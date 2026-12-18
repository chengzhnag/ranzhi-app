import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 防截屏/防录屏：在密码相关页面开启，防止密码被系统截屏或录屏泄露。
/// 原理：Android 设置 FLAG_SECURE，iOS 用频道通知原生层处理。
class ScreenGuard {
  static const MethodChannel _channel = MethodChannel('com.ranzhi.app/screen_guard');

  /// 当前页面是否受保护（锁定时自动关闭，避免影响其他页面）。
  static bool _protected = false;

  /// 开启防截屏。
  static Future<void> enable() async {
    if (_protected) return;
    _protected = true;
    try {
      await _channel.invokeMethod('enableSecureFlag');
    } on MissingPluginException catch (_) {
      // 原生端未实现时静默降级（V1 先用 Dart 层保护，原生实现见打包指南）。
      debugPrint('ScreenGuard: 原生端未实现，跳过防截屏');
    }
  }

  /// 关闭防截屏。
  static Future<void> disable() async {
    if (!_protected) return;
    _protected = false;
    try {
      await _channel.invokeMethod('disableSecureFlag');
    } on MissingPluginException catch (_) {
      debugPrint('ScreenGuard: 原生端未实现，跳过');
    }
  }
}
