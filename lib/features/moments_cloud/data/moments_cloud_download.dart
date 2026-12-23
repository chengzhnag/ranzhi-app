import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// 云端瞬间媒体下载：先用 HttpClient 拉到临时目录，再交给原生 MediaStore 存入相册/影库。
///
/// 服务端文件接口是公开的（无需登录），所以这里直接用完整 URL 下载；
/// 下载完立刻删掉临时文件，不在 App 私有目录留副本。
class MomentsCloudDownload {
  static const MethodChannel _channel =
      MethodChannel('com.ranzhi.app/moments_cloud');

  static Future<void> saveToGallery(
    String url, {
    required bool isVideo,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw const MomentsCloudDownloadException('文件地址不正确');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..idleTimeout = const Duration(seconds: 30);
    File? temp;
    try {
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 20));
      final response =
          await request.close().timeout(const Duration(seconds: 30));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw MomentsCloudDownloadException('下载失败（${response.statusCode}）');
      }
      final mime = response.headers.contentType?.mimeType ??
          (isVideo ? 'video/mp4' : 'image/jpeg');
      final ext = _guessExt(uri.path, mime, isVideo);
      final dir = await getTemporaryDirectory();
      final stamp = DateTime.now().millisecondsSinceEpoch;
      temp = File('${dir.path}/moments_$stamp.$ext');
      await response.pipe(temp.openWrite());

      await _channel.invokeMethod<void>('saveMedia', <String, dynamic>{
        'path': temp.path,
        'displayName': '然之瞬间_$stamp.$ext',
        'mimeType': mime,
        'isVideo': isVideo,
      });
    } on PlatformException catch (e) {
      throw MomentsCloudDownloadException(e.message ?? '保存到相册失败');
    } on SocketException {
      throw const MomentsCloudDownloadException('连不上服务，请检查网络');
    } on TimeoutException {
      throw const MomentsCloudDownloadException('下载超时，请稍后重试');
    } finally {
      client.close(force: true);
      try {
        temp?.deleteSync();
      } catch (_) {
        // 临时文件清理失败无需打扰用户。
      }
    }
  }

  static String _guessExt(String path, String mime, bool isVideo) {
    final lower = path.toLowerCase();
    for (final ext in [
      'jpg',
      'jpeg',
      'png',
      'gif',
      'webp',
      'heic',
      'mp4',
      'mov',
      'm4v',
      'webm',
    ]) {
      if (lower.endsWith('.$ext')) return ext;
    }
    if (mime.contains('png')) return 'png';
    if (mime.contains('gif')) return 'gif';
    if (mime.contains('webp')) return 'webp';
    if (mime.contains('quicktime')) return 'mov';
    if (mime.contains('webm')) return 'webm';
    return isVideo ? 'mp4' : 'jpg';
  }
}

class MomentsCloudDownloadException implements Exception {
  final String message;

  const MomentsCloudDownloadException(this.message);

  @override
  String toString() => message;
}
