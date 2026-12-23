import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 云端瞬间全屏预览（图片/视频）共用的系统栏管理。
///
/// 用计数避免「图片预览 → 视频播放」连续进入时，前一个页面退出把后一个页面的
/// 沉浸状态栏提前恢复；退出时延迟到路由转场结束再恢复，消除关闭瞬间的闪跳。
class MomentsFullscreen {
  static int _entered = 0;

  static void enter() {
    _entered++;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  static void leave() {
    if (_entered > 0) _entered--;
    if (_entered > 0) return;
    // 等 pop 转场动画走完再恢复系统 UI，否则状态栏高度变化会让画面闪一下。
    Future<void>.delayed(const Duration(milliseconds: 320), () {
      if (_entered == 0) {
        SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.edgeToEdge,
          overlays: SystemUiOverlay.values,
        );
      }
    });
  }

  /// 无横向位移的淡入淡出转场，避免全屏媒体关闭时「从左侧闪一下」。
  static Route<T> fadeRoute<T>(Widget page) {
    return PageRouteBuilder<T>(
      pageBuilder: (_, __, ___) => page,
      transitionDuration: const Duration(milliseconds: 180),
      reverseTransitionDuration: const Duration(milliseconds: 150),
      transitionsBuilder: (_, animation, __, child) =>
          FadeTransition(opacity: animation, child: child),
    );
  }
}
