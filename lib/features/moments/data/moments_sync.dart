import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../../core/storage/secure_store.dart';
import '../../sync/data/webdav_account.dart';
import '../../sync/data/webdav_client.dart';
import 'moment_models.dart';
import 'moments_native.dart';
import 'moments_store.dart';

class MomentsSyncException implements Exception {
  final String message;
  const MomentsSyncException(this.message);

  @override
  String toString() => message;
}

/// 本地记录的同步状态（不包含任何密码，只记录上传过的照片 id 与时间）。
class MomentsSyncState {
  final String remoteKey;
  final int lastTime;
  final Set<String> photoIds;

  const MomentsSyncState({
    required this.remoteKey,
    required this.lastTime,
    required this.photoIds,
  });
}

class MomentsSyncInfo {
  final WebDavAccount? account;
  final String remoteDir;
  final int lastTime;
  final int uploadedPhotos;

  const MomentsSyncInfo({
    required this.account,
    required this.remoteDir,
    required this.lastTime,
    required this.uploadedPhotos,
  });
}

class MomentsSyncResult {
  final int uploaded;
  final int downloaded;
  final int totalPhotos;
  final int themesAdded;
  final int entriesAdded;
  final int lastTime;

  const MomentsSyncResult({
    required this.uploaded,
    required this.downloaded,
    required this.totalPhotos,
    required this.themesAdded,
    required this.entriesAdded,
    required this.lastTime,
  });
}

/// 「时光记」WebDAV 备份/恢复：
///  - 服务器账号复用外层「设置 → WebDAV 服务器」，不单独保存密码；
///  - 远端独立目录 `<basePath>/ranzhi/moments/`，与密码库文件互不影响；
///  - 每张照片按 photoId 存放在 `photos/<主题 id>/<照片 id>.jpg`；
///  - 备份：增量上传本地照片 + 覆盖上传索引（云端以本机为准）；
///  - 恢复：下载云端索引合并进本地，只补齐本机缺少的主题/记录/照片，不删除本机已有内容；
///  - 自动备份：开关打开且连着 Wi-Fi 时，拍照/删除后静默增量备份一次；
///  - 照片按原始 JPG 上传（不加密），需要 HTTPS 与可信服务器。
class MomentsSyncService {
  MomentsSyncService._();

  static const String _stateFileName = 'moments_sync_state.json';
  static const String _pendingFileName = 'moments_auto_pending.json';

  /// 备份/恢复状态变化通知（同步页据此刷新「上次备份 / 云端已备份」）。
  static final ValueNotifier<int> infoRevision = ValueNotifier<int>(0);

  static void _bumpInfo() {
    infoRevision.value = infoRevision.value + 1;
  }

  static bool _autoRunning = false;
  static bool _autoPending = false;

  /// 照片内容变了、需要强制重传的 id（旋转后写入；上传成功后移除）。
  static final Set<String> _forceUploadIds = <String>{};

  /// 备份/恢复串行队列：手动备份、自动备份、恢复不会同时改同一份云端索引。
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
      joinRemotePath([account.basePath, 'ranzhi', 'moments']);

  static String _remoteKey(WebDavAccount account, String remoteDir) =>
      '${account.id}|$remoteDir';

  static Future<MomentsSyncState> _readState(
    String rootPath,
    String remoteKey,
  ) async {
    try {
      final f = File(p.join(rootPath, _stateFileName));
      if (!await f.exists()) {
        return const MomentsSyncState(remoteKey: '', lastTime: 0, photoIds: <String>{});
      }
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is! Map) {
        return const MomentsSyncState(remoteKey: '', lastTime: 0, photoIds: <String>{});
      }
      final photos = decoded['photos'];
      final ids = <String>{};
      if (photos is List) {
        for (final id in photos) {
          if (id != null && id.toString().isNotEmpty) ids.add(id.toString());
        }
      }
      final key = (decoded['remoteKey'] ?? '').toString();
      final last = int.tryParse('${decoded['lastTime'] ?? 0}') ?? 0;
      return MomentsSyncState(
        remoteKey: key,
        lastTime: last,
        photoIds: key == remoteKey ? ids : <String>{},
      );
    } catch (_) {
      return const MomentsSyncState(remoteKey: '', lastTime: 0, photoIds: <String>{});
    }
  }

  static Future<void> _writeState(
    String rootPath,
    MomentsSyncState state,
  ) async {
    try {
      final f = File(p.join(rootPath, _stateFileName));
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'remoteKey': state.remoteKey,
          'lastTime': state.lastTime,
          'photos': state.photoIds.toList(),
        }),
        flush: true,
      );
      await tmp.rename(f.path);
    } catch (_) {
      // 同步状态写失败不影响云端数据，下次最多重复上传。
    }
  }

  /// 自动备份暂挂标记：非 Wi-Fi / 备份失败时记下来，之后连上 Wi-Fi 或回到前台补跑。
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
      // 标记写失败最多导致下次修改时才备份，不影响本机数据。
    }
  }

  /// 给同步页展示用的当前信息。
  static Future<MomentsSyncInfo> loadInfo() async {
    final store = MomentsStore.instance;
    await store.ensureLoaded();
    final account = await pickAccount();
    if (account == null) {
      return const MomentsSyncInfo(
        account: null,
        remoteDir: '',
        lastTime: 0,
        uploadedPhotos: 0,
      );
    }
    final dir = remoteDirFor(account);
    final state = await _readState(store.rootPath, _remoteKey(account, dir));
    return MomentsSyncInfo(
      account: account,
      remoteDir: dir,
      lastTime: state.lastTime,
      uploadedPhotos: state.photoIds.length,
    );
  }

  static WebDavClient _clientFor(WebDavAccount account) => WebDavClient(
        baseUrl: account.serverUrl,
        username: account.username,
        password: account.password,
        allowBadCertificate: true,
        timeout: const Duration(seconds: 45),
      );

  /// 立即备份到云端（本地 → 云端，增量上传照片；远端索引以本地为准）。
  /// [onProgress] 报告进度：done/total（照片上传 + 最后写入云端索引）。
  static Future<MomentsSyncResult> backup({
    void Function(int done, int total)? onProgress,
  }) =>
      _serialize(() => _backupInternal(onProgress: onProgress));

  static Future<MomentsSyncResult> _backupInternal({
    void Function(int done, int total)? onProgress,
  }) async {
    final store = MomentsStore.instance;
    await store.ensureLoaded();
    final account = await pickAccount();
    if (account == null) {
      throw const MomentsSyncException(
        '还没有可用的 WebDAV 服务器。请回到首页「设置」→ WebDAV 服务器 添加账号后再试',
      );
    }
    final remoteDir = remoteDirFor(account);
    final key = _remoteKey(account, remoteDir);
    final client = _clientFor(account);
    try {
      // 云端还没有索引（或被清空）→ 视为首次备份，全部重新上传。
      List<int>? remoteIndex;
      try {
        remoteIndex = await client.download('$remoteDir/index.json');
      } on WebDavException {
        remoteIndex = null;
      }
      final prev = await _readState(store.rootPath, key);
      final uploadedIds = remoteIndex == null
          ? <String>{}
          : Set<String>.from(prev.photoIds);
      // 内容变化过的照片必须重新上传，不受旧记录影响。
      uploadedIds.removeAll(_forceUploadIds);

      await client.ensureDirectory(remoteDir);
      await client.ensureDirectory('$remoteDir/photos');

      final themes = store.themes;
      for (final t in themes) {
        await client.ensureDirectory('$remoteDir/photos/${t.id}');
      }

      // 先统计出需要上传的照片，界面才能显示完成进度。
      final pending = <List<String>>[];
      var total = 0;
      for (final t in themes) {
        for (final e in store.entriesOf(t.id)) {
          for (final pid in e.photos) {
            if (!store.photoExistsId(t.id, pid)) continue;
            total++;
            if (uploadedIds.contains(pid)) continue;
            pending.add(<String>[t.id, pid]);
          }
        }
      }
      final totalSteps = pending.length + 1; // + 最后上传云端索引
      var step = 0;
      onProgress?.call(step, totalSteps);

      var uploaded = 0;
      for (final job in pending) {
        final tid = job[0];
        final pid = job[1];
        final bytes = await File(store.photoPathOfId(tid, pid)).readAsBytes();
        await client.upload('$remoteDir/photos/$tid/$pid.jpg', bytes);
        uploadedIds.add(pid);
        _forceUploadIds.remove(pid);
        uploaded++;
        step++;
        onProgress?.call(step, totalSteps);
      }

      final indexBytes = utf8.encode(jsonEncode(store.toIndexJson()));
      await client.upload('$remoteDir/index.json', indexBytes);
      step++;
      onProgress?.call(step, totalSteps);

      final now = DateTime.now().millisecondsSinceEpoch;
      await _writeState(
        store.rootPath,
        MomentsSyncState(remoteKey: key, lastTime: now, photoIds: uploadedIds),
      );
      await _writeAutoPending(store.rootPath, false);
      _bumpInfo();
      return MomentsSyncResult(
        uploaded: uploaded,
        downloaded: 0,
        totalPhotos: total,
        themesAdded: 0,
        entriesAdded: 0,
        lastTime: now,
      );
    } finally {
      client.close();
    }
  }

  /// 自动备份：开关打开、连着 Wi-Fi、有账号时静默执行一次增量备份。
  /// 任何条件不满足或出错都直接跳过，不打扰用户，也不影响本机保存。
  /// 备份进行中又有新的本地改动时，会在本轮结束后再补跑一次，避免漏备。
  /// 非 Wi-Fi 或失败时记下暂挂标记，之后连上 Wi-Fi / 回到前台会补跑。
  static Future<void> autoBackupIfEnabled() async {
    final store = MomentsStore.instance;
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
          // 自动备份失败保持静默，记下标记等下次连 Wi-Fi/回前台再试。
          await _writeAutoPending(store.rootPath, true);
        }
        if (!_autoPending) break;
      }
    } finally {
      _autoRunning = false;
    }
    // 收尾瞬间又有新改动时再跑一轮。
    if (_autoPending && store.autoBackup) {
      _autoPending = false;
      await autoBackupIfEnabled();
    }
  }

  /// 有暂挂的自动备份时再尝试一次（App 回到前台、网络变化、启动时调用）。
  static Future<void> autoBackupOnOpportunity() async {
    try {
      final store = MomentsStore.instance;
      await store.ensureLoaded();
      if (!store.autoBackup) return;
      if (!await _readAutoPending(store.rootPath)) return;
      await autoBackupIfEnabled();
    } catch (_) {
      // 机会性补跑失败保持静默。
    }
  }

  /// 某张照片内容发生变化（例如旋转）后，让下次备份重新上传它。
  static Future<void> forgetUploadedPhoto(String photoId) async {
    _forceUploadIds.add(photoId);
    try {
      final store = MomentsStore.instance;
      await store.ensureLoaded();
      final account = await pickAccount();
      if (account == null) return;
      final dir = remoteDirFor(account);
      final key = _remoteKey(account, dir);
      final state = await _readState(store.rootPath, key);
      if (!state.photoIds.contains(photoId)) return;
      final next = Set<String>.from(state.photoIds)..remove(photoId);
      await _writeState(
        store.rootPath,
        MomentsSyncState(
          remoteKey: key,
          lastTime: state.lastTime,
          photoIds: next,
        ),
      );
      _bumpInfo();
    } catch (_) {
      // 记录失败最多导致下次备份多传一张，不影响使用。
    }
  }

  /// 从云端恢复（云端 → 本地）：补齐本机缺少的主题/记录/照片，
  /// 不删除本机已有内容；同一记录以更新时间较新的为准。
  static Future<MomentsSyncResult> restore() => _serialize(_restoreInternal);

  static Future<MomentsSyncResult> _restoreInternal() async {
    final store = MomentsStore.instance;
    await store.ensureLoaded();
    final account = await pickAccount();
    if (account == null) {
      throw const MomentsSyncException(
        '还没有可用的 WebDAV 服务器。请回到首页「设置」→ WebDAV 服务器 添加账号后再试',
      );
    }
    final remoteDir = remoteDirFor(account);
    final key = _remoteKey(account, remoteDir);
    final client = _clientFor(account);
    try {
      final indexBytes = await client.download('$remoteDir/index.json');
      if (indexBytes == null) {
        throw const MomentsSyncException(
          '云端还没有「时光记」备份。请先在这台设备上点「立即备份到云端」',
        );
      }
      MomentsIndex index;
      try {
        final decoded = jsonDecode(utf8.decode(indexBytes));
        if (decoded is! Map) throw const FormatException('不是有效的索引对象');
        index = parseMomentsIndex(Map<String, dynamic>.from(decoded));
      } catch (_) {
        throw const MomentsSyncException('云端索引文件损坏，无法恢复');
      }

      final report = await store.restoreFromRemote(
        remoteThemes: index.themes,
        remoteEntries: index.entries,
        fetchPhoto: (themeId, photoId) =>
            client.download('$remoteDir/photos/$themeId/$photoId.jpg'),
      );

      final now = DateTime.now().millisecondsSinceEpoch;
      final prev = await _readState(store.rootPath, key);
      final ids = Set<String>.from(prev.photoIds);
      for (final e in store.allEntries) {
        for (final pid in e.photos) {
          if (store.photoExistsId(e.themeId, pid)) ids.add(pid);
        }
      }
      await _writeState(
        store.rootPath,
        MomentsSyncState(remoteKey: key, lastTime: now, photoIds: ids),
      );
      _bumpInfo();

      var totalPhotos = 0;
      for (final t in store.themes) {
        for (final e in store.entriesOf(t.id)) {
          totalPhotos += store.photoCountOf(e);
        }
      }
      return MomentsSyncResult(
        uploaded: 0,
        downloaded: report.photosDownloaded,
        totalPhotos: totalPhotos,
        themesAdded: report.themesAdded,
        entriesAdded: report.entriesAdded,
        lastTime: now,
      );
    } finally {
      client.close();
    }
  }

  /// 把底层异常转成用户能看懂的提示。
  static String describeError(Object e) {
    if (e is MomentsSyncException) return e.message;
    if (e is WebDavException) return e.message;
    if (e is EtagConflictException) return '云端内容已被其他设备修改，请重试';
    if (e is SocketException) {
      return '网络连接失败（${e.osError?.message ?? e.message}），请检查网络与服务器地址';
    }
    if (e is HandshakeException) {
      return 'HTTPS 证书握手失败，请检查服务器地址的协议（http / https）';
    }
    if (e is TimeoutException) {
      return '操作超时，请检查网络后重试（照片较多时上传需要一些时间）';
    }
    if (e is FormatException) return '数据格式异常：${e.message}';
    if (e is FileSystemException) return '读写本地文件失败：${e.message}';
    final s = e.toString();
    return s.startsWith('Exception: ') ? s.substring(11) : s;
  }
}
