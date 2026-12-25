import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../core/storage/secure_store.dart';
import '../../sync/data/webdav_account.dart';
import '../../sync/data/webdav_client.dart';
import 'loan_models.dart';
import 'loan_store.dart';

/// 同步冲突时用户的选择。
enum LoanSyncChoice { local, remote, cancel }

/// 一次同步的结果。
class LoanSyncResult {
  final bool success;
  final String message;
  final bool conflict;

  const LoanSyncResult({
    required this.success,
    required this.message,
    this.conflict = false,
  });

  factory LoanSyncResult.ok(String message) =>
      LoanSyncResult(success: true, message: message);

  factory LoanSyncResult.fail(String message) =>
      LoanSyncResult(success: false, message: message);

  factory LoanSyncResult.conflict(String message) =>
      LoanSyncResult(success: false, message: message, conflict: true);
}

/// 本地保存的同步基线：上次成功同步时的远端 ETag 与时间。
class LoanSyncState {
  final String? accountId;
  final String? lastEtag;
  final int lastSyncAt;

  const LoanSyncState({
    this.accountId,
    this.lastEtag,
    this.lastSyncAt = 0,
  });

  Map<String, dynamic> toJson() => {
        'accountId': accountId ?? '',
        'lastEtag': lastEtag ?? '',
        'lastSyncAt': lastSyncAt,
      };

  factory LoanSyncState.fromJson(Map<String, dynamic> json) => LoanSyncState(
        accountId: (json['accountId'] ?? '').toString().isEmpty
            ? null
            : (json['accountId'] ?? '').toString(),
        lastEtag: (json['lastEtag'] ?? '').toString().isEmpty
            ? null
            : (json['lastEtag'] ?? '').toString(),
        lastSyncAt: (json['lastSyncAt'] is num)
            ? (json['lastSyncAt'] as num).toInt()
            : 0,
      );
}

/// 借还账本 WebDAV 同步服务。
///
/// 复用全局 WebDAV 账号与 WebDavClient，在 `<basePath>/ranzhi/loan_ledger/`
/// 下存放一个清单 `ledger.json` 和 `files/` 附件目录。
/// 同步前对比远端 ETag 与本地基线，冲突时一律交给用户选边，绝不自动覆盖。
class LoanSyncService {
  final LoanStore store;
  final WebDavAccount account;
  late final WebDavClient _client;

  LoanSyncService({
    required this.store,
    required this.account,
  }) {
    _client = WebDavClient(
      baseUrl: account.serverUrl,
      username: account.username,
      password: account.password,
    );
  }

  /// 解析借还账本当前已启用并绑定的 WebDAV 账号。
  /// 未手动开启、或绑定的账号已被删除时返回 null，绝不自动套用第一个账号。
  static Future<WebDavAccount?> resolveAccount() async {
    final binding = await SecureStore.readLoanSyncBinding();
    if (binding == null || !binding.enabled) return null;
    final accounts = await SecureStore.readWebDavAccounts();
    for (final a in accounts) {
      if (a.isValid && a.id == binding.accountId) return a;
    }
    return null;
  }

  String get remoteDir =>
      joinRemotePath([account.basePath, LoanStore.remoteDir]);
  String get remoteFilesDir =>
      joinRemotePath([account.basePath, LoanStore.remoteFilesDir]);
  String get remoteManifest =>
      joinRemotePath([remoteDir, LoanStore.manifestFileName]);

  File get _stateFile => File(p.join(store.rootDir.path, 'sync_state.json'));

  void close() => _client.close();

  /// 读取同步基线。换了 WebDAV 服务时不能沿用上一个服务的 ETag，
  /// 否则会把不同网盘上的文件误判成「远端没变」或「冲突」。
  Future<LoanSyncState> readState() async {
    try {
      if (!await _stateFile.exists()) return const LoanSyncState();
      final state = LoanSyncState.fromJson(
        Map<String, dynamic>.from(jsonDecode(await _stateFile.readAsString())),
      );
      if (state.accountId != null && state.accountId != account.id) {
        return const LoanSyncState();
      }
      return state;
    } catch (_) {
      return const LoanSyncState();
    }
  }

  Future<void> _saveState(String? etag) async {
    final state = LoanSyncState(
      accountId: account.id,
      lastEtag: etag,
      lastSyncAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _stateFile.writeAsString(jsonEncode(state.toJson()));
  }

  Future<LoanSyncResult> testConnection() async {
    try {
      await _client.testConnection();
      return LoanSyncResult.ok('连接成功');
    } on WebDavException catch (e) {
      return LoanSyncResult.fail(e.message);
    } on SocketException catch (e) {
      return LoanSyncResult.fail('网络连接失败（${e.osError?.message ?? e.message}）');
    } on TimeoutException {
      return LoanSyncResult.fail('连接超时');
    } catch (e) {
      return LoanSyncResult.fail('连接失败：$e');
    }
  }

  /// 执行一次同步。
  ///
  /// [onConflict] 仅在检测到「本地与远端都各自改过」时调用，
  /// 返回 local 表示用本地覆盖远端，remote 表示用远端覆盖本地，cancel 表示放弃。
  Future<LoanSyncResult> sync({
    Future<LoanSyncChoice> Function()? onConflict,
  }) async {
    try {
      await _client.ensureDirectory(remoteFilesDir);
      final state = await readState();
      final remoteEtag = await _client.fetchEtag(remoteManifest);
      final localHasData = !store.ledger.isEmpty;

      // 远端还没有清单：直接把本地传上去（本地为空则无需操作）。
      if (remoteEtag == null) {
        if (!localHasData) {
          await _saveState(null);
          return LoanSyncResult.ok('本地与远端都是空的，无需同步');
        }
        return await _upload(state.lastEtag);
      }

      // 远端 ETag 与本地基线一致：远端没被别的设备改过，本地有改动就上传。
      if (state.lastEtag != null && remoteEtag == state.lastEtag) {
        if (localHasData) return await _upload(state.lastEtag);
        return await _download(remoteEtag);
      }

      // 首次连线且远端已有数据：若本地也已有数据，视为冲突让用户选。
      if (state.lastEtag == null && localHasData) {
        return await _resolveConflict(
          onConflict: onConflict,
          remoteEtag: remoteEtag,
        );
      }

      // 两边都改过：交给用户选边。
      if (state.lastEtag != null) {
        return await _resolveConflict(
          onConflict: onConflict,
          remoteEtag: remoteEtag,
        );
      }

      // 首次连线、本地为空：拉取远端。
      return await _download(remoteEtag);
    } on EtagConflictException {
      return LoanSyncResult.conflict('远端刚刚被其他设备更新，请重新同步并选择以哪边为准');
    } on WebDavException catch (e) {
      return LoanSyncResult.fail(e.message);
    } on SocketException catch (e) {
      return LoanSyncResult.fail('网络连接失败（${e.osError?.message ?? e.message}）');
    } on TimeoutException {
      return LoanSyncResult.fail('连接超时');
    } on FormatException catch (e) {
      return LoanSyncResult.fail('远端账本格式不对：${e.message}');
    } catch (e) {
      return LoanSyncResult.fail('同步失败：$e');
    }
  }

  Future<LoanSyncResult> _resolveConflict({
    required Future<LoanSyncChoice> Function()? onConflict,
    required String remoteEtag,
  }) async {
    final choice =
        onConflict == null ? LoanSyncChoice.cancel : await onConflict();
    switch (choice) {
      // 用本地覆盖远端时带上当前远端 ETag 做乐观锁，避免上传瞬间又被别处改过。
      case LoanSyncChoice.local:
        return await _upload(remoteEtag);
      case LoanSyncChoice.remote:
        return await _download(remoteEtag);
      case LoanSyncChoice.cancel:
        return LoanSyncResult.conflict('已取消同步，本地与远端数据均未改动');
    }
  }

  Future<LoanSyncResult> _upload(String? ifMatch) async {
    // 先上传所有被引用的附件，再上传清单，保证远端拿到清单时附件已就位。
    final files = store.referencedAttachmentFiles();
    for (final file in files) {
      final local = File(p.join(store.attachmentsDir.path, file));
      if (!await local.exists()) continue;
      final bytes = await local.readAsBytes();
      await _client.upload(joinRemotePath([remoteFilesDir, file]), bytes);
    }
    final manifest = utf8.encode(store.ledger.toJsonString());
    final newEtag = await _client.upload(
      remoteManifest,
      manifest,
      ifMatch: ifMatch,
    );
    await _saveState(newEtag ?? await _client.fetchEtag(remoteManifest));
    return LoanSyncResult.ok('已上传 ${store.records.length} 笔记录到 WebDAV');
  }

  Future<LoanSyncResult> _download(String remoteEtag) async {
    final bytes = await _client.download(remoteManifest);
    if (bytes == null) return LoanSyncResult.fail('远端账本不存在或已删除');
    final next = LoanLedger.fromJsonString(utf8.decode(bytes));

    // 按清单下载本地缺失的附件。
    await store.attachmentsDir.create(recursive: true);
    for (final r in next.records) {
      for (final a in r.attachments) {
        if (a.file.isEmpty) continue;
        final file = p.basename(a.file);
        final local = File(p.join(store.attachmentsDir.path, file));
        if (await local.exists()) continue;
        final data =
            await _client.download(joinRemotePath([remoteFilesDir, file]));
        if (data != null) await local.writeAsBytes(data);
      }
    }
    await store.replaceLedger(next);
    await _saveState(remoteEtag);
    return LoanSyncResult.ok('已从 WebDAV 恢复 ${next.records.length} 笔记录');
  }
}
