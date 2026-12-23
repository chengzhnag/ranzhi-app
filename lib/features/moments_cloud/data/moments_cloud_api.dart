import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'moments_cloud_models.dart';

/// moments-workers 服务的极简 REST 客户端。
///
/// 只用 dart:io 的 HttpClient，和项目里 WebDAV 客户端一个路子，不引入额外网络包。
/// 服务端认证：登录接口通过 Set-Cookie 返回 HttpOnly token；这里提取出来，
/// 后续请求统一带 Authorization: Bearer <token>（服务端 authMiddleware 明确支持）。
class MomentsCloudApi {
  final String baseUrl;
  final String token;
  final Duration timeout;

  late final HttpClient _http;

  /// 登录/初始化管理员成功后，服务端只在 Set-Cookie 里给 token，这里暴露出来供 App 保存。
  String? issuedToken;

  MomentsCloudApi({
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
    if (text.isEmpty) throw const MomentsCloudApiException('请输入服务域名');
    if (!text.contains('://')) text = 'https://$text';
    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty) {
      throw const MomentsCloudApiException('域名格式不正确，请检查后重试');
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw const MomentsCloudApiException('只支持 http 或 https 地址');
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

  /// 探测服务是否在线。/api/auth/me 未登录会返回 401，这同样说明服务可达。
  Future<void> probe() async {
    try {
      await _send('GET', '/api/auth/me', auth: false);
    } on MomentsCloudApiException catch (e) {
      if (e.isUnauthorized) return;
      rethrow;
    }
  }

  Future<MomentUser> login(String account, String password) async {
    final res = await _send(
      'POST',
      '/api/auth/login',
      body: <String, dynamic>{'account': account, 'password': password},
      auth: false,
    );
    if (res.token == null || res.token!.isEmpty) {
      throw const MomentsCloudApiException('服务没有返回登录凭证，请确认部署版本');
    }
    issuedToken = res.token;
    return MomentUser.fromJson(_asMap(res.data));
  }

  Future<MomentUser> initAdmin(String password, String secret) async {
    final res = await _send(
      'POST',
      '/api/auth/init-admin',
      body: <String, dynamic>{
        'account': 'admin',
        'password': password,
        'secret': secret,
      },
      auth: false,
    );
    if (res.token == null || res.token!.isEmpty) {
      throw const MomentsCloudApiException('服务没有返回登录凭证，请确认部署版本');
    }
    issuedToken = res.token;
    return MomentUser.fromJson(_asMap(res.data));
  }

  Future<MomentUser> me() async {
    final res = await _send('GET', '/api/auth/me');
    return MomentUser.fromJson(_asMap(res.data));
  }

  Future<MomentPage> fetchRecords({int page = 1, int limit = 10}) async {
    final res = await _send(
      'GET',
      '/api/records',
      query: <String, String>{'page': '$page', 'limit': '$limit'},
    );
    return MomentPage.fromJson(_asMap(res.data));
  }

  Future<MomentRecord> fetchRecord(int id) async {
    final res = await _send('GET', '/api/records/$id');
    return MomentRecord.fromJson(_asMap(res.data));
  }

  /// 新建记录：仅管理员可用（服务端限制）。
  Future<MomentRecord> createRecord({
    required int creatorId,
    required String contentText,
    required List<MomentMedia> medias,
  }) async {
    final res = await _send(
      'POST',
      '/api/records',
      body: <String, dynamic>{
        'creator_id': creatorId,
        'content_text': contentText,
        'content_media': medias.map((m) => m.toJson()).toList(),
        'extra_data': <String, dynamic>{
          'likes': <dynamic>[],
          'comments': <dynamic>[],
        },
      },
    );
    return MomentRecord.fromJson(_asMap(res.data));
  }

  /// 点赞/评论走更新 extra_data（服务端没有独立的点赞接口）。
  Future<MomentRecord> updateExtraData(
    int id,
    Map<String, dynamic> extraData,
  ) async {
    final res = await _send(
      'PUT',
      '/api/records/$id',
      body: <String, dynamic>{'extra_data': extraData},
    );
    return MomentRecord.fromJson(_asMap(res.data));
  }

  /// 删除记录：与服务端 records.delete('/:id') 对应，仅管理员可用。
  Future<void> deleteRecord(int id) async {
    await _send('DELETE', '/api/records/$id');
  }

  /// 上传文件：multipart/form-data，字段名 file，与网页版一致。
  Future<MomentUploadedFile> uploadFile(String path) async {
    final bytes = await File(path).readAsBytes();
    final name = path.split(RegExp(r'[\\/]')).last;
    final boundary = '----RanzhiBoundary${DateTime.now().microsecondsSinceEpoch}';
    final body = BytesBuilder(copy: false)
      ..add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="file"; filename="$name"\r\n'
          'Content-Type: ${_guessMime(name)}\r\n'
          '\r\n',
        ),
      )
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));

    final res = await _sendBytes(
      'POST',
      '/api/upload-file',
      body.takeBytes(),
      'multipart/form-data; boundary=$boundary',
    );
    final data = _asMap(res.data);
    if (data['success'] == false) {
      throw MomentsCloudApiException(_message(data['message'], '文件上传失败'));
    }
    return MomentUploadedFile.fromJson(_asMap(data['data']));
  }

  // ── 底层请求 ────────────────────────────────────────────────────
  Future<_ApiResponse> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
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
    return _sendBytes(method, uri.toString(), bytes, null, headers: headers, auth: auth);
  }

  Future<_ApiResponse> _sendBytes(
    String method,
    String target,
    List<int>? body,
    String? contentType, {
    Map<String, String>? headers,
    bool auth = true,
  }) async {
    Uri uri;
    try {
      uri = Uri.parse(target.startsWith('http') ? target : '$baseUrl$target');
    } catch (_) {
      throw const MomentsCloudApiException('服务地址不正确');
    }
    final request = await _http.openUrl(method, uri).timeout(timeout);
    request.followRedirects = true;
    request.maxRedirects = 5;
    final allHeaders = <String, String>{...?headers};
    if (auth && token.isNotEmpty) {
      allHeaders['Authorization'] = 'Bearer $token';
    }
    if (contentType != null) allHeaders['Content-Type'] = contentType;
    allHeaders.forEach((key, value) => request.headers.set(key, value));
    if (body != null) {
      request.contentLength = body.length;
      request.add(body);
    } else {
      request.contentLength = 0;
    }

    late final HttpClientResponse response;
    try {
      response = await request.close().timeout(timeout);
    } on SocketException {
      throw const MomentsCloudApiException('连不上服务，请检查域名和部署状态');
    } on TimeoutException {
      throw const MomentsCloudApiException('连接超时，请稍后重试');
    }
    final raw = await utf8.decoder.bind(response).join();
    final parsed = _tryJson(raw);
    final cookies = response.headers[HttpHeaders.setCookieHeader] ?? const <String>[];
    String? sessionToken;
    for (final cookie in cookies) {
      final match = RegExp(r'(?:^|;\s*)token=([^;]+)').firstMatch(cookie);
      if (match != null) {
        sessionToken = match.group(1);
        break;
      }
    }

    final code = response.statusCode;
    if (code == 401) {
      throw MomentsCloudApiException(
        _apiMessage(parsed),
        statusCode: 401,
        isUnauthorized: true,
      );
    }
    if (code < 200 || code >= 300) {
      throw MomentsCloudApiException(
        _apiMessage(parsed),
        statusCode: code,
      );
    }
    final map = parsed is Map<String, dynamic> ? parsed : <String, dynamic>{};
    if (map['success'] == false) {
      throw MomentsCloudApiException(
        _message(map['error'] is Map ? map['error']['message'] : map['message'], '请求失败'),
        statusCode: code,
      );
    }
    return _ApiResponse(
      data: map['data'],
      token: sessionToken,
      statusCode: code,
    );
  }

  static dynamic _tryJson(String raw) {
    if (raw.isEmpty) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  static String _apiMessage(dynamic parsed) {
    final map = parsed is Map<String, dynamic> ? parsed : <String, dynamic>{};
    final error = map['error'];
    if (error is Map) {
      return _message(error['message'], '请求失败');
    }
    return _message(map['message'], '请求失败');
  }

  static String _message(dynamic value, String fallback) {
    final text = value?.toString() ?? '';
    return text.isNotEmpty ? text : fallback;
  }

  static String _guessMime(String name) {
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    switch (ext) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'gif':
        return 'image/gif';
      case 'webp':
        return 'image/webp';
      case 'heic':
        return 'image/heic';
      case 'mp4':
        return 'video/mp4';
      case 'mov':
        return 'video/quicktime';
      case 'm4v':
        return 'video/x-m4v';
      default:
        return 'application/octet-stream';
    }
  }
}

class _ApiResponse {
  final dynamic data;
  final String? token;
  final int statusCode;

  const _ApiResponse({
    required this.data,
    this.token,
    required this.statusCode,
  });
}

/// API 异常：带状态码和是否 401，页面据此决定是提示还是跳登录。
class MomentsCloudApiException implements Exception {
  final String message;
  final int? statusCode;
  final bool isUnauthorized;

  const MomentsCloudApiException(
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
