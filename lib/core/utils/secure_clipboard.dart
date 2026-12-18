import 'dart:async';

import 'package:flutter/services.dart';

/// 安全剪贴板：复制密码后定时清空，防止密码长期留在剪贴板被别的 App 读走。
///
/// Android 端优先走原生通道（原生定时器 + 比较当前剪贴板内容后清空）：
/// Android 10+ 应用在后台读取剪贴板会被系统拦截，纯 Dart 侧比对会失败；
/// 原生侧用系统 ClipboardManager 清空不受此限制。
class SecureClipboard {
  static const MethodChannel _channel = MethodChannel('com.ranzhi.app/clipboard');
  static Timer? _timer;

  /// 复制文本，并在 [seconds] 秒后自动清空剪贴板。
  /// 清空时只清除"我们刚复制的内容"，避免误删用户自己复制的东西。
  static Future<void> copyWithAutoClear(
    String text, {
    int seconds = 30,
  }) async {
    // 优先使用原生实现（Android）。
    try {
      await _channel.invokeMethod('copyWithAutoClear', <String, dynamic>{
        'text': text,
        'seconds': seconds,
      });
      _timer?.cancel();
      _timer = null;
      return;
    } on MissingPluginException {
      // 非 Android 或未实现：走下面的 Dart 兜底。
    } catch (_) {
      // 原生调用失败时同样退回 Dart 方案，保证至少能复制。
    }

    await Clipboard.setData(ClipboardData(text: text));
    _timer?.cancel();
    _timer = Timer(Duration(seconds: seconds), () async {
      try {
        final current = await Clipboard.getData(Clipboard.kTextPlain);
        // 只有剪贴板内容仍是我们复制的那份（或系统后台读取受限返回空）才清空。
        if (current?.text == text || current == null) {
          await Clipboard.setData(const ClipboardData(text: ''));
        }
      } catch (_) {
        // 后台读取剪贴板被系统拒绝时直接尝试清空。
        try {
          await Clipboard.setData(const ClipboardData(text: ''));
        } catch (_) {}
      }
    });
  }

  /// App 退出时取消定时器。
  static void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
