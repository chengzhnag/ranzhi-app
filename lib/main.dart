import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/storage/secure_store.dart';
import 'core/utils/error_reporter.dart';
import 'features/cast/data/cast_native.dart';
import 'features/file_share/data/file_share_native.dart';
import 'features/loan_ledger/data/loan_auto_backup_watcher.dart';
import 'features/loan_ledger/data/loan_store.dart';
import 'features/loan_ledger/data/loan_sync.dart';
import 'features/score_board/data/score_native.dart';
import 'features/moments/data/moments_store.dart';
import 'features/moments/data/moments_sync.dart';
import 'features/moments/data/moments_auto_backup_watcher.dart';
import 'features/moments/ui/moments_notification_router.dart';
import 'features/settings/ui/app_update_prompt.dart';
import 'features/travel_guides/data/guide_auto_backup_watcher.dart';
import 'features/travel_guides/data/guide_store.dart';
import 'features/travel_guides/data/guide_sync.dart';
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

    // 沉浸式状态栏：内容延伸到状态栏下方，状态栏透明。
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.dark,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarContrastEnforced: false,
    ));

    // 启动前先读回上次选择的主题，避免首帧闪一下默认配色。
    try {
      final themeId = await SecureStore.readThemeId();
      AppTheme.applyPalette(themeId);
    } catch (_) {
      // 读取失败用默认「松烟 · 墨绿」，不影响启动。
    }

    // 时光记：本地数据变化后触发「Wi-Fi 下自动备份」检查（未开启时直接跳过）。
    MomentsStore.instance.onLocalMutation =
        MomentsSyncService.autoBackupIfEnabled;

    // 行迹攻略：同样在本地改动后按需触发 Wi-Fi 自动备份。
    TravelGuideStore.instance.onLocalMutation =
        GuideSyncService.autoBackupIfEnabled;

    // 借还账本：本地数据变化后触发「Wi-Fi 下自动备份」检查（未开启时直接跳过）。
    await LoanStore.ensureInitialized();
    LoanStore.instance.onLocalMutation = LoanSyncService.autoBackupIfEnabled;

    // 时光记：点拍照提醒通知时，启动后跳到对应主题页（冷启动取暂存 id，热启动听事件）。
    MomentsNotificationRouter.start();

    // 时光记：回到前台 / 连上 Wi-Fi 时，补跑之前暂挂的自动备份。
    MomentsAutoBackupWatcher.start();

    // 行迹攻略：同样补跑暂挂的自动备份。
    GuideAutoBackupWatcher.start();

    // 借还账本：同样补跑暂挂的自动备份。
    LoanAutoBackupWatcher.start();

    // 投屏排播：注册原生回调（通知栏「停止投屏」按钮）。
    CastNative.installHandler();

    // 文件快传：注册原生回调（通知栏「停止传递」按钮）。
    FileShareNative.installHandler();

    // 多人计分：注册原生回调（房间状态变化 / 通知栏「结束计分」按钮）。
    ScoreNative.installHandler();

    runApp(const RanzhiApp());
    // 首帧完成后，未捕获异常不再整屏接管界面（只记录日志 + 轻提示）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ErrorReporter.markStarted();
      // 启动后自动检查一次更新：有新版就弹窗，点「立即更新」进更新页下载安装。
      AppUpdatePrompt.checkOnLaunch();
    });
  }, (error, stack) {
    ErrorReporter.report(error, stack);
  });
}
