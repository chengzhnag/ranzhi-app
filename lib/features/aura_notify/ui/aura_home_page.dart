import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../data/aura_store.dart';
import 'aura_login_page.dart';
import 'aura_main_page.dart';
import 'aura_setup_page.dart';

/// Aura Notify 模块入口：未配置 → 服务介绍与地址 / 未登录或失效 → 独立密码登录 / 已登录 → 主界面。
/// 与「云端瞬间」「礼尚账本」一致；工具箱只 push 这一个页面。
class AuraHomePage extends StatefulWidget {
  const AuraHomePage({Key? key}) : super(key: key);

  @override
  State<AuraHomePage> createState() => _AuraHomePageState();
}

class _AuraHomePageState extends State<AuraHomePage> {
  final AuraStore _store = AuraStore.instance;

  @override
  void initState() {
    super.initState();
    _store.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _store,
      builder: (_, __) {
        if (!_store.loaded) {
          return Scaffold(
            backgroundColor: AppTheme.background,
            body: Center(
              child: CircularProgressIndicator(
                color: AppTheme.primary,
                strokeWidth: 2,
              ),
            ),
          );
        }
        if (!_store.configured) {
          return AuraSetupPage(store: _store, onDone: _refresh);
        }
        if (!_store.loggedIn) {
          return AuraLoginPage(store: _store, onDone: _refresh);
        }
        return AuraMainPage(store: _store);
      },
    );
  }
}
