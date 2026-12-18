import 'dart:async';

import 'package:flutter/material.dart';

import '../storage/secure_store.dart';
import '../storage/session.dart';
import '../storage/vault_database.dart';

/// 全局导航 / 提示句柄：自动锁定时用它把页面栈退回首页并弹提示。
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();
final GlobalKey<ScaffoldMessengerState> appScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

/// 后台自动锁定监听器：包在 App 最外层。
///
/// 行为：App 切到后台时记下时间；回到前台时若超过设置的时间（默认 60 秒）
/// 且密码库处于解锁状态，就清空内存密钥、关闭已打开的页面回到首页，
/// 下次进密码库需重新输入主密码或指纹解锁。
class AppLockWatcher extends StatefulWidget {
  final Widget child;
  const AppLockWatcher({Key? key, required this.child}) : super(key: key);

  @override
  State<AppLockWatcher> createState() => _AppLockWatcherState();
}

class _AppLockWatcherState extends State<AppLockWatcher>
    with WidgetsBindingObserver {
  DateTime? _backgroundAt;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _backgroundAt = vaultDatabase.isOpen ? DateTime.now() : null;
    } else if (state == AppLifecycleState.resumed) {
      final at = _backgroundAt;
      _backgroundAt = null;
      if (at != null) {
        _maybeLock(at);
      }
    }
  }

  Future<void> _maybeLock(DateTime backgroundAt) async {
    if (_checking || !vaultDatabase.isOpen) return;
    _checking = true;
    try {
      final seconds = await SecureStore.readAutoLockSeconds();
      if (seconds < 0) return; // 用户选择"从不自动锁定"
      final elapsed = DateTime.now().difference(backgroundAt);
      // "立即锁定"也至少离开 1 秒，避免指纹/权限系统弹窗造成的短暂 pause 误锁。
      final need = Duration(seconds: seconds < 1 ? 1 : seconds);
      if (elapsed < need) return;
      if (!vaultDatabase.isOpen) return; // 期间已被手动锁定

      await Session.lockVault();
      if (!mounted) return;
      appNavigatorKey.currentState?.popUntil((route) => route.isFirst);
      appScaffoldMessengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('已自动锁定密码库，再次进入需重新解锁'),
            duration: Duration(seconds: 3),
          ),
        );
    } catch (_) {
      // 自动锁定出错时静默处理，不影响用户继续使用。
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
