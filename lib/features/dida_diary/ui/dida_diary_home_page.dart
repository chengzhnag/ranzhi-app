import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../data/dida_diary_store.dart';
import 'dida_diary_list_page.dart';
import 'dida_diary_login_page.dart';
import 'dida_diary_setup_page.dart';
import 'dida_diary_verify_page.dart';

/// 模块入口：按「未配置域名 → 管理锁登录 → 时光锁解锁 → 日记列表」自动选择第一层页面。
///
/// 工具箱只 push 这一个页面；后续配置、登录都在同一路由内切换，
/// 返回键始终回到工具箱，不会在模块里堆一堆路由。
class DidaDiaryHomePage extends StatefulWidget {
  const DidaDiaryHomePage({Key? key}) : super(key: key);

  @override
  State<DidaDiaryHomePage> createState() => _DidaDiaryHomePageState();
}

class _DidaDiaryHomePageState extends State<DidaDiaryHomePage> {
  final DidaDiaryStore _store = DidaDiaryStore.instance;
  bool _checkingSession = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  /// 先读本地配置，再校验管理锁 token 是否仍有效，最后决定进入哪一层页面。
  /// 校验期间保持 loading，避免先闪出时光锁页再跳管理锁登录页。
  Future<void> _init() async {
    await _store.load();
    await _store.validateSession();
    if (mounted) setState(() => _checkingSession = false);
  }

  @override
  void dispose() {
    // 退出模块即锁回时光锁：下次从工具箱再进入必须重新输入 DIARY_PASS。
    // 模块内推入编辑页/设置页不会销毁本页，因此不会误锁。
    _store.lockList(notify: false);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _handleUnauthorized() {
    _store.invalidateToken();
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    if (!_store.loaded || _checkingSession) {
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
      return DidaDiarySetupPage(onDone: _refresh);
    }
    if (!_store.loggedIn) {
      return DidaDiaryLoginPage(onDone: _refresh);
    }
    if (!_store.unlocked) {
      return DidaDiaryVerifyPage(
        onDone: _refresh,
        onLogout: () {
          _store.logout();
          _refresh();
        },
      );
    }
    return DidaDiaryListPage(
      onSessionChanged: _refresh,
      onUnauthorized: _handleUnauthorized,
    );
  }
}
