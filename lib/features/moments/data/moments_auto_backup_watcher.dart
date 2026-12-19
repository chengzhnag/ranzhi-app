import 'package:flutter/material.dart';

import 'moments_native.dart';
import 'moments_sync.dart';

/// 时光记自动备份补跑：
///  - App 回到前台、或系统网络发生变化（例如从移动网络切到 Wi-Fi）时，
///    若之前有因非 Wi-Fi/失败暂挂的自动备份，就静默补跑一次；
///  - 启动时也检查一次，进程被杀后重开仍能补上。
class MomentsAutoBackupWatcher {
  MomentsAutoBackupWatcher._();

  static bool _started = false;
  static final _LifecycleObserver _observer = _LifecycleObserver();

  static void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(_observer);
    MomentsNative.installHandler();
    MomentsNative.networkChanges.listen((_) {
      MomentsSyncService.autoBackupOnOpportunity();
    });
    MomentsSyncService.autoBackupOnOpportunity();
  }
}

class _LifecycleObserver with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      MomentsSyncService.autoBackupOnOpportunity();
    }
  }
}
