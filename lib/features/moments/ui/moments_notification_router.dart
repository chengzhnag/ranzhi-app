import 'package:flutter/material.dart';

import '../../../core/utils/app_lock_watcher.dart';
import '../data/moments_native.dart';
import '../data/moments_store.dart';
import 'moments_theme_page.dart';

/// 拍照提醒通知的跳转路由：
/// 用户点通知后，冷启动（原生暂存，启动后取走）或热启动（原生推送事件）
/// 都会交给这里，打开对应的主题时间轴页。
class MomentsNotificationRouter {
  MomentsNotificationRouter._();

  static bool _started = false;
  static String? _pendingThemeId;
  static bool _opening = false;
  static String? _lastThemeId;
  static DateTime? _lastOpenAt;

  /// App 启动时调用一次：注册监听并处理冷启动带来的主题 id。
  static void start() {
    if (_started) return;
    _started = true;
    MomentsNative.installHandler();
    MomentsNative.openThemeRequests.listen(openTheme);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final id = await MomentsNative.consumePendingThemeId();
      if (id != null) openTheme(id);
    });
  }

  /// 打开指定主题页；重复的同一通知（冷启动时可能同时走暂存与推送）只处理一次。
  static void openTheme(String themeId) {
    if (themeId.isEmpty) return;
    final now = DateTime.now();
    final lastAt = _lastOpenAt;
    if (_lastThemeId == themeId &&
        lastAt != null &&
        now.difference(lastAt).inMilliseconds < 1500) {
      return;
    }
    _lastThemeId = themeId;
    _lastOpenAt = now;
    _pendingThemeId = themeId;
    _tryOpen();
  }

  static Future<void> _tryOpen() async {
    if (_opening) return;
    final id = _pendingThemeId;
    if (id == null) return;
    final navigator = appNavigatorKey.currentState;
    if (navigator == null) {
      // 首帧还没建好导航栈，等下一帧再试。
      WidgetsBinding.instance.addPostFrameCallback((_) => _tryOpen());
      return;
    }
    _opening = true;
    _pendingThemeId = null;
    try {
      await MomentsStore.instance.ensureLoaded();
      final theme = MomentsStore.instance.themeById(id);
      if (theme == null) {
        appScaffoldMessengerKey.currentState
          ?..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(
            content: Text('这个主题已被删除，无法打开'),
            duration: Duration(seconds: 2),
          ));
        return;
      }
      // 不 await push：页面停留期间也要能继续响应下一次通知点击。
      navigator.push(MaterialPageRoute(
        builder: (_) => MomentsThemePage(themeId: id),
      ));
    } catch (_) {
      // 数据未就绪等异常不打断启动流程。
    } finally {
      _opening = false;
      if (_pendingThemeId != null) _tryOpen();
    }
  }
}
