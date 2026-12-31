import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../features/aura_notify/data/aura_models.dart';
import '../../features/sync/data/webdav_account.dart';
import '../crypto/key_derivation.dart';
import 'session.dart';
import 'vault_database.dart';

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

  // ---- 外观主题 ----
  static const String _kThemeId = 'app_theme_id';

  /// 读取上次选择的主题 id，未设置或读取失败时返回默认值。
  static Future<String> readThemeId() async {
    try {
      final value = await _storage.read(key: _kThemeId);
      if (value == null || value.isEmpty) return _defaultThemeId;
      return value;
    } catch (_) {
      return _defaultThemeId;
    }
  }

  static const String _defaultThemeId = 'green';

  static Future<void> saveThemeId(String id) async {
    await _storage.write(key: _kThemeId, value: id);
  }

  // ---- 首页模块排序 ----
  static const String _kHomeOrder = 'home_module_order';

  static Future<String?> readHomeOrder() => _storage.read(key: _kHomeOrder);

  static Future<void> saveHomeOrder(String value) =>
      _storage.write(key: _kHomeOrder, value: value);

  // ---- 安全设置 ----
  static const String _kAutoLockSec = 'vault_auto_lock_sec'; // -1=不自动锁
  static const String _kFailedAttempts = 'vault_failed_attempts';
  static const String _kLockUntil = 'vault_lock_until_ms';

  // ---- V2 WebDAV 同步相关 ----
  // 全局可配置多个 WebDAV 服务器；模块（如密码库）选择其一并附加自己的同步目录。
  static const String _kWdavAccounts = 'wdav_accounts'; // JSON 列表
  static const String _kVaultBinding = 'vault_sync_binding'; // JSON 对象
  static const String _kModuleWdavPrefix =
      'module_wdav_account:'; // 各模块选中的 WebDAV 服务
  static const String _kSyncEtagPrefix = 'sync_last_etag:';
  static const String _kSyncTimePrefix = 'sync_last_time:';

  // 旧版单配置键（仅用于老版本升级迁移）
  static const String _kWdavServer = 'wdav_server';
  static const String _kWdavUser = 'wdav_user';
  static const String _kWdavPassword = 'wdav_password';
  static const String _kWdavPath = 'wdav_remote_path';
  static const String _kWdavAutoSync = 'wdav_auto_sync';

  static bool _legacyChecked = false;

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

  // ============ 修改主密码 ============

  /// 读取当前主密码派生的盐（导出备份时写进备份头，供换机恢复用）。
  static Future<List<int>?> readSalt() async {
    final saltStr = await _storage.read(key: _kSalt);
    if (saltStr == null) return null;
    return base64Decode(saltStr);
  }

  /// 修改主密码：校验旧密码 → 换新盐派生新密钥 → 用新密钥重新加密密码库文件
  /// → 更新校验值；若开启了指纹解锁，同时更新 Keystore 里保存的密钥。
  /// 旧密码不正确时抛出 [StateError]。
  static Future<void> changeMaster(String oldPwd, String newPwd) async {
    final oldKey = await verifyMaster(oldPwd);
    if (oldKey == null) {
      throw StateError('原主密码不正确');
    }

    final newSalt = _randomBytes(16);
    final newKey = KeyDerivation.deriveBase64(newPwd, newSalt);
    final newVerifier = KeyDerivation.buildVerifier(newKey);
    final oldSaltStr = await _storage.read(key: _kSalt);
    final oldVerifier = await _storage.read(key: _kVerifier);

    // 1. 先把密码库文件换成新密钥加密的版本。
    await vaultDatabase.reencrypt(oldKey, newKey);

    // 2. 再更新盐与校验值；若写入失败则把文件回滚成旧密钥，避免"文件用了新钥匙、
    //    校验还是旧密码"导致再也打不开。
    try {
      await _storage.write(key: _kSalt, value: base64Encode(newSalt));
      await _storage.write(key: _kVerifier, value: newVerifier);
    } catch (e) {
      try {
        await vaultDatabase.reencrypt(newKey, oldKey);
        if (oldSaltStr != null) {
          await _storage.write(key: _kSalt, value: oldSaltStr);
        }
        if (oldVerifier != null) {
          await _storage.write(key: _kVerifier, value: oldVerifier);
        }
      } catch (_) {
        // 回滚失败交由上层提示，不再二次抛出掩盖原始错误。
      }
      rethrow;
    }

    // 3. 指纹解锁保存的密钥、当前会话密钥同步换成新密钥。
    if (await isBiometricOn()) {
      await _storage.write(key: _kDbKey, value: newKey);
    }
    if (Session.dbKey == oldKey) {
      Session.unlock(newKey, password: newPwd);
    }
  }

  // ============ 输错主密码的冷却限制 ============

  /// 连续输错达到该次数后开始冷却等待。
  static const int freeAttempts = 5;

  /// 当前连续输错次数。
  static Future<int> readFailedAttempts() async {
    final raw = await _storage.read(key: _kFailedAttempts);
    return int.tryParse(raw ?? '') ?? 0;
  }

  /// 冷却截止时间；未在冷却中返回 null。
  static Future<DateTime?> readLockUntil() async {
    final raw = await _storage.read(key: _kLockUntil);
    if (raw == null) return null;
    final ms = int.tryParse(raw);
    if (ms == null) return null;
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    return t.isAfter(DateTime.now()) ? t : null;
  }

  /// 记录一次输错，返回本次需要冷却到的截止时间（未达阈值返回 null）。
  /// 冷却时长：第 5 次 30 秒，之后每多错一次翻倍，最长 5 分钟。
  static Future<DateTime?> registerFailedAttempt() async {
    final count = (await readFailedAttempts()) + 1;
    await _storage.write(key: _kFailedAttempts, value: count.toString());
    if (count < freeAttempts) return null;
    final extra = count - freeAttempts;
    int seconds = 30;
    for (int i = 0; i < extra && seconds < 300; i++) {
      seconds *= 2;
    }
    if (seconds > 300) seconds = 300;
    final until = DateTime.now().add(Duration(seconds: seconds));
    await _storage.write(
      key: _kLockUntil,
      value: until.millisecondsSinceEpoch.toString(),
    );
    return until;
  }

  /// 解锁成功后清空输错记录与冷却时间。
  static Future<void> resetFailedAttempts() async {
    await _storage.delete(key: _kFailedAttempts);
    await _storage.delete(key: _kLockUntil);
  }

  // ============ 后台自动锁定 ============

  /// 默认切后台 60 秒后自动锁定。
  static const int defaultAutoLockSeconds = 60;

  /// 读取自动锁定时间（秒）。-1 表示从不自动锁定。
  static Future<int> readAutoLockSeconds() async {
    final raw = await _storage.read(key: _kAutoLockSec);
    final value = int.tryParse(raw ?? '');
    if (value == null) return defaultAutoLockSeconds;
    if (value < -1) return defaultAutoLockSeconds;
    return value;
  }

  static Future<void> saveAutoLockSeconds(int seconds) async {
    await _storage.write(key: _kAutoLockSec, value: seconds.toString());
  }

  // ============ WebDAV 全局配置（可多个，凭据进 Keystore）============

  /// 读取全部 WebDAV 服务器配置。首次读取时自动迁移旧版单配置。
  static Future<List<WebDavAccount>> readWebDavAccounts() async {
    await _migrateLegacyIfNeeded();
    final raw = await _storage.read(key: _kWdavAccounts);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map((e) => WebDavAccount.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveWebDavAccounts(List<WebDavAccount> accounts) async {
    await _storage.write(
      key: _kWdavAccounts,
      value: jsonEncode(accounts.map((a) => a.toJson()).toList()),
    );
  }

  /// 新增或更新一个 WebDAV 配置。
  static Future<void> upsertWebDavAccount(WebDavAccount account) async {
    final list = await readWebDavAccounts();
    final idx = list.indexWhere((a) => a.id == account.id);
    if (idx >= 0) {
      list[idx] = account;
    } else {
      list.add(account);
    }
    await saveWebDavAccounts(list);
  }

  /// 删除一个 WebDAV 配置；若密码库正绑定它，同时解除绑定。
  static Future<void> deleteWebDavAccount(String id) async {
    final list = await readWebDavAccounts();
    list.removeWhere((a) => a.id == id);
    await saveWebDavAccounts(list);
    final binding = await readVaultSyncBinding();
    if (binding != null && binding.accountId == id) {
      await clearVaultSyncBinding();
    }
    // 各模块选中的服务被删掉后，解析时会自动回退到第一个有效账号。
    for (final module in const ['moments', 'guides', 'loan_ledger']) {
      if (await readModuleWebDavAccountId(module) == id) {
        await saveModuleWebDavAccountId(module, null);
      }
    }
  }

  // ============ 模块 WebDAV 服务选择（时光记 / 行迹攻略 / 借还账本共用）============
  // 账号本身都在外层「设置 → WebDAV 服务器」里配置；这里只记住每个模块选了哪个，
  // 默认用第一个有效账号，各模块互不干扰。

  static Future<String?> readModuleWebDavAccountId(String module) async {
    final raw = await _storage.read(key: '$_kModuleWdavPrefix$module');
    return (raw == null || raw.isEmpty) ? null : raw;
  }

  static Future<void> saveModuleWebDavAccountId(
    String module,
    String? accountId,
  ) async {
    if (accountId == null || accountId.isEmpty) {
      await _storage.delete(key: '$_kModuleWdavPrefix$module');
    } else {
      await _storage.write(
        key: '$_kModuleWdavPrefix$module',
        value: accountId,
      );
    }
  }

  /// 解析某个模块选用的 WebDAV 账号：优先该模块选中的服务，
  /// 否则默认用第一个有效账号；没有可用账号时返回 null。
  static Future<WebDavAccount?> pickModuleWebDavAccount(String module) async {
    final accounts = await readWebDavAccounts();
    final valid = accounts.where((a) => a.isValid).toList();
    if (valid.isEmpty) return null;
    final chosen = await readModuleWebDavAccountId(module);
    if (chosen != null && chosen.isNotEmpty) {
      for (final a in valid) {
        if (a.id == chosen) return a;
      }
    }
    return valid.first;
  }

  // ============ 模块同步绑定（目前仅密码库）============

  static Future<VaultSyncBinding?> readVaultSyncBinding() async {
    await _migrateLegacyIfNeeded();
    final raw = await _storage.read(key: _kVaultBinding);
    if (raw == null || raw.isEmpty) return null;
    try {
      return VaultSyncBinding.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveVaultSyncBinding(VaultSyncBinding binding) async {
    await _storage.write(
      key: _kVaultBinding,
      value: jsonEncode(binding.toJson()),
    );
  }

  static Future<void> clearVaultSyncBinding() async {
    await _storage.delete(key: _kVaultBinding);
  }

  /// 解析密码库当前生效的同步配置：绑定的账号 + 完整远程路径。
  /// 返回 null 表示未配置或绑定的账号已被删除。
  static Future<VaultSyncResolved?> resolveVaultSync() async {
    final binding = await readVaultSyncBinding();
    if (binding == null) return null;
    final accounts = await readWebDavAccounts();
    WebDavAccount? account;
    for (final a in accounts) {
      if (a.id == binding.accountId) {
        account = a;
        break;
      }
    }
    if (account == null) return null;
    final remotePath = joinRemotePath([
      account.basePath,
      binding.directory,
      'vault.db',
    ]);
    return VaultSyncResolved(
      account: account,
      remotePath: remotePath,
      autoSync: binding.autoSync,
    );
  }

  /// 是否已配置密码库同步。
  static Future<bool> isSyncConfigured() async {
    return (await resolveVaultSync()) != null;
  }

  /// 清除密码库同步绑定与同步记录（不删除全局 WebDAV 配置）。
  static Future<void> clearVaultSyncState() async {
    await _storage.delete(key: _kVaultBinding);
  }

  /// 记录某远程路径上次成功同步时的 ETag 与时间。
  static Future<void> saveSyncState(String path, String etag) async {
    await _storage.write(key: '$_kSyncEtagPrefix$path', value: etag);
    await _storage.write(
      key: '$_kSyncTimePrefix$path',
      value: DateTime.now().millisecondsSinceEpoch.toString(),
    );
  }

  static Future<String?> readSyncEtag(String path) =>
      _storage.read(key: '$_kSyncEtagPrefix$path');

  static Future<DateTime?> readSyncTime(String path) async {
    final value = await _storage.read(key: '$_kSyncTimePrefix$path');
    if (value == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(int.tryParse(value) ?? 0);
  }

  /// 老版本只有一套 WebDAV 配置，升级后自动转成「一个账号 + 密码库绑定」。
  static Future<void> _migrateLegacyIfNeeded() async {
    if (_legacyChecked) return;
    _legacyChecked = true;
    try {
      final existing = await _storage.read(key: _kWdavAccounts);
      if (existing != null && existing.isNotEmpty) return;
      final server = await _storage.read(key: _kWdavServer);
      if (server == null || server.trim().isEmpty) return;

      final user = await _storage.read(key: _kWdavUser) ?? '';
      final pwd = await _storage.read(key: _kWdavPassword) ?? '';
      final oldPath = await _storage.read(key: _kWdavPath) ?? 'ranzhi/vault.db';
      final auto = (await _storage.read(key: _kWdavAutoSync)) == '1';

      final parts = oldPath
          .split('/')
          .where((s) => s.trim().isNotEmpty)
          .map((s) => s.trim())
          .toList();
      String dir = 'ranzhi';
      String file = 'vault.db';
      if (parts.isNotEmpty) {
        file = parts.last;
        dir = parts.take(parts.length - 1).join('/');
        if (dir.isEmpty) dir = 'ranzhi';
      }

      final account = WebDavAccount(
        id: 'wdav_${DateTime.now().millisecondsSinceEpoch}',
        name: '默认 WebDAV',
        serverUrl: server,
        username: user,
        password: pwd,
      );
      await saveWebDavAccounts([account]);
      await saveVaultSyncBinding(
        VaultSyncBinding(accountId: account.id, directory: dir, autoSync: auto),
      );

      // 迁移旧同步状态到按路径存放的新键。
      final oldEtag = await _storage.read(key: 'sync_last_etag');
      final oldTime = await _storage.read(key: 'sync_last_time');
      final newPath = joinRemotePath([account.basePath, dir, file]);
      if (oldEtag != null) {
        await _storage.write(key: '$_kSyncEtagPrefix$newPath', value: oldEtag);
      }
      if (oldTime != null) {
        await _storage.write(key: '$_kSyncTimePrefix$newPath', value: oldTime);
      }

      for (final key in [
        _kWdavServer,
        _kWdavUser,
        _kWdavPassword,
        _kWdavPath,
        _kWdavAutoSync,
        'sync_last_etag',
        'sync_last_time',
      ]) {
        await _storage.delete(key: key);
      }
    } catch (_) {
      // 迁移失败不影响正常使用（按未配置处理）。
    }
  }

  // ---- 云端瞬间（moments-workers 客户端）----
  // 域名不算机密，但和登录凭证一起放在系统保险箱里，统一管理、退出登录时一起清。
  static const String _kMomentsDomain = 'moments_cloud_domain';
  static const String _kMomentsToken = 'moments_cloud_token';
  static const String _kMomentsUser = 'moments_cloud_user';

  static Future<String?> readMomentsDomain() =>
      _storage.read(key: _kMomentsDomain);

  static Future<void> saveMomentsDomain(String domain) =>
      _storage.write(key: _kMomentsDomain, value: domain);

  static Future<String?> readMomentsToken() =>
      _storage.read(key: _kMomentsToken);

  static Future<void> saveMomentsToken(String token) =>
      _storage.write(key: _kMomentsToken, value: token);

  static Future<Map<String, dynamic>?> readMomentsUser() async {
    final raw = await _storage.read(key: _kMomentsUser);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  static Future<void> saveMomentsUser(Map<String, dynamic> user) =>
      _storage.write(key: _kMomentsUser, value: jsonEncode(user));

  static Future<void> clearMomentsAuth() async {
    await _storage.delete(key: _kMomentsToken);
    await _storage.delete(key: _kMomentsUser);
  }

  // ---- 滴答日记（dida-diary 客户端）----
  // 域名与 JWT token 一同放系统保险箱；时光锁密码不落盘，仅存内存会话。
  static const String _kDidaDomain = 'dida_diary_domain';
  static const String _kDidaToken = 'dida_diary_token';

  static Future<String?> readDidaDomain() => _storage.read(key: _kDidaDomain);

  static Future<void> saveDidaDomain(String domain) =>
      _storage.write(key: _kDidaDomain, value: domain);

  static Future<String?> readDidaToken() => _storage.read(key: _kDidaToken);

  static Future<void> saveDidaToken(String token) =>
      _storage.write(key: _kDidaToken, value: token);

  static Future<void> clearDidaAuth() => _storage.delete(key: _kDidaToken);

  // ---- 礼尚账本（harmony-ledger-workers 客户端）----
  // 服务地址与 JWT 会话都放系统保险箱；切换服务或退出登录时一起清。
  static const String _kHarmonyDomain = 'harmony_ledger_domain';
  static const String _kHarmonyToken = 'harmony_ledger_token';
  static const String _kHarmonySession = 'harmony_ledger_session';
  // 记住登录邮箱：登录态失效或主动退出后保留，重新登录只需输入密码。
  static const String _kHarmonyEmail = 'harmony_ledger_email';

  static Future<String?> readHarmonyDomain() =>
      _storage.read(key: _kHarmonyDomain);

  static Future<String?> readHarmonyEmail() =>
      _storage.read(key: _kHarmonyEmail);

  static Future<void> saveHarmonyEmail(String email) =>
      _storage.write(key: _kHarmonyEmail, value: email);

  static Future<void> saveHarmonyDomain(String domain) =>
      _storage.write(key: _kHarmonyDomain, value: domain);

  static Future<String?> readHarmonyToken() =>
      _storage.read(key: _kHarmonyToken);

  static Future<void> saveHarmonyToken(String token) =>
      _storage.write(key: _kHarmonyToken, value: token);

  static Future<Map<String, dynamic>?> readHarmonySession() async {
    final raw = await _storage.read(key: _kHarmonySession);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  static Future<void> saveHarmonySession(Map<String, dynamic> session) =>
      _storage.write(key: _kHarmonySession, value: jsonEncode(session));

  static Future<void> clearHarmonyAuth() async {
    await _storage.delete(key: _kHarmonyToken);
    await _storage.delete(key: _kHarmonySession);
  }

  static Future<void> clearHarmonyEmail() =>
      _storage.delete(key: _kHarmonyEmail);

  static Future<void> clearHarmonyConfig() async {
    await clearHarmonyAuth();
    await _storage.delete(key: _kHarmonyDomain);
    await _storage.delete(key: _kHarmonyEmail);
  }

  // ---- Aura Notify（aura-notify-workers 客户端）----
  // 只保存服务地址与 7 天 JWT；管理员密码不落盘。
  static const String _kAuraDomain = 'aura_notify_domain';
  static const String _kAuraToken = 'aura_notify_token';
  static const String _kAuraSession = 'aura_notify_session';
  static const String _kAuraTemplates = 'aura_notify_templates';

  static Future<String?> readAuraDomain() => _storage.read(key: _kAuraDomain);

  static Future<void> saveAuraDomain(String domain) =>
      _storage.write(key: _kAuraDomain, value: domain);

  static Future<String?> readAuraToken() => _storage.read(key: _kAuraToken);

  static Future<void> saveAuraToken(String token) =>
      _storage.write(key: _kAuraToken, value: token);

  static Future<Map<String, dynamic>?> readAuraSession() async {
    final raw = await _storage.read(key: _kAuraSession);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  static Future<void> saveAuraSession(Map<String, dynamic> session) =>
      _storage.write(key: _kAuraSession, value: jsonEncode(session));

  static Future<void> clearAuraAuth() async {
    await _storage.delete(key: _kAuraToken);
    await _storage.delete(key: _kAuraSession);
  }

  static Future<void> clearAuraConfig() async {
    await clearAuraAuth();
    await _storage.delete(key: _kAuraDomain);
  }

  /// 读取快速通知模板；返回 null 表示首次使用（尚未初始化）。
  /// 模板不属于登录凭据，换服务或退出登录时都会保留。
  static Future<List<AuraNoticeTemplate>?> readAuraTemplates() async {
    final raw = await _storage.read(key: _kAuraTemplates);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) =>
                AuraNoticeTemplate.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return null;
  }

  static Future<void> saveAuraTemplates(
      List<AuraNoticeTemplate> templates) async {
    await _storage.write(
      key: _kAuraTemplates,
      value: jsonEncode(templates.map((t) => t.toJson()).toList()),
    );
  }

  /// 生成安全随机字节（Random.secure 来自系统熵源，不可预测）。
  static Uint8List _randomBytes(int length) {
    final random = Random.secure();
    return Uint8List.fromList(
      List<int>.generate(length, (_) => random.nextInt(256)),
    );
  }
}
