import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'aura_models.dart';

/// Aura Notify（aura-notify-workers）REST 客户端。
///
/// 只用 dart:io 的 HttpClient，不引入额外网络包。
/// 后端统一返回 { code, success, message, data, meta }；
/// 登录接口只在 Set-Cookie 中下发 7 天 JWT，取出后所有业务接口带
/// Authorization: Bearer <token>（后端 authMiddleware 同时支持 Bearer 与 Cookie）。
class AuraApi {
  final String baseUrl;
  final String token;
  final Duration timeout;

  late final HttpClient _http;

  AuraApi({
    required String baseUrl,
    this.token = '',
    this.timeout = const Duration(seconds: 20),
  }) : baseUrl = normalizeBaseUrl(baseUrl) {
    _http = HttpClient()
      ..connectionTimeout = timeout
      ..idleTimeout = timeout;
  }

  void close() => _http.close(force: true);

  /// 规范化服务地址：自动补 https://、去尾部斜杠、拒绝非法地址。
  static String normalizeBaseUrl(String raw) {
    var text = raw.trim();
    if (text.isEmpty) throw const AuraApiException('请输入 Aura Notify 服务地址');
    if (!text.contains('://')) text = 'https://$text';
    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty) {
      throw const AuraApiException('服务地址格式不正确，请检查后重试');
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw const AuraApiException('只支持 http 或 https 地址');
    }
    var out = '${uri.scheme}://${uri.host}';
    if (uri.hasPort && uri.port != 80 && uri.port != 443) {
      out += ':${uri.port}';
    }
    if (uri.path.isNotEmpty && uri.path != '/') {
      out += uri.path;
    }
    while (out.endsWith('/')) {
      out = out.substring(0, out.length - 1);
    }
    return out;
  }

  /// 探测服务是否在线（/api/health 公开，无需登录）。
  Future<void> probe() async {
    await _send('GET', '/api/health', auth: false);
  }

  /// 管理员密码登录：从 Set-Cookie 提取 7 天 JWT。
  Future<AuraSession> login({required String password}) async {
    final res = await _send(
      'POST',
      '/api/auth/login',
      body: <String, dynamic>{'password': password},
      auth: false,
    );
    final data = _asMap(res['data']);
    final extracted = _extractCookieToken(_lastSetCookies);
    if (extracted.isEmpty) {
      throw const AuraApiException('服务没有返回登录凭证，请确认部署版本');
    }
    return AuraSession(
      username: _toStr(data['username'], 'admin'),
      role: _toStr(data['role'], 'administrator'),
      token: extracted,
    );
  }

  Future<void> logout() async {
    await _send('POST', '/api/auth/logout', auth: false);
  }

  Future<AuraPage<AuraChannel>> fetchChannels({
    int page = 1,
    int pageSize = 100,
    String? type,
    int? isActive,
  }) async {
    final query = <String, String>{
      'page': '$page',
      'pageSize': '$pageSize',
    };
    if (type != null && type.isNotEmpty) query['type'] = type;
    if (isActive != null) query['is_active'] = '$isActive';
    return _pageOf(
      await _send('GET', '/api/channels', query: query),
      AuraChannel.fromJson,
    );
  }

  Future<List<AuraChannel>> fetchAllChannels() async {
    final res = await _send('GET', '/api/channels/all');
    return _listOf(res['data'], AuraChannel.fromJson);
  }

  Future<AuraChannel> createChannel({
    required String name,
    required String type,
    required String config,
    bool isActive = true,
  }) async {
    final res = await _send(
      'POST',
      '/api/channels',
      body: <String, dynamic>{
        'name': name.trim(),
        'type': type,
        'config': config,
        'is_active': isActive ? 1 : 0,
      },
    );
    return AuraChannel.fromJson(_asMap(res['data']));
  }

  Future<AuraChannel> updateChannel(
    int id, {
    String? name,
    String? type,
    String? config,
    bool? isActive,
  }) async {
    final body = <String, dynamic>{};
    if (name != null) body['name'] = name.trim();
    if (type != null) body['type'] = type;
    if (config != null) body['config'] = config;
    if (isActive != null) body['is_active'] = isActive ? 1 : 0;
    final res = await _send('PUT', '/api/channels/$id', body: body);
    return AuraChannel.fromJson(_asMap(res['data']));
  }

  Future<void> toggleChannel(int id) async {
    await _send('PATCH', '/api/channels/$id/toggle');
  }

  Future<void> deleteChannel(int id) async {
    await _send('DELETE', '/api/channels/$id');
  }

  /// 发送一条测试消息：失败会抛出服务端给出的具体错误。
  Future<void> testChannel(
      {required String type, required String config}) async {
    final res = await _send(
      'POST',
      '/api/channels/test',
      body: <String, dynamic>{'type': type, 'config': config},
    );
    final data = _asMap(res['data']);
    if (data['success'] == false) {
      throw AuraApiException(_toStr(data['error'], '测试消息发送失败'));
    }
  }

  Future<int> fetchActiveCount() async {
    final res = await _send('GET', '/api/tasks/active-count');
    return _toInt(_asMap(res['data'])['activeCount']);
  }

  Future<int> fetchTotalTaskCount() async {
    final res = await _send('GET', '/api/tasks/active-count');
    return _toInt(_asMap(res['data'])['totalCount']);
  }

  Future<AuraPage<AuraTask>> fetchTasks({
    int page = 1,
    int pageSize = 20,
    String? taskType,
    String? status,
    String? dateTypes,
    String? keyword,
  }) async {
    final query = <String, String>{
      'page': '$page',
      'pageSize': '$pageSize',
    };
    if (taskType != null && taskType.isNotEmpty) query['task_type'] = taskType;
    if (status != null && status.isNotEmpty) query['status'] = status;
    if (dateTypes != null && dateTypes.isNotEmpty) {
      query['date_types'] = dateTypes;
    }
    if (keyword != null && keyword.trim().isNotEmpty) {
      query['keyword'] = keyword.trim();
    }
    return _pageOf(
      await _send('GET', '/api/tasks', query: query),
      AuraTask.fromJson,
    );
  }

  Future<AuraTask> createTask(Map<String, dynamic> body) async {
    final res = await _send('POST', '/api/tasks', body: body);
    return AuraTask.fromJson(_asMap(res['data']));
  }

  Future<AuraTask> updateTask(int id, Map<String, dynamic> body) async {
    final res = await _send('PUT', '/api/tasks/$id', body: body);
    return AuraTask.fromJson(_asMap(res['data']));
  }

  Future<String> toggleTaskStatus(int id) async {
    final res = await _send('PATCH', '/api/tasks/$id/status');
    return _toStr(_asMap(res['data'])['status']);
  }

  /// 把任务标记为「已结束」：后端通过 PUT /api/tasks/:id 的 status 字段保存，
  /// 与 Web 端「标记结束」一致；已结束任务不能再切换状态，也不参与定时调度。
  Future<void> finishTask(int id) async {
    await _send('PUT', '/api/tasks/$id', body: <String, dynamic>{
      'status': 'finished',
    });
  }

  Future<void> deleteTask(int id) async {
    await _send('DELETE', '/api/tasks/$id');
  }

  Future<AuraTriggerResult> triggerTask(int id) async {
    final res = await _send('POST', '/api/tasks/$id/trigger');
    return AuraTriggerResult.fromJson(_asMap(res['data']));
  }

  Future<AuraPage<AuraLog>> fetchLogs({
    int page = 1,
    int pageSize = 20,
    int? taskId,
    int? channelId,
    String? status,
    String? startTime,
    String? endTime,
  }) async {
    final query = <String, String>{
      'page': '$page',
      'pageSize': '$pageSize',
    };
    if (taskId != null && taskId > 0) query['task_id'] = '$taskId';
    if (channelId != null && channelId > 0) query['channel_id'] = '$channelId';
    if (status != null && status.isNotEmpty) query['status'] = status;
    if (startTime != null && startTime.isNotEmpty) {
      query['start_time'] = startTime;
    }
    if (endTime != null && endTime.isNotEmpty) {
      query['end_time'] = endTime;
    }
    return _pageOf(
      await _send('GET', '/api/logs', query: query),
      AuraLog.fromJson,
    );
  }

  Future<void> deleteLog(int id) async {
    await _send('DELETE', '/api/logs/$id');
  }

  Future<int> clearLogs({int? taskId, String? status, String? before}) async {
    final query = <String, String>{};
    if (taskId != null && taskId > 0) query['task_id'] = '$taskId';
    if (status != null && status.isNotEmpty) query['status'] = status;
    if (before != null && before.isNotEmpty) query['before'] = before;
    final res = await _send('DELETE', '/api/logs', query: query);
    return _toInt(_asMap(res['data'])['deleted']);
  }

  /// 即时通知：按渠道类型群发给已启用的渠道，无需管理鉴权。
  Future<List<AuraSendResult>> sendQuickNotice({
    required String title,
    required String content,
    List<String>? channels,
  }) async {
    final body = <String, dynamic>{
      'title': title,
      'content': content,
    };
    if (channels != null && channels.isNotEmpty) {
      body['channels'] = channels;
    }
    final res = await _send(
      'POST',
      '/api/common/notice',
      body: body,
      auth: false,
    );
    final list = _asMap(res['data'])['results'];
    return list is List
        ? list
            .whereType<Map>()
            .map((e) => AuraSendResult.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : const <AuraSendResult>[];
  }

  List<String>? _lastSetCookies;

  /// 统一请求：拆包、超时、401 识别。
  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
    bool auth = true,
  }) async {
    final uri = Uri.parse('$baseUrl$path').replace(
      queryParameters: (query == null || query.isEmpty) ? null : query,
    );
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (auth && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    final bytes = body == null ? null : utf8.encode(jsonEncode(body));
    final request = await _http.openUrl(method, uri).timeout(timeout);
    request.followRedirects = true;
    request.maxRedirects = 5;
    headers.forEach((key, value) => request.headers.set(key, value));
    if (bytes != null) {
      request.contentLength = bytes.length;
      request.add(bytes);
    } else {
      request.contentLength = 0;
    }

    late final HttpClientResponse response;
    try {
      response = await request.close().timeout(timeout);
    } on SocketException {
      throw const AuraApiException('连不上 Aura Notify 服务，请检查地址与网络');
    } on TimeoutException {
      throw const AuraApiException('连接超时，请稍后重试');
    }
    _lastSetCookies = response.headers['set-cookie'];
    final raw = await utf8.decoder.bind(response).join();
    final parsed = _tryJson(raw);
    final map = parsed is Map<String, dynamic>
        ? parsed
        : (parsed is Map
            ? Map<String, dynamic>.from(parsed)
            : <String, dynamic>{});
    final code = response.statusCode;
    final errorText = _toStr(map['message'], '');

    final unauthorized = code == 401 ||
        errorText.contains('未授权') ||
        errorText.contains('Token 无效') ||
        errorText.contains('登录已过期');
    if (unauthorized) {
      throw AuraApiException(
        errorText.isEmpty ? '登录已过期，请重新登录' : errorText,
        statusCode: code,
        isUnauthorized: true,
      );
    }
    if (code < 200 || code >= 300 || map['success'] == false) {
      throw AuraApiException(
        errorText.isEmpty ? '请求失败（$code）' : errorText,
        statusCode: code,
      );
    }
    return map;
  }

  static dynamic _tryJson(String raw) {
    if (raw.isEmpty) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  static String _extractCookieToken(List<String>? cookies) {
    for (final cookie in cookies ?? const <String>[]) {
      for (final part in cookie.split(';')) {
        final piece = part.trim();
        if (piece.startsWith('token=')) {
          final value = piece.substring('token='.length).trim();
          if (value.isNotEmpty && value != ';') return value;
        }
      }
    }
    return '';
  }

  static AuraPage<T> _pageOf<T>(
    Map<String, dynamic> res,
    T Function(Map<String, dynamic>) mapper,
  ) {
    final meta = _asMap(res['meta']);
    return AuraPage<T>(
      items: _listOf(res['data'], mapper),
      total: _toInt(meta['total']),
      page: _toInt(meta['page'], 1),
      pageSize: _toInt(meta['pageSize'], 20),
      totalPages: _toInt(meta['totalPages'], 1),
    );
  }

  static List<T> _listOf<T>(
    dynamic data,
    T Function(Map<String, dynamic>) mapper,
  ) {
    if (data is! List) return <T>[];
    return data
        .whereType<Map>()
        .map((e) => mapper(Map<String, dynamic>.from(e)))
        .toList();
  }

  static Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return <String, dynamic>{};
  }

  static String _toStr(dynamic value, [String fallback = '']) {
    final text = value?.toString() ?? '';
    return text.isNotEmpty ? text : fallback;
  }

  static int _toInt(dynamic value, [int fallback = 0]) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }
}

/// API 异常：带状态码与是否登录失效，页面据此提示或回登录页。
class AuraApiException implements Exception {
  final String message;
  final int? statusCode;
  final bool isUnauthorized;

  const AuraApiException(
    this.message, {
    this.statusCode,
    this.isUnauthorized = false,
  });

  @override
  String toString() => message;
}
