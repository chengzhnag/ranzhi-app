import 'dart:async';

import 'package:flutter/material.dart';

import '../storage/secure_store.dart';
import '../storage/session.dart';
import '../storage/vault_database.dart';

/// 全局导航 / 提示句柄：自动锁定时用它把页面栈退回首页并弹提示。
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();
final GlobalKey<ScaffoldMessengerState> appScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

/// 导航栈观察者：记录当前栈中的路由，用来判断用户是否停留在「密码库」模块内。
/// 密码库模块的所有页面在 push 时统一带 `vault/` 前缀的路由名
/// （见各页面的 RouteSettings），叠在密码库页面上的弹窗/选择器不会影响判断。
class VaultRouteObserver extends NavigatorObserver {
  final List<Route<dynamic>> _routes = <Route<dynamic>>[];

  /// 路由栈变化计数：首页等常驻页面可监听它，在从密码库返回时刷新数据。
  final ValueNotifier<int> routeTick = ValueNotifier<int>(0);

  static bool _isVaultRoute(Route<dynamic> route) {
    final name = route.settings.name;
    return name != null && name.startsWith('vault/');
  }

  /// 当前导航栈中是否还有密码库模块的页面。
  bool get isInVault => _routes.any(_isVaultRoute);

  /// 当前导航栈深度，便于常驻首页判断「从子页面返回到根」。
  int get routeCount => _routes.length;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // 切换主题会以新 key 重建 MaterialApp/Navigator，从首页重新压栈，先清空旧记录。
    if (route.isFirst) _routes.clear();
    _routes.add(route);
    routeTick.value++;
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    routeTick.value++;
    super.didPop(route, previousRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    routeTick.value++;
    super.didRemove(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (newRoute != null) {
      if (index >= 0) {
        _routes[index] = newRoute;
      } else {
        _routes.add(newRoute);
      }
    } else if (index >= 0) {
      _routes.removeAt(index);
    }
    routeTick.value++;
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }
}

/// 全局唯一的导航栈观察者（在 MaterialApp.navigatorObservers 中注册）。
final VaultRouteObserver appRouteObserver = VaultRouteObserver();

/// 系统文件选择器等「必须暂时离开 App 界面」的操作期间，暂停后台自动锁定。
/// 例如导出 / 恢复 .rzbak 时系统会弹 SAF 保存界面，选目录和命名可能耗时较久，
/// 不能因此被判定为「离开 App 超时」而锁库并跳回首页。
class SystemPickerGuard {
  static int _active = 0;

  static bool get isActive => _active > 0;

  static void enter() => _active++;

  static void exit() {
    if (_active > 0) _active--;
  }
}

/// 后台自动锁定监听器：包在 App 最外层。
///
/// 行为：App 切到后台时记下时间；回到前台时若超过设置的时间（默认 60 秒）
/// 且密码库处于解锁状态，就清空内存密钥（锁定）。
/// - 离开时停留在密码库页面：关闭已打开的页面退回首页，并提示「已自动锁定」；
/// - 离开时在别的模块（首页、时光记、设置等）：只静默锁定，不跳页也不弹提示，
///   避免打断用户正在看的页面；下次进入密码库时再重新解锁。
class AppLockWatcher extends StatefulWidget {
  final Widget child;
  const AppLockWatcher({Key? key, required this.child}) : super(key: key);

  @override
  State<AppLockWatcher> createState() => _AppLockWatcherState();
}

class _AppLockWatcherState extends State<AppLockWatcher>
    with WidgetsBindingObserver {
  DateTime? _backgroundAt;

  /// 离开 App 时是否停留在密码库模块页面（决定回来超时后要不要退回首页并提示）。
  bool _backgroundInVault = false;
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
      if (SystemPickerGuard.isActive) {
        // 系统文件选择器在前台：不是用户离开 App，不启动自动锁定计时。
        _backgroundAt = null;
        _backgroundInVault = false;
        return;
      }
      final open = vaultDatabase.isOpen;
      _backgroundAt = open ? DateTime.now() : null;
      _backgroundInVault = open && appRouteObserver.isInVault;
    } else if (state == AppLifecycleState.resumed) {
      final at = _backgroundAt;
      final inVault = _backgroundInVault;
      _backgroundAt = null;
      _backgroundInVault = false;
      if (at != null) {
        _maybeLock(at, inVault: inVault);
      }
    }
  }

  Future<void> _maybeLock(DateTime backgroundAt,
      {required bool inVault}) async {
    if (_checking || SystemPickerGuard.isActive || !vaultDatabase.isOpen) return;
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
      // 离开 App 时不在密码库页面：只静默锁定，不把用户从当前页面拽回首页，
      // 也不弹「已自动锁定密码库」提示（用户没在密码库里，看到提示会莫名其妙）。
      if (!inVault) return;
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
