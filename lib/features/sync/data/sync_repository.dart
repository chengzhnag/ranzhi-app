import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../../../core/crypto/key_derivation.dart';
import '../../../core/storage/secure_store.dart';
import '../../../core/storage/vault_cipher.dart';
import '../../../core/storage/vault_database.dart';
import 'sync_config.dart';
import 'webdav_client.dart';

/// 同步决策：对比本地与远端的 ETag / 修改时间后得出结论。
enum SyncDecision {
  upload, // 本地较新，上传
  download, // 远端较新，下载
  conflict, // 两边都改过，需用户选择
  upToDate, // 一致，无需操作
}

/// 一次同步的结果。
class SyncResult {
  final bool success;
  final String message;
  final SyncDecision? decision;

  const SyncResult({
    required this.success,
    required this.message,
    this.decision,
  });

  factory SyncResult.ok(String message, {SyncDecision? decision}) =>
      SyncResult(success: true, message: message, decision: decision);

  factory SyncResult.fail(String message) =>
      SyncResult(success: false, message: message);
}

/// 同步所需的本地状态存取（生产走系统保险箱，测试可注入内存实现）。
abstract class SyncStateStore {
  Future<String?> readEtag(String path);
  Future<DateTime?> readSyncTime(String path);
  Future<void> saveState(String path, String etag);
  Future<List<int>?> readLocalSalt();
}

/// 默认实现：盐与同步基线都存在系统保险箱里。
class SecureSyncStateStore implements SyncStateStore {
  const SecureSyncStateStore();

  @override
  Future<String?> readEtag(String path) => SecureStore.readSyncEtag(path);

  @override
  Future<DateTime?> readSyncTime(String path) => SecureStore.readSyncTime(path);

  @override
  Future<void> saveState(String path, String etag) =>
      SecureStore.saveSyncState(path, etag);

  @override
  Future<List<int>?> readLocalSalt() => SecureStore.readSalt();
}

/// WebDAV 同步服务。
///
/// 核心原则：只搬运"已加密的数据库文件"本身。
/// 密钥（dbKey）永不上传；上传时把派生盐（非机密）一起封进 RZS1 文件头，
/// 这样换机/重装后只要主密码一致，就能从云端把数据同步回来。
class SyncRepository {
  final SyncConfig config;
  final VaultDatabase database;

  late final WebDavClient _client;
  final SyncStateStore _state;

  SyncRepository({
    required this.config,
    required this.database,
    WebDavClient? client,
    SyncStateStore? stateStore,
  })  : _client = client ??
            WebDavClient(
              baseUrl: config.serverUrl,
              username: config.username,
              password: config.password,
            ),
        _state = stateStore ?? const SecureSyncStateStore();

  void close() => _client.close();

  /// 测试连接是否可用。
  Future<SyncResult> testConnection() async {
    try {
      await _client.testConnection();
      return SyncResult.ok('连接成功');
    } on WebDavException catch (e) {
      return SyncResult.fail(e.message);
    } on SocketException catch (e) {
      return SyncResult.fail(
        '网络连接失败（${e.osError?.message ?? e.message}）：请检查网络，以及服务器地址/端口是否正确',
      );
    } on HandshakeException {
      return SyncResult.fail('HTTPS 证书握手失败：请检查服务器地址协议（http/https）是否正确');
    } on TimeoutException {
      return SyncResult.fail('连接超时：服务器无响应，请检查网络或服务器地址');
    } on FormatException {
      return SyncResult.fail('服务器地址格式不正确，请填写完整地址（含 http:// 或 https://）');
    } catch (e) {
      return SyncResult.fail('连接失败：$e');
    }
  }

  /// 执行一次同步。
  ///
  /// [dbKey] 是当前会话的数据库密钥，仅用于"下载后试解密"校验，绝不上送。
  /// [masterPassword] 仅存内存的主密码；跨设备/重装恢复时用它配合云端文件里的盐
  /// 重新派生 dbKey，不提供时只能按本机密钥解密（同机同步不受影响）。
  /// [resolveConflict] 在检测到冲突时由 UI 提供选择：local / remote / cancel。
  Future<SyncResult> sync({
    required String dbKey,
    required Future<ConflictChoice> Function() resolveConflict,
    String? masterPassword,
  }) async {
    try {
      // 1. 确保本地密码库文件已落盘（每次保存都是整体原子写入，无需额外检查点）。
      if (!database.isOpen) {
        return SyncResult.fail('密码库未解锁，请先解锁');
      }
      final localPath = await database.dbFilePath;
      final localFile = File(localPath);
      if (!await localFile.exists()) {
        return SyncResult.fail('本地数据库文件不存在');
      }

      // 2. 查远端 ETag。
      await _client.ensureDirectory(_dirOf(config.remotePath));
      final remoteEtag = await _client.fetchEtag(config.remotePath);

      // 3. 无远端文件 → 直接上传（首次同步）。
      if (remoteEtag == null) {
        return await _doUpload(localFile, isFirst: true);
      }

      // 4. 有远端文件 → 对比上次同步的 ETag 与本地修改时间。
      final lastEtag = await _state.readEtag(config.remotePath);
      final lastSyncTime = await _state.readSyncTime(config.remotePath);
      final localModified = await localFile.lastModified();

      // 远端 ETag 与上次同步一致：远端没变动。
      if (lastEtag != null && remoteEtag == lastEtag) {
        // 本地在上次同步后有改动 → 上传；否则已同步。
        if (lastSyncTime != null &&
            localModified.isAfter(lastSyncTime.add(const Duration(seconds: 1)))) {
          return await _doUpload(localFile, ifMatch: remoteEtag);
        }
        // 改动前上传的旧版无盐 RZV1 文件，内容虽已是最新，但仍需升级成
        // 带盐 RZS1，否则换机 / 重装后无法直接从 WebDAV 恢复。
        final upgraded = await _upgradeLegacyRemote(remoteEtag);
        if (upgraded != null) return upgraded;
        return SyncResult.ok('已是最新，无需同步', decision: SyncDecision.upToDate);
      }

      // 远端 ETag 变了：远端被改过。
      if (lastSyncTime == null) {
        // 从未同步过但远端有文件：视为远端权威，下载。
        return await _doDownload(
          remoteEtag,
          dbKey,
          localPath,
          masterPassword: masterPassword,
        );
      }
      final localChanged = localModified.isAfter(
        lastSyncTime.add(const Duration(seconds: 1)),
      );
      if (!localChanged) {
        // 本地没动，直接接受远端。
        return await _doDownload(
          remoteEtag,
          dbKey,
          localPath,
          masterPassword: masterPassword,
        );
      }

      // 两边都改过 → 交给用户决定。
      final choice = await resolveConflict();
      switch (choice) {
        case ConflictChoice.local:
          // 用本地覆盖远端：先删（绕过旧 ETag），再无 If-Match 上传。
          await _client.delete(config.remotePath);
          return await _doUpload(localFile, isFirst: true);
        case ConflictChoice.remote:
          return await _doDownload(
            remoteEtag,
            dbKey,
            localPath,
            masterPassword: masterPassword,
          );
        case ConflictChoice.cancel:
          // 用户取消属于「未完成」，不能当成同步成功（否则会误显示上次成功）。
          return const SyncResult(
            success: false,
            message: '检测到同步冲突，已取消（数据未改动）',
            decision: SyncDecision.conflict,
          );
      }
    } on EtagConflictException {
      return SyncResult.fail(
        '同步时远端被其他设备修改，已中止本次上传，请稍后重试',
      );
    } on WebDavException catch (e) {
      return SyncResult.fail(e.message);
    } on SocketException {
      return SyncResult.fail('网络不可达，请检查网络或服务器地址');
    } catch (e) {
      return SyncResult.fail('同步失败：$e');
    }
  }

  /// 上传本地加密文件：把本机派生盐一起封进 RZS1，供换机 / 重装后恢复。
  Future<SyncResult> _doUpload(
    File localFile, {
    String? ifMatch,
    bool isFirst = false,
  }) async {
    final bytes = await localFile.readAsBytes();
    final salt = await _state.readLocalSalt();
    final payload = salt != null && salt.length == VaultCipher.saltLength
        ? VaultCipher.wrapForSync(bytes, salt)
        : bytes;
    final newEtag = await _client.upload(
      config.remotePath,
      payload,
      ifMatch: ifMatch,
    );
    await _state.saveState(
      config.remotePath,
      newEtag ?? 'unknown-etag',
    );
    return SyncResult.ok('已上传到云端', decision: SyncDecision.upload);
  }

  /// 下载远端加密文件，替换前先备份，并用正确的密钥试解密校验。
  ///
  /// 新格式 RZS1 自带盐：换机 / 重装后可用「主密码 + 文件里的盐」派生出
  /// 云端数据的 dbKey，解密成功后用本机当前 dbKey 重新加密落盘，保证本机可解锁。
  /// 旧格式 RZV1 无盐：仍按本机 dbKey 处理，兼容老数据。
  Future<SyncResult> _doDownload(
    String remoteEtag,
    String dbKey,
    String localPath, {
    String? masterPassword,
  }) async {
    final bytes = await _client.download(config.remotePath);
    if (bytes == null) {
      return SyncResult.fail('远端文件读取失败');
    }
    final envelope = VaultCipher.unwrapSync(bytes);
    if (envelope == null) {
      return SyncResult.fail('云端密码库文件格式不正确，已保留本地数据不变');
    }

    // 决定校验远端密文用的密钥：带盐文件 + 有主密码时优先按文件里的盐派生。
    String verifyKey = dbKey;
    var reEncryptForLocal = false;
    if (envelope.salt != null &&
        masterPassword != null &&
        masterPassword.isNotEmpty) {
      final derived =
          KeyDerivation.deriveBase64(masterPassword, envelope.salt!);
      if (derived != dbKey) {
        verifyKey = derived;
        reEncryptForLocal = true;
      }
    }

    Uint8List localBytes = envelope.vaultBytes;
    if (reEncryptForLocal) {
      try {
        final plain = VaultCipher.decrypt(envelope.vaultBytes, verifyKey);
        localBytes = VaultCipher.encrypt(plain, dbKey);
      } catch (_) {
        return SyncResult.fail(
          '云端数据无法用当前主密码解开，已保留本地数据不变',
        );
      }
    }

    // 先写临时文件 → 用本机 dbKey 试解密 → 成功才替换。
    final tempPath = '$localPath.sync_tmp';
    final backupPath = '$localPath.sync_bak';
    final tempFile = File(tempPath)..writeAsBytesSync(localBytes);

    try {
      final ok = await database.verifyFileWithKey(tempPath, dbKey);
      if (!ok) {
        // 试解密失败：主密码与云端数据不匹配，绝不覆盖本地。
        tempFile.deleteSync();
        return SyncResult.fail(
          envelope.hasSalt && (masterPassword == null || masterPassword.isEmpty)
              ? '云端数据来自其它设备，请先用主密码解锁密码库后重试'
              : '云端数据无法用当前主密码解开，已保留本地数据不变',
        );
      }
    } catch (_) {
      // 试解密过程出错：同样绝不覆盖本地。
      tempFile.deleteSync();
      return SyncResult.fail(
        '云端数据无法用当前主密码解开，已保留本地数据不变',
      );
    }

    // 备份本地文件 → 用下载文件替换 → 重新打开数据库。
    final localFile = File(localPath);
    if (await localFile.exists()) {
      await localFile.copy(backupPath);
    }
    await tempFile.rename(localPath);

    await database.close();
    await database.open(dbKey);
    await _state.saveState(config.remotePath, remoteEtag);

    // 若云端仍是旧版无盐文件，顺手用本机盐升级，保证之后换机可恢复。
    if (!envelope.hasSalt) {
      final salt = await _state.readLocalSalt();
      if (salt != null && salt.length == VaultCipher.saltLength) {
        final payload = VaultCipher.wrapForSync(localBytes, salt);
        final newEtag = await _client.upload(
          config.remotePath,
          payload,
          ifMatch: remoteEtag,
        );
        await _state.saveState(config.remotePath, newEtag ?? 'unknown-etag');
      }
    }

    // 备份保留一份即可，删除上次留下的旧备份（本次已覆盖）。
    return SyncResult.ok(
      reEncryptForLocal ? '已从云端恢复（已用本机主密码重新加密）' : '已从云端恢复',
      decision: SyncDecision.download,
    );
  }

  /// 检查远端文件是否为旧版无盐 RZV1；是则原样封入本机盐升级为 RZS1。
  /// 密文内容一字不改，只补文件头，因此不改动本地数据，也不影响其它设备解密。
  Future<SyncResult?> _upgradeLegacyRemote(String remoteEtag) async {
    final remoteBytes = await _client.download(config.remotePath);
    if (remoteBytes == null) return null;
    final envelope = VaultCipher.unwrapSync(remoteBytes);
    if (envelope == null || envelope.hasSalt) return null;
    final salt = await _state.readLocalSalt();
    if (salt == null || salt.length != VaultCipher.saltLength) return null;
    final payload = VaultCipher.wrapForSync(envelope.vaultBytes, salt);
    final newEtag = await _client.upload(
      config.remotePath,
      payload,
      ifMatch: remoteEtag,
    );
    await _state.saveState(config.remotePath, newEtag ?? 'unknown-etag');
    return SyncResult.ok(
      '已将云端备份升级为可跨设备恢复格式',
      decision: SyncDecision.upload,
    );
  }

  /// 取远端路径的目录部分（如 ranzhi/vault.db → ranzhi）。
  String _dirOf(String path) {
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx <= 0 ? '' : normalized.substring(0, idx);
  }
}

/// 冲突时用户的选择。
enum ConflictChoice { local, remote, cancel }
