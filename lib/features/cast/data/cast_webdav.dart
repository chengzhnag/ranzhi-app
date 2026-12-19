import '../../../core/storage/secure_store.dart';
import '../../sync/data/webdav_account.dart';
import '../../sync/data/webdav_client.dart';
import 'cast_models.dart';

/// 「投屏排播」的 WebDAV 广告素材同步：
///  - 复用外层「设置 → WebDAV 服务器」里的账号；
///  - 只读列出广告目录里的视频文件并下载到 App 私有素材库，不回写/删除云端文件。
class CastWebDav {
  CastWebDav._();

  static const List<String> videoExtensions = <String>[
    'mp4',
    'm4v',
    'mov',
    'mkv',
    'webm',
    'avi',
    '3gp',
    'ts',
  ];

  static bool isVideoFile(String name) {
    final lower = name.trim().toLowerCase();
    final dot = lower.lastIndexOf('.');
    if (dot < 0 || dot == lower.length - 1) return false;
    return videoExtensions.contains(lower.substring(dot + 1));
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

  static WebDavClient _clientFor(WebDavAccount account) {
    return WebDavClient(
      baseUrl: account.serverUrl,
      username: account.username,
      password: account.password,
    );
  }

  /// 列出广告目录下的视频文件（按文件名排序）。
  static Future<List<WebDavEntry>> listAdVideos(
    WebDavAccount account,
    String directory,
  ) async {
    final client = _clientFor(account);
    try {
      final remoteDir = joinRemotePath([account.basePath, directory]);
      final entries = await client.listDirectory(remoteDir);
      final files = entries
          .where((e) => !e.isDir && isVideoFile(e.name))
          .toList(growable: false);
      final sorted = files.toList()
        ..sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
      return sorted;
    } finally {
      client.close();
    }
  }

  /// 下载一个视频到本地文件（.part 写完再改名），可回调进度。
  static Future<void> downloadVideo({
    required WebDavAccount account,
    required WebDavEntry entry,
    required String localPath,
    void Function(int received, int total)? onProgress,
  }) async {
    final client = _clientFor(account);
    try {
      await client.downloadToFile(entry.path, localPath,
          onProgress: onProgress);
    } finally {
      client.close();
    }
  }

  /// 云端条目相对本地素材库是否需要下载 / 更新（本地没有、大小变了、修改时间更新）。
  static bool needsDownload(WebDavEntry entry, CastLibraryItem? local) {
    if (local == null) return true;
    if (local.sizeBytes > 0 &&
        entry.size > 0 &&
        local.sizeBytes != entry.size) {
      return true;
    }
    if (local.remoteModifiedMs > 0 &&
        entry.modifiedMs > 0 &&
        entry.modifiedMs > local.remoteModifiedMs + 1000) {
      return true;
    }
    return false;
  }
}
