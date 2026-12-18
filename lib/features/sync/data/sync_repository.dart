import 'dart:async';
import 'dart:io';

import '../../../core/storage/secure_store.dart';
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

/// WebDAV 同步服务。
///
/// 核心原则：只搬运"已加密的数据库文件"本身。
/// 密钥（dbKey）永不上传；服务器拿到的始终是加密后的密文。
class SyncRepository {
  final SyncConfig config;
  final VaultDatabase database;

  late final WebDavClient _client;

  SyncRepository({required this.config, required this.database}) {
    _client = WebDavClient(
      baseUrl: config.serverUrl,
      username: config.username,
      password: config.password,
    );
  }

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
  /// [resolveConflict] 在检测到冲突时由 UI 提供选择：local / remote / cancel。
  Future<SyncResult> sync({
    required String dbKey,
    required Future<ConflictChoice> Function() resolveConflict,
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
        return await _doUpload(localFile, dbKey, isFirst: true);
      }

      // 4. 有远端文件 → 对比上次同步的 ETag 与本地修改时间。
      final lastEtag = await SecureStore.readSyncEtag(config.remotePath);
      final lastSyncTime = await SecureStore.readSyncTime(config.remotePath);
      final localModified = await localFile.lastModified();

      // 远端 ETag 与上次同步一致：远端没变动。
      if (lastEtag != null && remoteEtag == lastEtag) {
        // 本地在上次同步后有改动 → 上传；否则已同步。
        if (lastSyncTime != null &&
            localModified.isAfter(lastSyncTime.add(const Duration(seconds: 1)))) {
          return await _doUpload(localFile, dbKey, ifMatch: remoteEtag);
        }
        return SyncResult.ok('已是最新，无需同步', decision: SyncDecision.upToDate);
      }

      // 远端 ETag 变了：远端被改过。
      if (lastSyncTime == null) {
        // 从未同步过但远端有文件：视为远端权威，下载。
        return await _doDownload(remoteEtag, dbKey, localPath);
      }
      final localChanged = localModified.isAfter(
        lastSyncTime.add(const Duration(seconds: 1)),
      );
      if (!localChanged) {
        // 本地没动，直接接受远端。
        return await _doDownload(remoteEtag, dbKey, localPath);
      }

      // 两边都改过 → 交给用户决定。
      final choice = await resolveConflict();
      switch (choice) {
        case ConflictChoice.local:
          // 用本地覆盖远端：先删（绕过旧 ETag），再无 If-Match 上传。
          await _client.delete(config.remotePath);
          return await _doUpload(localFile, dbKey, isFirst: true);
        case ConflictChoice.remote:
          return await _doDownload(remoteEtag, dbKey, localPath);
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

  /// 上传本地加密文件。
  Future<SyncResult> _doUpload(
    File localFile,
    String dbKey, {
    String? ifMatch,
    bool isFirst = false,
  }) async {
    final bytes = await localFile.readAsBytes();
    final newEtag = await _client.upload(
      config.remotePath,
      bytes,
      ifMatch: ifMatch,
    );
    await SecureStore.saveSyncState(
      config.remotePath,
      newEtag ?? 'unknown-etag',
    );
    return SyncResult.ok('已上传到云端', decision: SyncDecision.upload);
  }

  /// 下载远端加密文件，替换前先备份，并用 dbKey 试解密校验。
  Future<SyncResult> _doDownload(
    String remoteEtag,
    String dbKey,
    String localPath,
  ) async {
    final bytes = await _client.download(config.remotePath);
    if (bytes == null) {
      return SyncResult.fail('远端文件读取失败');
    }

    // 先用 dbKey 试解密：写临时文件 → 尝试打开 → 成功才替换。
    final tempPath = '$localPath.sync_tmp';
    final backupPath = '$localPath.sync_bak';
    final tempFile = File(tempPath)..writeAsBytesSync(bytes);

    try {
      final ok = await database.verifyFileWithKey(tempPath, dbKey);
      if (!ok) {
        // 试解密失败：主密码与云端数据不匹配，绝不覆盖本地。
        tempFile.deleteSync();
        return SyncResult.fail(
          '云端数据无法用当前主密码解开，已保留本地数据不变',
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
    await SecureStore.saveSyncState(config.remotePath, remoteEtag);

    // 备份保留一份即可，删除上次留下的旧备份（本次已覆盖）。
    return SyncResult.ok('已从云端恢复', decision: SyncDecision.download);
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
