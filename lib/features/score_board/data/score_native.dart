import 'dart:async';

import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import 'score_models.dart';

/// 手机当前局域网状态。
class ScoreLanStatus {
  final bool wifiEnabled;
  final String ip;
  const ScoreLanStatus({required this.wifiEnabled, this.ip = ''});
}

/// 多人计分原生能力异常（消息可直接展示给用户）。
class ScoreException implements Exception {
  final String message;
  const ScoreException(this.message);

  @override
  String toString() => message;
}

/// 多人计分原生封装：局域网 WebSocket 服务、前台保活、房主侧操作。
/// 统一走 `com.ranzhi.app/score` 通道。
class ScoreNative {
  ScoreNative._();

  static const MethodChannel _channel = MethodChannel('com.ranzhi.app/score');

  static final StreamController<ScoreRoom> _stateController =
      StreamController<ScoreRoom>.broadcast();
  static final StreamController<Map<String, dynamic>> _stopController =
      StreamController<Map<String, dynamic>>.broadcast();

  /// 房间状态变化（网页玩家加入 / 改名 / 改分 / 开始 / 结束）。
  static Stream<ScoreRoom> get stateChanges => _stateController.stream;

  /// 通知栏点「结束计分」时原生推送的事件（携带最终状态）。
  static Stream<Map<String, dynamic>> get stopRequests => _stopController.stream;

  static bool _installed = false;

  /// 注册原生回调（App 启动时调用一次）。
  static void installHandler() {
    if (_installed) return;
    _installed = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'scoreStateChanged':
          final arg = call.arguments;
          if (arg is Map) {
            _stateController.add(
              ScoreRoom.fromJson(Map<String, dynamic>.from(arg)),
            );
          }
          break;
        case 'scoreServerStopped':
          final arg = call.arguments;
          if (arg is Map) {
            _stopController.add(Map<String, dynamic>.from(arg));
          } else {
            _stopController.add(<String, dynamic>{});
          }
          break;
      }
      return null;
    });
  }

  static String _describe(PlatformException e, String fallback) {
    final msg = e.message;
    if (msg != null && msg.trim().isNotEmpty) return msg.trim();
    return fallback;
  }

  /// 把当前 App 主题色拼进访问地址，让扫码打开的网页配色与 App 一致。
  /// 参数顺序与网页端一致：主色、渐变起、渐变止、浅底、页面底、
  /// 卡片底、次底、主文字、次文字、弱文字、分隔线、最浅文字。
  /// 前 5 段保持旧格式兼容，后面的段为网页端整体主题化追加。
  /// 房间号 `r` 等已有参数会原样保留（用 `&` 追加）。
  /// 当前主题的 12 段色值串（与网页端参数顺序一致）。
  static String _themeValues() {
    final p = AppTheme.palette;
    String hex(int argb) => (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0');
    return [
      hex(p.primary.value),
      hex(p.brandStart.value),
      hex(p.brandEnd.value),
      hex(p.primaryWash.value),
      hex(p.background.value),
      hex(p.surface.value),
      hex(p.surfaceAlt.value),
      hex(p.ink.value),
      hex(p.inkSoft.value),
      hex(p.muted.value),
      hex(p.hairline.value),
      hex(p.faint.value),
    ].join(',');
  }

  static ScoreSession _withTheme(ScoreSession s) {
    return ScoreSession(
      url: appendThemeParams(s.url, _themeValues()),
      ip: s.ip,
      port: s.port,
      room: s.room,
    );
  }

  /// 已开局后新增玩家用的链接（带一次本局口令 k，历史链接无法再加入）。
  /// 同样拼入主题参数，保证新加入的网页配色与 App 一致。
  static Future<String?> getJoinUrl() async {
    try {
      final raw = await _channel.invokeMethod<String>('getJoinUrl');
      final url = (raw ?? '').trim();
      if (url.isEmpty) return null;
      return appendThemeParams(url, _themeValues());
    } on PlatformException catch (_) {
      return null;
    } on MissingPluginException catch (_) {
      return null;
    }
  }

  /// 纯函数：在访问地址上追加主题参数，保留已有的房间号等查询参数。
  /// 抽出来便于单测，确保二维码 URL 结构稳定（`?r=..&t=..`）。
  static String appendThemeParams(String url, String theme) {
    final sep = url.contains('?') ? '&' : '?';
    return '$url${sep}t=$theme';
  }

  /// 开启计分服务。
  static Future<ScoreSession> startServer({
    required int playerCount,
    required bool hostIsPlayer,
    required String hostName,
    required SettleTemplate settleTemplate,
  }) async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('startServer', {
        'playerCount': playerCount,
        'hostIsPlayer': hostIsPlayer,
        'hostName': hostName,
        'settleTemplate': settleTemplate.value,
      });
      if (res == null) throw const ScoreException('开启失败，请重试');
      return _withTheme(ScoreSession.fromJson(Map<String, dynamic>.from(res)));
    } on PlatformException catch (e) {
      throw ScoreException(_describe(e, '开启计分服务失败'));
    }
  }

  /// 查询当前服务状态；未开启时返回 null。
  static Future<ScoreSession?> getStatus() async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('getStatus');
      if (res == null) return null;
      final map = Map<String, dynamic>.from(res);
      if (map['running'] != true) return null;
      return _withTheme(ScoreSession.fromJson(map));
    } on PlatformException catch (e) {
      throw ScoreException(_describe(e, '查询状态失败'));
    }
  }

  /// 房主点「开始计分」：所有人分数清零并进入进行中。
  static Future<ScoreRoom> startGame() async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('startGame');
      if (res == null) throw const ScoreException('开始失败，请重试');
      return ScoreRoom.fromJson(Map<String, dynamic>.from(res));
    } on PlatformException catch (e) {
      throw ScoreException(_describe(e, '开始计分失败'));
    }
  }

  /// 房主改名。
  static Future<ScoreRoom> renamePlayer(String playerId, String name) async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('renamePlayer', {
        'playerId': playerId,
        'name': name,
      });
      if (res == null) throw const ScoreException('改名失败，请重试');
      return ScoreRoom.fromJson(Map<String, dynamic>.from(res));
    } on PlatformException catch (e) {
      throw ScoreException(_describe(e, '改名失败'));
    }
  }

  /// 房主给某玩家改分。
  static Future<ScoreRoom> adjustScore(String playerId, int delta) async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('adjustScore', {
        'playerId': playerId,
        'delta': delta,
      });
      if (res == null) throw const ScoreException('改分失败，请重试');
      return ScoreRoom.fromJson(Map<String, dynamic>.from(res));
    } on PlatformException catch (e) {
      throw ScoreException(_describe(e, '改分失败'));
    }
  }

  /// 结束并关闭服务，返回最终状态。
  static Future<ScoreRoom> stopServer() async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('stopServer');
      if (res == null) return ScoreRoom.empty();
      return ScoreRoom.fromJson(Map<String, dynamic>.from(res));
    } on PlatformException catch (e) {
      throw ScoreException(_describe(e, '结束计分失败'));
    }
  }

  /// 请求通知权限（Android 13+）。必须在开启前台服务前调用，否则常驻通知
  /// 不显示、服务退化成普通后台服务，切到其它 App 后 SYSTEM 会杀掉服务导致玩家访问不到。
  static Future<bool> requestNotificationPermission() async {
    try {
      final ok = await _channel.invokeMethod<bool>('requestNotificationPermission');
      return ok ?? true;
    } on PlatformException catch (_) {
      return true; // 旧版本或不支持时放行，避免阻断开服务
    } on MissingPluginException catch (_) {
      return true;
    }
  }

  /// 本机是否仍对本 App 施加电池优化（true = 切后台可能被冻结）。
  static Future<bool> isBatteryOptimized() async {
    try {
      final ok = await _channel.invokeMethod<bool>('isBatteryOptimized');
      return ok ?? false;
    } on PlatformException catch (_) {
      return false;
    } on MissingPluginException catch (_) {
      return false;
    }
  }

  /// 拉起系统「忽略电池优化」白名单授权页。
  static Future<void> requestBatteryWhitelist() async {
    try {
      await _channel.invokeMethod('requestBatteryWhitelist');
    } on PlatformException catch (_) {
    } on MissingPluginException catch (_) {
    }
  }

  /// 获取局域网状态（是否连着 Wi-Fi、本机 IP）。复用文件快传通道的查询能力。
  static const MethodChannel _lanChannel = MethodChannel('com.ranzhi.app/fileshare');

  static Future<ScoreLanStatus> getLanStatus() async {
    try {
      final res = await _lanChannel.invokeMethod<Map<dynamic, dynamic>>('getLanStatus');
      if (res == null) return const ScoreLanStatus(wifiEnabled: true);
      return ScoreLanStatus(
        wifiEnabled: res['wifiEnabled'] == true,
        ip: (res['ip'] ?? '').toString(),
      );
    } on PlatformException catch (_) {
      return const ScoreLanStatus(wifiEnabled: true);
    }
  }
}
