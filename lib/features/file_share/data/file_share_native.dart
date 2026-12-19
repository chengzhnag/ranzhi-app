import 'dart:async';

import 'package:flutter/services.dart';

import 'file_share_models.dart';

/// 文件快传原生能力异常（消息可直接展示给用户）。
class FileShareException implements Exception {
  final String message;
  const FileShareException(this.message);

  @override
  String toString() => message;
}

/// 手机当前局域网状态。
class LanStatus {
  final bool wifiEnabled;
  final String ip;

  const LanStatus({required this.wifiEnabled, this.ip = ''});
}

/// 一次已开启的文件服务会话。
class FileShareSession {
  final String url;
  final String ip;
  final int port;
  final List<ShareFileItem> files;

  const FileShareSession({
    required this.url,
    required this.ip,
    required this.port,
    required this.files,
  });
}

/// 文件快传原生封装：系统文件选择器、局域网文件 HTTP 服务、
/// 前台服务（息屏 / 切后台继续）与 Wi-Fi 状态。
/// 统一走 `com.ranzhi.app/fileshare` 通道。
class FileShareNative {
  FileShareNative._();

  static const MethodChannel _channel =
      MethodChannel('com.ranzhi.app/fileshare');

  static final StreamController<void> _stopController =
      StreamController<void>.broadcast();

  /// 通知栏点「停止传递」时原生推送的事件。
  static Stream<void> get stopRequests => _stopController.stream;

  static bool _installed = false;

  /// 注册原生回调（App 启动时调用一次）。
  static void installHandler() {
    if (_installed) return;
    _installed = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'fileServerStopped') {
        _stopController.add(null);
      }
      return null;
    });
  }

  static String _describe(PlatformException e, String fallback) {
    final msg = e.message;
    if (msg != null && msg.trim().isNotEmpty) return msg.trim();
    return fallback;
  }

  /// 读取手机 Wi-Fi 开关状态与当前局域网 IPv4 地址。
  static Future<LanStatus> lanStatus() async {
    try {
      final res =
          await _channel.invokeMethod<Map<dynamic, dynamic>>('getLanStatus');
      if (res == null) return const LanStatus(wifiEnabled: true);
      return LanStatus(
        wifiEnabled: res['wifiEnabled'] != false,
        ip: (res['ip'] ?? '').toString(),
      );
    } on MissingPluginException {
      return const LanStatus(wifiEnabled: true);
    } catch (_) {
      return const LanStatus(wifiEnabled: true);
    }
  }

  /// 打开系统 Wi-Fi 设置页。
  static Future<void> openWifiSettings() async {
    try {
      await _channel.invokeMethod<bool>('openWifiSettings');
    } on PlatformException catch (e) {
      throw FileShareException(
          _describe(e, '无法打开系统 Wi-Fi 设置，请手动到设置里打开'));
    } on MissingPluginException {
      throw const FileShareException('当前设备不支持打开系统 Wi-Fi 设置');
    }
  }

  /// 打开系统文件选择器（任意类型，可多选）。
  static Future<List<ShareFileItem>> pickFiles() async {
    try {
      final list = await _channel.invokeMethod<List<dynamic>>('pickFiles');
      if (list == null) return <ShareFileItem>[];
      final out = <ShareFileItem>[];
      var index = 0;
      for (final item in list) {
        if (item is Map) {
          final f = ShareFileItem.fromNativeJson(
            Map<String, dynamic>.from(item),
            index,
          );
          if (f.uri.isNotEmpty) {
            out.add(f);
            index++;
          }
        }
      }
      return out;
    } on PlatformException catch (e) {
      throw FileShareException(_describe(e, '无法打开系统文件选择器'));
    } on MissingPluginException {
      throw const FileShareException('当前设备不支持系统文件选择');
    }
  }

  /// 启动局域网文件服务，并开启前台服务（息屏 / 切后台继续）。
  static Future<FileShareSession> startServer(List<ShareFileItem> files) async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'startServer',
        {'files': files.map((f) => f.toNativeMap()).toList()},
      );
      if (res == null) throw const FileShareException('开启文件服务失败');
      final url = (res['url'] ?? '').toString();
      if (url.isEmpty) throw const FileShareException('开启文件服务失败');
      final list = res['files'];
      final out = <ShareFileItem>[];
      if (list is List) {
        var index = 0;
        for (final item in list) {
          if (item is Map) {
            final f = ShareFileItem.fromNativeJson(
              Map<String, dynamic>.from(item),
              index,
            );
            if (f.uri.isNotEmpty) {
              out.add(f);
              index++;
            }
          }
        }
      }
      return FileShareSession(
        url: url,
        ip: (res['ip'] ?? '').toString(),
        port: (res['port'] is num) ? (res['port'] as num).toInt() : 0,
        files: out.isEmpty ? files : out,
      );
    } on PlatformException catch (e) {
      throw FileShareException(_describe(e, '开启文件服务失败，请重试'));
    } on MissingPluginException {
      throw const FileShareException('当前设备不支持局域网文件传递');
    }
  }

  /// 停止文件服务与前台服务。
  static Future<void> stopServer() async {
    try {
      await _channel.invokeMethod<bool>('stopServer');
    } catch (_) {
      // 停止失败不影响页面退出。
    }
  }

  /// 查询是否仍有服务在运行（例如从后台返回时恢复状态）。
  static Future<FileShareSession?> currentSession() async {
    try {
      final res =
          await _channel.invokeMethod<Map<dynamic, dynamic>>('getStatus');
      if (res == null || res['running'] != true) return null;
      final url = (res['url'] ?? '').toString();
      if (url.isEmpty) return null;
      final list = res['files'];
      final out = <ShareFileItem>[];
      if (list is List) {
        var index = 0;
        for (final item in list) {
          if (item is Map) {
            final f = ShareFileItem.fromNativeJson(
              Map<String, dynamic>.from(item),
              index,
            );
            if (f.uri.isNotEmpty) {
              out.add(f);
              index++;
            }
          }
        }
      }
      return FileShareSession(
        url: url,
        ip: (res['ip'] ?? '').toString(),
        port: (res['port'] is num) ? (res['port'] as num).toInt() : 0,
        files: out,
      );
    } catch (_) {
      return null;
    }
  }

  /// 请求通知权限（Android 13+ 用于显示「正在传递」常驻通知）。
  static Future<bool> requestNotificationPermission() async {
    try {
      final v =
          await _channel.invokeMethod<bool>('requestNotificationPermission');
      return v ?? false;
    } catch (_) {
      return false;
    }
  }
}
