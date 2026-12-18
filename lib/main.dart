import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/storage/secure_store.dart';
import 'core/utils/error_reporter.dart';
import 'shared/theme.dart';

/// App 入口。
void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // ===== 诊断脚手架：捕获所有 Dart 层异常，避免直接白屏/闪退且无从排查 =====
  FlutterError.onError = (FlutterErrorDetails details) {
    ErrorReporter.report(details.exceptionAsString(), details.stack);
  };
  // 捕获 async / zone 里的异常（如 SecureStore 初始化失败）。
  runZonedGuarded(() async {
    // 锁定竖屏（密码库工具类不需要横屏）。
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);

    // 启动前先读回上次选择的主题，避免首帧闪一下默认配色。
    try {
      final themeId = await SecureStore.readThemeId();
      AppTheme.applyPalette(themeId);
    } catch (_) {
      // 读取失败用默认「松烟 · 墨绿」，不影响启动。
    }

    runApp(const RanzhiApp());
  }, (error, stack) {
    ErrorReporter.report(error, stack);
  });
}
