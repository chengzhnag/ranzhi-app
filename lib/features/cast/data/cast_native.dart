import 'dart:async';

import 'package:flutter/services.dart';

import 'cast_models.dart';

/// 投屏排播原生能力异常（消息可直接展示给用户）。
class CastNativeException implements Exception {
  final String message;
  const CastNativeException(this.message);

  @override
  String toString() => message;
}

/// 原生能力封装：DLNA 设备发现、UPnP 控制、本地媒体服务、调用系统选择器、
/// 前台服务（息屏播放）与屏幕调暗。
/// 统一走 `com.ranzhi.app/cast` 通道。
class CastNative {
  CastNative._();

  static const MethodChannel _channel = MethodChannel('com.ranzhi.app/cast');

  static final StreamController<void> _stopController =
      StreamController<void>.broadcast();

  /// 通知栏点「停止投屏」时原生推送的事件。
  static Stream<void> get stopRequests => _stopController.stream;

  static bool _installed = false;

  /// 注册原生回调（App 启动时调用一次）。
  static void installHandler() {
    if (_installed) return;
    _installed = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'castStopRequested') {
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

  /// 检查手机本身的 Wi-Fi 开关是否打开；无法判断时返回 true，避免误拦截搜索。
  static Future<bool> isWifiEnabled() async {
    try {
      final v = await _channel.invokeMethod<bool>('isWifiEnabled');
      return v ?? true;
    } on MissingPluginException {
      return true;
    } catch (_) {
      return true;
    }
  }

  /// 打开系统 Wi-Fi 设置页（Android 10+ 不允许 App 直接开关 Wi-Fi）。
  static Future<void> openWifiSettings() async {
    try {
      await _channel.invokeMethod<bool>('openWifiSettings');
    } on PlatformException catch (e) {
      throw CastNativeException(
          _describe(e, '无法打开系统 Wi-Fi 设置，请手动到设置里打开'));
    } on MissingPluginException {
      throw const CastNativeException('当前设备不支持打开系统 Wi-Fi 设置');
    }
  }

  /// 搜索同一 Wi-Fi 下的 DLNA 电视（耗时约 3–4 秒）。
  static Future<List<CastDevice>> discoverDevices() async {
    try {
      final list =
          await _channel.invokeMethod<List<dynamic>>('discoverDevices');
      if (list == null) return <CastDevice>[];
      final out = <CastDevice>[];
      for (final item in list) {
        if (item is Map) {
          final d = CastDevice.fromJson(Map<String, dynamic>.from(item));
          // 只保留 controlUrl 是 http(s) 的设备：过滤 urn: 等无效地址，
          // 避免投屏时原生层抛 "no protocol"。
          if (isCastableControlUrl(d.controlUrl)) out.add(d);
        }
      }
      return out;
    } on PlatformException catch (e) {
      throw CastNativeException(_describe(e, '搜索电视失败，请检查 Wi-Fi 连接'));
    } on MissingPluginException {
      return <CastDevice>[];
    }
  }

  /// 打开系统视频选择器（可多选），返回选中的视频信息。
  static Future<List<CastVideoItem>> pickVideos() async {
    try {
      final list = await _channel.invokeMethod<List<dynamic>>('pickVideos');
      if (list == null) return <CastVideoItem>[];
      final out = <CastVideoItem>[];
      for (final item in list) {
        if (item is Map) {
          final m = Map<String, dynamic>.from(item);
          final uri = (m['uri'] ?? '').toString();
          if (uri.isEmpty) continue;
          out.add(
            CastVideoItem(
              id: newCastId('v'),
              uri: uri,
              name: (m['name'] ?? '未命名视频').toString(),
              sizeBytes: (m['size'] is num) ? (m['size'] as num).toInt() : 0,
              durationMs: (m['durationMs'] is num)
                  ? (m['durationMs'] as num).toInt()
                  : 0,
            ),
          );
        }
      }
      return out;
    } on PlatformException catch (e) {
      throw CastNativeException(_describe(e, '无法打开系统视频选择器'));
    } on MissingPluginException {
      throw const CastNativeException('当前设备不支持系统视频选择');
    }
  }

  /// 把本地媒体注册到内置 HTTP 服务，返回电视可直接访问的局域网地址。
  static Future<String> publishMedia(String source) async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'publishMedia',
        {'source': source},
      );
      final url = (res?['url'] ?? '').toString();
      if (url.isEmpty) throw const CastNativeException('无法生成投屏地址');
      return url;
    } on PlatformException catch (e) {
      throw CastNativeException(_describe(e, '无法启动本地媒体服务'));
    } on MissingPluginException {
      throw const CastNativeException('当前设备不支持投屏（原生模块未加载）');
    }
  }

  static Future<void> stopMediaServer() async {
    try {
      await _channel.invokeMethod<bool>('stopMediaServer');
    } catch (_) {
      // 停止失败不影响页面退出。
    }
  }

  static Future<void> upnpSetUri({
    required String controlUrl,
    required String url,
    required String title,
    required String mimeType,
  }) async {
    try {
      await _channel.invokeMethod<bool>('upnpSetUri', {
        'controlUrl': controlUrl,
        'url': url,
        'title': title,
        'mimeType': mimeType,
      });
    } on PlatformException catch (e) {
      throw CastNativeException(_describe(e, '电视没有接受这个视频，请重试'));
    } on MissingPluginException {
      throw const CastNativeException('当前设备不支持投屏（原生模块未加载）');
    }
  }

  static Future<void> upnpPlay(String controlUrl) async {
    try {
      await _channel.invokeMethod<bool>('upnpPlay', {'controlUrl': controlUrl});
    } on PlatformException catch (e) {
      throw CastNativeException(_describe(e, '电视播放失败'));
    } on MissingPluginException {
      throw const CastNativeException('当前设备不支持投屏（原生模块未加载）');
    }
  }

  static Future<void> upnpPause(String controlUrl) async {
    try {
      await _channel
          .invokeMethod<bool>('upnpPause', {'controlUrl': controlUrl});
    } on PlatformException catch (e) {
      throw CastNativeException(_describe(e, '电视暂停失败'));
    }
  }

  static Future<void> upnpStop(String controlUrl) async {
    try {
      await _channel.invokeMethod<bool>('upnpStop', {'controlUrl': controlUrl});
    } catch (_) {
      // 停止命令失败不阻塞退出。
    }
  }

  /// 让电视跳到指定进度（毫秒）。失败抛异常，由调用方决定是否退化处理。
  static Future<void> upnpSeek(String controlUrl, int positionMs) async {
    try {
      await _channel.invokeMethod<bool>('upnpSeek', {
        'controlUrl': controlUrl,
        'positionMs': positionMs,
      });
    } on PlatformException catch (e) {
      throw CastNativeException(_describe(e, '这台电视不支持跳转进度'));
    }
  }

  /// 查询电视当前播放位置与状态。
  static Future<CastPlaybackPosition> upnpPosition(String controlUrl) async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'upnpPosition',
        {'controlUrl': controlUrl},
      );
      if (res == null) return const CastPlaybackPosition();
      return CastPlaybackPosition(
        positionMs: _asInt(res['positionMs']),
        durationMs: _asInt(res['durationMs']),
        state: (res['state'] ?? '').toString(),
      );
    } on PlatformException catch (e) {
      throw CastNativeException(_describe(e, '读取电视播放状态失败'));
    } on MissingPluginException {
      throw const CastNativeException('当前设备不支持投屏');
    }
  }

  /// 读取电视音量（0-100）与静音状态。电视不支持时抛异常，由 UI 降级。
  static Future<CastVolumeState> upnpGetVolume(String controlUrl) async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'upnpGetVolume',
        {'controlUrl': controlUrl},
      );
      if (res == null) return const CastVolumeState();
      return CastVolumeState(
        volume: _asInt(res['volume']).clamp(0, 100),
        muted: res['muted'] == true,
      );
    } on PlatformException catch (e) {
      throw CastNativeException(_describe(e, '这台电视不支持音量调节'));
    } on MissingPluginException {
      throw const CastNativeException('当前设备不支持投屏');
    }
  }

  /// 设置电视音量（0-100）。
  static Future<void> upnpSetVolume(String controlUrl, int volume) async {
    try {
      await _channel.invokeMethod<bool>('upnpSetVolume', {
        'controlUrl': controlUrl,
        'volume': volume.clamp(0, 100),
      });
    } on PlatformException catch (e) {
      throw CastNativeException(_describe(e, '调节电视音量失败'));
    } on MissingPluginException {
      throw const CastNativeException('当前设备不支持投屏');
    }
  }

  /// 设置电视静音。
  static Future<void> upnpSetMute(String controlUrl, bool mute) async {
    try {
      await _channel.invokeMethod<bool>('upnpSetMute', {
        'controlUrl': controlUrl,
        'mute': mute,
      });
    } on PlatformException catch (e) {
      throw CastNativeException(_describe(e, '设置电视静音失败'));
    } on MissingPluginException {
      throw const CastNativeException('当前设备不支持投屏');
    }
  }

  static int _asInt(dynamic v) {
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v) ?? 0;
    return 0;
  }

  /// 读取本地视频的时长（毫秒）；失败返回 0。
  static Future<int> probeVideoMs(String source) async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'probeVideo',
        {'source': source},
      );
      return _asInt(res?['durationMs']);
    } catch (_) {
      return 0;
    }
  }

  /// 启动前台服务（常驻通知 + CPU/Wi-Fi 唤醒锁），保证息屏后继续投屏。
  static Future<void> startCastService(String deviceName) async {
    try {
      await _channel.invokeMethod<bool>('startCastService', {
        'deviceName': deviceName,
      });
    } on PlatformException catch (e) {
      throw CastNativeException(_describe(e, '无法开启息屏播放'));
    } on MissingPluginException {
      // 测试环境无原生模块，忽略。
    }
  }

  static Future<void> stopCastService() async {
    try {
      await _channel.invokeMethod<bool>('stopCastService');
    } catch (_) {
      // 忽略。
    }
  }

  /// 息屏播放遮罩：把窗口亮度调到最低 / 恢复系统亮度。
  static Future<void> setDimScreen(bool enabled) async {
    try {
      await _channel.invokeMethod<bool>('setDimScreen', {'enabled': enabled});
    } catch (_) {
      // 忽略。
    }
  }

  /// 请求通知权限（Android 13+ 用于显示「正在投屏」常驻通知）。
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
