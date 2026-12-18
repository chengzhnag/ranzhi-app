import 'dart:async';

import 'package:flutter/services.dart';

/// 安全剪贴板：复制密码后定时清空，防止密码长期留在剪贴板被别的 App 读走。
class SecureClipboard {
  static Timer? _timer;

  /// 复制文本，并在 [seconds] 秒后自动清空剪贴板。
  /// 清空时只清除"我们刚复制的内容"，避免误删用户自己复制的东西。
  static Future<void> copyWithAutoClear(
    String text, {
    int seconds = 30,
  }) async {
    await Clipboard.setData(ClipboardData(text: text));

    // 取消上一次的定时器，避免多个复制叠加。
    _timer?.cancel();
    _timer = Timer(Duration(seconds: seconds), () async {
      final current = await Clipboard.getData(Clipboard.kTextPlain);
      // 只有剪贴板内容仍是我们复制的那份，才清空（不误删用户新复制的内容）。
      if (current?.text == text) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    });
  }

  /// App 退出时取消定时器。
  static void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
