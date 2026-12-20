import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'score_models.dart';

/// 「多人计分」数据仓库：对局存档保存在 App 私有目录 `score/archives.json`。
/// 内存操作立即生效并异步落盘；测试环境取不到目录时仍保留内存状态。
class ScoreStore extends ChangeNotifier {
  ScoreStore._();

  static final ScoreStore instance = ScoreStore._();

  bool _loaded = false;
  Future<void>? _loading;
  String? _rootPath;
  final List<ScoreArchive> _archives = <ScoreArchive>[];

  bool get loaded => _loaded;
  String get rootPath => _rootPath ?? '';
  List<ScoreArchive> get archives => List<ScoreArchive>.unmodifiable(_archives);

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loading ??= _load();
    await _loading;
  }

  Future<void> _load() async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final root = Directory(p.join(docs.path, 'score'));
      if (!await root.exists()) await root.create(recursive: true);
      _rootPath = root.path;
      final file = File(p.join(root.path, 'archives.json'));
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is List) {
          _archives
            ..clear()
            ..addAll(
              decoded.whereType<Map>().map(
                    (e) => ScoreArchive.fromJson(Map<String, dynamic>.from(e)),
                  ),
            );
          _archives.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        }
      }
    } catch (_) {
      _rootPath ??= '';
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    final root = _rootPath;
    if (root == null || root.isEmpty) return;
    try {
      final file = File(p.join(root, 'archives.json'));
      final data = jsonEncode(_archives.map((a) => a.toJson()).toList());
      await file.writeAsString(data);
    } catch (_) {
      // 落盘失败不影响内存状态。
    }
  }

  /// 归档一局结束的对局，返回生成的存档。
  Future<ScoreArchive> archive(ScoreRoom room) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = 'a$now-${_archives.length}';
    final winner = room.settledPlayers();
    final title = winner.isEmpty
        ? '空局'
        : '${winner.first.name} · ${winner.first.score}分';
    final archive = ScoreArchive(
      id: id,
      createdAt: now,
      title: title,
      room: room,
    );
    _archives.insert(0, archive);
    if (_archives.length > 100) {
      _archives.removeRange(100, _archives.length);
    }
    await _persist();
    notifyListeners();
    return archive;
  }

  Future<void> remove(String id) async {
    _archives.removeWhere((a) => a.id == id);
    await _persist();
    notifyListeners();
  }

  Future<void> clear() async {
    _archives.clear();
    await _persist();
    notifyListeners();
  }
}
