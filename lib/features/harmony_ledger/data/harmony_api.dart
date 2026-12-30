import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'harmony_models.dart';

/// 礼尚账本（harmony-ledger-workers）REST 客户端。
///
/// 与滴答日记 / 云端瞬间一样只用 dart:io 的 HttpClient，不引入额外网络包。
/// 服务端所有业务接口均返回 {success, data, error}，并需要
/// Authorization: Bearer <JWT>（登录/注册签发，7 天有效）。
/// 这里负责拆包、规范化域名、超时与错误文案。
class HarmonyApi {
  final String baseUrl;
  final String token;
  final Duration timeout;

  late final HttpClient _http;

  HarmonyApi({
    required String baseUrl,
    this.token = '',
    this.timeout = const Duration(seconds: 20),
  }) : baseUrl = normalizeBaseUrl(baseUrl) {
    _http = HttpClient()
      ..connectionTimeout = timeout
      ..idleTimeout = timeout;
  }

  void close() => _http.close(force: true);

  /// 把用户输入的地址规范化：自动补 https://、去尾部斜杠、拒绝非法地址。
  static String normalizeBaseUrl(String raw) {
    var text = raw.trim();
    if (text.isEmpty) throw const HarmonyApiException('请输入礼尚服务地址');
    if (!text.contains('://')) text = 'https://$text';
    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty) {
      throw const HarmonyApiException('服务地址格式不正确，请检查后重试');
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw const HarmonyApiException('只支持 http 或 https 地址');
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

  Future<HarmonySession> login({
    required String email,
    required String password,
  }) async {
    final data = await _send(
      'POST',
      '/api/auth/login',
      body: <String, dynamic>{'email': email.trim(), 'password': password},
      auth: false,
    );
    final session = HarmonySession.fromJson(_asMap(data));
    if (session.token.isEmpty) {
      throw const HarmonyApiException('服务没有返回登录凭证，请确认部署版本');
    }
    return session;
  }

  Future<HarmonySession> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final data = await _send(
      'POST',
      '/api/auth/register',
      body: <String, dynamic>{
        'name': name.trim(),
        'email': email.trim(),
        'password': password,
      },
      auth: false,
    );
    final session = HarmonySession.fromJson(_asMap(data));
    if (session.token.isEmpty) {
      throw const HarmonyApiException('服务没有返回登录凭证，请确认部署版本');
    }
    return session;
  }

  Future<HarmonySummary> fetchSummary(String familyId) async {
    final data = await _send(
      'GET',
      '/api/stats/summary',
      query: <String, String>{'familyId': familyId},
    );
    return HarmonySummary.fromJson(_asMap(data));
  }

  Future<HarmonyDetailedStats> fetchDetailed(String familyId) async {
    final data = await _send(
      'GET',
      '/api/stats/detailed',
      query: <String, String>{'familyId': familyId},
    );
    return HarmonyDetailedStats.fromJson(_asMap(data));
  }

  Future<List<HarmonyReminder>> fetchReminders(String familyId) async {
    final data = await _send(
      'GET',
      '/api/stats/reminders',
      query: <String, String>{'familyId': familyId},
    );
    if (data is! List) return const <HarmonyReminder>[];
    return data
        .whereType<Map>()
        .map((e) => HarmonyReminder.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<HarmonyRecordPage> fetchRecords(
    String familyId, {
    String? ledgerId,
    String? query,
    HarmonyType? type,
    int page = 1,
    int limit = 30,
  }) async {
    final params = <String, String>{
      'familyId': familyId,
      'page': '$page',
      'limit': '$limit',
    };
    if (ledgerId != null) params['ledgerId'] = ledgerId;
    if (query != null && query.trim().isNotEmpty) params['query'] = query.trim();
    final data = await _send('GET', '/api/records', query: params);
    // 兼容旧版直接返回数组的部署。
    if (data is List) {
      final items = data
          .whereType<Map>()
          .map((e) => HarmonyRecord.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      return HarmonyRecordPage(
        records: _filterType(items, type),
        total: items.length,
        page: 1,
        limit: items.isEmpty ? limit : items.length,
        totalPages: 1,
      );
    }
    final result = HarmonyRecordPage.fromJson(_asMap(data));
    if (type == null) return result;
    return HarmonyRecordPage(
      records: _filterType(result.records, type),
      total: result.total,
      page: result.page,
      limit: result.limit,
      totalPages: result.totalPages,
    );
  }

  Future<HarmonyRecordPage> fetchTimeline(
    String familyId, {
    String? ledgerId,
    int page = 1,
    int limit = 30,
  }) async {
    final params = <String, String>{
      'familyId': familyId,
      'page': '$page',
      'limit': '$limit',
    };
    if (ledgerId != null) params['ledgerId'] = ledgerId;
    final data = await _send('GET', '/api/records/timeline', query: params);
    if (data is List) {
      final items = data
          .whereType<Map>()
          .map((e) => HarmonyRecord.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      return HarmonyRecordPage(records: items, total: items.length, limit: limit);
    }
    return HarmonyRecordPage.fromJson(_asMap(data));
  }

  Future<List<HarmonyRecord>> fetchByContact(
    String familyId,
    String contactId,
  ) async {
    final data = await _send(
      'GET',
      '/api/records/by-contact/$contactId',
      query: <String, String>{'familyId': familyId},
    );
    if (data is! List) return const <HarmonyRecord>[];
    return data
        .whereType<Map>()
        .map((e) => HarmonyRecord.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<String> createRecord(HarmonyRecord record) async {
    final data = await _send(
      'POST',
      '/api/records',
      body: record.toCreateBody(record.familyId),
    );
    final id = _asMap(data)['id']?.toString() ?? '';
    if (id.isEmpty) throw const HarmonyApiException('保存记录失败：服务未返回记录编号');
    return id;
  }

  Future<void> patchRecord(String id, Map<String, dynamic> updates) async {
    await _send('PATCH', '/api/records/$id', body: updates);
  }

  Future<void> deleteRecord(String id) async {
    await _send('DELETE', '/api/records/$id');
  }

  Future<List<HarmonyLedger>> fetchLedgers(String familyId) async {
    final data = await _send(
      'GET',
      '/api/ledgers',
      query: <String, String>{'familyId': familyId},
    );
    if (data is! List) return const <HarmonyLedger>[];
    return data
        .whereType<Map>()
        .map((e) => HarmonyLedger.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<String> createLedger(HarmonyLedger ledger) async {
    final data = await _send(
      'POST',
      '/api/ledgers',
      body: ledger.toCreateBody(ledger.familyId),
    );
    final id = _asMap(data)['id']?.toString() ?? '';
    if (id.isEmpty) throw const HarmonyApiException('创建礼簿失败：服务未返回编号');
    return id;
  }

  Future<void> patchLedger(String id, Map<String, dynamic> updates) async {
    await _send('PATCH', '/api/ledgers/$id', body: updates);
  }

  Future<void> deleteLedger(String id) async {
    await _send('DELETE', '/api/ledgers/$id');
  }

  Future<List<HarmonyContact>> fetchContacts(
    String familyId, {
    String query = '',
  }) async {
    final params = <String, String>{'familyId': familyId};
    if (query.trim().isNotEmpty) params['q'] = query.trim();
    final data = await _send('GET', '/api/contacts/search', query: params);
    if (data is! List) return const <HarmonyContact>[];
    return data
        .whereType<Map>()
        .map((e) => HarmonyContact.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<String> createContact({
    required String familyId,
    required String name,
    String remarks = '',
  }) async {
    final data = await _send(
      'POST',
      '/api/contacts',
      body: <String, dynamic>{
        'familyId': familyId,
        'name': name.trim(),
        'remarks': remarks.trim(),
      },
    );
    return _asMap(data)['id']?.toString() ?? '';
  }

  /// 编辑联系人姓名与备注（V3）。
  Future<void> patchContact(String id, Map<String, dynamic> updates) async {
    await _send('PATCH', '/api/contacts/$id', body: updates);
  }

  /// 删除联系人（V3）；服务端保留已有礼金记录，仅解除关联。
  Future<void> deleteContact(String id) async {
    await _send('DELETE', '/api/contacts/$id');
  }

  // ── 家庭协作（V2） ──────────────────────────────────────────────

  Future<List<HarmonyFamilySummary>> fetchFamilies(String userId) async {
    final data = await _send(
      'GET',
      '/api/user/families',
      query: <String, String>{'userId': userId},
    );
    if (data is! List) return const <HarmonyFamilySummary>[];
    return data
        .whereType<Map>()
        .map((e) => HarmonyFamilySummary.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<HarmonyFamilyInfo> fetchFamilyInfo(String familyId) async {
    final data = await _send(
      'GET',
      '/api/family/info',
      query: <String, String>{'familyId': familyId},
    );
    return HarmonyFamilyInfo.fromJson(_asMap(data));
  }

  Future<HarmonySession> switchFamily(String familyId) async {
    final data = await _send(
      'POST',
      '/api/family/switch',
      body: <String, dynamic>{'familyId': familyId},
    );
    return HarmonySession.fromJson(_asMap(data));
  }

  Future<HarmonySession> joinFamily(String inviteCode) async {
    final data = await _send(
      'POST',
      '/api/family/join',
      body: <String, dynamic>{'inviteCode': inviteCode.trim()},
    );
    return HarmonySession.fromJson(_asMap(data));
  }

  Future<HarmonySession> leaveFamily(String familyId) async {
    final data = await _send('POST', '/api/family/leave/$familyId');
    return HarmonySession.fromJson(_asMap(data));
  }

  static List<HarmonyRecord> _filterType(
    List<HarmonyRecord> records,
    HarmonyType? type,
  ) =>
      type == null
          ? records
          : records.where((r) => r.type == type).toList();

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
      throw const HarmonyApiException('连不上礼尚服务，请检查地址与网络');
    } on TimeoutException {
      throw const HarmonyApiException('连接超时，请稍后重试');
    }
    final raw = await utf8.decoder.bind(response).join();
    final parsed = _tryJson(raw);
    final map = parsed is Map<String, dynamic> ? parsed : <String, dynamic>{};
    final code = response.statusCode;
    final errorText = _message(map['error'], '');

    final unauthorized = code == 401 ||
        code == 403 ||
        errorText.contains('登录已过期') ||
        errorText.contains('未授权') ||
        errorText.contains('无权');
    if (unauthorized) {
      throw HarmonyApiException(
        errorText.isEmpty ? '登录已过期，请重新登录' : errorText,
        statusCode: code,
        isUnauthorized: true,
      );
    }
    if (code < 200 || code >= 300) {
      throw HarmonyApiException(
        errorText.isEmpty ? '请求失败（$code）' : errorText,
        statusCode: code,
      );
    }
    if (map['success'] == false) {
      throw HarmonyApiException(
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

/// API 异常：带状态码与是否登录失效，页面据此决定提示还是回登录页。
class HarmonyApiException implements Exception {
  final String message;
  final int? statusCode;
  final bool isUnauthorized;

  const HarmonyApiException(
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
