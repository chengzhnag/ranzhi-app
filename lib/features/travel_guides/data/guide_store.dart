import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'guide_models.dart';

/// 恢复合并结果统计。
class GuideRestoreReport {
  int guidesAdded = 0;
  int guidesUpdated = 0;
}

/// 「旅游攻略DIY」数据仓库：
///  - 数据保存在 App 私有目录 `travel_guides/guides.json`（纯 Dart JSON，原子写）；
///  - 设置（自动备份开关）保存在 `travel_guides/guide_settings.json`，不同步；
///  - 攻略删除立即生效；本地删除后再次备份会覆盖云端，恢复时按修改时间合并补齐。
class TravelGuideStore extends ChangeNotifier {
  TravelGuideStore._();

  static final TravelGuideStore instance = TravelGuideStore._();

  final List<TravelGuide> _guides = <TravelGuide>[];
  String? _rootPath;
  bool _loaded = false;
  Future<void>? _loading;

  bool _autoBackup = false;

  /// 本地数据发生增删改后的回调（用于 Wi-Fi 下自动备份），由 App 启动时注入。
  Future<void> Function()? onLocalMutation;

  bool get loaded => _loaded;
  bool get autoBackup => _autoBackup;

  String get rootPath {
    final r = _rootPath;
    if (r == null) throw StateError('旅游攻略数据尚未加载');
    return r;
  }

  /// 攻略列表：最近修改的排前面。
  List<TravelGuide> get guides {
    final list = _guides.toList();
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  TravelGuide? guideById(String id) {
    for (final g in _guides) {
      if (g.id == id) return g;
    }
    return null;
  }

  int totalSections() {
    var n = 0;
    for (final g in _guides) {
      n += g.sections.length;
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
      final root = Directory(p.join(docs.path, 'travel_guides'));
      if (!await root.exists()) await root.create(recursive: true);
      _rootPath = root.path;
      final file = File(p.join(root.path, 'guides.json'));
      if (await file.exists()) {
        try {
          final raw = await file.readAsString();
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            final list = decoded['guides'];
            if (list is List) {
              _guides.clear();
              for (final item in list) {
                if (item is Map) {
                  _guides.add(
                    TravelGuide.fromJson(Map<String, dynamic>.from(item)),
                  );
                }
              }
            }
          }
        } catch (_) {
          // 数据损坏：改名保留现场，避免下次保存把原文件覆盖得无迹可寻。
          try {
            await file.rename(
              p.join(
                root.path,
                'guides.corrupt-${DateTime.now().millisecondsSinceEpoch}.json',
              ),
            );
          } catch (_) {
            // 保留失败也不阻塞启动。
          }
        }
      }
      await _loadSettings();
    } catch (_) {
      _rootPath ??= '';
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _loadSettings() async {
    if (_rootPath == null || _rootPath!.isEmpty) return;
    try {
      final f = File(p.join(_rootPath!, 'guide_settings.json'));
      if (!await f.exists()) return;
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is Map) {
        _autoBackup = decoded['autoBackup'] == true;
      }
    } catch (_) {
      // 设置损坏时回退默认值。
    }
  }

  Future<void> _persistSettings() async {
    if (_rootPath == null || _rootPath!.isEmpty) return;
    try {
      final f = File(p.join(_rootPath!, 'guide_settings.json'));
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({'autoBackup': _autoBackup}),
        flush: true,
      );
      await tmp.rename(f.path);
    } catch (_) {
      // 设置保存失败不影响主流程。
    }
  }

  Future<void> setAutoBackup(bool enabled) async {
    await ensureLoaded();
    if (enabled == _autoBackup) return;
    _autoBackup = enabled;
    await _persistSettings();
    notifyListeners();
  }

  Map<String, dynamic> _toPersistJson() => {
        'app': 'ranzhi-guides',
        'version': 1,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
        'guides': _guides.map((g) => g.toJson()).toList(),
      };

  /// 对外备份（云端 / 本地备份文件）用的数据，格式与本地一致。
  Map<String, dynamic> toBackupJson() => {
        'app': 'ranzhi-guides',
        'version': 1,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
        'guides': _guides.map((g) => g.toJson()).toList(),
      };

  Future<void> _persist() async {
    if (_rootPath == null || _rootPath!.isEmpty) return;
    final file = File(p.join(_rootPath!, 'guides.json'));
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(_toPersistJson()), flush: true);
    await tmp.rename(file.path);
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

  int _now() => DateTime.now().millisecondsSinceEpoch;

  // ── 攻略 ─────────────────────────────────────────────────────────────

  Future<TravelGuide> createGuide({
    required String title,
    List<GuideSection> sections = const <GuideSection>[],
  }) async {
    await ensureLoaded();
    final now = _now();
    final trimmed = title.trim();
    final guide = TravelGuide(
      id: newGuideId('g'),
      title: trimmed.isEmpty ? '未命名攻略' : trimmed,
      sections: sections.map((s) => s.copy()).toList(),
      createdAt: now,
      updatedAt: now,
    );
    _guides.add(guide);
    await _persist();
    notifyListeners();
    _fireLocalMutation();
    return guide;
  }

  Future<void> renameGuide(String guideId, String title) async {
    await ensureLoaded();
    final guide = guideById(guideId);
    if (guide == null) return;
    final trimmed = title.trim();
    if (trimmed.isEmpty) return;
    guide.title = trimmed;
    guide.updatedAt = _now();
    await _persist();
    notifyListeners();
    _fireLocalMutation();
  }

  Future<void> deleteGuide(String guideId) async {
    await ensureLoaded();
    final before = _guides.length;
    _guides.removeWhere((g) => g.id == guideId);
    if (_guides.length == before) return;
    await _persist();
    notifyListeners();
    _fireLocalMutation();
  }

  /// 把刚删除的攻略放回列表（提示条「撤销」用），保持原来的修改时间。
  Future<void> restoreGuide(TravelGuide guide) async {
    await ensureLoaded();
    if (guideById(guide.id) != null) return;
    _guides.add(guide);
    await _persist();
    notifyListeners();
    _fireLocalMutation();
  }

  /// 在攻略末尾追加若干节（粘贴拆节后保存用）。
  Future<void> addSections(
    String guideId,
    List<GuideSection> sections,
  ) async {
    await ensureLoaded();
    final guide = guideById(guideId);
    if (guide == null || sections.isEmpty) return;
    final additions = sections.map((s) => s.copy()).toList();
    for (final s in additions) {
      if (s.id.trim().isEmpty) s.id = newGuideId('s');
      if (s.name.trim().isEmpty) s.name = '未命名地点';
      s.name = s.name.trim();
      s.description = s.description.trim();
    }
    guide.sections.addAll(additions);
    guide.updatedAt = _now();
    await _persist();
    notifyListeners();
    _fireLocalMutation();
  }

  Future<void> updateSection(String guideId, GuideSection section) async {
    await ensureLoaded();
    final guide = guideById(guideId);
    if (guide == null) return;
    for (final s in guide.sections) {
      if (s.id == section.id) {
        s.name = section.name.trim().isEmpty ? '未命名地点' : section.name.trim();
        s.description = section.description.trim();
        guide.updatedAt = _now();
        await _persist();
        notifyListeners();
        _fireLocalMutation();
        return;
      }
    }
  }

  /// 删除一节，返回被删掉的节（用于提示条「撤销」）。
  Future<GuideSection?> deleteSection(String guideId, String sectionId) async {
    await ensureLoaded();
    final guide = guideById(guideId);
    if (guide == null) return null;
    var index = -1;
    for (var i = 0; i < guide.sections.length; i++) {
      if (guide.sections[i].id == sectionId) {
        index = i;
        break;
      }
    }
    if (index < 0) return null;
    final removed = guide.sections.removeAt(index);
    guide.updatedAt = _now();
    await _persist();
    notifyListeners();
    _fireLocalMutation();
    return removed;
  }

  /// 把一节插回指定位置（撤销删除时用）。
  Future<void> insertSection(
    String guideId,
    int index,
    GuideSection section,
  ) async {
    await ensureLoaded();
    final guide = guideById(guideId);
    if (guide == null) return;
    final at = index.clamp(0, guide.sections.length);
    guide.sections.insert(at, section.copy());
    guide.updatedAt = _now();
    await _persist();
    notifyListeners();
    _fireLocalMutation();
  }

  Future<void> reorderSections(
    String guideId,
    int oldIndex,
    int newIndex,
  ) async {
    await ensureLoaded();
    final guide = guideById(guideId);
    if (guide == null) return;
    if (oldIndex < 0 || oldIndex >= guide.sections.length) return;
    var target = newIndex;
    if (target > oldIndex) target -= 1;
    if (target < 0) target = 0;
    if (target >= guide.sections.length) target = guide.sections.length - 1;
    if (target == oldIndex) return;
    final item = guide.sections.removeAt(oldIndex);
    guide.sections.insert(target, item);
    guide.updatedAt = _now();
    await _persist();
    notifyListeners();
    _fireLocalMutation();
  }

  // ── 备份合并 ─────────────────────────────────────────────────────────

  /// 解析备份内容并合并进本机：
  ///  - 本机没有的攻略直接新增；
  ///  - 本机已有的，仅当备份里的修改时间更新时才覆盖；
  ///  - 不会删除本机已有攻略。
  Future<GuideRestoreReport> mergeBackup(Map<String, dynamic> data) async {
    await ensureLoaded();
    final app = (data['app'] ?? '').toString();
    if (app.isNotEmpty && app != 'ranzhi-guides') {
      throw const FormatException('不是旅游攻略DIY的备份文件');
    }
    final rawList = data['guides'];
    if (rawList is! List) {
      throw const FormatException('备份文件缺少攻略列表');
    }
    final report = GuideRestoreReport();
    var changed = false;
    for (final item in rawList) {
      if (item is! Map) continue;
      final remote = TravelGuide.fromJson(Map<String, dynamic>.from(item));
      if (remote.id.isEmpty) continue;
      final local = guideById(remote.id);
      if (local == null) {
        _guides.add(remote);
        report.guidesAdded++;
        changed = true;
      } else if (remote.updatedAt > local.updatedAt) {
        local.title = remote.title;
        local.sections = remote.sections.map((s) => s.copy()).toList();
        local.updatedAt = remote.updatedAt;
        report.guidesUpdated++;
        changed = true;
      }
    }
    if (changed) {
      await _persist();
      notifyListeners();
    }
    return report;
  }
}
