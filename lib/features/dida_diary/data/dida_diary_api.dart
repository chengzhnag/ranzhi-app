import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'dida_diary_models.dart';

/// 滴答日记（dida-diary）服务的极简 REST 客户端。
///
/// 与云端瞬间一样只用 dart:io 的 HttpClient，不引入额外网络包。
/// 服务端鉴权：POST /api/auth/login 用 ADMIN_PASS 换 7 天有效的 JWT，
/// 后续请求统一带 Authorization: Bearer <token>。
/// 所有响应统一包在 {success, data, error} 里，这里拆包并转成可读异常。
class DidaDiaryApi {
  final String baseUrl;
  final String token;
  final Duration timeout;

  late final HttpClient _http;

  DidaDiaryApi({
    required String baseUrl,
    this.token = '',
    this.timeout = const Duration(seconds: 20),
  }) : baseUrl = normalizeBaseUrl(baseUrl) {
    _http = HttpClient()
      ..connectionTimeout = timeout
      ..idleTimeout = timeout;
  }

  void close() => _http.close(force: true);

  /// 把用户输入的域名规范化：自动补 https://、去尾部斜杠、拒绝非法地址。
  static String normalizeBaseUrl(String raw) {
    var text = raw.trim();
    if (text.isEmpty) throw const DidaDiaryApiException('请输入服务域名');
    if (!text.contains('://')) text = 'https://$text';
    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty) {
      throw const DidaDiaryApiException('域名格式不正确，请检查后重试');
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw const DidaDiaryApiException('只支持 http 或 https 地址');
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

  /// 管理锁：用 ADMIN_PASS 换取 JWT token。
  Future<String> login(String password) async {
    final data = await _send(
      'POST',
      '/api/auth/login',
      body: <String, dynamic>{'password': password},
      auth: false,
    );
    final token = data is Map ? (data['token'] ?? '').toString() : '';
    if (token.isEmpty) {
      throw const DidaDiaryApiException('服务没有返回登录凭证，请确认部署版本');
    }
    return token;
  }

  /// 校验已保存的 token 是否仍有效。
  Future<void> validateToken() async {
    await _send('GET', '/api/auth/validate');
  }

  /// 时光锁：用 DIARY_PASS 解锁日记列表。
  Future<void> verifyList(String password) async {
    await _send(
      'POST',
      '/api/diaries/verify-list',
      body: <String, dynamic>{'password': password},
    );
  }

  Future<DiaryPage> fetchDiaries({
    String? q,
    String? startDate,
    String? endDate,
    int page = 1,
    int limit = 10,
  }) async {
    final query = <String, String>{
      'page': '$page',
      'limit': '$limit',
    };
    if (q != null && q.trim().isNotEmpty) query['q'] = q.trim();
    if (startDate != null && startDate.isNotEmpty) {
      query['startDate'] = startDate;
    }
    if (endDate != null && endDate.isNotEmpty) query['endDate'] = endDate;
    final data = await _send('GET', '/api/diaries', query: query);
    return DiaryPage.fromJson(_asMap(data));
  }

  Future<DiaryEntry?> fetchDiary(String id) async {
    final data = await _send('GET', '/api/diaries/$id');
    if (data == null) return null;
    return DiaryEntry.fromJson(_asMap(data));
  }

  Future<DiaryEntry?> createDiary({
    required String title,
    required String content,
    required bool isMarkdown,
    required List<String> tags,
    required List<String> categories,
    required String date,
    bool isLocked = true,
  }) async {
    final data = await _send(
      'POST',
      '/api/diaries',
      body: <String, dynamic>{
        'title': title,
        'content': content,
        'isMarkdown': isMarkdown,
        'tags': tags,
        'categories': categories,
        'date': date,
        'isLocked': isLocked,
      },
    );
    return data == null ? null : DiaryEntry.fromJson(_asMap(data));
  }

  Future<DiaryEntry?> updateDiary(
      String id, Map<String, dynamic> updates) async {
    final data = await _send('PUT', '/api/diaries/$id', body: updates);
    return data == null ? null : DiaryEntry.fromJson(_asMap(data));
  }

  Future<void> deleteDiary(String id) async {
    await _send('DELETE', '/api/diaries/$id');
  }

  /// V2：拉取服务端提供的 AI 润色风格列表（6 种预设）。
  Future<List<PolishStyle>> fetchPolishStyles() async {
    final data = await _send('GET', '/api/polish-styles');
    if (data is! List) return const <PolishStyle>[];
    return data
        .whereType<Map>()
        .map((e) => PolishStyle.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// V2：AI 润色正文。二选一传 styleId（预设风格）或 customSystemPrompt（自定义提示词）。
  /// 服务端要求正文不超过 5000 字，且需已在 Cloudflare 绑定 AI 能力。
  Future<PolishResult> polish({
    required String content,
    String? styleId,
    String? customSystemPrompt,
  }) async {
    final payload = <String, dynamic>{'content': content};
    if (customSystemPrompt != null && customSystemPrompt.trim().isNotEmpty) {
      payload['customSystemPrompt'] = customSystemPrompt.trim();
    } else if (styleId != null && styleId.isNotEmpty) {
      payload['styleId'] = styleId;
    }
    final data = await _send('POST', '/api/polish', body: payload);
    return PolishResult.fromJson(_asMap(data));
  }

  /// V2：导出全部日记（JSON 数组，用于本地备份）。
  Future<List<DiaryEntry>> exportDiaries() async {
    final data = await _send('GET', '/api/diaries-export');
    if (data is! List) return const <DiaryEntry>[];
    return data
        .whereType<Map>()
        .map((e) => DiaryEntry.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// V2：从备份文件恢复日记。注意服务端该接口直接接收 JSON 数组，不做 {success,data} 包装。
  Future<int> importDiaries(List<DiaryEntry> items) async {
    final payload = items.map((e) => e.toJson()).toList();
    final data = await _send('POST', '/api/diaries/import', body: payload);
    final count = _asMap(data)['count'];
    return count is num ? count.toInt() : items.length;
  }

  // ── 底层请求 ──────────────────────────────────────────────────────
  Future<dynamic> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool auth = true,
  }) async {
    final uri = Uri.parse('$baseUrl$path').replace(
      queryParameters: query == null || query.isEmpty ? null : query,
    );
    final headers = <String, String>{'Accept': 'application/json'};
    List<int>? bytes;
    if (body != null) {
      headers['Content-Type'] = 'application/json';
      bytes = utf8.encode(jsonEncode(body));
    }
    if (auth && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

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
      throw const DidaDiaryApiException('连不上服务，请检查域名和部署状态');
    } on TimeoutException {
      throw const DidaDiaryApiException('连接超时，请稍后重试');
    }
    final raw = await utf8.decoder.bind(response).join();
    final parsed = _tryJson(raw);
    final map = parsed is Map<String, dynamic> ? parsed : <String, dynamic>{};
    final code = response.statusCode;
    final errorText = _message(map['error'], '');

    final unauthorized = code == 401 ||
        errorText.contains('登录已过期') ||
        errorText.contains('未授权访问');
    if (unauthorized) {
      throw DidaDiaryApiException(
        errorText.isEmpty ? '登录已过期' : errorText,
        statusCode: code,
        isUnauthorized: true,
      );
    }
    if (code < 200 || code >= 300) {
      throw DidaDiaryApiException(
        errorText.isEmpty ? '请求失败（$code）' : errorText,
        statusCode: code,
      );
    }
    if (map['success'] == false) {
      throw DidaDiaryApiException(
        errorText.isEmpty ? '请求失败' : errorText,
        statusCode: code,
      );
    }
    return map['data'];
  }

  static dynamic _tryJson(String raw) {
    if (raw.isEmpty) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  static String _message(dynamic value, String fallback) {
    final text = value?.toString() ?? '';
    return text.isNotEmpty ? text : fallback;
  }
}

/// API 异常：带状态码与是否 401，页面据此决定提示还是跳登录。
class DidaDiaryApiException implements Exception {
  final String message;
  final int? statusCode;
  final bool isUnauthorized;

  const DidaDiaryApiException(
    this.message, {
    this.statusCode,
    this.isUnauthorized = false,
  });

  @override
  String toString() => message;
}

Map<String, dynamic> _asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return <String, dynamic>{};
}
