import 'package:flutter/material.dart';

import '../../moments/data/moments_native.dart';
import 'guide_sync.dart';

/// 旅游攻略DIY 自动备份补跑：
///  - App 回到前台、或网络变化（例如切到 Wi-Fi）时，若之前有暂挂的自动备份就补跑；
///  - 启动时检查一次，进程被杀后重开仍能补上。
class GuideAutoBackupWatcher {
  GuideAutoBackupWatcher._();

  static bool _started = false;
  static final _LifecycleObserver _observer = _LifecycleObserver();

  static void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(_observer);
    MomentsNative.installHandler();
    MomentsNative.networkChanges.listen((_) {
      GuideSyncService.autoBackupOnOpportunity();
    });
    GuideSyncService.autoBackupOnOpportunity();
  }
}

class _LifecycleObserver with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      GuideSyncService.autoBackupOnOpportunity();
    }
  }
}
