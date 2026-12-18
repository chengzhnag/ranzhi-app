import 'package:sqflite_sqlcipher/sqflite.dart';

import '../../../core/storage/vault_database.dart';
import 'vault_entry.dart';

/// 仓储层：页面层不直接写 SQL，统一走这里。
/// 好处：以后加 WebDAV 同步、改表结构，只动这一层，不动页面。
class VaultRepository {
  final VaultDatabase _vaultDatabase;
  VaultRepository(this._vaultDatabase);

  /// 每次操作前拿到已打开的数据库实例。
  Future<Database> get _db => _vaultDatabase.database;

  /// 查询所有条目，可按关键词搜索（标题/账号/备注模糊匹配）。
  Future<List<VaultEntry>> queryAll({String keyword = ''}) async {
    final db = await _db;
    final List<Map<String, dynamic>> rows;
    if (keyword.trim().isEmpty) {
      rows = await db.query('vault_entries', orderBy: 'updated_at DESC');
    } else {
      final like = '%${keyword.trim()}%';
      rows = await db.query(
        'vault_entries',
        where: 'title LIKE ? OR username LIKE ? OR note LIKE ?',
        whereArgs: [like, like, like],
        orderBy: 'updated_at DESC',
      );
    }
    return rows.map(VaultEntry.fromMap).toList();
  }

  /// 新增一条，返回新记录 id。
  Future<int> insert(VaultEntry entry) async {
    final db = await _db;
    final now = DateTime.now().millisecondsSinceEpoch;
    return await db.insert(
      'vault_entries',
      entry.copyWith(createdAt: now, updatedAt: now).toMap(),
    );
  }

  /// 更新一条。
  Future<int> update(VaultEntry entry) async {
    if (entry.id == null) return 0;
    final db = await _db;
    return await db.update(
      'vault_entries',
      entry.copyWith(updatedAt: DateTime.now().millisecondsSinceEpoch).toMap(),
      where: 'id = ?',
      whereArgs: [entry.id],
    );
  }

  /// 删除一条。
  Future<int> delete(int id) async {
    final db = await _db;
    return await db.delete('vault_entries', where: 'id = ?', whereArgs: [id]);
  }

  /// 统计条数（首页展示用）。
  Future<int> count() async {
    final db = await _db;
    final result = await db.rawQuery('SELECT COUNT(*) AS c FROM vault_entries');
    return (result.first['c'] as int?) ?? 0;
  }

  /// V2 统计：按分类统计条目数。
  Future<Map<String, int>> countByCategory() async {
    final db = await _db;
    final rows = await db.rawQuery(
      'SELECT category, COUNT(*) AS c FROM vault_entries GROUP BY category',
    );
    return {
      for (final r in rows)
        (r['category'] as String? ?? '其他'): (r['c'] as int?) ?? 0,
    };
  }

  /// V2 统计：取所有密码用于强度分布分析。
  Future<List<String>> allPasswords() async {
    final db = await _db;
    final rows = await db.rawQuery('SELECT password FROM vault_entries');
    return rows.map((r) => r['password'] as String).toList();
  }
}
