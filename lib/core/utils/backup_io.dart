import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'app_lock_watcher.dart';

/// 加密备份文件的导出 / 导入：
/// 走 Android 系统的文件保存/选择界面（SAF），用户自己选存到哪（下载、网盘等），
/// 不需要申请存储权限。备份内容就是密码库加密文件本身，
/// 用当前主密码才能解开，服务器/文件管理器拿到的都是密文。
class BackupIo {
  static const MethodChannel _channel = MethodChannel('com.ranzhi.app/backup');

  /// 让用户选择保存位置并写入备份。
  /// 返回 true=已保存，false=用户取消；原生出错抛 [PlatformException]。
  static Future<bool> exportBackup(List<int> bytes, String fileName) async {
    SystemPickerGuard.enter();
    try {
      final uri = await _channel.invokeMethod<String>('exportBackup', {
        'bytes': Uint8List.fromList(bytes),
        'fileName': fileName,
      });
      return uri != null;
    } finally {
      SystemPickerGuard.exit();
    }
  }

  /// 让用户选择备份文件并读入内存。
  /// 返回 null=用户取消；原生出错抛 [PlatformException]。
  static Future<Uint8List?> importBackup() async {
    SystemPickerGuard.enter();
    try {
      return await _channel.invokeMethod<Uint8List>('importBackup');
    } finally {
      SystemPickerGuard.exit();
    }
  }
}
