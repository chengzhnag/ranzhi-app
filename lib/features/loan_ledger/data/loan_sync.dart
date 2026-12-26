import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../core/storage/secure_store.dart';
import '../../moments/data/moments_native.dart';
import '../../sync/data/webdav_account.dart';
import '../../sync/data/webdav_client.dart';
import 'loan_models.dart';
import 'loan_store.dart';

/// 一次备份或恢复的结果。
class LoanSyncResult {
  final bool success;
  final String message;

  /// 本次上传的附件数 / 下载补齐的附件数。
  final int uploaded;
  final int downloaded;

  /// 恢复时补齐的人数 / 记录数 / 按更新时间更新的记录数。
  final int addedPersons;
  final int addedRecords;
  final int updatedRecords;

  const LoanSyncResult({
    required this.success,
    required this.message,
    this.uploaded = 0,
    this.downloaded = 0,
    this.addedPersons = 0,
    this.addedRecords = 0,
    this.updatedRecords = 0,
  });

  factory LoanSyncResult.ok(
    String message, {
    int uploaded = 0,
    int downloaded = 0,
    int addedPersons = 0,
    int addedRecords = 0,
    int updatedRecords = 0,
  }) =>
      LoanSyncResult(
        success: true,
        message: message,
        uploaded: uploaded,
        downloaded: downloaded,
        addedPersons: addedPersons,
        addedRecords: addedRecords,
        updatedRecords: updatedRecords,
      );

  factory LoanSyncResult.fail(String message) =>
      LoanSyncResult(success: false, message: message);
}

/// 本地同步基线：按「账号 + 远端目录」隔离，
/// 记录已上传的附件与上次备份/恢复时间，用于增量上传与展示「上次备份」。
class LoanSyncState {
  final String remoteKey;
  final int lastTime;
  final Set<String> uploadedFiles;

  const LoanSyncState({
    this.remoteKey = '',
    this.lastTime = 0,
    this.uploadedFiles = const {},
  });

  Map<String, dynamic> toJson() => {
        'remoteKey': remoteKey,
        'lastTime': lastTime,
        'uploadedFiles': uploadedFiles.toList(),
      };

  factory LoanSyncState.fromJson(Map<String, dynamic> json) {
    final files = <String>{};
    if (json['uploadedFiles'] is List) {
      for (final f in json['uploadedFiles'] as List) {
        if (f != null && f.toString().isNotEmpty) files.add(f.toString());
      }
    }
    return LoanSyncState(
      remoteKey: (json['remoteKey'] ?? '').toString(),
      lastTime: int.tryParse('${json['lastTime'] ?? 0}') ?? 0,
      uploadedFiles: files,
    );
  }
}

/// 给同步页展示用的当前信息。
class LoanSyncInfo {
  final WebDavAccount? account;
  final String remoteDir;
  final int lastTime;
  final int uploadedFiles;

  const LoanSyncInfo({
    this.account,
    this.remoteDir = '',
    this.lastTime = 0,
    this.uploadedFiles = 0,
  });
}

/// 借还账本 WebDAV 备份服务（与时光记同款模式）。
///
/// 复用外层「设置 → WebDAV 服务器」的全局账号（优先密码库绑定，否则第一个），
/// 在 `<basePath>/ranzhi/loan_ledger/` 下存放清单 `ledger.json` 和 `files/` 附件。
/// 两个单向动作，语义清晰、不做冲突选边：
///  - 备份：本地 → 云端，云端索引以本机为准，附件只传新增的；
///  - 恢复：云端 → 本地，按 id 补齐本机缺少的人/记录/附件，不删除本机已有内容，
///    同一条记录以更新时间较新的为准。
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
      allowBadCertificate: true,
      timeout: const Duration(seconds: 45),
    );
  }

  static const String moduleKey = 'loan_ledger';

  /// 选用的全局账号：与时光记、行迹攻略共用同一套规则——
  /// 优先本模块选中的服务，否则默认用外层配置里的第一个有效账号。
  static Future<WebDavAccount?> pickAccount() =>
      SecureStore.pickModuleWebDavAccount(moduleKey);

  static String remoteDirFor(WebDavAccount account) =>
      joinRemotePath([account.basePath, LoanStore.remoteDir]);

  String get remoteDir => remoteDirFor(account);
  String get remoteFilesDir =>
      joinRemotePath([account.basePath, LoanStore.remoteFilesDir]);
  String get remoteManifest =>
      joinRemotePath([remoteDir, LoanStore.manifestFileName]);

  String get _remoteKey => '${account.id}|$remoteDir';
  File get _stateFile => File(p.join(store.rootDir.path, 'sync_state.json'));

  void close() => _client.close();

  /// 给同步页展示当前账号与上次备份信息。
  static Future<LoanSyncInfo> loadInfo(LoanStore store) async {
    final account = await pickAccount();
    if (account == null) {
      return const LoanSyncInfo();
    }
    final service = LoanSyncService(store: store, account: account);
    try {
      final state = await service.readState();
      return LoanSyncInfo(
        account: account,
        remoteDir: service.remoteDir,
        lastTime: state.lastTime,
        uploadedFiles: state.uploadedFiles.length,
      );
    } finally {
      service.close();
    }
  }

  /// 读取本机基线；账号或远端目录变了就视为首次使用，不沿用旧基线。
  Future<LoanSyncState> readState() async {
    try {
      if (!await _stateFile.exists()) return const LoanSyncState();
      final state = LoanSyncState.fromJson(
        Map<String, dynamic>.from(jsonDecode(await _stateFile.readAsString())),
      );
      if (state.remoteKey != _remoteKey) return const LoanSyncState();
      return state;
    } catch (_) {
      return const LoanSyncState();
    }
  }

  Future<void> _saveState(Set<String> uploadedFiles) async {
    final state = LoanSyncState(
      remoteKey: _remoteKey,
      lastTime: DateTime.now().millisecondsSinceEpoch,
      uploadedFiles: uploadedFiles,
    );
    try {
      final tmp = File('${_stateFile.path}.tmp');
      await tmp.writeAsString(jsonEncode(state.toJson()), flush: true);
      await tmp.rename(_stateFile.path);
    } catch (_) {
      // 同步状态写失败不影响云端数据，下次最多重复上传附件。
    }
  }

  Future<LoanSyncResult> testConnection() async {
    try {
      await _client.testConnection();
      return LoanSyncResult.ok('连接成功');
    } catch (e) {
      return LoanSyncResult.fail(describeError(e));
    }
  }

  /// 立即备份到云端（本地 → 云端，云端清单以本机为准）。
  /// [onProgress] 报告进度 done/total（附件上传 + 最后写入云端清单）。
  Future<LoanSyncResult> backup({
    void Function(int done, int total)? onProgress,
  }) async {
    try {
      await _client.ensureDirectory(remoteFilesDir);
      final prev = await readState();
      final uploaded = Set<String>.from(prev.uploadedFiles);

      final referenced = store.referencedAttachmentFiles();
      final pending = <String>[];
      for (final file in referenced) {
        if (!uploaded.contains(file)) pending.add(file);
      }
      final total = pending.length + 1; // + 最后上传清单
      var step = 0;
      onProgress?.call(step, total);

      for (final file in pending) {
        final local = File(p.join(store.attachmentsDir.path, file));
        if (await local.exists()) {
          await _client.upload(
            joinRemotePath([remoteFilesDir, file]),
            await local.readAsBytes(),
          );
        }
        uploaded.add(file);
        step++;
        onProgress?.call(step, total);
      }

      final manifest = utf8.encode(store.ledger.toJsonString());
      await _client.upload(remoteManifest, manifest);
      step++;
      onProgress?.call(step, total);

      // 清理基线里已经不再被引用的附件记录，避免无限增长。
      uploaded.retainWhere(referenced.contains);
      await _saveState(uploaded);
      return LoanSyncResult.ok(
        pending.isEmpty
            ? '备份完成：云端已是最新（共 ${store.records.length} 笔记录）'
            : '备份完成：上传 ${pending.length} 个凭证，共 ${store.records.length} 笔记录已在云端',
        uploaded: pending.length,
      );
    } catch (e) {
      return LoanSyncResult.fail('备份失败：${describeError(e)}');
    }
  }

  /// 从云端恢复（云端 → 本地）：只补齐本机缺少的人/记录/附件，
  /// 不删除本机已有内容；同一条记录以更新时间较新的为准。
  Future<LoanSyncResult> restore({
    void Function(int done, int total)? onProgress,
  }) async {
    try {
      final bytes = await _client.download(remoteManifest);
      if (bytes == null) {
        return LoanSyncResult.fail(
          '云端还没有「借还账本」备份，请先在这台设备上点「立即备份到云端」',
        );
      }
      final remote = LoanLedger.fromJsonString(utf8.decode(bytes));
      onProgress?.call(0, 1);
      final report = await store.restoreFromRemote(
        remote: remote,
        fetchAttachment: (file) =>
            _client.download(joinRemotePath([remoteFilesDir, file])),
      );
      onProgress?.call(1, 1);
      await _saveState(store.referencedAttachmentFiles());
      final added = report.addedPersons + report.addedRecords;
      return LoanSyncResult.ok(
        added == 0 && report.downloadedAttachments == 0
            ? '恢复完成：本机已经包含云端的全部内容'
            : '恢复完成：补齐 ${report.addedPersons} 个人、'
                '${report.addedRecords} 笔记录，下载 ${report.downloadedAttachments} 个凭证',
        downloaded: report.downloadedAttachments,
        addedPersons: report.addedPersons,
        addedRecords: report.addedRecords,
        updatedRecords: report.updatedRecords,
      );
    } catch (e) {
      return LoanSyncResult.fail('恢复失败：${describeError(e)}');
    }
  }

  // ── Wi-Fi 下自动备份（与时光记、行迹攻略同一套机制）────────────────

  static const String _pendingFileName = 'loan_auto_pending.json';
  static bool _autoRunning = false;
  static bool _autoPending = false;

  static Future<bool> _readAutoPending(String rootPath) async {
    try {
      final f = File(p.join(rootPath, _pendingFileName));
      if (!await f.exists()) return false;
      final decoded = jsonDecode(await f.readAsString());
      return decoded is Map && decoded['pending'] == true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _writeAutoPending(String rootPath, bool pending) async {
    try {
      final f = File(p.join(rootPath, _pendingFileName));
      if (!pending) {
        if (await f.exists()) await f.delete();
        return;
      }
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode({'pending': true}), flush: true);
      await tmp.rename(f.path);
    } catch (_) {
      // 标记写失败最多导致下次修改时才备份，不影响本机数据。
    }
  }

  /// 自动备份：开关打开、连着 Wi-Fi、有账号时静默执行一次增量备份。
  /// 任何条件不满足或出错都直接跳过，不打扰用户，也不影响本机保存。
  static Future<void> autoBackupIfEnabled() async {
    final store = await LoanStore.ensureInitialized();
    if (!store.autoBackup) {
      await _writeAutoPending(store.rootDir.path, false);
      return;
    }
    if (_autoRunning) {
      _autoPending = true;
      return;
    }
    _autoRunning = true;
    try {
      while (true) {
        _autoPending = false;
        if (!store.autoBackup) {
          await _writeAutoPending(store.rootDir.path, false);
          break;
        }
        var wifi = false;
        try {
          wifi = await MomentsNative.isOnWifi();
        } catch (_) {
          wifi = false;
        }
        final account = await pickAccount();
        if (!wifi || account == null) {
          await _writeAutoPending(store.rootDir.path, true);
          break;
        }
        final service = LoanSyncService(store: store, account: account);
        try {
          final result = await service.backup();
          await _writeAutoPending(store.rootDir.path, !result.success);
        } finally {
          service.close();
        }
        if (!_autoPending) break;
      }
    } finally {
      _autoRunning = false;
    }
    if (_autoPending && store.autoBackup) {
      _autoPending = false;
      await autoBackupIfEnabled();
    }
  }

  /// 有暂挂的自动备份时再尝试一次（App 回到前台、网络变化、启动时调用）。
  static Future<void> autoBackupOnOpportunity() async {
    try {
      final store = await LoanStore.ensureInitialized();
      if (!store.autoBackup) return;
      if (!await _readAutoPending(store.rootDir.path)) return;
      await autoBackupIfEnabled();
    } catch (_) {
      // 机会性补跑失败保持静默。
    }
  }

  /// 把底层异常转成用户能看懂的提示。
  static String describeError(Object e) {
    if (e is WebDavException) return e.message;
    if (e is SocketException) {
      return '网络连接失败（${e.osError?.message ?? e.message}），请检查网络与服务器地址';
    }
    if (e is HandshakeException) {
      return 'HTTPS 证书握手失败，请检查服务器地址的协议（http / https）';
    }
    if (e is TimeoutException) {
      return '操作超时，请检查网络后重试（凭证较多时上传需要一些时间）';
    }
    if (e is FormatException) return '数据格式异常：${e.message}';
    if (e is FileSystemException) return '读写本地文件失败：${e.message}';
    final s = e.toString();
    return s.startsWith('Exception: ') ? s.substring(11) : s;
  }
}
