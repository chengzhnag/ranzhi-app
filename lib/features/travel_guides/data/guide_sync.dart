import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../../core/storage/secure_store.dart';
import '../../../core/utils/backup_io.dart';
import '../../moments/data/moments_native.dart';
import '../../sync/data/webdav_account.dart';
import '../../sync/data/webdav_client.dart';
import 'guide_store.dart';

class GuideSyncException implements Exception {
  final String message;
  const GuideSyncException(this.message);

  @override
  String toString() => message;
}

class GuideSyncInfo {
  final WebDavAccount? account;
  final String remoteDir;
  final int lastTime;
  final int guideCount;

  const GuideSyncInfo({
    required this.account,
    required this.remoteDir,
    required this.lastTime,
    required this.guideCount,
  });
}

class GuideSyncResult {
  final int guideCount;
  final int lastTime;

  const GuideSyncResult({
    required this.guideCount,
    required this.lastTime,
  });
}

class GuideRestoreResult {
  final int added;
  final int updated;
  final int total;

  const GuideRestoreResult({
    required this.added,
    required this.updated,
    required this.total,
  });
}

/// 「旅游攻略DIY」WebDAV 备份 / 恢复与本地备份文件：
///  - 服务器账号复用外层「设置 → WebDAV 服务器」，不单独保存密码；
///  - 远端独立目录 `<basePath>/ranzhi/guides/`，文件 `guides.json`；
///  - 备份：云端内容以本机为准（覆盖上传整份 JSON）；
///  - 恢复：下载云端内容合并进本地，同一份攻略取修改时间较新的，不删除本机已有攻略；
///  - 本地备份：导出/读取 `.rzguide` JSON 文件（走系统保存/选择界面，不加密）。
class GuideSyncService {
  GuideSyncService._();

  static const String _stateFileName = 'guides_sync_state.json';
  static const String _pendingFileName = 'guides_auto_pending.json';

  /// 备份/恢复状态变化通知（同步页据此刷新）。
  static final ValueNotifier<int> infoRevision = ValueNotifier<int>(0);

  static void _bumpInfo() {
    infoRevision.value = infoRevision.value + 1;
  }

  static bool _autoRunning = false;
  static bool _autoPending = false;

  /// 备份/恢复串行队列，避免手动与自动操作同时读写云端。
  static Future<void> _queueTail = Future<void>.value();

  static Future<T> _serialize<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _queueTail = _queueTail.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// 选用的账号：优先密码库正在绑定的那个，否则用列表里的第一个。
  static Future<WebDavAccount?> pickAccount() async {
    final accounts = await SecureStore.readWebDavAccounts();
    if (accounts.isEmpty) return null;
    final binding = await SecureStore.readVaultSyncBinding();
    if (binding != null) {
      for (final a in accounts) {
        if (a.id == binding.accountId) return a;
      }
    }
    return accounts.first;
  }

  static String remoteDirFor(WebDavAccount account) =>
      joinRemotePath([account.basePath, 'ranzhi', 'guides']);

  static String _remoteKey(WebDavAccount account, String remoteDir) =>
      '${account.id}|$remoteDir';

  static Future<int> _readLastTime(String rootPath, String remoteKey) async {
    if (rootPath.isEmpty) return 0;
    try {
      final f = File(p.join(rootPath, _stateFileName));
      if (!await f.exists()) return 0;
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is! Map) return 0;
      if ((decoded['remoteKey'] ?? '').toString() != remoteKey) return 0;
      return int.tryParse('${decoded['lastTime'] ?? 0}') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<void> _writeState(
    String rootPath,
    String remoteKey,
    int lastTime,
    int guideCount,
  ) async {
    if (rootPath.isEmpty) return;
    try {
      final f = File(p.join(rootPath, _stateFileName));
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'remoteKey': remoteKey,
          'lastTime': lastTime,
          'guideCount': guideCount,
        }),
        flush: true,
      );
      await tmp.rename(f.path);
    } catch (_) {
      // 状态写失败不影响云端数据。
    }
  }

  static Future<int> _readGuideCount(String rootPath, String remoteKey) async {
    if (rootPath.isEmpty) return 0;
    try {
      final f = File(p.join(rootPath, _stateFileName));
      if (!await f.exists()) return 0;
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is! Map) return 0;
      if ((decoded['remoteKey'] ?? '').toString() != remoteKey) return 0;
      return int.tryParse('${decoded['guideCount'] ?? 0}') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<bool> _readAutoPending(String rootPath) async {
    if (rootPath.isEmpty) return false;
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
    if (rootPath.isEmpty) return;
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
      // 标记写失败最多导致下次修改时才备份。
    }
  }

  static Future<GuideSyncInfo> loadInfo() async {
    final store = TravelGuideStore.instance;
    await store.ensureLoaded();
    final account = await pickAccount();
    if (account == null) {
      return const GuideSyncInfo(
        account: null,
        remoteDir: '',
        lastTime: 0,
        guideCount: 0,
      );
    }
    final dir = remoteDirFor(account);
    final key = _remoteKey(account, dir);
    final last = await _readLastTime(store.rootPath, key);
    final count = await _readGuideCount(store.rootPath, key);
    return GuideSyncInfo(
      account: account,
      remoteDir: dir,
      lastTime: last,
      guideCount: count,
    );
  }

  static WebDavClient _clientFor(WebDavAccount account) => WebDavClient(
        baseUrl: account.serverUrl,
        username: account.username,
        password: account.password,
        allowBadCertificate: true,
        timeout: const Duration(seconds: 45),
      );

  static Future<GuideSyncResult> backup() => _serialize(_backupInternal);

  static Future<GuideSyncResult> _backupInternal() async {
    final store = TravelGuideStore.instance;
    await store.ensureLoaded();
    final account = await pickAccount();
    if (account == null) {
      throw const GuideSyncException(
        '还没有可用的 WebDAV 服务器。请回到首页「设置」→ WebDAV 服务器 添加账号后再试',
      );
    }
    final remoteDir = remoteDirFor(account);
    final key = _remoteKey(account, remoteDir);
    final client = _clientFor(account);
    try {
      await client.ensureDirectory(remoteDir);
      final bytes = utf8.encode(jsonEncode(store.toBackupJson()));
      await client.upload('$remoteDir/guides.json', bytes);
      final now = DateTime.now().millisecondsSinceEpoch;
      await _writeState(store.rootPath, key, now, store.guides.length);
      await _writeAutoPending(store.rootPath, false);
      _bumpInfo();
      return GuideSyncResult(guideCount: store.guides.length, lastTime: now);
    } finally {
      client.close();
    }
  }

  static Future<GuideRestoreResult> restore() => _serialize(_restoreInternal);

  static Future<GuideRestoreResult> _restoreInternal() async {
    final store = TravelGuideStore.instance;
    await store.ensureLoaded();
    final account = await pickAccount();
    if (account == null) {
      throw const GuideSyncException(
        '还没有可用的 WebDAV 服务器。请回到首页「设置」→ WebDAV 服务器 添加账号后再试',
      );
    }
    final remoteDir = remoteDirFor(account);
    final key = _remoteKey(account, remoteDir);
    final client = _clientFor(account);
    try {
      final bytes = await client.download('$remoteDir/guides.json');
      if (bytes == null) {
        throw const GuideSyncException(
          '云端还没有「旅游攻略DIY」备份。请先在这台设备上点「立即备份到云端」',
        );
      }
      Map<String, dynamic> data;
      try {
        final decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is! Map) throw const FormatException('不是有效的备份对象');
        data = Map<String, dynamic>.from(decoded);
      } catch (_) {
        throw const GuideSyncException('云端备份文件损坏，无法恢复');
      }
      final report = await store.mergeBackup(data);
      final now = DateTime.now().millisecondsSinceEpoch;
      await _writeState(store.rootPath, key, now, store.guides.length);
      _bumpInfo();
      return GuideRestoreResult(
        added: report.guidesAdded,
        updated: report.guidesUpdated,
        total: store.guides.length,
      );
    } finally {
      client.close();
    }
  }

  /// 自动备份：开关打开、连着 Wi-Fi、有账号时静默备份一次。
  static Future<void> autoBackupIfEnabled() async {
    final store = TravelGuideStore.instance;
    await store.ensureLoaded();
    if (!store.autoBackup) {
      await _writeAutoPending(store.rootPath, false);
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
          await _writeAutoPending(store.rootPath, false);
          break;
        }
        var wifi = false;
        try {
          wifi = await MomentsNative.isOnWifi();
        } catch (_) {
          wifi = false;
        }
        if (!wifi) {
          await _writeAutoPending(store.rootPath, true);
          break;
        }
        final account = await pickAccount();
        if (account == null) {
          await _writeAutoPending(store.rootPath, true);
          break;
        }
        try {
          await backup();
          await _writeAutoPending(store.rootPath, false);
        } catch (_) {
          await _writeAutoPending(store.rootPath, true);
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

  static Future<void> autoBackupOnOpportunity() async {
    try {
      final store = TravelGuideStore.instance;
      await store.ensureLoaded();
      if (!store.autoBackup) return;
      if (!await _readAutoPending(store.rootPath)) return;
      await autoBackupIfEnabled();
    } catch (_) {
      // 机会性补跑失败保持静默。
    }
  }

  /// 导出本机全部攻略为 `.rzguide` 备份文件，返回 true=已保存，false=用户取消。
  static Future<bool> exportLocalBackup() async {
    final store = TravelGuideStore.instance;
    await store.ensureLoaded();
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}';
    final bytes = utf8.encode(jsonEncode(store.toBackupJson()));
    return BackupIo.exportBackup(bytes, 'ranzhi-guides-$stamp.rzguide');
  }

  /// 从备份文件恢复并合并，返回 null 表示用户取消选择文件。
  static Future<GuideRestoreResult?> importLocalBackup() async {
    final raw = await BackupIo.importBackup();
    if (raw == null) return null;
    final store = TravelGuideStore.instance;
    await store.ensureLoaded();
    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is! Map) throw const FormatException('不是有效的备份对象');
      data = Map<String, dynamic>.from(decoded);
    } catch (_) {
      throw const GuideSyncException('备份文件格式不正确，无法恢复');
    }
    final report = await store.mergeBackup(data);
    _bumpInfo();
    return GuideRestoreResult(
      added: report.guidesAdded,
      updated: report.guidesUpdated,
      total: store.guides.length,
    );
  }

  static String describeError(Object e) {
    if (e is GuideSyncException) return e.message;
    if (e is WebDavException) return e.message;
    if (e is EtagConflictException) return '云端内容已被其他设备修改，请重试';
    if (e is SocketException) {
      return '网络连接失败（${e.osError?.message ?? e.message}），请检查网络与服务器地址';
    }
    if (e is HandshakeException) {
      return 'HTTPS 证书握手失败，请检查服务器地址的协议（http / https）';
    }
    if (e is TimeoutException) return '操作超时，请检查网络后重试';
    if (e is FormatException) return '数据格式异常：${e.message}';
    if (e is FileSystemException) return '读写本地文件失败：${e.message}';
    final s = e.toString();
    return s.startsWith('Exception: ') ? s.substring(11) : s;
  }
}
