import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../data/harmony_store.dart';
import 'harmony_login_page.dart';
import 'harmony_main_page.dart';
import 'harmony_setup_page.dart';

/// 礼尚账本模块入口：按「未配置 → 介绍与服务地址 / 未登录 → 独立登录页 / 已登录 → 主界面」切换。
/// 与「云端瞬间」保持一致；工具箱只 push 这一个页面，返回键始终回到工具箱。
class HarmonyHomePage extends StatefulWidget {
  const HarmonyHomePage({Key? key}) : super(key: key);

  @override
  State<HarmonyHomePage> createState() => _HarmonyHomePageState();
}

class _HarmonyHomePageState extends State<HarmonyHomePage> {
  final HarmonyStore _store = HarmonyStore.instance;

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
          return HarmonySetupPage(store: _store, onDone: _refresh);
        }
        if (!_store.loggedIn) {
          return HarmonyLoginPage(store: _store, onDone: _refresh);
        }
        return HarmonyMainPage(store: _store);
      },
    );
  }
}
