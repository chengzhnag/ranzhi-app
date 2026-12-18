import 'dart:math' as math;

import '../../../core/storage/vault_database.dart';
import 'vault_entry.dart';

/// 仓储层：页面层不直接碰存储，统一走这里。
/// 数据都放在加密文件里，解锁后加载在内存，每次增删改后整体加密落盘。
class VaultRepository {
  final VaultDatabase _vaultDatabase;
  VaultRepository(this._vaultDatabase);

  /// 查询所有条目，可按关键词搜索（标题/账号/备注模糊匹配，忽略大小写）。
  /// 结果按修改时间倒序。
  Future<List<VaultEntry>> queryAll({String keyword = ''}) async {
    final k = keyword.trim().toLowerCase();
    final list = List<VaultEntry>.from(_vaultDatabase.entries)
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    if (k.isEmpty) return list;
    return list
        .where((e) =>
            e.title.toLowerCase().contains(k) ||
            e.username.toLowerCase().contains(k) ||
            e.note.toLowerCase().contains(k))
        .toList();
  }

  /// 新增一条，返回新记录 id。
  Future<int> insert(VaultEntry entry) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final entries = List<VaultEntry>.from(_vaultDatabase.entries);
    // 简单自增 id：取当前最大 id + 1。
    final nextId = entries.fold<int>(0, (m, e) => math.max(m, e.id ?? 0)) + 1;
    final saved = entry.copyWith(id: nextId, createdAt: now, updatedAt: now);
    entries.add(saved);
    await _vaultDatabase.save(entries);
    return nextId;
  }

  /// 更新一条。
  Future<int> update(VaultEntry entry) async {
    if (entry.id == null) return 0;
    final entries = List<VaultEntry>.from(_vaultDatabase.entries);
    final idx = entries.indexWhere((e) => e.id == entry.id);
    if (idx < 0) return 0;
    entries[idx] = entry.copyWith(
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _vaultDatabase.save(entries);
    return 1;
  }

  /// 删除一条。
  Future<int> delete(int id) async {
    final entries = List<VaultEntry>.from(_vaultDatabase.entries);
    final before = entries.length;
    entries.removeWhere((e) => e.id == id);
    if (entries.length == before) return 0;
    await _vaultDatabase.save(entries);
    return before - entries.length;
  }

  /// 统计条数（首页展示用）。
  Future<int> count() async {
    return _vaultDatabase.entries.length;
  }

  /// V2 统计：按分类统计条目数。
  Future<Map<String, int>> countByCategory() async {
    final result = <String, int>{};
    for (final e in _vaultDatabase.entries) {
      final key = e.category.isEmpty ? '其他' : e.category;
      result[key] = (result[key] ?? 0) + 1;
    }
    return result;
  }

  /// V2 统计：取所有密码用于强度分布分析。
  Future<List<String>> allPasswords() async {
    return _vaultDatabase.entries.map((e) => e.password).toList();
  }
}
