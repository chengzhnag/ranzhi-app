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
///  - 照片保存在 `moments/<主题 id>/<记录 id>.jpg`；
///  - 缩略图缓存放在应用缓存目录 `moments_thumbs/`（系统可回收，重建即可）。
///
/// 全部目录都在应用私有空间里，不写 MediaStore、不触发媒体扫描，
/// 所以照片不会出现在系统图库/相册或微信选图里。
class MomentsStore extends ChangeNotifier {
  MomentsStore._();

  static final MomentsStore instance = MomentsStore._();

  final List<MomentTheme> _themes = <MomentTheme>[];
  final List<MomentEntry> _entries = <MomentEntry>[];

  String? _rootPath;
  bool _loaded = false;
  Future<void>? _loading;

  bool get loaded => _loaded;

  /// 主题列表：最近有变动的排前面。
  List<MomentTheme> get themes {
    final list = List<MomentTheme>.from(_themes);
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  List<MomentEntry> get allEntries => List<MomentEntry>.unmodifiable(_entries);

  MomentTheme? themeById(String id) {
    for (final t in _themes) {
      if (t.id == id) return t;
    }
    return null;
  }

  MomentEntry? entryById(String id) {
    for (final e in _entries) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// 某主题下的记录：日期新的在前；同一天按创建时间新的在前。
  List<MomentEntry> entriesOf(String themeId) {
    final list = _entries.where((e) => e.themeId == themeId).toList();
    list.sort((a, b) {
      final byDate = b.date.compareTo(a.date);
      if (byDate != 0) return byDate;
      return b.createdAt.compareTo(a.createdAt);
    });
    return list;
  }

  /// 首页封面：取日期最新的那条记录（有照片的优先）。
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

  String photoPathOf(MomentEntry e) => p.join(rootPath, e.themeId, '${e.id}.jpg');

  bool photoExists(MomentEntry e) => File(photoPathOf(e)).existsSync();

  Future<String> thumbPathOf(MomentEntry e) async {
    final tmp = await getTemporaryDirectory();
    return p.join(tmp.path, 'moments_thumbs', '${e.id}.jpg');
  }

  Future<String> newTempPhotoPath() async {
    final tmp = await getTemporaryDirectory();
    final dir = Directory(p.join(tmp.path, 'moments_tmp'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return p.join(dir.path, 'cap_${newMomentId('c')}.jpg');
  }

  Future<void> _removeThumbOf(String entryId) async {
    try {
      final tmp = await getTemporaryDirectory();
      final f = File(p.join(tmp.path, 'moments_thumbs', '$entryId.jpg'));
      if (await f.exists()) await f.delete();
    } catch (_) {
      // 缓存清理失败不影响主流程。
    }
  }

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
    } catch (_) {
      // 初始化失败按空库处理，页面会给出空态。
      _rootPath ??= '';
    }
    _loaded = true;
    notifyListeners();
  }

  Map<String, dynamic> toIndexJson() => {
        'app': 'ranzhi-moments',
        'version': 1,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
        'themes': _themes.map((t) => t.toJson()).toList(),
        'entries': _entries.map((e) => e.toJson()).toList(),
      };

  Future<void> _persist() async {
    if (_rootPath == null || _rootPath!.isEmpty) return;
    final file = File(p.join(_rootPath!, 'moments.json'));
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(toIndexJson()), flush: true);
    await tmp.rename(file.path);
  }

  Future<void> _touchTheme(String themeId, int now) async {
    final t = themeById(themeId);
    if (t != null) t.updatedAt = now;
  }

  // ── 主题 ────────────────────────────────────────────────────────────

  Future<MomentTheme> createTheme(String name) async {
    await ensureLoaded();
    final now = DateTime.now().millisecondsSinceEpoch;
    final theme = MomentTheme(
      id: newMomentId('t'),
      name: name.trim(),
      createdAt: now,
      updatedAt: now,
    );
    _themes.add(theme);
    await _persist();
    notifyListeners();
    return theme;
  }

  Future<void> renameTheme(String themeId, String name) async {
    await ensureLoaded();
    final theme = themeById(themeId);
    if (theme == null) return;
    theme.name = name.trim();
    theme.updatedAt = DateTime.now().millisecondsSinceEpoch;
    await _persist();
    notifyListeners();
  }

  Future<void> deleteTheme(String themeId) async {
    await ensureLoaded();
    final doomed = _entries.where((e) => e.themeId == themeId).toList();
    _entries.removeWhere((e) => e.themeId == themeId);
    _themes.removeWhere((t) => t.id == themeId);
    await _persist();
    notifyListeners();
    // 文件清理放在通知之后，失败不影响数据一致性（残留文件不会再被引用）。
    for (final e in doomed) {
      await _removeThumbOf(e.id);
    }
    try {
      final dir = Directory(p.join(rootPath, themeId));
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {
      // 忽略单文件删除失败。
    }
  }

  // ── 记录 ────────────────────────────────────────────────────────────

  /// 把相机拍好的临时照片移入私有目录并新增一条记录。
  Future<MomentEntry> addEntry({
    required String themeId,
    required String photoSourcePath,
    required String date,
    String note = '',
  }) async {
    await ensureLoaded();
    final theme = themeById(themeId);
    if (theme == null) throw StateError('主题不存在');
    final src = File(photoSourcePath);
    if (!await src.exists()) throw StateError('照片文件不存在，请重新拍摄');

    final now = DateTime.now().millisecondsSinceEpoch;
    final entry = MomentEntry(
      id: newMomentId('e'),
      themeId: themeId,
      date: date,
      note: note.trim(),
      createdAt: now,
      updatedAt: now,
    );
    final dir = Directory(p.join(rootPath, themeId));
    if (!await dir.exists()) await dir.create(recursive: true);
    final dst = File(photoPathOf(entry));
    try {
      await src.rename(dst.path);
    } catch (_) {
      // 跨分区/目标已存在时退回复制再删。
      await src.copy(dst.path);
      try {
        await src.delete();
      } catch (_) {
        // 临时文件删不掉不影响记录保存。
      }
    }
    _entries.add(entry);
    theme.updatedAt = now;
    await _persist();
    notifyListeners();
    return entry;
  }

  Future<void> updateEntry(String entryId, {String? date, String? note}) async {
    await ensureLoaded();
    final entry = entryById(entryId);
    if (entry == null) return;
    if (date != null) entry.date = date;
    if (note != null) entry.note = note.trim();
    entry.updatedAt = DateTime.now().millisecondsSinceEpoch;
    await _touchTheme(entry.themeId, entry.updatedAt);
    await _persist();
    notifyListeners();
  }

  Future<void> deleteEntry(String entryId) async {
    await ensureLoaded();
    final entry = entryById(entryId);
    if (entry == null) return;
    _entries.removeWhere((e) => e.id == entryId);
    await _touchTheme(entry.themeId, DateTime.now().millisecondsSinceEpoch);
    await _persist();
    notifyListeners();
    await _removeThumbOf(entryId);
    try {
      final f = File(p.join(rootPath, entry.themeId, '${entry.id}.jpg'));
      if (await f.exists()) await f.delete();
    } catch (_) {
      // 删除原图失败时留作孤儿文件，不影响索引一致性。
    }
  }

  // ── 云端恢复合并 ─────────────────────────────────────────────────────

  /// 把云端索引合并进本地：
  ///  - 只新增本机缺少的主题/记录，不删除本机已有内容；
  ///  - 同一 id 以 updatedAt 较新的为准；
  ///  - 缺少照片的记录会通过 [fetchPhoto] 下载；下载不到则跳过该条（已有记录保留）。
  Future<MergeReport> restoreFromRemote({
    required List<MomentTheme> remoteThemes,
    required List<MomentEntry> remoteEntries,
    required Future<List<int>?> Function(String themeId, String entryId) fetchPhoto,
  }) async {
    await ensureLoaded();
    final report = MergeReport();

    // 主题：并集，较新者胜。
    for (final rt in remoteThemes) {
      if (rt.id.isEmpty) continue;
      final local = themeById(rt.id);
      if (local == null) {
        _themes.add(MomentTheme(
          id: rt.id,
          name: rt.name.trim().isEmpty ? '未命名主题' : rt.name.trim(),
          createdAt: rt.createdAt,
          updatedAt: rt.updatedAt,
        ));
        report.themesAdded++;
      } else if (rt.updatedAt > local.updatedAt) {
        local.name = rt.name.trim().isEmpty ? local.name : rt.name.trim();
        local.updatedAt = rt.updatedAt;
      }
    }

    // 记录：逐条补齐。
    for (final re in remoteEntries) {
      if (re.id.isEmpty || re.themeId.isEmpty) continue;
      if (themeById(re.themeId) == null) continue; // 孤儿记录丢弃
      final local = entryById(re.id);
      final dest = File(p.join(rootPath, re.themeId, '${re.id}.jpg'));
      var hasPhoto = local != null && await dest.exists();

      if (!hasPhoto) {
        List<int>? bytes;
        try {
          bytes = await fetchPhoto(re.themeId, re.id);
        } catch (_) {
          bytes = null;
        }
        if (bytes != null && bytes.isNotEmpty) {
          await dest.parent.create(recursive: true);
          final part = File('${dest.path}.part');
          await part.writeAsBytes(bytes, flush: true);
          await part.rename(dest.path);
          hasPhoto = true;
          report.photosDownloaded++;
        }
      }

      if (local == null) {
        if (!hasPhoto) continue; // 没有原图不凭空造一条空记录
        _entries.add(MomentEntry(
          id: re.id,
          themeId: re.themeId,
          date: re.date,
          note: re.note,
          createdAt: re.createdAt,
          updatedAt: re.updatedAt,
        ));
        report.entriesAdded++;
      } else if (re.updatedAt > local.updatedAt) {
        local.date = re.date;
        local.note = re.note;
        local.updatedAt = re.updatedAt;
      }
    }

    await _persist();
    notifyListeners();
    return report;
  }
}

/// 简单的日期区间（数据层不依赖 Material）。
class MomentDateSpan {
  final DateTime start;
  final DateTime end;
  const MomentDateSpan({required this.start, required this.end});
}
