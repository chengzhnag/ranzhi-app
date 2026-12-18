import 'package:flutter/material.dart';

import 'core/storage/secure_store.dart';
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
    final set = await SecureStore.isMasterSet();
    if (mounted) setState(() => _masterSet = set);
  }

  @override
  Widget build(BuildContext context) {
    if (_masterSet == null) {
      // 检查中：显示启动页，避免闪屏。
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    // 首次使用（未设置主密码）→ 走设置流程；否则 → 走解锁流程。
    return UnlockPage(
      firstSetup: !_masterSet!,
      key: ValueKey(_masterSet! ? 'unlock' : 'first-setup'),
    );
  }
}

/// 统一的页面跳转方法供全局使用（此处保留，便于以后加深链）。
void navigateToHome(BuildContext context) {
  Navigator.of(context).pushReplacement(
    MaterialPageRoute(builder: (_) => const ToolboxHomePage()),
  );
}
