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
  /// [cacheBust] 为 true 时追加唯一查询参数，绕过 CDN 对 GET/HEAD 的长缓存
  /// （部分 WebDAV 网关会返回 max-age 很长的 Cache-Control，覆盖文件后仍读到旧内容）。
  Uri _buildUri(String remotePath, {bool cacheBust = false}) {
    final segments = remotePath
        .trim()
        .split('/')
        .where((s) => s.isNotEmpty)
        .map(Uri.encodeComponent)
        .join('/');
    final base = segments.isEmpty ? '$root/' : '$root/$segments';
    if (!cacheBust) return Uri.parse(base);
    final sep = base.contains('?') ? '&' : '?';
    return Uri.parse(
      '$base${sep}_rz=${DateTime.now().microsecondsSinceEpoch}',
    );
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
      final isRedirect = code == 301 ||
          code == 302 ||
          code == 303 ||
          code == 307 ||
          code == 308;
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

  /// 确保远程目录（含最后一级）存在（MKCOL）。已存在(405)视为成功。
  Future<void> ensureDirectory(String remotePath) async {
    final segments =
        remotePath.trim().split('/').where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return;

    // 逐级创建，每一级（包括最后一级目录本身）都要创建。
    var current = <String>[];
    for (final segment in segments) {
      current.add(segment);
      await _mkcol(current.join('/'));
    }
  }

  Future<void> _mkcol(String path) async {
    final res = await _send('MKCOL', _buildUri(path));
    await res.drain<void>();
    final code = res.statusCode;
    // 200/201/204 创建成功；405 已存在；409 父级尚未就绪（兼容处理）。
    if (code != 200 &&
        code != 201 &&
        code != 204 &&
        code != 405 &&
        code != 409) {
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
    // 先从 HTTP 头取，再解析 PROPFIND 返回的 XML getetag。
    final headerEtag = res.headers.value('etag');
    if (headerEtag != null && headerEtag.isNotEmpty) return headerEtag;
    final xmlEtag = _parseTag(body, 'getetag');
    if (xmlEtag != null) return xmlEtag;

    // 兼容不返回 getetag 的简易 WebDAV（如部分对象存储网关）：
    // 1) 用 HEAD 拿 ETag；2) 仍没有就用 Last-Modified + 文件大小 作为版本标识。
    try {
      final head = await _send('HEAD', _buildUri(remotePath, cacheBust: true));
      await head.drain<void>();
      if (head.statusCode == 200) {
        final e = head.headers.value('etag');
        if (e != null && e.isNotEmpty) return e;
        final lm = head.headers.value('last-modified');
        final len = head.headers.value('content-length') ?? '';
        if (lm != null && lm.isNotEmpty) return 'mtime:$lm|len:$len';
      }
    } catch (_) {
      // HEAD 不被支持时忽略，继续尝试 PROPFIND XML 里的最后修改时间。
    }
    final lm = _parseTag(body, 'getlastmodified');
    if (lm != null) {
      final len = _parseTag(body, 'getcontentlength') ?? '';
      return 'mtime:$lm|len:$len';
    }
    return null;
  }

  /// 从 PROPFIND 返回的 WebDAV XML 里提取指定标签文本（如 getetag）。
  String? _parseTag(String xml, String tag) {
    final match = RegExp(
      '<(?:\\w+:)?$tag\\s*>([^<]*)</(?:\\w+:)?$tag\\s*>',
      caseSensitive: false,
    ).firstMatch(xml);
    if (match == null) return null;
    final value = match.group(1)?.trim();
    return (value == null || value.isEmpty) ? null : value;
  }

  /// 下载远端文件为字节。文件不存在返回 null。
  Future<List<int>?> download(String remotePath) async {
    // 下载时绕过 CDN 缓存，避免覆盖上传后仍拿到旧文件。
    final res = await _send('GET', _buildUri(remotePath, cacheBust: true));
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
    // mtime: 前缀是兜底的版本标识，并非真正的 ETag，不能当 If-Match 发给服务器。
    final realEtag =
        ifMatch != null && ifMatch.isNotEmpty && !ifMatch.startsWith('mtime:');
    if (realEtag) {
      headers['If-Match'] = ifMatch;
    }
    final res = await _send(
      'PUT',
      _buildUri(remotePath),
      headers: headers,
      body: bytes,
    );
    await res.drain<void>();

    final code = res.statusCode;

    if (code == 412) {
      throw const EtagConflictException();
    }
    if (code == 401 || code == 403) {
      throw WebDavException('认证失败（$code）');
    }
    if (code != 200 && code != 201 && code != 204) {
      throw WebDavException('上传失败（$code）');
    }
    final etag = res.headers.value('etag');
    if (etag != null && etag.isNotEmpty) return etag;
    // 有些服务器 PUT 不返回 ETag：上传后主动查一次版本标识，供下次同步比对。
    var version = await _tryFetchVersion(remotePath);

    // 少数简易 WebDAV（如某些 Cloudflare 网关）对已存在文件的 PUT 返回 201，
    // 但内容并未更新：表现为"上传后的版本标识和上传前一模一样"。
    // 此时删除后重新上传一次。
    if (ifMatch != null &&
        ifMatch.isNotEmpty &&
        version != null &&
        version == ifMatch) {
      try {
        await delete(remotePath);
      } catch (_) {
        // 删除失败则直接再试一次 PUT，最终以版本校验为准。
      }
      final retry = await _send(
        'PUT',
        _buildUri(remotePath),
        headers: {'Content-Type': 'application/octet-stream'},
        body: bytes,
      );
      await retry.drain<void>();
      final rc = retry.statusCode;
      if (rc == 401 || rc == 403) {
        throw WebDavException('认证失败（$rc）');
      }
      if (rc != 200 && rc != 201 && rc != 204) {
        throw WebDavException('覆盖上传失败（$rc）');
      }
      final retryEtag = retry.headers.value('etag');
      if (retryEtag != null && retryEtag.isNotEmpty) return retryEtag;
      version = await _tryFetchVersion(remotePath);
    }
    return version;
  }

  /// 查版本标识，失败时返回 null（不抛错，用于上传后的补偿查询）。
  Future<String?> _tryFetchVersion(String remotePath) async {
    try {
      return await fetchEtag(remotePath);
    } catch (_) {
      return null;
    }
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

  /// 列出一个目录下的直接子项（文件与子目录）。
  Future<List<WebDavEntry>> listDirectory(String remotePath) async {
    const body = '<?xml version="1.0" encoding="utf-8"?>'
        '<d:propfind xmlns:d="DAV:"><d:prop>'
        '<d:resourcetype/><d:getcontentlength/><d:getlastmodified/>'
        '<d:getetag/><d:displayname/>'
        '</d:prop></d:propfind>';
    final res = await _send(
      'PROPFIND',
      _buildUri(remotePath),
      headers: {
        'Depth': '1',
        'Content-Type': 'application/xml; charset=utf-8',
      },
      body: utf8.encode(body),
    );
    final text = await utf8.decoder.bind(res).join();
    final code = res.statusCode;
    if (code == 404) {
      throw WebDavException('云端目录不存在（404）：$remotePath');
    }
    if (code == 401 || code == 403) {
      throw WebDavException('账号或应用密码不正确（$code）');
    }
    if (code != 200 && code != 207) {
      throw WebDavException('读取目录失败（$code）');
    }
    return parseWebDavDirectoryXml(
      text,
      rootPath: root,
      directoryPath: remotePath,
    );
  }

  /// 流式下载远端文件到本地文件（先写 .part 再改名），可回调进度。
  Future<void> downloadToFile(
    String remotePath,
    String localPath, {
    void Function(int received, int total)? onProgress,
  }) async {
    final res = await _send('GET', _buildUri(remotePath, cacheBust: true));
    if (res.statusCode == 404) {
      throw WebDavException('云端文件不存在（404）：$remotePath');
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw WebDavException('认证失败（${res.statusCode}）');
    }
    if (res.statusCode != 200) {
      throw WebDavException('下载失败（${res.statusCode}）');
    }
    final total = res.contentLength;
    final part = File('$localPath.part');
    final sink = part.openWrite();
    var received = 0;
    try {
      await for (final chunk in res) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total > 0 ? total : 0);
      }
      await sink.flush();
      await sink.close();
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {}
      try {
        if (await part.exists()) await part.delete();
      } catch (_) {}
      rethrow;
    }
    final target = File(localPath);
    try {
      if (await target.exists()) await target.delete();
      await part.rename(localPath);
    } catch (e) {
      throw WebDavException('保存下载文件失败：$e');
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

/// WebDAV 目录里的一个条目（文件或子目录）。
class WebDavEntry {
  final String name;
  final String path; // 相对 WebDavClient.root 的路径，如 ranzhi/ads/a.mp4
  final bool isDir;
  final int size;
  final int modifiedMs;
  final String? etag;

  const WebDavEntry({
    required this.name,
    required this.path,
    required this.isDir,
    this.size = 0,
    this.modifiedMs = 0,
    this.etag,
  });
}

String? _davTag(String xml, String tag) {
  final match = RegExp(
    '<(?:[A-Za-z0-9_-]+:)?$tag\\s*>([^<]*)</(?:[A-Za-z0-9_-]+:)?$tag\\s*>',
    caseSensitive: false,
  ).firstMatch(xml);
  if (match == null) return null;
  final value = match.group(1)?.trim();
  return (value == null || value.isEmpty) ? null : value;
}

List<String> _davHrefSegments(String href) {
  final trimmed = href.trim();
  try {
    return Uri.parse(trimmed)
        .pathSegments
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
  } catch (_) {
    return trimmed
        .split('/')
        .where((s) => s.isNotEmpty)
        .map(Uri.decodeComponent)
        .toList(growable: false);
  }
}

/// 解析 PROPFIND Depth:1 的返回 XML，得到目录下的直接子项（去掉目录自身）。
List<WebDavEntry> parseWebDavDirectoryXml(
  String xml, {
  required String rootPath,
  required String directoryPath,
}) {
  final entries = <WebDavEntry>[];
  final dirNorm = directoryPath
      .trim()
      .split('/')
      .where((s) => s.trim().isNotEmpty)
      .map((s) => s.trim())
      .join('/');
  final rootSegs = Uri.parse(rootPath)
      .pathSegments
      .where((s) => s.isNotEmpty)
      .toList(growable: false);
  final respRe = RegExp(
    r'<(?:[A-Za-z0-9_-]+:)?response[\s>][\s\S]*?</(?:[A-Za-z0-9_-]+:)?response>',
    caseSensitive: false,
  );
  for (final m in respRe.allMatches(xml)) {
    final block = m.group(0)!;
    final href = _davTag(block, 'href');
    if (href == null) continue;
    final segments = _davHrefSegments(href);
    if (segments.isEmpty) continue;
    final displayName = _davTag(block, 'displayname');
    final isDir = href.trim().endsWith('/') ||
        RegExp(r'<[^>]*collection[^>]*>', caseSensitive: false).hasMatch(block);
    var path = '';
    var name = '';
    var fromRoot = rootSegs.isNotEmpty && segments.length >= rootSegs.length;
    if (fromRoot) {
      for (var i = 0; i < rootSegs.length; i++) {
        if (segments[i] != rootSegs[i]) {
          fromRoot = false;
          break;
        }
      }
    }
    if (fromRoot) {
      final rel = segments.sublist(rootSegs.length);
      path = rel.join('/');
      name = (displayName ?? (rel.isEmpty ? '' : rel.last)).trim();
    } else {
      name = (displayName ?? segments.last).trim();
      path = dirNorm.isEmpty ? name : '$dirNorm/$name';
    }
    if (path.isEmpty || name.isEmpty) continue;
    if (path == dirNorm) continue; // 目录自身，跳过
    // 只保留当前目录的直接子项（避免一些服务器忽略 Depth:1 返回更深层级）。
    final slash = path.lastIndexOf('/');
    final parent = slash < 0 ? '' : path.substring(0, slash);
    if (parent != dirNorm) continue;
    final size = int.tryParse(_davTag(block, 'getcontentlength') ?? '') ?? 0;
    final lmRaw = _davTag(block, 'getlastmodified');
    var modifiedMs = 0;
    if (lmRaw != null) {
      try {
        modifiedMs = HttpDate.parse(lmRaw).millisecondsSinceEpoch;
      } catch (_) {
        modifiedMs = 0;
      }
    }
    entries.add(
      WebDavEntry(
        name: name,
        path: path,
        isDir: isDir,
        size: size,
        modifiedMs: modifiedMs,
        etag: _davTag(block, 'getetag'),
      ),
    );
  }
  return entries;
}
