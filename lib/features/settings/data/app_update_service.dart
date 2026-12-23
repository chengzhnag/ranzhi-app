import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// App 更新相关错误（消息可直接展示给用户）。
class AppUpdateException implements Exception {
  final String message;
  final String? code;
  const AppUpdateException(this.message, {this.code});

  @override
  String toString() => message;
}

/// 当前安装的 App 版本（来自 Android 包信息）。
class AppVersion {
  final String versionName;
  final int versionCode;

  const AppVersion({required this.versionName, required this.versionCode});
}

/// GitHub 上最新一次 Release 的信息。
class AppRelease {
  final String version;
  final String tagName;
  final String releaseUrl;
  final String publishedAt;
  final String? apkUrl;
  final int apkSize;
  final List<String> notes;

  const AppRelease({
    required this.version,
    required this.tagName,
    required this.releaseUrl,
    required this.publishedAt,
    required this.apkUrl,
    required this.apkSize,
    required this.notes,
  });
}

/// App 检查更新：读取当前版本、请求 GitHub 最新 Release、调用原生下载并安装。
class AppUpdateService {
  AppUpdateService._();

  /// 公开仓库地址（App 内检查更新直接读取 GitHub Releases，无需账号）。
  static const String repo = 'chengzhnag/ranzhi-app';
  static const MethodChannel _channel = MethodChannel('com.ranzhi.app/update');

  static final StreamController<double> _progressController =
      StreamController<double>.broadcast();
  static Stream<double> get downloadProgress => _progressController.stream;
  static bool _handlerInstalled = false;

  /// 注册原生回调（下载进度），App 启动时调用一次即可。
  static void installHandler() {
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'updateDownloadProgress') {
        final v = call.arguments;
        if (v is num) {
          _progressController.add(v.toDouble().clamp(0.0, 1.0));
        }
      }
      return null;
    });
  }

  /// 读取当前安装包的版本号。
  static Future<AppVersion> currentVersion() async {
    try {
      final map = await _channel.invokeMethod<dynamic>('getVersion');
      if (map is Map) {
        return AppVersion(
          versionName: (map['versionName'] ?? '').toString(),
          versionCode: (map['versionCode'] is num)
              ? (map['versionCode'] as num).toInt()
              : 0,
        );
      }
      return const AppVersion(versionName: '', versionCode: 0);
    } catch (_) {
      return const AppVersion(versionName: '', versionCode: 0);
    }
  }

  /// 请求 GitHub 上最新 Release（公开接口，无需登录）。
  static Future<AppRelease> fetchLatest() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final uri = Uri.parse('https://api.github.com/repos/$repo/releases/latest');
      final req = await client.getUrl(uri);
      req.headers.set('User-Agent', 'RanzhiApp-Android');
      req.headers.set('Accept', 'application/vnd.github+json');
      final res = await req.close().timeout(const Duration(seconds: 20));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        if (res.statusCode == 404) {
          throw const AppUpdateException('还没有找到可用的发布版本');
        }
        if (res.statusCode == 403) {
          throw const AppUpdateException('检查太频繁了，请稍后再试');
        }
        throw AppUpdateException('检查更新失败（服务器返回 ${res.statusCode}）');
      }
      final data = jsonDecode(body);
      if (data is! Map) {
        throw const AppUpdateException('服务器返回的数据格式不正确');
      }
      final tag = (data['tag_name'] ?? '').toString();
      final version = tag.startsWith('v') || tag.startsWith('V')
          ? tag.substring(1)
          : tag;
      final htmlUrl = (data['html_url'] ?? '').toString();

      // 只选 ARM64 安装包（与 CI 产出一致）。
      String? apkUrl;
      int apkSize = 0;
      bool pickedArm64 = false;
      final assets = (data['assets'] is List) ? data['assets'] as List : const [];
      for (final a in assets) {
        if (a is! Map) continue;
        final name = (a['name'] ?? '').toString().toLowerCase();
        if (!name.endsWith('.apk')) continue;
        final url = (a['browser_download_url'] ?? '').toString();
        if (url.isEmpty) continue;
        final size = (a['size'] is num) ? (a['size'] as num).toInt() : 0;
        final isArm64 = name.contains('arm64');
        if (apkUrl == null || (isArm64 && !pickedArm64)) {
          apkUrl = url;
          apkSize = size;
          pickedArm64 = isArm64;
          if (isArm64) break;
        }
      }

      return AppRelease(
        version: version.isEmpty ? tag : version,
        tagName: tag,
        releaseUrl: htmlUrl,
        publishedAt: (data['published_at'] ?? '').toString(),
        apkUrl: apkUrl,
        apkSize: apkSize,
        notes: parseNotes((data['body'] ?? '').toString()),
      );
    } on AppUpdateException {
      rethrow;
    } on SocketException {
      throw const AppUpdateException('网络连接失败，请检查网络后重试');
    } on HandshakeException {
      throw const AppUpdateException('HTTPS 连接失败，请检查网络环境后重试');
    } on TimeoutException {
      throw const AppUpdateException('连接超时，请稍后重试');
    } on FormatException {
      throw const AppUpdateException('服务器返回的数据无法解析');
    } catch (e) {
      throw AppUpdateException('检查更新失败：$e');
    } finally {
      client.close(force: true);
    }
  }

  /// 解析 Release 说明里的「## 更新内容」小节，取出每条以 - / * 开头的更新点。
  static List<String> parseNotes(String markdown) {
    final lines = markdown.replaceAll('\r\n', '\n').split('\n');
    final notes = <String>[];
    bool inNotes = false;
    bool foundSection = false;
    for (final raw in lines) {
      final line = raw.trim();
      if (line.startsWith('#')) {
        final title = line.replaceFirst(RegExp(r'^#+\s*'), '').trim();
        if (title.contains('更新内容') || title.contains('更新日志')) {
          inNotes = true;
          foundSection = true;
        } else if (inNotes) {
          inNotes = false;
        }
        continue;
      }
      if (!inNotes) continue;
      final m = RegExp(r'^[-*•]\s+(.*)$').firstMatch(line);
      if (m != null) {
        final text = m.group(1)!.trim();
        if (text.isNotEmpty) notes.add(text);
      }
    }
    if (!foundSection) {
      // 兼容没写小节标题的旧 Release：只取像更新点的条目。
      for (final raw in lines) {
        final line = raw.trim();
        final m = RegExp(r'^[-*•]\s+(.*)$').firstMatch(line);
        if (m == null) continue;
        final text = m.group(1)!.trim();
        if (text.isEmpty) continue;
        if (text.contains('下载 APK') ||
            text.contains('安装未知来源') ||
            text.contains('设置主密码')) {
          continue;
        }
        notes.add(text);
      }
    }
    return notes;
  }

  /// 比较版本号：latest 比 current 新返回 true。
  static bool isNewer(String latest, String current) {
    List<int> parts(String s) {
      final cleaned = s.trim().replaceFirst(RegExp(r'^[vV]'), '');
      final nums = cleaned.split(RegExp(r'[^0-9]+'))
          .where((e) => e.isNotEmpty)
          .map((e) => int.tryParse(e) ?? 0)
          .toList();
      return nums;
    }

    final a = parts(latest);
    final b = parts(current);
    if (a.isEmpty) return false;
    final len = a.length > b.length ? a.length : b.length;
    for (int i = 0; i < len; i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }

  /// 下载更新包到 App 缓存目录，返回本地 APK 路径；进度通过 [downloadProgress] 推送。
  static Future<String> downloadApk({
    required String url,
    required String fileName,
  }) async {
    try {
      final path = await _channel.invokeMethod<String>('downloadApk', {
        'url': url,
        'fileName': fileName,
      });
      if (path == null || path.isEmpty) {
        throw const AppUpdateException('下载失败，请重试');
      }
      return path;
    } on PlatformException catch (e) {
      throw AppUpdateException(
        (e.message == null || e.message!.trim().isEmpty)
            ? '下载更新失败，请重试'
            : e.message!.trim(),
        code: e.code,
      );
    } on MissingPluginException {
      throw const AppUpdateException('当前设备不支持 App 内下载更新');
    }
  }

  /// 取消正在进行的更新包下载（打断原生连接并清理临时文件）。
  /// 取消会令 [downloadApk] 抛出 code = CANCELLED 的 [AppUpdateException]。
  static Future<void> cancelDownload() async {
    try {
      await _channel.invokeMethod<bool>('cancelUpdateDownload');
    } catch (_) {
      // 取消失败不影响页面状态恢复。
    }
  }

  /// 调起系统安装器安装已下载的 APK。
  /// 若缺「安装未知应用」权限会抛出 code = NEED_INSTALL_PERMISSION。
  static Future<void> installApk(String path) async {
    try {
      await _channel.invokeMethod<bool>('installApk', {'path': path});
    } on PlatformException catch (e) {
      throw AppUpdateException(
        (e.message == null || e.message!.trim().isEmpty)
            ? '无法打开系统安装器'
            : e.message!.trim(),
        code: e.code,
      );
    } on MissingPluginException {
      throw const AppUpdateException('当前设备不支持 App 内安装更新');
    }
  }

  /// 打开系统「安装未知应用」权限设置页。
  static Future<void> openInstallPermissionSettings() async {
    try {
      await _channel.invokeMethod<bool>('openInstallPermissionSettings');
    } catch (_) {
      // 打不开设置页时由界面提示用户手动去设置。
    }
  }

  /// 便于展示的版本号文本。
  static String formatVersion(String version) {
    final v = version.trim();
    if (v.isEmpty) return '未知';
    return v.startsWith('v') || v.startsWith('V') ? v : 'v$v';
  }
}
