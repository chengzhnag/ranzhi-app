import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'moment_models.dart';

/// 恢复合并结果统计。
class MergeReport {
  int themesAdded = 0;
  int entriesAdded = 0;
  int photosDownloaded = 0;
}

/// 「时光记」数据仓库：
///  - 元数据保存在 App 私有目录 `moments/moments.json`（纯 Dart JSON，原子写）；
///  - 照片保存在 `moments/<主题 id>/<照片 id>.jpg`；
///  - 缩略图缓存放在应用缓存目录 `moments_thumbs/`（系统可回收，重建即可）；
///  - 删除的主题/记录先进回收站（索引里打 deletedAt 标记），保留 30 天；
///  - 界面设置（列数、自动备份）存在 `moments/moments_settings.json`，不同步不上传。
///
/// 全部目录都在应用私有空间里，不写 MediaStore、不触发媒体扫描，
/// 所以照片不会出现在系统图库/相册或微信选图里。
class MomentsStore extends ChangeNotifier {
  MomentsStore._();

  static final MomentsStore instance = MomentsStore._();

  /// 回收站保留天数。
  static const int trashRetentionDays = 30;

  /// 一条记录最多照片数。
  static const int maxPhotosPerEntry = 9;

  final List<MomentTheme> _themes = <MomentTheme>[];
  final List<MomentEntry> _entries = <MomentEntry>[];

  String? _rootPath;
  bool _loaded = false;

  /// 照片文件是否存在的内存缓存（避免列表/统计反复同步查磁盘）。
  /// 所有增删照片的位置都会同步更新或清除这里。
  final Map<String, bool> _existsCache = <String, bool>{};
  Future<void>? _loading;

  int _gridColumns = 2;
  bool _autoBackup = false;

  /// 本地数据发生增删改后的回调（用于 Wi-Fi 下自动备份），由 App 启动时注入。
  Future<void> Function()? onLocalMutation;

  bool get loaded => _loaded;

  int get gridColumns => _gridColumns;
  bool get autoBackup => _autoBackup;

  /// 主题列表（回收站里的不算）：最近有变动的排前面。
  List<MomentTheme> get themes {
    final list = _themes.where((t) => !t.isTrashed).toList();
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  /// 回收站里的主题：最近删除的排前面。
  List<MomentTheme> get trashedThemes {
    final list = _themes.where((t) => t.isTrashed).toList();
    list.sort((a, b) => (b.deletedAt ?? 0).compareTo(a.deletedAt ?? 0));
    return list;
  }

  List<MomentEntry> get allEntries => List<MomentEntry>.unmodifiable(
        _entries.where((e) => !e.isTrashed && _isThemeActive(e.themeId)).toList(),
      );

  /// 回收站里单独删除的记录（所属主题本身还在的才单独展示）。
  List<MomentEntry> get trashedEntries {
    final list = _entries
        .where((e) => e.isTrashed && _isThemeActive(e.themeId))
        .toList();
    list.sort((a, b) => (b.deletedAt ?? 0).compareTo(a.deletedAt ?? 0));
    return list;
  }

  bool get hasTrash => trashedThemes.isNotEmpty || trashedEntries.isNotEmpty;

  int get trashCount => trashedThemes.length + trashedEntries.length;

  bool _isThemeActive(String themeId) {
    final t = _rawThemeById(themeId);
    return t != null && !t.isTrashed;
  }

  MomentTheme? themeById(String id) {
    for (final t in _themes) {
      if (t.id == id && !t.isTrashed) return t;
    }
    return null;
  }

  MomentTheme? _rawThemeById(String id) {
    for (final t in _themes) {
      if (t.id == id) return t;
    }
    return null;
  }

  MomentEntry? entryById(String id) {
    for (final e in _entries) {
      if (e.id == id && !e.isTrashed && _isThemeActive(e.themeId)) return e;
    }
    return null;
  }

  MomentEntry? _rawEntryById(String id) {
    for (final e in _entries) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// 某主题下的记录（不含回收站）：日期新的在前；同一天按创建时间新的在前。
  List<MomentEntry> entriesOf(String themeId) {
    final list = _entries
        .where((e) => e.themeId == themeId && !e.isTrashed)
        .toList();
    list.sort((a, b) {
      final byDate = b.date.compareTo(a.date);
      if (byDate != 0) return byDate;
      return b.createdAt.compareTo(a.createdAt);
    });
    return list;
  }

  int entryCountOf(String themeId) => entriesOf(themeId).length;

  /// 某主题在回收站里的记录数（主题被删时连同记录一起进回收站）。
  int trashedEntryCountOf(String themeId) =>
      _entries.where((e) => e.themeId == themeId && e.isTrashed).length;

  /// 主题封面：取日期最新、且封面照片文件还在的那条记录。
  MomentEntry? coverOf(String themeId) {
    final list = entriesOf(themeId);
    for (final e in list) {
      if (photoExists(e)) return e;
    }
    return null;
  }

  /// 主题最早与最晚记录日期（用于导出摘要），没有记录返回 null。
  MomentDateSpan? dateSpanOf(String themeId) {
    final list = entriesOf(themeId);
    if (list.isEmpty) return null;
    String minD = list.first.date;
    String maxD = list.first.date;
    for (final e in list) {
      if (e.date.compareTo(minD) < 0) minD = e.date;
      if (e.date.compareTo(maxD) > 0) maxD = e.date;
    }
    return MomentDateSpan(start: parseYmd(minD), end: parseYmd(maxD));
  }

  // ── 路径 ────────────────────────────────────────────────────────────

  String get rootPath {
    final r = _rootPath;
    if (r == null) throw StateError('时光记数据尚未加载');
    return r;
  }

  String photoPathOfId(String themeId, String photoId) =>
      p.join(rootPath, themeId, '$photoId.jpg');

  /// 记录封面照片路径（第一张）。
  String photoPathOf(MomentEntry e) => photoPathOfId(e.themeId, e.coverPhotoId);

  bool photoExistsId(String themeId, String photoId) {
    final key = _photoKey(themeId, photoId);
    final cached = _existsCache[key];
    if (cached != null) return cached;
    final exists = File(photoPathOfId(themeId, photoId)).existsSync();
    _existsCache[key] = exists;
    return exists;
  }

  bool photoExists(MomentEntry e) => photoExistsId(e.themeId, e.coverPhotoId);

  /// 记录里实际存在文件的照片 id（按封面顺序）。
  List<String> existingPhotoIds(MomentEntry e) =>
      e.photos.where((pid) => photoExistsId(e.themeId, pid)).toList();

  int photoCountOf(MomentEntry e) => existingPhotoIds(e).length;

  Future<String> thumbPathOfId(String photoId) async {
    final tmp = await getTemporaryDirectory();
    // v2：旧缓存可能没按 EXIF 转正，换目录让缩略图重新生成一次。
    return p.join(tmp.path, 'moments_thumbs_v2', '$photoId.jpg');
  }

  Future<String> thumbPathOf(MomentEntry e) => thumbPathOfId(e.coverPhotoId);

  Future<String> newTempPhotoPath() async {
    final tmp = await getTemporaryDirectory();
    final dir = Directory(p.join(tmp.path, 'moments_tmp'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return p.join(dir.path, 'cap_${newMomentId('c')}.jpg');
  }

  Future<void> _removeThumbOfId(String photoId) async {
    try {
      final tmp = await getTemporaryDirectory();
      final f = File(p.join(tmp.path, 'moments_thumbs_v2', '$photoId.jpg'));
      if (await f.exists()) await f.delete();
    } catch (_) {
      // 缓存清理失败不影响主流程。
    }
  }

  String _photoKey(String themeId, String photoId) => '$themeId/$photoId';

  // ── 加载与持久化 ─────────────────────────────────────────────────────

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loading ??= _load();
    await _loading;
  }

  Future<void> _load() async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final root = Directory(p.join(docs.path, 'moments'));
      if (!await root.exists()) await root.create(recursive: true);
      _rootPath = root.path;
      _existsCache.clear();

      final file = File(p.join(root.path, 'moments.json'));
      if (await file.exists()) {
        try {
          final raw = await file.readAsString();
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            final idx = parseMomentsIndex(Map<String, dynamic>.from(decoded));
            _themes
              ..clear()
              ..addAll(idx.themes);
            _entries
              ..clear()
              ..addAll(idx.entries);
          }
        } catch (_) {
          // 索引损坏：先改名保留现场，避免下次保存把原文件覆盖得无迹可寻。
          try {
            final bad = file.renameSync(
              p.join(root.path, 'moments.corrupt-${DateTime.now().millisecondsSinceEpoch}.json'),
            );
            assert(bad.existsSync() || !bad.existsSync());
          } catch (_) {
            // 保留失败也不阻塞启动。
          }
        }
      }
      await _loadSettings();
      await _purgeExpiredTrash(silentLoad: true);
    } catch (_) {
      // 初始化失败按空库处理，页面会给出空态。
      _rootPath ??= '';
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _loadSettings() async {
    if (_rootPath == null || _rootPath!.isEmpty) return;
    try {
      final f = File(p.join(_rootPath!, 'moments_settings.json'));
      if (!await f.exists()) return;
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is Map) {
        final cols = int.tryParse('${decoded['gridColumns'] ?? 2}') ?? 2;
        _gridColumns = cols.clamp(1, 3);
        _autoBackup = decoded['autoBackup'] == true;
      }
    } catch (_) {
      // 设置损坏时回退默认值。
    }
  }

  Future<void> _persistSettings() async {
    if (_rootPath == null || _rootPath!.isEmpty) return;
    try {
      final f = File(p.join(_rootPath!, 'moments_settings.json'));
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'gridColumns': _gridColumns,
          'autoBackup': _autoBackup,
        }),
        flush: true,
      );
      await tmp.rename(f.path);
    } catch (_) {
      // 设置保存失败不影响主流程。
    }
  }

  Future<void> setGridColumns(int columns) async {
    await ensureLoaded();
    final v = columns.clamp(1, 3);
    if (v == _gridColumns) return;
    _gridColumns = v;
    await _persistSettings();
    notifyListeners();
  }

  Future<void> setAutoBackup(bool enabled) async {
    await ensureLoaded();
    if (enabled == _autoBackup) return;
    _autoBackup = enabled;
    await _persistSettings();
    notifyListeners();
  }

  /// 回收站里超过 30 天的内容彻底清理。
  Future<void> _purgeExpiredTrash({bool silentLoad = false}) async {
    if (_rootPath == null || _rootPath!.isEmpty) return;
    final cutoff =
        DateTime.now().millisecondsSinceEpoch - trashRetentionDays * 24 * 3600 * 1000;
    final doomedThemes =
        _themes.where((t) => t.deletedAt != null && t.deletedAt! <= cutoff).toList();
    final doomedEntries = _entries
        .where((e) =>
            e.deletedAt != null &&
            e.deletedAt! <= cutoff &&
            !doomedThemes.any((t) => t.id == e.themeId))
        .toList();
    if (doomedThemes.isEmpty && doomedEntries.isEmpty) return;

    final removedEntries = <MomentEntry>[];
    for (final t in doomedThemes) {
      final owned = _entries.where((e) => e.themeId == t.id).toList();
      removedEntries.addAll(owned);
      _entries.removeWhere((e) => e.themeId == t.id);
      _themes.removeWhere((x) => x.id == t.id);
    }
    for (final e in doomedEntries) {
      _entries.removeWhere((x) => x.id == e.id);
      removedEntries.add(e);
    }
    await _persist();
    for (final e in removedEntries) {
      await _deleteEntryFiles(e);
    }
    for (final t in doomedThemes) {
      await _deleteThemeDir(t.id);
    }
  }

  Map<String, dynamic> _toPersistJson() => {
        'app': 'ranzhi-moments',
        'version': 2,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
        'themes': _themes.map((t) => t.toJson()).toList(),
        'entries': _entries.map((e) => e.toJson()).toList(),
      };

  /// 对外（导出 / WebDAV）的索引：只含正常状态的内容，不含回收站和设置。
  Map<String, dynamic> toIndexJson() => {
        'app': 'ranzhi-moments',
        'version': 2,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
        'themes': themes.map((t) => t.toJson()).toList(),
        'entries': allEntries.map((e) => e.toJson()).toList(),
      };

  Future<void> _persist() async {
    if (_rootPath == null || _rootPath!.isEmpty) return;
    final file = File(p.join(_rootPath!, 'moments.json'));
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(_toPersistJson()), flush: true);
    await tmp.rename(file.path);
  }

  Future<void> _touchTheme(String themeId, int now) async {
    final t = _rawThemeById(themeId);
    if (t != null) t.updatedAt = now;
  }

  void _fireLocalMutation() {
    final cb = onLocalMutation;
    if (cb == null) return;
    Future<void>(() async {
      try {
        await cb();
      } catch (_) {
        // 自动备份失败不影响本机保存。
      }
    });
  }

  // ── 文件移动与清理 ───────────────────────────────────────────────────

  Future<void> _moveIntoPlace(String srcPath, String dstPath) async {
    final src = File(srcPath);
    if (!await src.exists()) {
      throw StateError('照片文件不存在，请重新拍摄或选择');
    }
    final dst = File(dstPath);
    if (!await dst.parent.exists()) await dst.parent.create(recursive: true);
    try {
      await src.rename(dstPath);
    } catch (_) {
      // 跨分区/目标已存在时退回复制再删。
      await src.copy(dstPath);
      try {
        await src.delete();
      } catch (_) {
        // 临时文件删不掉不影响记录保存。
      }
    }
  }

  Future<void> _deleteEntryFiles(MomentEntry e) async {
    for (final pid in e.photos) {
      _existsCache.remove(_photoKey(e.themeId, pid));
      try {
        final f = File(photoPathOfId(e.themeId, pid));
        if (await f.exists()) await f.delete();
      } catch (_) {
        // 忽略单文件删除失败。
      }
      await _removeThumbOfId(pid);
    }
  }

  Future<void> _deleteThemeDir(String themeId) async {
    try {
      final dir = Directory(p.join(rootPath, themeId));
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {
      // 忽略单目录删除失败。
    }
  }

  // ── 主题 ────────────────────────────────────────────────────────────

  Future<MomentTheme> createTheme(String name, {String description = ''}) async {
    await ensureLoaded();
    final now = DateTime.now().millisecondsSinceEpoch;
    final theme = MomentTheme(
      id: newMomentId('t'),
      name: name.trim(),
      description: description.trim(),
      createdAt: now,
      updatedAt: now,
    );
    _themes.add(theme);
    await _persist();
    notifyListeners();
    _fireLocalMutation();
    return theme;
  }

  /// 修改主题名称 / 描述；description 为 null 时保持原值。
  Future<void> renameTheme(
    String themeId,
    String name, {
    String? description,
  }) async {
    await ensureLoaded();
    final theme = themeById(themeId);
    if (theme == null) return;
    theme.name = name.trim();
    if (description != null) theme.description = description.trim();
    theme.updatedAt = DateTime.now().millisecondsSinceEpoch;
    await _persist();
    notifyListeners();
    _fireLocalMutation();
  }

  /// 删除主题：移入回收站（连同其中的记录），30 天内可恢复。
  Future<void> deleteTheme(String themeId) async {
    await ensureLoaded();
    final theme = themeById(themeId);
    if (theme == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    theme.deletedAt = now;
    for (final e in _entries) {
      if (e.themeId == themeId && !e.isTrashed) e.deletedAt = now;
    }
    await _persist();
    notifyListeners();
    _fireLocalMutation();
  }

  /// 从回收站恢复主题（连同里面的记录）。
  Future<void> restoreTheme(String themeId) async {
    await ensureLoaded();
    await _purgeExpiredTrash();
    final theme = _rawThemeById(themeId);
    if (theme == null || !theme.isTrashed) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    // 只恢复和主题同一批被删的记录，之前单独删进回收站的记录仍留在回收站。
    final stamp = theme.deletedAt;
    theme.deletedAt = null;
    theme.updatedAt = now;
    for (final e in _entries) {
      if (e.themeId == themeId && e.deletedAt == stamp && stamp != null) {
        e.deletedAt = null;
      }
    }
    await _persist();
    notifyListeners();
    _fireLocalMutation();
  }

  /// 彻底删除主题（清空回收站里的这个主题，不可恢复）。
  Future<void> purgeTheme(String themeId) async {
    await ensureLoaded();
    final theme = _rawThemeById(themeId);
    if (theme == null) return;
    final doomed = _entries.where((e) => e.themeId == themeId).toList();
    _entries.removeWhere((e) => e.themeId == themeId);
    _themes.removeWhere((t) => t.id == themeId);
    await _persist();
    notifyListeners();
    for (final e in doomed) {
      await _deleteEntryFiles(e);
    }
    await _deleteThemeDir(themeId);
  }

  /// 保存主题的拍照提醒设置；传 null 表示清除。
  Future<void> setThemeReminder(String themeId, MomentReminder? reminder) async {
    await ensureLoaded();
    final theme = themeById(themeId);
    if (theme == null) return;
    theme.reminder = reminder;
    await _persist();
    notifyListeners();
  }

  // ── 记录 ────────────────────────────────────────────────────────────

  /// 新增一条记录：把临时照片移入私有目录，第一张为封面。
  Future<MomentEntry> addEntry({
    required String themeId,
    required List<String> photoSourcePaths,
    required String date,
    String note = '',
  }) async {
    await ensureLoaded();
    final theme = themeById(themeId);
    if (theme == null) throw StateError('主题不存在');
    final sources = photoSourcePaths.where((s) => s.trim().isNotEmpty).toList();
    if (sources.isEmpty) throw StateError('至少需要一张照片');
    if (sources.length > maxPhotosPerEntry) {
      throw StateError('一条记录最多 $maxPhotosPerEntry 张照片');
    }
    for (final s in sources) {
      if (!await File(s).exists()) throw StateError('照片文件不存在，请重新拍摄或选择');
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final entryId = newMomentId('e');
    // 第一张照片 id 与记录 id 相同，兼容 v1 的存储与备份路径。
    final photoIds = <String>[entryId];
    for (var i = 1; i < sources.length; i++) {
      photoIds.add(newMomentId('p'));
    }
    final dir = Directory(p.join(rootPath, themeId));
    if (!await dir.exists()) await dir.create(recursive: true);
    for (var i = 0; i < sources.length; i++) {
      await _moveIntoPlace(sources[i], photoPathOfId(themeId, photoIds[i]));
      _existsCache[_photoKey(themeId, photoIds[i])] = true;
    }
    final entry = MomentEntry(
      id: entryId,
      themeId: themeId,
      date: date,
      note: note.trim(),
      createdAt: now,
      updatedAt: now,
      photos: photoIds,
    );
    _entries.add(entry);
    theme.updatedAt = now;
    await _persist();
    notifyListeners();
    _fireLocalMutation();
    return entry;
  }

  /// 修改记录：日期 / 备注，并可增删照片（删到一张不剩会报错）。
  Future<void> updateEntry(
    String entryId, {
    String? date,
    String? note,
    List<String> addPhotoSourcePaths = const <String>[],
    List<String> removePhotoIds = const <String>[],
    List<String>? photoOrder,
  }) async {
    await ensureLoaded();
    final entry = entryById(entryId);
    if (entry == null) return;
    final adds = addPhotoSourcePaths.where((s) => s.trim().isNotEmpty).toList();
    final remaining = <String>[];
    if (photoOrder != null) {
      // 按编辑页给的顺序保留既有照片（用于换封面 / 调整顺序）。
      for (final pid in photoOrder) {
        if (entry.photos.contains(pid) &&
            !removePhotoIds.contains(pid) &&
            !remaining.contains(pid)) {
          remaining.add(pid);
        }
      }
      for (final pid in entry.photos) {
        if (!removePhotoIds.contains(pid) && !remaining.contains(pid)) {
          remaining.add(pid);
        }
      }
    } else {
      remaining.addAll(entry.photos.where((pid) => !removePhotoIds.contains(pid)));
    }
    if (remaining.isEmpty && adds.isEmpty) {
      throw StateError('至少保留一张照片，想清空请直接删除这条记录');
    }
    if (remaining.length + adds.length > maxPhotosPerEntry) {
      throw StateError('一条记录最多 $maxPhotosPerEntry 张照片');
    }
    for (final s in adds) {
      if (!await File(s).exists()) throw StateError('照片文件不存在，请重新选择');
    }
    final newIds = <String>[];
    for (var i = 0; i < adds.length; i++) {
      newIds.add(newMomentId('p'));
    }
    for (var i = 0; i < adds.length; i++) {
      await _moveIntoPlace(adds[i], photoPathOfId(entry.themeId, newIds[i]));
      _existsCache[_photoKey(entry.themeId, newIds[i])] = true;
    }
    final removed = entry.photos
        .where((pid) => removePhotoIds.contains(pid))
        .toList();
    entry.photos = <String>[...remaining, ...newIds];
    if (date != null) entry.date = date;
    if (note != null) entry.note = note.trim();
    entry.updatedAt = DateTime.now().millisecondsSinceEpoch;
    await _touchTheme(entry.themeId, entry.updatedAt);
    await _persist();
    notifyListeners();
    for (final pid in removed) {
      _existsCache.remove(_photoKey(entry.themeId, pid));
      try {
        final f = File(photoPathOfId(entry.themeId, pid));
        if (await f.exists()) await f.delete();
      } catch (_) {
        // 忽略单文件删除失败。
      }
      await _removeThumbOfId(pid);
    }
    _fireLocalMutation();
  }

  /// 从一条多图记录里删除单张照片（其余照片与备注保留）。
  Future<void> removePhotoFromEntry(String entryId, String photoId) async {
    await ensureLoaded();
    final entry = entryById(entryId);
    if (entry == null) return;
    if (!entry.photos.contains(photoId)) return;
    if (entry.photos.length <= 1) {
      throw StateError('至少保留一张照片，想清空请直接删除这条记录');
    }
    entry.photos = entry.photos.where((pid) => pid != photoId).toList();
    entry.updatedAt = DateTime.now().millisecondsSinceEpoch;
    await _touchTheme(entry.themeId, entry.updatedAt);
    await _persist();
    notifyListeners();
    _existsCache.remove(_photoKey(entry.themeId, photoId));
    try {
      final f = File(photoPathOfId(entry.themeId, photoId));
      if (await f.exists()) await f.delete();
    } catch (_) {
      // 忽略单文件删除失败。
    }
    await _removeThumbOfId(photoId);
    _fireLocalMutation();
  }

  /// 照片内容被就地修改（例如旋转）后标记记录有更新，触发自动备份。
  Future<void> markEntryPhotoChanged(String entryId) async {
    await ensureLoaded();
    final entry = entryById(entryId);
    if (entry == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    entry.updatedAt = now;
    await _touchTheme(entry.themeId, now);
    await _persist();
    notifyListeners();
    _fireLocalMutation();
  }

  /// 删除记录：移入回收站，30 天内可恢复。
  Future<void> deleteEntry(String entryId) async {
    await ensureLoaded();
    final entry = entryById(entryId);
    if (entry == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    entry.deletedAt = now;
    await _touchTheme(entry.themeId, now);
    await _persist();
    notifyListeners();
    _fireLocalMutation();
  }

  /// 从回收站恢复记录。
  Future<void> restoreEntry(String entryId) async {
    await ensureLoaded();
    await _purgeExpiredTrash();
    final entry = _rawEntryById(entryId);
    if (entry == null || !entry.isTrashed) return;
    if (!_isThemeActive(entry.themeId)) return;
    entry.deletedAt = null;
    await _touchTheme(entry.themeId, DateTime.now().millisecondsSinceEpoch);
    await _persist();
    notifyListeners();
    _fireLocalMutation();
  }

  /// 彻底删除一条记录（不可恢复）。
  Future<void> purgeEntry(String entryId) async {
    await ensureLoaded();
    final entry = _rawEntryById(entryId);
    if (entry == null) return;
    _entries.removeWhere((e) => e.id == entryId);
    await _persist();
    notifyListeners();
    await _deleteEntryFiles(entry);
  }

  // ── 云端恢复合并 ─────────────────────────────────────────────────────

  /// 把云端索引合并进本地：
  ///  - 只新增本机缺少的主题/记录，不删除本机已有内容；
  ///  - 同一 id 以 updatedAt 较新的为准；
  ///  - 每张照片按 photoId 下载，缺哪张补哪张；
  ///  - 本机已删除（回收站）的记录不会被云端旧备份复活。
  Future<MergeReport> restoreFromRemote({
    required List<MomentTheme> remoteThemes,
    required List<MomentEntry> remoteEntries,
    required Future<List<int>?> Function(String themeId, String photoId) fetchPhoto,
  }) async {
    await ensureLoaded();
    final report = MergeReport();

    // 主题：并集，较新者胜。
    for (final rt in remoteThemes) {
      if (rt.id.isEmpty) continue;
      final local = _rawThemeById(rt.id);
      if (local == null) {
        _themes.add(MomentTheme(
          id: rt.id,
          name: rt.name.trim().isEmpty ? '未命名主题' : rt.name.trim(),
          description: rt.description.trim(),
          createdAt: rt.createdAt,
          updatedAt: rt.updatedAt,
        ));
        report.themesAdded++;
      } else if (!local.isTrashed && rt.updatedAt > local.updatedAt) {
        local.name = rt.name.trim().isEmpty ? local.name : rt.name.trim();
        local.description = rt.description.trim();
        local.updatedAt = rt.updatedAt;
      }
    }

    // 记录：逐条补齐。
    for (final re in remoteEntries) {
      if (re.id.isEmpty || re.themeId.isEmpty) continue;
      final theme = _rawThemeById(re.themeId);
      if (theme == null) continue; // 孤儿记录丢弃
      if (theme.isTrashed) continue; // 本机主题在回收站里，不恢复
      final local = _rawEntryById(re.id);

      final existingIds = <String>[];
      for (final pid in re.photos) {
        final dest = File(photoPathOfId(re.themeId, pid));
        var ok = await dest.exists();
        if (!ok) {
          List<int>? bytes;
          try {
            bytes = await fetchPhoto(re.themeId, pid);
          } catch (_) {
            bytes = null;
          }
          if (bytes != null && bytes.isNotEmpty) {
            await dest.parent.create(recursive: true);
            final part = File('${dest.path}.part');
            await part.writeAsBytes(bytes, flush: true);
            await part.rename(dest.path);
            ok = true;
            report.photosDownloaded++;
          }
        }
        if (ok) {
          _existsCache[_photoKey(re.themeId, pid)] = true;
          existingIds.add(pid);
        }
      }

      if (local == null) {
        if (existingIds.isEmpty) continue; // 没有原图不凭空造一条空记录
        _entries.add(MomentEntry(
          id: re.id,
          themeId: re.themeId,
          date: re.date,
          note: re.note,
          createdAt: re.createdAt,
          updatedAt: re.updatedAt,
          photos: existingIds,
        ));
        report.entriesAdded++;
      } else {
        if (local.isTrashed) continue; // 本机已删除，不复活
        final newer = re.updatedAt > local.updatedAt;
        final localSet = local.photos.toSet();
        // 云端有、本机列表里还没有的照片（上次下载失败，这次补上了）。
        final hasExtra = existingIds.any((pid) => !localSet.contains(pid));
        if (newer) {
          local.date = re.date;
          local.note = re.note;
        }
        if (existingIds.isNotEmpty && (newer || hasExtra)) {
          // 按云端顺序合并已经可用的照片，同时保留本机独有的照片。
          final merged = <String>[];
          for (final pid in re.photos) {
            if (existingIds.contains(pid)) merged.add(pid);
          }
          for (final pid in local.photos) {
            if (!merged.contains(pid)) merged.add(pid);
          }
          if (merged.isNotEmpty && !_sameList(merged, local.photos)) {
            local.photos = merged;
            if (!newer) {
              // 只是补齐了缺失照片：更新时间让下次备份把新索引传到云端。
              local.updatedAt = DateTime.now().millisecondsSinceEpoch;
            }
          }
        }
        if (newer) local.updatedAt = re.updatedAt;
      }
    }

    await _persist();
    notifyListeners();
    return report;
  }
}

bool _sameList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 简单的日期区间（数据层不依赖 Material）。
class MomentDateSpan {
  final DateTime start;
  final DateTime end;
  const MomentDateSpan({required this.start, required this.end});
}
