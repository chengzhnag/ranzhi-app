import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/storage/secure_store.dart';
import 'core/utils/error_reporter.dart';
import 'features/password_vault/ui/unlock_page.dart';
import 'features/toolbox_home/ui/toolbox_home_page.dart';
import 'shared/theme.dart';

/// 根 Widget：根据"是否已设置主密码"决定进入解锁页还是首页。
class RanzhiApp extends StatelessWidget {
  const RanzhiApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '然之',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: const AppGate(),
    );
  }
}

/// 启动门禁：异步判断是否首次使用。
class AppGate extends StatefulWidget {
  const AppGate({Key? key}) : super(key: key);

  @override
  State<AppGate> createState() => _AppGateState();
}

class _AppGateState extends State<AppGate> {
  bool? _masterSet;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    // 诊断版：捕获启动期异常，显示错误页而不是白屏。
    try {
      final set = await SecureStore.isMasterSet();
      if (mounted) setState(() => _masterSet = set);
    } catch (e, st) {
      ErrorReporter.report(e, st);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 一旦捕获到异常，显示可滚动的错误页（可截图/复制反馈）。
    return ValueListenableBuilder<String?>(
      valueListenable: ErrorReporter.lastError,
      builder: (context, error, _) {
        if (error != null) return _ErrorScreen(message: error);
        return _buildNormal();
      },
    );
  }

  Widget _buildNormal() {
    if (_masterSet == null) {
      // 检查中：显示启动页，避免闪屏。
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    return UnlockPage(
      firstSetup: !_masterSet!,
      key: ValueKey(_masterSet! ? 'unlock' : 'first-setup'),
    );
  }
}

/// 诊断用错误页：把崩溃信息直接显示在屏幕上，方便截图反馈。
class _ErrorScreen extends StatelessWidget {
  final String message;
  const _ErrorScreen({Key? key, required this.message}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('诊断信息'),
        backgroundColor: Colors.red.shade700,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'App 启动时遇到问题。请截图本页发给开发者：',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(12),
                color: Colors.grey.shade100,
                child: SingleChildScrollView(
                  child: SelectableText(
                    message,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.copy),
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
