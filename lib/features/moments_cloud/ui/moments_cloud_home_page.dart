import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../data/moments_cloud_store.dart';
import 'moments_cloud_feed_page.dart';
import 'moments_cloud_login_page.dart';
import 'moments_cloud_setup_page.dart';

/// 模块入口：按「未配置域名 → 未登录 → 已登录」自动选择第一层页面。
///
/// 工具箱只 push 这一个页面；后续配置、登录都是同一路由内的切换，
/// 返回键始终回到工具箱，不会在模块里堆一堆路由。
class MomentsCloudHomePage extends StatefulWidget {
  const MomentsCloudHomePage({Key? key}) : super(key: key);

  @override
  State<MomentsCloudHomePage> createState() => _MomentsCloudHomePageState();
}

class _MomentsCloudHomePageState extends State<MomentsCloudHomePage> {
  final MomentsCloudStore _store = MomentsCloudStore.instance;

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
    if (!_store.loaded) {
      return Scaffold(
        backgroundColor: AppTheme.background,
        body: Center(
          child: CircularProgressIndicator(color: AppTheme.primary, strokeWidth: 2),
        ),
      );
    }
    if (!_store.configured) {
      return MomentsCloudSetupPage(onDone: _refresh);
    }
    if (!_store.loggedIn) {
      return MomentsCloudLoginPage(onDone: _refresh);
    }
    return MomentsCloudFeedPage(onSessionChanged: _refresh);
  }
}
