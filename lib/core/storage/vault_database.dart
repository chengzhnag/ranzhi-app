import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../features/password_vault/data/vault_entry.dart';
import '../crypto/key_derivation.dart';
import 'backup_format.dart';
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
  final String? _dbPathOverride;

  VaultDatabase({String? dbPathOverride}) : _dbPathOverride = dbPathOverride;

  /// 加密密码库文件的完整路径（WebDAV 同步要搬运的就是这个文件）。
  Future<String> get dbFilePath async {
    if (_dbPath != null) return _dbPath!;
    if (_dbPathOverride != null) {
      _dbPath = _dbPathOverride;
    } else {
      final dir = await getApplicationDocumentsDirectory();
      _dbPath = p.join(dir.path, 'ranzhi_vault.db');
    }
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
    // 首次安装 / 重装后还没录入条目时先落一个空库：
    // 保证后续 WebDAV 同步（尤其是直接从云端恢复）总能拿到本地文件，
    // 不会因为「本地数据库文件不存在」而失败。
    if (!await file.exists()) {
      await save(entries);
    }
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

  /// 修改主密码：用旧密钥解出全部条目，改用新密钥重新加密并原子写盘。
  /// 若当前密码库正处于打开状态，同时把内存密钥换成新密钥，用户无需重新解锁。
  /// 返回密码库里的条目数。
  Future<int> reencrypt(String oldKey, String newKey) async {
    final path = await dbFilePath;
    final file = File(path);

    List<VaultEntry> entries = [];
    if (await file.exists()) {
      final bytes = await file.readAsBytes();
      if (bytes.isNotEmpty) {
        final plain = VaultCipher.decrypt(bytes, oldKey);
        final decoded = json.decode(plain) as List<dynamic>;
        entries = decoded
            .map((e) =>
                VaultEntry.fromMap(Map<String, dynamic>.from(e as Map)))
            .toList();
      }
    }

    final plain = json.encode(entries.map((e) => e.toMap()).toList());
    final bytes = VaultCipher.encrypt(plain, newKey);
    final tmp = File('$path.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(path);

    // 如果当前正处于解锁状态，同步更新内存里的密钥与条目。
    if (_dbKey == oldKey) {
      _dbKey = newKey;
      _entries = entries;
    }
    return entries.length;
  }

  /// 读取密码库原始密文字节（导出加密备份用）。文件不存在时返回 null。
  Future<List<int>?> readRawBytes() async {
    final path = await dbFilePath;
    final file = File(path);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  /// 从备份字节恢复密码库。
  ///
  /// [backupPassword] 是导出备份时用的主密码（用来解开备份，配合备份头里的盐）；
  /// [deviceKey] 是本机当前主密码派生的密钥（恢复后的数据用它重新加密）。
  ///
  /// 先完整解密并校验备份（损坏/密码不对直接抛异常，不动本地数据），
  /// 通过后原子替换本地文件，并关闭当前会话（调用方应提示重新解锁）。
  /// 返回恢复出的条目数。
  Future<int> restoreFromBackup({
    required List<int> backupBytes,
    required String backupPassword,
    required String deviceKey,
  }) async {
    final parsed = BackupFile.parse(backupBytes);
    if (parsed == null) {
      throw const FormatException('这不是然之导出的备份文件（.rzbak）');
    }
    final backupKey = KeyDerivation.deriveBase64(backupPassword, parsed.salt);
    final plain = VaultCipher.decrypt(parsed.cipher, backupKey);
    final decoded = json.decode(plain) as List<dynamic>;
    final entries = decoded
        .map((e) => VaultEntry.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();

    // 用本机密钥重新加密（换机恢复时两把密钥通常不同）。
    final reEncrypted = VaultCipher.encrypt(
      json.encode(entries.map((e) => e.toMap()).toList()),
      deviceKey,
    );

    final path = await dbFilePath;
    final tmp = File('$path.restore_tmp');
    await tmp.writeAsBytes(reEncrypted, flush: true);
    await tmp.rename(path);

    // 本地的旧会话基于旧数据，恢复后统一关闭，让用户用主密码重新解锁。
    await close();
    return entries.length;
  }
}

/// 全局单例：整个 App 共用一个密码库封装对象。
final VaultDatabase vaultDatabase = VaultDatabase();
