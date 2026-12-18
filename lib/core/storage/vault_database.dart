import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../features/password_vault/data/vault_entry.dart';
import 'vault_cipher.dart';

/// 密码库本地存储封装：整个密码库是一个 AES-256-GCM 加密文件。
///
/// 设计要点：
///  - 不再依赖 sqflite_sqlcipher / libsqlcipher.so（原生库在部分机型上加载即崩）；
///  - 解锁时用 dbKey 解密整个文件，把条目读进内存；每次增删改后整体重新加密、
///    原子写盘（先写临时文件再改名，避免写入中断损坏文件）；
///  - 文件本身始终是密文，WebDAV 同步搬运的就是这个加密文件，密钥不出设备。
class VaultDatabase {
  List<VaultEntry>? _entries;
  String? _dbKey;
  String? _dbPath;

  /// 加密密码库文件的完整路径（WebDAV 同步要搬运的就是这个文件）。
  Future<String> get dbFilePath async {
    if (_dbPath != null) return _dbPath!;
    final dir = await getApplicationDocumentsDirectory();
    _dbPath = p.join(dir.path, 'ranzhi_vault.db');
    return _dbPath!;
  }

  /// 用外部传入的密钥打开密码库（单例）。
  ///
  /// 若文件已存在但密钥错误/文件损坏，解密会抛异常，解锁页据此提示"密码错误"。
  Future<void> open(String dbKey) async {
    final path = await dbFilePath;
    final file = File(path);

    List<VaultEntry> entries = [];
    if (await file.exists()) {
      final bytes = await file.readAsBytes();
      if (bytes.isNotEmpty) {
        final plain = VaultCipher.decrypt(bytes, dbKey);
        final decoded = json.decode(plain) as List<dynamic>;
        entries = decoded
            .map((e) => VaultEntry.fromMap(Map<String, dynamic>.from(e as Map)))
            .toList();
      }
    }

    _entries = entries;
    _dbKey = dbKey;
  }

  /// 当前内存中的全部条目（只读视图）。
  List<VaultEntry> get entries {
    final list = _entries;
    if (list == null) {
      throw StateError('密码库未打开，请先用密钥调用 open()');
    }
    return List.unmodifiable(list);
  }

  /// 整体保存：用内存中的密钥重新加密并原子写盘。
  Future<void> save(List<VaultEntry> entries) async {
    final dbKey = _dbKey;
    if (dbKey == null) {
      throw StateError('密码库未打开，无法保存');
    }
    final plain = json.encode(entries.map((e) => e.toMap()).toList());
    final bytes = VaultCipher.encrypt(plain, dbKey);

    final path = await dbFilePath;
    final tmp = File('$path.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    // rename 在同一目录下是原子操作：要么旧文件完整，要么新文件完整。
    await tmp.rename(path);

    _entries = List<VaultEntry>.from(entries);
  }

  /// 校验"任意路径"的加密文件能否用指定密钥解开（同步下载后试解密用）。
  Future<bool> verifyFileWithKey(String path, String dbKey) async {
    try {
      final bytes = await File(path).readAsBytes();
      VaultCipher.decrypt(bytes, dbKey);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 关闭密码库（登出/锁定时调用），清空内存中的条目与密钥。
  Future<void> close() async {
    _entries = null;
    _dbKey = null;
  }

  bool get isOpen => _entries != null && _dbKey != null;
}

/// 全局单例：整个 App 共用一个密码库封装对象。
final VaultDatabase vaultDatabase = VaultDatabase();
