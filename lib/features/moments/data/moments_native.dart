import 'dart:io';

import 'package:flutter/services.dart';

/// 原生能力封装（相机、缩略图、ZIP 保存到系统选择的位置）。
/// 统一走 `com.ranzhi.app/moments` 通道，出错时抛出可直接展示给用户的
/// [MomentsNativeException]。
class MomentsNativeException implements Exception {
  final String message;
  const MomentsNativeException(this.message);

  @override
  String toString() => message;
}

class MomentsNative {
  MomentsNative._();

  static const MethodChannel _channel = MethodChannel('com.ranzhi.app/moments');

  static String _describe(PlatformException e) {
    // 原生侧给了具体中文原因时优先展示（权限被拒、初始化失败等各有不同文案）。
    final msg = e.message;
    if (msg != null && msg.trim().isNotEmpty) return msg.trim();
    final code = e.code.toUpperCase();
    if (code == 'PERMISSION_DENIED') {
      return '没有相机权限。请在系统「设置 → 应用 → 然之 → 权限」中允许使用相机';
    }
    if (code == 'CAMERA_BUSY') {
      return '上一次拍照还没有结束，请稍候再试';
    }
    if (code == 'NO_CAMERA') {
      return '没有找到可用的摄像头';
    }
    return '系统相机暂时不可用（${e.code}）';
  }

  /// 打开 App 内置全屏相机（原生 CameraX，支持前后置切换）。
  /// [outputPath] 是 App 私有目录里的最终保存路径；
  /// 返回保存后的路径（与 outputPath 相同），用户取消返回 null。
  static Future<String?> openCamera(String outputPath) async {
    try {
      final path = await _channel.invokeMethod<String>('openCamera', {
        'outputPath': outputPath,
      });
      return path;
    } on PlatformException catch (e) {
      throw MomentsNativeException(_describe(e));
    } on MissingPluginException {
      throw const MomentsNativeException('当前设备不支持内置相机（原生模块未加载）');
    }
  }

  /// 生成缩略图到 [dstPath]（最长边不超过 [maxSize]），返回 dstPath；失败返回 null。
  static Future<String?> makeThumb({
    required String srcPath,
    required String dstPath,
    int maxSize = 560,
  }) async {
    try {
      return await _channel.invokeMethod<String>('makeThumb', {
        'srcPath': srcPath,
        'dstPath': dstPath,
        'maxSize': maxSize,
      });
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// 把临时 ZIP 交给系统文件保存界面（SAF），用户自选保存位置。
  /// 返回保存后的 URI；用户取消返回 null。
  static Future<String?> saveZip({
    required String tempPath,
    required String fileName,
  }) async {
    try {
      return await _channel.invokeMethod<String>('saveZip', {
        'tempPath': tempPath,
        'fileName': fileName,
      });
    } on PlatformException catch (e) {
      final msg = e.message;
      if (msg != null && msg.trim().isNotEmpty) {
        throw MomentsNativeException(msg.trim());
      }
      throw const MomentsNativeException('无法保存 ZIP 文件，请重试');
    } on MissingPluginException {
      throw const MomentsNativeException('当前设备不支持系统文件保存');
    }
  }

  /// 兜底：清理临时文件，失败忽略。
  static Future<void> deleteQuietly(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {
      // 临时文件清理失败不影响主流程。
    }
  }
}
