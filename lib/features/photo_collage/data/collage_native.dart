import 'package:flutter/services.dart';

const MethodChannel _collageChannel = MethodChannel('com.ranzhi.app/collage');

/// 拼图工坊原生能力异常。
class CollageNativeException implements Exception {
  final String message;
  const CollageNativeException(this.message);

  @override
  String toString() => message;
}

/// 拼图工坊与原生层的桥接。
///
/// 选图直接复用「时光记」的系统照片选择器（返回复制到 App 缓存的图片路径，
/// 不需要相册/存储权限）；「保存到相册」与「系统分享」走本模块新增的原生通道。
class CollageNative {
  /// 从系统照片选择器挑选图片，返回本地临时路径列表；取消返回空列表。
  static Future<List<String>> pickPhotos({int maxCount = 9}) async {
    const channel = MethodChannel('com.ranzhi.app/moments');
    try {
      final list = await channel.invokeMethod<List<dynamic>>('pickPhotos', {
        'maxCount': maxCount,
      });
      if (list == null) return <String>[];
      return list.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    } on PlatformException catch (e) {
      throw CollageNativeException(
        '无法打开系统照片选择器：${e.message ?? e.code}',
      );
    } on MissingPluginException {
      throw const CollageNativeException('当前设备不支持从系统选择照片');
    }
  }

  /// 把生成的 PNG 写入系统相册（Pictures/然之拼图），返回相册条目 URI。
  static Future<String> saveToGallery({
    required String path,
    required String displayName,
  }) async {
    try {
      final uri = await _collageChannel.invokeMethod<String>('saveToGallery', {
        'path': path,
        'displayName': displayName,
      });
      return uri ?? '';
    } on PlatformException catch (e) {
      throw CollageNativeException(_describe(e, '保存到相册失败'));
    } on MissingPluginException {
      throw const CollageNativeException('当前设备不支持保存到相册');
    }
  }

  /// 调起系统分享面板分享生成的 PNG。
  static Future<bool> shareFile({
    required String path,
    String title = '分享拼图',
  }) async {
    try {
      final ok = await _collageChannel.invokeMethod<bool>('shareFile', {
        'path': path,
        'mimeType': 'image/png',
        'title': title,
      });
      return ok ?? false;
    } on PlatformException catch (e) {
      throw CollageNativeException(_describe(e, '无法调起系统分享'));
    } on MissingPluginException {
      throw const CollageNativeException('当前设备不支持系统分享');
    }
  }

  static String _describe(PlatformException e, String fallback) {
    final msg = e.message;
    return msg == null || msg.isEmpty ? fallback : msg;
  }
}
