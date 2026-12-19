import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'cast_models.dart';

/// 「投屏排播」数据仓库：
///  - 配置保存在 App 私有目录 `cast/config.json`（视频列表、已选广告、播放规则、上次设备）；
///  - 内部广告库保存在 `cast/library.json`，同时容纳「手机本地添加」和「WebDAV 下载」的广告；
///    WebDAV 下载的视频文件放在 `cast/cast_library/`，本地广告保存系统选择器给的 content:// 地址；
///  - 「选择广告」只从内部广告库勾选，已选广告用 libraryId 指向库中条目；
///  - 内存操作立即生效并异步落盘；测试环境取不到目录时仍保留内存状态，不影响逻辑测试。
class CastStore extends ChangeNotifier {
  CastStore._();

  static final CastStore instance = CastStore._();

  bool _loaded = false;
  Future<void>? _loading;
  String? _rootPath;

  final List<CastVideoItem> _videos = <CastVideoItem>[];
  final List<CastAdItem> _ads = <CastAdItem>[];
  final List<CastLibraryItem> _library = <CastLibraryItem>[];

  int _intervalMinutes = 5;
  bool _shuffleAds = false;
  bool _loopVideos = true;
  bool _adsEnabled = true;
  String _adDir = 'ranzhi/ads';
  CastDevice? _lastDevice;

  bool get loaded => _loaded;
  String get rootPath => _rootPath ?? '';
  String get libraryDir =>
      rootPath.isEmpty ? '' : p.join(rootPath, 'cast_library');

  List<CastVideoItem> get videos => List<CastVideoItem>.unmodifiable(_videos);
  List<CastAdItem> get ads => List<CastAdItem>.unmodifiable(_ads);
  List<CastLibraryItem> get library =>
      List<CastLibraryItem>.unmodifiable(_library);

  int get intervalMinutes => _intervalMinutes;
  bool get shuffleAds => _shuffleAds;
  bool get loopVideos => _loopVideos;
  bool get adsEnabled => _adsEnabled;
  String get adDir => _adDir;
  CastDevice? get lastDevice => _lastDevice;

  int get totalVideoMs {
    var n = 0;
    for (final v in _videos) {
      n += v.durationMs;
    }
    return n;
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loading ??= _load();
    await _loading;
  }

  Future<void> _load() async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final root = Directory(p.join(docs.path, 'cast'));
      if (!await root.exists()) await root.create(recursive: true);
      _rootPath = root.path;
      await _loadConfig(File(p.join(root.path, 'config.json')));
      await _loadLibrary(File(p.join(root.path, 'library.json')));
      await _migrateLegacyLocalAds();
    } catch (_) {
      _rootPath ??= '';
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _loadConfig(File file) async {
    if (!await file.exists()) return;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return;
      final map = Map<String, dynamic>.from(decoded);
      final vs = map['videos'];
      if (vs is List) {
        _videos
          ..clear()
          ..addAll(
            vs.whereType<Map>().map(
                  (e) => CastVideoItem.fromJson(Map<String, dynamic>.from(e)),
                ),
          );
      }
      final asList = map['ads'];
      if (asList is List) {
        _ads
          ..clear()
          ..addAll(
            asList.whereType<Map>().map(
                  (e) => CastAdItem.fromJson(Map<String, dynamic>.from(e)),
                ),
          );
      }
      final rules = map['rules'];
      if (rules is Map) {
        final r = Map<String, dynamic>.from(rules);
        final interval = r['intervalMinutes'];
        if (interval is num) _intervalMinutes = interval.toInt().clamp(1, 120);
        _shuffleAds = r['shuffleAds'] == true;
        _loopVideos = r['loopVideos'] != false;
        _adsEnabled = r['adsEnabled'] != false;
        final dir = (r['adDir'] ?? '').toString().trim();
        if (dir.isNotEmpty) _adDir = dir;
      }
      final dev = map['lastDevice'];
      if (dev is Map) {
        final d = CastDevice.fromJson(Map<String, dynamic>.from(dev));
        if (d.controlUrl.isNotEmpty) _lastDevice = d;
      }
    } catch (_) {
      // 配置损坏时回退默认值。
    }
  }

  Future<void> _loadLibrary(File file) async {
    if (!await file.exists()) return;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return;
      _library
        ..clear()
        ..addAll(
          decoded.whereType<Map>().map(
                (e) => CastLibraryItem.fromJson(Map<String, dynamic>.from(e)),
              ),
        );
    } catch (_) {
      // 素材库索引损坏时回退为空。
    }
  }

  /// 旧版本里「本地广告」直接存在已选列表里（没有 libraryId）。
  /// 启动时把这些广告补进内部广告库并建立关联，保证升级后仍能正常勾选 / 取消。
  Future<void> _migrateLegacyLocalAds() async {
    var configChanged = false;
    var libraryChanged = false;
    for (var i = 0; i < _ads.length; i++) {
      final a = _ads[i];
      if (a.libraryId != null) continue;
      if (a.source == 'webdav') continue;
      CastLibraryItem? lib = libraryByPath(a.uri);
      if (lib == null) {
        lib = CastLibraryItem(
          id: newCastId('lib'),
          title: a.title,
          source: 'local',
          fileName: '',
          path: a.uri,
          remotePath: '',
          sizeBytes: a.sizeBytes,
          durationMs: a.durationMs,
        );
        _library.add(lib);
        libraryChanged = true;
      }
      _ads[i] = CastAdItem(
        id: a.id,
        title: a.title,
        source: 'local',
        uri: a.uri,
        durationMs: a.durationMs,
        sizeBytes: a.sizeBytes,
        libraryId: lib.id,
      );
      configChanged = true;
    }
    if (libraryChanged) await _persistLibrary();
    if (configChanged) await _persist();
  }

  Future<void> _persist() async {
    final root = _rootPath;
    if (root == null || root.isEmpty) return;
    try {
      final file = File(p.join(root, 'config.json'));
      final tmp = File('${file.path}.tmp');
      final payload = {
        'app': 'ranzhi-cast',
        'version': 1,
        'videos': _videos.map((v) => v.toJson()).toList(),
        'ads': _ads.map((a) => a.toJson()).toList(),
        'rules': {
          'intervalMinutes': _intervalMinutes,
          'shuffleAds': _shuffleAds,
          'loopVideos': _loopVideos,
          'adsEnabled': _adsEnabled,
          'adDir': _adDir,
        },
        if (_lastDevice != null) 'lastDevice': _lastDevice!.toJson(),
      };
      await tmp.writeAsString(jsonEncode(payload), flush: true);
      await tmp.rename(file.path);
    } catch (_) {
      // 写盘失败不影响内存状态。
    }
  }

  Future<void> _persistLibrary() async {
    final root = _rootPath;
    if (root == null || root.isEmpty) return;
    try {
      final file = File(p.join(root, 'library.json'));
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(
        jsonEncode(_library.map((e) => e.toJson()).toList()),
        flush: true,
      );
      await tmp.rename(file.path);
    } catch (_) {
      // 忽略。
    }
  }

  // ── 待播视频 ──────────────────────────────────────────────────────────

  /// 追加选中的视频（自动跳过同地址的重复项），返回实际新增数量。
  Future<int> addVideos(List<CastVideoItem> items) async {
    await ensureLoaded();
    var added = 0;
    for (final item in items) {
      if (_videos.any((v) => v.uri == item.uri)) continue;
      _videos.add(item);
      added++;
    }
    if (added > 0) {
      await _persist();
      notifyListeners();
    }
    return added;
  }

  /// 移除一个视频，返回 (被移除项, 原位置)；越界返回 null。
  Future<MapEntry<int, CastVideoItem>?> removeVideoAt(int index) async {
    await ensureLoaded();
    if (index < 0 || index >= _videos.length) return null;
    final removed = _videos.removeAt(index);
    await _persist();
    notifyListeners();
    return MapEntry(index, removed);
  }

  /// 把删除的视频放回原位置（撤销用）。
  Future<void> insertVideoAt(int index, CastVideoItem item) async {
    await ensureLoaded();
    final at = index.clamp(0, _videos.length);
    _videos.insert(at, item);
    await _persist();
    notifyListeners();
  }

  Future<void> reorderVideos(int oldIndex, int newIndex) async {
    await ensureLoaded();
    if (oldIndex < 0 || oldIndex >= _videos.length) return;
    var target = newIndex;
    if (target > oldIndex) target -= 1;
    target = target.clamp(0, _videos.length - 1);
    if (target == oldIndex) return;
    final item = _videos.removeAt(oldIndex);
    _videos.insert(target, item);
    await _persist();
    notifyListeners();
  }

  // ── 广告列表 ──────────────────────────────────────────────────────────

  bool isAdSelected(CastAdItem ad) {
    if (ad.libraryId != null) {
      return _ads.any((a) => a.libraryId == ad.libraryId);
    }
    return _ads.any((a) => a.source == ad.source && a.uri == ad.uri);
  }

  /// 添加一条广告（重复则跳过），返回是否新增。
  Future<bool> addAd(CastAdItem ad) async {
    await ensureLoaded();
    if (isAdSelected(ad)) return false;
    _ads.add(ad);
    await _persist();
    notifyListeners();
    return true;
  }

  Future<MapEntry<int, CastAdItem>?> removeAdAt(int index) async {
    await ensureLoaded();
    if (index < 0 || index >= _ads.length) return null;
    final removed = _ads.removeAt(index);
    await _persist();
    notifyListeners();
    return MapEntry(index, removed);
  }

  Future<void> insertAdAt(int index, CastAdItem item) async {
    await ensureLoaded();
    final at = index.clamp(0, _ads.length);
    _ads.insert(at, item);
    await _persist();
    notifyListeners();
  }

  /// 内部广告库里的某条广告是否已被勾选进「广告列表」。
  bool isLibrarySelected(String itemId) {
    return _ads.any((a) => a.libraryId == itemId);
  }

  /// 按内部广告库条目取消 / 勾选广告（无论来源是本地还是 WebDAV）。
  Future<bool> setLibraryAdSelected(CastLibraryItem item, bool selected) async {
    await ensureLoaded();
    final existing = _ads.indexWhere((a) => a.libraryId == item.id);
    if (selected) {
      if (existing >= 0) return false;
      _ads.add(
        CastAdItem(
          id: newCastId('ad'),
          title: item.title,
          source: item.source,
          uri: item.path,
          durationMs: item.durationMs,
          sizeBytes: item.sizeBytes,
          libraryId: item.id,
        ),
      );
      await _persist();
      notifyListeners();
      return true;
    } else {
      if (existing < 0) return false;
      _ads.removeAt(existing);
      await _persist();
      notifyListeners();
      return true;
    }
  }

  Future<void> reorderAds(int oldIndex, int newIndex) async {
    await ensureLoaded();
    if (oldIndex < 0 || oldIndex >= _ads.length) return;
    var target = newIndex;
    if (target > oldIndex) target -= 1;
    target = target.clamp(0, _ads.length - 1);
    if (target == oldIndex) return;
    final item = _ads.removeAt(oldIndex);
    _ads.insert(target, item);
    await _persist();
    notifyListeners();
  }

  // ── 播放规则 ──────────────────────────────────────────────────────────

  Future<void> setIntervalMinutes(int minutes) async {
    await ensureLoaded();
    final v = minutes.clamp(1, 120);
    if (v == _intervalMinutes) return;
    _intervalMinutes = v;
    await _persist();
    notifyListeners();
  }

  Future<void> setShuffleAds(bool v) async {
    await ensureLoaded();
    if (v == _shuffleAds) return;
    _shuffleAds = v;
    await _persist();
    notifyListeners();
  }

  Future<void> setLoopVideos(bool v) async {
    await ensureLoaded();
    if (v == _loopVideos) return;
    _loopVideos = v;
    await _persist();
    notifyListeners();
  }

  Future<void> setAdsEnabled(bool v) async {
    await ensureLoaded();
    if (v == _adsEnabled) return;
    _adsEnabled = v;
    await _persist();
    notifyListeners();
  }

  Future<void> setAdDir(String dir) async {
    await ensureLoaded();
    final v = dir.trim();
    if (v.isEmpty || v == _adDir) return;
    _adDir = v;
    await _persist();
    notifyListeners();
  }

  Future<void> setLastDevice(CastDevice? device) async {
    await ensureLoaded();
    _lastDevice = device;
    await _persist();
    notifyListeners();
  }

  // ── 内部广告库（本地添加 + WebDAV 下载）────────────────────────────────

  CastLibraryItem? libraryById(String? id) {
    if (id == null) return null;
    for (final item in _library) {
      if (item.id == id) return item;
    }
    return null;
  }

  /// WebDAV 条目按云端相对路径匹配；本地广告不参与匹配。
  CastLibraryItem? libraryByRemotePath(String remotePath) {
    for (final item in _library) {
      if (item.isWebDav && item.remotePath == remotePath) return item;
    }
    return null;
  }

  /// 按播放地址匹配内部广告库条目（本地为 content:// 地址）。
  CastLibraryItem? libraryByPath(String path) {
    for (final item in _library) {
      if (item.path == path) return item;
    }
    return null;
  }

  /// 把手机本地选中的视频加入内部广告库（同地址自动去重），返回实际新增数量。
  /// 只入库，不自动勾选；到「选择广告」里再决定播哪几条。
  Future<int> addLocalLibraryItems(List<CastVideoItem> items) async {
    await ensureLoaded();
    var added = 0;
    for (final v in items) {
      if (libraryByPath(v.uri) != null) continue;
      _library.add(
        CastLibraryItem(
          id: newCastId('lib'),
          title: v.name,
          source: 'local',
          fileName: '',
          path: v.uri,
          remotePath: '',
          sizeBytes: v.sizeBytes,
          durationMs: v.durationMs,
        ),
      );
      added++;
    }
    if (added > 0) {
      await _persistLibrary();
      notifyListeners();
    }
    return added;
  }

  /// 新增或更新一条内部广告库记录，并把已选广告里的对应项同步成最新地址/时长。
  Future<void> upsertLibraryItem(CastLibraryItem item) async {
    await ensureLoaded();
    final idx = _library.indexWhere((e) => e.id == item.id);
    if (idx >= 0) {
      _library[idx] = item;
    } else {
      _library.add(item);
    }
    for (var i = 0; i < _ads.length; i++) {
      final a = _ads[i];
      if (a.libraryId == item.id) {
        _ads[i] = CastAdItem(
          id: a.id,
          title: item.title,
          source: item.source,
          uri: item.path,
          durationMs: item.durationMs,
          sizeBytes: item.sizeBytes,
          libraryId: item.id,
        );
      }
    }
    await _persistLibrary();
    await _persist();
    notifyListeners();
  }

  /// 从内部广告库删除一条广告：
  ///  - 已选广告里的对应项一起移除，避免留下失效条目；
  ///  - 仅 WebDAV 下载的素材会删除手机里的副本，本地视频不会删除原文件。
  Future<void> removeLibraryItem(String id) async {
    await ensureLoaded();
    final item = libraryById(id);
    if (item == null) return;
    _library.removeWhere((e) => e.id == id);
    final beforeAds = _ads.length;
    _ads.removeWhere((a) => a.libraryId == id);
    await _persistLibrary();
    if (_ads.length != beforeAds) await _persist();
    notifyListeners();
    if (!item.isWebDav) return;
    try {
      final f = File(item.path);
      if (await f.exists()) await f.delete();
    } catch (_) {
      // 文件删除失败不影响索引更新。
    }
  }

  /// 当前生效的广告：按已选顺序从内部广告库里取最新信息，库里已删掉的自动跳过。
  List<CastAdItem> playableAds() {
    final out = <CastAdItem>[];
    for (final a in _ads) {
      final lib = libraryById(a.libraryId);
      if (lib != null) {
        out.add(
          CastAdItem(
            id: a.id,
            title: lib.title,
            source: lib.source,
            uri: lib.path,
            durationMs: lib.durationMs,
            sizeBytes: lib.sizeBytes,
            libraryId: lib.id,
          ),
        );
      } else if (a.libraryId == null && a.source != 'webdav') {
        // 兼容尚未迁移的本地广告。
        out.add(a);
      }
    }
    return out;
  }
}
