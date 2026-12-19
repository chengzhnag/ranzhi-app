import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/utils/app_lock_watcher.dart';
import 'core/utils/error_reporter.dart';
import 'features/home_shell/ui/home_shell_page.dart';
import 'features/toolbox_home/ui/toolbox_home_page.dart';
import 'shared/theme.dart';
import 'shared/widgets/rz_ui.dart';

/// 根 Widget：打开 App 直接进入工具箱首页（不解锁）。
/// 解锁发生在"点进密码库"时，由 ToolboxHomePage 跳转 UnlockPage。
class RanzhiApp extends StatelessWidget {
  const RanzhiApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    // 主题切换时整体重建（以主题 id 作为 key），确保各处静态取色的
    // 自定义组件都立刻按新配色重绘；首页/设置 Tab 通过静态状态保持。
    return ValueListenableBuilder<RzPalette>(
      valueListenable: AppTheme.paletteNotifier,
      builder: (context, palette, _) {
        return MaterialApp(
          key: ValueKey('rz-theme-${palette.id}'),
          title: '然之',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          // 中文环境：日期选择器等系统组件显示中文。
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          navigatorKey: appNavigatorKey,
          scaffoldMessengerKey: appScaffoldMessengerKey,
          // 记录导航栈：自动锁定时据此判断用户是否停留在密码库页面。
          navigatorObservers: [appRouteObserver],
          // 外层监听前后台切换，离开超时自动锁定密码库。
          // 同时用 AnnotatedRegion 保证所有页面（含切换主题后）状态栏都是透明沉浸式。
          builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: const SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: Brightness.dark,
              statusBarBrightness: Brightness.light,
              systemNavigationBarColor: Colors.transparent,
              systemNavigationBarDividerColor: Colors.transparent,
              systemNavigationBarIconBrightness: Brightness.dark,
              systemStatusBarContrastEnforced: false,
              systemNavigationBarContrastEnforced: false,
            ),
            child: AppLockWatcher(child: child!),
          ),
          home: const AppGate(),
        );
      },
    );
  }
}

/// 启动门禁：直接进工具箱首页；若捕获到异常则显示错误页。
class AppGate extends StatelessWidget {
  const AppGate({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    // 一旦捕获到异常，显示可滚动的错误页（可截图/复制反馈）。
    return ValueListenableBuilder<String?>(
      valueListenable: ErrorReporter.lastError,
      builder: (context, error, _) {
        if (error != null) return _ErrorScreen(message: error);
        return const HomeShellPage();
      },
    );
  }
}

/// 诊断用错误页：把崩溃信息直接显示在屏幕上，方便截图反馈。
class _ErrorScreen extends StatelessWidget {
  final String message;
  const _ErrorScreen({Key? key, required this.message}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '诊断',
      title: '启动遇到问题',
      showBack: false,
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'App 启动时遇到问题。请截图本页发给开发者：',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.hairline),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    message,
                    style: TextStyle(
                      fontFamily: AppTheme.mono,
                      fontSize: 11.5,
                      height: 1.45,
                      color: AppTheme.inkSoft,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.close_rounded, size: 17),
                    label: const Text('忽略并继续'),
                    onPressed: ErrorReporter.clear,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.copy_rounded, size: 17),
                    label: const Text('复制错误信息'),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: message));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已复制，可粘贴发给开发者')),
                      );
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 统一的页面跳转方法供全局使用（此处保留，便于以后加深链）。
void navigateToHome(BuildContext context) {
  Navigator.of(context).pushReplacement(
    MaterialPageRoute(builder: (_) => const ToolboxHomePage()),
  );
}
