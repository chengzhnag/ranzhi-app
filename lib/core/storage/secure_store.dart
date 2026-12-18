import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../crypto/key_derivation.dart';

/// 安全存储封装：把敏感的东西放进系统「保险箱」。
/// Android 用 Keystore，iOS 用 Keychain，普通 SharedPreferences 存不了。
///
/// 存的东西：
///  - salt：派生密钥用的随机盐（非机密，但和密钥绑定）。
///  - verifier：主密码校验值（用来判断密码输对没有，不存密码本身）。
///  - db_key：解锁后的数据库密钥（开启指纹解锁时存这里，由生物识别把关读取）。
///  - 各种开关标记。
class SecureStore {
  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  // 存储键名
  static const String _kSalt = 'vault_salt';
  static const String _kVerifier = 'vault_verifier';
  static const String _kDbKey = 'vault_db_key';
  static const String _kMasterSet = 'vault_master_set';
  static const String _kBiometricOn = 'vault_biometric_on';

  // ---- V2 WebDAV 同步相关 ----
  static const String _kWdavServer = 'wdav_server';
  static const String _kWdavUser = 'wdav_user';
  static const String _kWdavPassword = 'wdav_password';
  static const String _kWdavPath = 'wdav_remote_path';
  static const String _kWdavAutoSync = 'wdav_auto_sync';
  static const String _kSyncEtag = 'sync_last_etag';
  static const String _kSyncTime = 'sync_last_time';

  /// 是否已经设置过主密码（决定进 App 走「设置」还是「解锁」流程）。
  static Future<bool> isMasterSet() async {
    final value = await _storage.read(key: _kMasterSet);
    return value == '1';
  }

  /// 首次设置主密码：生成随机盐 → 派生密钥 → 保存盐和校验值。
  /// 注意：此时不保存 db_key，纯主密码模式每次解锁都要重新派生。
  static Future<void> setupMaster(String password) async {
    final salt = _randomBytes(16);
    final dbKey = KeyDerivation.deriveBase64(password, salt);
    final verifier = KeyDerivation.buildVerifier(dbKey);

    await _storage.write(key: _kSalt, value: base64Encode(salt));
    await _storage.write(key: _kVerifier, value: verifier);
    await _storage.write(key: _kMasterSet, value: '1');
  }

  /// 校验主密码是否正确：用输入的密码 + 已存的盐重新派生，比对校验值。
  /// 正确则返回派生出的 db_key（用于打开数据库），错误返回 null。
  static Future<String?> verifyMaster(String password) async {
    final saltStr = await _storage.read(key: _kSalt);
    final verifier = await _storage.read(key: _kVerifier);
    if (saltStr == null || verifier == null) return null;

    final salt = base64Decode(saltStr);
    final dbKey = KeyDerivation.deriveBase64(password, salt);
    if (KeyDerivation.buildVerifier(dbKey) == verifier) {
      return dbKey;
    }
    return null;
  }

  /// 开启指纹/面容后，把 db_key 存进 Keystore。
  /// 之后生物识别通过才能从 Keystore 里读出来（见 unlock_page 的调用顺序）。
  static Future<void> saveDbKeyForBiometric(String dbKey) async {
    await _storage.write(key: _kDbKey, value: dbKey);
    await _storage.write(key: _kBiometricOn, value: '1');
  }

  /// 是否已开启指纹/面容解锁。
  static Future<bool> isBiometricOn() async {
    return (await _storage.read(key: _kBiometricOn)) == '1';
  }

  /// 生物识别通过后读取 db_key。
  static Future<String?> readDbKey() async {
    return await _storage.read(key: _kDbKey);
  }

  /// 关闭指纹解锁：删掉 Keystore 里的密钥，只留主密码方式。
  static Future<void> disableBiometric() async {
    await _storage.delete(key: _kDbKey);
    await _storage.write(key: _kBiometricOn, value: '0');
  }

  /// 危险操作：清空所有数据（重置 App）。
  static Future<void> wipeAll() async {
    await _storage.deleteAll();
  }

  // ============ V2 WebDAV 同步配置（凭据同样进 Keystore）============

  /// 是否配置过 WebDAV（有服务器地址即视为配置过）。
  static Future<bool> isSyncConfigured() async {
    final server = await _storage.read(key: _kWdavServer);
    return server != null && server.isNotEmpty;
  }

  static Future<void> saveWebDavConfig({
    required String server,
    required String user,
    required String password,
    required String remotePath,
    required bool autoSync,
  }) async {
    await _storage.write(key: _kWdavServer, value: server);
    await _storage.write(key: _kWdavUser, value: user);
    await _storage.write(key: _kWdavPassword, value: password);
    await _storage.write(key: _kWdavPath, value: remotePath);
    await _storage.write(key: _kWdavAutoSync, value: autoSync ? '1' : '0');
  }

  /// 读取配置（密码仅在此处返回，调用方不得打印/落盘）。
  static Future<Map<String, String>> readWebDavConfig() async {
    final values = await _storage.readAll();
    return {
      'server': values[_kWdavServer] ?? '',
      'user': values[_kWdavUser] ?? '',
      'password': values[_kWdavPassword] ?? '',
      'remotePath': values[_kWdavPath] ?? 'ranzhi/vault.db',
      'autoSync': values[_kWdavAutoSync] ?? '0',
    };
  }

  static Future<void> clearWebDavConfig() async {
    for (final key in [
      _kWdavServer,
      _kWdavUser,
      _kWdavPassword,
      _kWdavPath,
      _kWdavAutoSync,
      _kSyncEtag,
      _kSyncTime,
    ]) {
      await _storage.delete(key: key);
    }
  }

  /// 记录上次成功同步时的远端 ETag 与时间。
  static Future<void> saveSyncState(String etag) async {
    await _storage.write(key: _kSyncEtag, value: etag);
    await _storage.write(
      key: _kSyncTime,
      value: DateTime.now().millisecondsSinceEpoch.toString(),
    );
  }

  static Future<String?> readSyncEtag() => _storage.read(key: _kSyncEtag);

  static Future<DateTime?> readSyncTime() async {
    final value = await _storage.read(key: _kSyncTime);
    if (value == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(int.tryParse(value) ?? 0);
  }

  /// 生成安全随机字节（Random.secure 来自系统熵源，不可预测）。
  static Uint8List _randomBytes(int length) {
    final random = Random.secure();
    return Uint8List.fromList(
      List<int>.generate(length, (_) => random.nextInt(256)),
    );
  }
}
