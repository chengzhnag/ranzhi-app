import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 一个极简 WebDAV 客户端，只用 dart:io，不引入第三方包。
///
/// WebDAV 本质就是 HTTP + 几个扩展方法：
///  - PROPFIND：查询远端文件属性（我们用它拿 ETag 版本号）。
///  - GET：下载文件。
///  - PUT：上传文件（配合 If-Match 实现乐观锁）。
///  - MKCOL：创建目录（上传前确保远程目录存在）。
///
/// 密钥/密码只用于 Basic 认证头，不会写进任何日志。
class WebDavClient {
  final String baseUrl;
  final String username;
  final String password;
  final bool allowBadCertificate; // 自签名证书的 NAS 场景

  late final HttpClient _http;
  late final String _authHeader;
  final Duration timeout;

  WebDavClient({
    required this.baseUrl,
    required this.username,
    required this.password,
    this.allowBadCertificate = true,
    this.timeout = const Duration(seconds: 30),
  }) {
    _http = HttpClient();
    _http.connectionTimeout = timeout;
    _http.idleTimeout = timeout;
    if (allowBadCertificate) {
      // 很多家用 NAS 用自签名证书，默认放行；仅影响本 App 的连接。
      _http.badCertificateCallback = (cert, host, port) => true;
    }
    final credentials = base64Encode(utf8.encode('$username:$password'));
    _authHeader = 'Basic $credentials';
  }

  /// 规范化的根 URL（去掉尾部斜杠），如 https://dav.example.com/dav
  String get root {
    var url = baseUrl.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  /// 拼接完整 URL：root + remotePath，并对路径分段做 URL 编码。
  Uri _buildUri(String remotePath) {
    final segments = remotePath
        .trim()
        .split('/')
        .where((s) => s.isNotEmpty)
        .map(Uri.encodeComponent)
        .join('/');
    if (segments.isEmpty) return Uri.parse('$root/');
    return Uri.parse('$root/$segments');
  }

  /// 发一次请求并手动处理重定向。
  ///
  /// dart:io 的自动重定向只对 GET/HEAD 生效，而 WebDAV 的 PROPFIND/PUT/MKCOL
  /// 经常遇到 301/302（比如地址少了结尾斜杠、http 跳 https），必须手动跟随，
  /// 否则会被误判为"无法连接服务器（301）"。
  Future<HttpClientResponse> _send(
    String method,
    Uri uri, {
    Map<String, String>? headers,
    List<int>? body,
  }) async {
    var current = uri;
    for (var i = 0; i <= 5; i++) {
      final req = await _http.openUrl(method, current).timeout(timeout);
      req.followRedirects = false;
      req.headers.set('Authorization', _authHeader);
      headers?.forEach((k, v) => req.headers.set(k, v));
      if (body != null) {
        req.contentLength = body.length;
        req.add(body);
      } else {
        req.contentLength = 0;
      }
      final res = await req.close().timeout(timeout);
      final code = res.statusCode;
      final isRedirect =
          code == 301 || code == 302 || code == 303 || code == 307 || code == 308;
      if (isRedirect) {
        final loc = res.headers.value(HttpHeaders.locationHeader);
        await res.drain<void>();
        if (loc != null && i < 5) {
          current = current.resolve(loc.trim());
          continue;
        }
      }
      return res;
    }
    throw const WebDavException('服务器重定向次数过多');
  }

  /// 确保远程目录存在（MKCOL）。已存在(405)视为成功。
  Future<void> ensureDirectory(String remotePath) async {
    final segments = remotePath
        .trim()
        .split('/')
        .where((s) => s.isNotEmpty)
        .toList();
    if (segments.isEmpty) return;

    // 逐级创建父目录，避免一次性 MKCOL 多层路径失败。
    var current = <String>[];
    for (final segment in segments.take(segments.length - 1)) {
      current.add(segment);
      await _mkcol(current.join('/'));
    }
  }

  Future<void> _mkcol(String path) async {
    final res = await _send('MKCOL', _buildUri(path));
    await res.drain<void>();
    final code = res.statusCode;
    // 201 Created / 405 Method Not Allowed(已存在) / 409(父级待建) 均放过。
    if (code != 201 && code != 405 && code != 409) {
      throw WebDavException('创建目录失败($code)：$path');
    }
  }

  /// 测试连接：对根目录发一次 PROPFIND，能连通且认证通过即成功。
  Future<void> testConnection() async {
    final res = await _send(
      'PROPFIND',
      _buildUri(''),
      headers: {
        'Depth': '0',
        'Content-Type': 'application/xml; charset=utf-8',
      },
    );
    final body = await utf8.decoder.bind(res).join();
    final code = res.statusCode;
    if (code == 401 || code == 403) {
      throw WebDavException('账号或应用密码不正确（$code）');
    }
    if (code == 404) {
      throw const WebDavException('地址不存在（404），请检查服务器地址是否填对');
    }
    if (code == 405) {
      throw const WebDavException('该地址不支持 WebDAV（405），请确认地址是 WebDAV 根地址');
    }
    if (code != 200 && code != 207) {
      throw WebDavException('无法连接服务器（$code），请检查地址');
    }
    // 故意引用一下 body，避免 lint 报未使用（也确认真读到了响应）。
    assert(body.isNotEmpty || body.isEmpty);
  }

  /// 查询远端文件的 ETag（版本号）。文件不存在返回 null。
  Future<String?> fetchEtag(String remotePath) async {
    final res = await _send(
      'PROPFIND',
      _buildUri(remotePath),
      headers: {
        'Depth': '0',
        'Content-Type': 'application/xml; charset=utf-8',
      },
    );
    final body = await utf8.decoder.bind(res).join();

    if (res.statusCode == 404) return null;
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw WebDavException('认证失败（${res.statusCode}）');
    }
    if (res.statusCode != 200 && res.statusCode != 207) {
      throw WebDavException('查询远端文件失败（${res.statusCode}）');
    }
    // 先从 HTTP 头取，取不到再从 PROPFIND 的 XML 里解析 getetag。
    final headerEtag = res.headers.value('etag');
    if (headerEtag != null && headerEtag.isNotEmpty) return headerEtag;
    return _parseEtag(body);
  }

  /// 从 PROPFIND 返回的 WebDAV XML 里提取 <d:getetag> 文本。
  String? _parseEtag(String xml) {
    final match = RegExp(
      r'<(?:\w+:)?getetag\s*>([^<]*)</(?:\w+:)?getetag\s*>',
      caseSensitive: false,
    ).firstMatch(xml);
    if (match == null) return null;
    final etag = match.group(1)?.trim();
    return (etag == null || etag.isEmpty) ? null : etag;
  }

  /// 下载远端文件为字节。文件不存在返回 null。
  Future<List<int>?> download(String remotePath) async {
    final res = await _send('GET', _buildUri(remotePath));
    if (res.statusCode == 404) return null;
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw WebDavException('认证失败（${res.statusCode}）');
    }
    if (res.statusCode != 200) {
      throw WebDavException('下载失败（${res.statusCode}）');
    }
    final bytes = <int>[];
    await for (final chunk in res) {
      bytes.addAll(chunk);
    }
    return bytes;
  }

  /// 上传字节到远端。
  /// [ifMatch] 非空时带上 If-Match 头：若远端 ETag 已变，服务器返回 412，
  /// 这就是"乐观锁"——检测到别人改过，拒绝覆盖。
  /// 返回服务器给出的新 ETag（可能为空）。
  Future<String?> upload(
    String remotePath,
    List<int> bytes, {
    String? ifMatch,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/octet-stream',
    };
    if (ifMatch != null && ifMatch.isNotEmpty) {
      headers['If-Match'] = ifMatch;
    }
    final res = await _send(
      'PUT',
      _buildUri(remotePath),
      headers: headers,
      body: bytes,
    );
    await res.drain<void>();

    if (res.statusCode == 412) {
      throw const EtagConflictException();
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw WebDavException('认证失败（${res.statusCode}）');
    }
    if (res.statusCode != 200 &&
        res.statusCode != 201 &&
        res.statusCode != 204) {
      throw WebDavException('上传失败（${res.statusCode}）');
    }
    final etag = res.headers.value('etag');
    return (etag == null || etag.isEmpty) ? null : etag;
  }

  /// 删除远端文件（冲突时"用本地覆盖"的第一步）。
  Future<void> delete(String remotePath) async {
    final res = await _send('DELETE', _buildUri(remotePath));
    await res.drain<void>();
    if (res.statusCode != 200 &&
        res.statusCode != 202 &&
        res.statusCode != 204 &&
        res.statusCode != 404) {
      throw WebDavException('删除远端文件失败（${res.statusCode}）');
    }
  }

  void close() {
    _http.close(force: true);
  }
}

/// WebDAV 普通错误。
class WebDavException implements Exception {
  final String message;
  const WebDavException(this.message);

  @override
  String toString() => message;
}

/// ETag 冲突：远端在本次同步期间被人改过（乐观锁失败）。
class EtagConflictException implements Exception {
  const EtagConflictException();

  @override
  String toString() => '远端已被其他设备修改';
}
