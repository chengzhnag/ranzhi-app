import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 全局错误收集器：把未捕获异常显示在屏幕上，并写到文件，方便真机诊断。
/// 这是一段"诊断脚手架"，定位到问题后可移除。
class ErrorReporter {
  static final ValueNotifier<String?> lastError = ValueNotifier<String?>(null);

  /// 记录一条错误：更新屏幕显示 + 落盘到应用文档目录的 crash_log.txt。
  static void report(Object error, StackTrace? stack) {
    final buffer = StringBuffer()
      ..writeln('崩溃时间: ${DateTime.now()}')
      ..writeln('错误信息: $error')
      ..writeln()
      ..writeln('调用堆栈:')
      ..writeln(stack ?? '(无堆栈)');
    final text = buffer.toString();
    lastError.value = text;
    _writeFile(text);
  }

  static Future<void> _writeFile(String text) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/crash_log.txt');
      await file.writeAsString(
        '\n===== 崩溃记录 =====\n$text',
        mode: FileMode.append,
      );
    } catch (_) {
      // 写文件失败不影响屏幕显示。
    }
  }

  /// 读取已落盘的崩溃日志（供页面展示，便于用户复制）。
  static Future<String> readLogFile() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/crash_log.txt');
      if (await file.exists()) return await file.readAsString();
    } catch (_) {}
    return '(暂无日志文件)';
  }
}
