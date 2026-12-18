import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
    return MaterialApp(
      title: '然之',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      navigatorKey: appNavigatorKey,
      scaffoldMessengerKey: appScaffoldMessengerKey,
      // 外层监听前后台切换，离开超时自动锁定密码库。
      builder: (context, child) => AppLockWatcher(child: child!),
      home: const AppGate(),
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
      eyebrow: '诊断 · DIAGNOSTICS',
      title: '启动遇到问题',
      showBack: false,
      body: Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'App 启动时遇到问题。请截图本页发给开发者：',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.paperDeep,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: AppTheme.hairline),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    message,
                    style: const TextStyle(
                      fontFamily: AppTheme.mono,
                      fontSize: 12,
                      height: 1.45,
                      color: AppTheme.inkSoft,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              icon: const Icon(Icons.copy_rounded, size: 19),
              label: const Text('复制错误信息'),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: message));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已复制，可粘贴发给开发者')),
                );
              },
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
