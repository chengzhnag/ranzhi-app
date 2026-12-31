import 'package:flutter/foundation.dart';

import 'vault_database.dart';

/// 会话内存：保存本次解锁后的数据库密钥（仅存在内存里，App 被杀掉即消失）。
/// 用途：用户在密码库页开启"指纹/面容解锁"时，需要把当前密钥写进 Keystore。
class Session {
  static String? dbKey;

  /// 本次主密码解锁时输入的明文主密码，仅存内存、锁定即清空、绝不落盘。
  /// 用途：跨设备 / 重装后从 WebDAV 恢复时，用云端文件自带的盐重新派生 dbKey。
  /// 指纹解锁时为空，此时只能用本机已有密钥同步。
  static String? masterPassword;

  /// 每次锁定（手动或自动）自增，首页等常驻页面监听它来刷新状态。
  static final ValueNotifier<int> lockTick = ValueNotifier<int>(0);

  /// 会话代次：每次解锁或锁定自增。退出模块时若先异步同步再锁库，
  /// 可用它判断期间用户是否已经重新解锁，避免误锁新会话。
  static int epoch = 0;

  /// 统一入口：记录本次解锁得到的密钥与可选主密码，并递增会话代次。
  static void unlock(String key, {String? password}) {
    dbKey = key;
    masterPassword = password;
    epoch++;
  }

  static void clear() {
    dbKey = null;
    masterPassword = null;
    epoch++;
  }

  /// 锁定密码库：关闭数据库、清空内存密钥，并通知监听者。
  /// 不负责页面跳转，由调用方（首页按钮 / 自动锁定监听器）决定 UI 行为。
  static Future<void> lockVault() async {
    await vaultDatabase.close();
    clear();
    lockTick.value++;
  }

  /// 仅当会话代次仍为 [epoch] 时锁定，避免退出模块时的异步同步完成后
  /// 误锁用户已经重新解锁的新会话。
  static Future<bool> lockIfSameEpoch(int epoch) async {
    if (epoch != Session.epoch) return false;
    await lockVault();
    return true;
  }
}
