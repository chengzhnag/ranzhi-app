import 'dart:async';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

/// 加密数据库封装：用 SQLCipher 打开一个 AES-256 加密的 SQLite 文件。
/// 关键点：打开时必须传入 dbKey（由主密码派生），密码不对就打不开——
/// 这意味着即使别人拿到 db 文件，没有主密码也读不出任何内容。
class VaultDatabase {
  Database? _db;
  String? _dbPath;

  /// 加密数据库文件的完整路径（WebDAV 同步要搬运的就是这个文件）。
  Future<String> get dbFilePath async {
    if (_dbPath != null) return _dbPath!;
    final dir = await getApplicationDocumentsDirectory();
    _dbPath = p.join(dir.path, 'ranzhi_vault.db');
    return _dbPath!;
  }

  /// 用外部传入的密钥打开数据库（单例）。
  Future<Database> open(String dbKey) async {
    if (_db != null && _db!.isOpen) return _db!;

    final path = await dbFilePath;

    _db = await openDatabase(
      path,
      password: dbKey, // SQLCipher 加密密码
      version: 1,
      onCreate: _onCreate,
      onOpen: (db) async {
        // 打开后做一次校验读，若密码错误这里会抛异常（解锁页据此提示"密码错误"）。
        await db.rawQuery('SELECT count(*) FROM vault_entries');
      },
    );
    return _db!;
  }

  /// 建表：密码条目表 + 元数据表（预留 future 用）。
  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE vault_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        username TEXT NOT NULL DEFAULT '',
        password TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT '其他',
        note TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    // 索引：按修改时间排序、按标题搜索会更快。
    await db.execute(
      'CREATE INDEX idx_vault_updated ON vault_entries(updated_at DESC)',
    );
  }

  /// 用指定密钥打开"任意路径"的加密库做校验（同步下载后试解密用）。
  /// 这里刻意不用单例字段，避免污染当前已打开的主库。
  Future<Database> openFileWithKey(String path, String dbKey) async {
    return await openDatabase(
      path,
      password: dbKey,
      version: 1,
      singleInstance: false,
      onOpen: (db) async {
        // 能查到表说明密钥正确；密码错会在这里抛异常。
        await db.rawQuery('SELECT count(*) FROM vault_entries');
      },
    );
  }

  /// 取已打开的数据库实例。
  Future<Database> get database async {
    if (_db != null && _db!.isOpen) return _db!;
    throw StateError('数据库未打开，请先用密钥调用 open()');
  }

  /// 关闭数据库（登出/锁定时调用）。
  Future<void> close() async {
    if (_db != null && _db!.isOpen) {
      await _db!.close();
    }
    _db = null;
  }

  bool get isOpen => _db != null && _db!.isOpen;
}

/// 全局单例：整个 App 共用一个数据库封装对象。
final VaultDatabase vaultDatabase = VaultDatabase();
