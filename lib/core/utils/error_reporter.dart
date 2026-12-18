import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'app_lock_watcher.dart';

/// 错误收集器：把未捕获异常写到日志文件，方便排查。
///
/// 规则：
///  - 启动完成之前的异常才整屏显示错误页，避免后续任意异常把 App 卡死在错误页；
///  - 启动完成后的异常只落盘 + 一条 SnackBar 提示，不打断当前页面；
///  - 各页面的保存/删除等操作也会自行 try/catch 提示，不依赖这里兜底。
class ErrorReporter {
  static final ValueNotifier<String?> lastError = ValueNotifier<String?>(null);

  /// 是否已完成首帧。完成后不再让错误页接管整个界面。
  static bool _started = false;

  static void markStarted() {
    _started = true;
  }

  /// 用户点「忽略并继续」时清除错误页。
  static void clear() {
    lastError.value = null;
  }

  /// 记录一条错误：更新屏幕显示 + 落盘到应用文档目录的 crash_log.txt。
  static void report(Object error, StackTrace? stack) {
    final buffer = StringBuffer()
      ..writeln('崩溃时间: ${DateTime.now()}')
      ..writeln('错误信息: $error')
      ..writeln()
      ..writeln('调用堆栈:')
      ..writeln(stack ?? '(无堆栈)');
    final text = buffer.toString();
    _writeFile(text);

    if (!_started) {
      lastError.value = text;
      return;
    }

    // 启动完成后：不再占满整屏，给一个简短提示即可。
    try {
      final messenger = appScaffoldMessengerKey.currentState;
      if (messenger != null) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('操作出错，已记录日志：${_summary(error)}'),
              duration: const Duration(seconds: 3),
            ),
          );
      }
    } catch (_) {
      // 提示失败不影响日志落盘。
    }
  }

  static String _summary(Object error) {
    final line = error.toString().split('\n').first.trim();
    return line.length > 80 ? '${line.substring(0, 80)}…' : line;
  }

  static Future<void> _writeFile(String text) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/crash_log.txt');
      await file.writeAsString(
        '\n===== 错误记录 =====\n$text',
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
