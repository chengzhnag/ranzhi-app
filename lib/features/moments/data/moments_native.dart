import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'moment_models.dart';

/// 原生能力封装（相机、缩略图、ZIP/文件保存、系统选图、分享、提醒、Wi-Fi 检测）。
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

  /// 原生侧推送的事件：用户点了拍照提醒通知，需要打开对应主题页。
  static final StreamController<String> _openThemeController =
      StreamController<String>.broadcast();
  static Stream<String> get openThemeRequests => _openThemeController.stream;

  /// 原生侧推送的网络变化事件（用于自动备份在连上 Wi-Fi 后补跑）。
  static final StreamController<void> _networkController =
      StreamController<void>.broadcast();
  static Stream<void> get networkChanges => _networkController.stream;
  static bool _handlerInstalled = false;

  /// 注册原生回调（App 启动时调用一次即可）。
  static void installHandler() {
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'openTheme') {
        final id = call.arguments?.toString() ?? '';
        if (id.isNotEmpty) _openThemeController.add(id);
      } else if (call.method == 'onNetworkChanged') {
        _networkController.add(null);
      }
      return null;
    });
  }

  /// 冷启动时取走通知带来的主题 id（取一次后原生侧清空）。
  static Future<String?> consumePendingThemeId() async {
    try {
      final id = await _channel.invokeMethod<String>('getPendingThemeId');
      return (id == null || id.isEmpty) ? null : id;
    } catch (_) {
      return null;
    }
  }

  static String _describe(PlatformException e, String fallback) {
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
    return fallback;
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
      throw MomentsNativeException(_describe(e, '系统相机暂时不可用（${e.code}）'));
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

  /// 从系统照片选择器挑选照片（不需要相册/存储权限），复制到 App 缓存目录。
  /// 返回临时照片路径列表；用户取消返回空列表。
  static Future<List<String>> pickPhotos({int maxCount = 9}) async {
    try {
      final list = await _channel.invokeMethod<List<dynamic>>('pickPhotos', {
        'maxCount': maxCount,
      });
      if (list == null) return <String>[];
      return list.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    } on PlatformException catch (e) {
      throw MomentsNativeException(_describe(e, '无法打开系统照片选择器：${e.message ?? e.code}'));
    } on MissingPluginException {
      throw const MomentsNativeException('当前设备不支持从系统选择照片');
    }
  }

  /// 把临时文件交给系统文件保存界面（SAF），用户自选保存位置。
  /// 返回保存后的 URI；用户取消返回 null。
  static Future<String?> saveFile({
    required String tempPath,
    required String fileName,
    String mimeType = 'application/octet-stream',
  }) async {
    try {
      return await _channel.invokeMethod<String>('saveFile', {
        'tempPath': tempPath,
        'fileName': fileName,
        'mimeType': mimeType,
      });
    } on PlatformException catch (e) {
      throw MomentsNativeException(_describe(e, '无法保存文件，请重试'));
    } on MissingPluginException {
      throw const MomentsNativeException('当前设备不支持系统文件保存');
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
      throw MomentsNativeException(_describe(e, '无法保存 ZIP 文件，请重试'));
    } on MissingPluginException {
      throw const MomentsNativeException('当前设备不支持系统文件保存');
    }
  }

  /// 通过系统分享面板分享文件（FileProvider 授权只读）。
  static Future<bool> shareFile({
    required String path,
    required String mimeType,
    String? title,
  }) async {
    try {
      final ok = await _channel.invokeMethod<bool>('shareFile', {
        'path': path,
        'mimeType': mimeType,
        'title': title ?? '分享',
      });
      return ok ?? false;
    } on PlatformException catch (e) {
      throw MomentsNativeException(_describe(e, '无法调起系统分享'));
    } on MissingPluginException {
      throw const MomentsNativeException('当前设备不支持系统分享');
    }
  }

  /// 把 App 私有目录里的照片顺时针旋转 [degrees] 度并覆盖保存。
  static Future<void> rotatePhoto(String path, {int degrees = 90}) async {
    try {
      await _channel.invokeMethod<bool>('rotatePhoto', {
        'path': path,
        'degrees': degrees,
      });
    } on PlatformException catch (e) {
      throw MomentsNativeException(_describe(e, '旋转照片失败，请重试'));
    } on MissingPluginException {
      throw const MomentsNativeException('当前设备不支持旋转照片');
    }
  }

  /// 当前是否连接着 Wi-Fi（自动备份只在 Wi-Fi 下执行）。
  static Future<bool> isOnWifi() async {
    try {
      final v = await _channel.invokeMethod<bool>('isOnWifi');
      return v ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 请求通知权限（Android 13+ 需要；更低版本直接返回 true）。
  static Future<bool> requestNotificationPermission() async {
    try {
      final v = await _channel.invokeMethod<bool>('requestNotificationPermission');
      return v ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// 设置/更新主题的拍照提醒。
  /// [mode] 0=每 [everyDays] 天，1=每周 [weekday]（1=周一…7=周日）。
  static Future<void> scheduleReminder({
    required String id,
    required String title,
    required String body,
    required int hour,
    required int minute,
    required int mode,
    required int everyDays,
    required int weekday,
  }) async {
    try {
      await _channel.invokeMethod<bool>('scheduleReminder', {
        'id': id,
        'title': title,
        'body': body,
        'hour': hour,
        'minute': minute,
        'mode': mode,
        'everyDays': everyDays,
        'weekday': weekday,
      });
    } on PlatformException catch (e) {
      throw MomentsNativeException(_describe(e, '设置提醒失败'));
    } on MissingPluginException {
      throw const MomentsNativeException('当前设备不支持本地提醒');
    }
  }

  /// 取消主题的拍照提醒。
  static Future<void> cancelReminder(String id) async {
    try {
      await _channel.invokeMethod<bool>('cancelReminder', {'id': id});
    } catch (_) {
      // 取消失败不阻塞界面；下次保存会重新覆盖。
    }
  }

  /// 按主题保存的提醒配置重新排程或取消（恢复/删除主题时用）。
  static Future<void> applyThemeReminder(MomentTheme theme) async {
    final r = theme.reminder;
    if (r == null || !r.enabled) {
      await cancelReminder(theme.id);
      return;
    }
    await scheduleReminder(
      id: theme.id,
      title: '时光记 · ${theme.name}',
      body: '该给「${theme.name}」拍一张啦，记录今天的变化',
      hour: r.hour,
      minute: r.minute,
      mode: r.mode,
      everyDays: r.everyDays,
      weekday: r.weekday,
    );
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
