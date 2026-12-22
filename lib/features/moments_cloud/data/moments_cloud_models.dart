import 'dart:convert';

/// moments-workers 云端瞬间：数据模型。
///
/// 字段与开源项目后端 D1 表 / API 返回保持一致：
///  - users：id / account / name / role / extra_data
///  - records：id / creator_id / content_text / content_media / extra_data
/// 服务端把 content_media、extra_data 存成 JSON 字符串，这里统一解析成对象。

/// 登录用户。
class MomentUser {
  final int id;
  final String account;
  final String name;
  final String role;
  final Map<String, dynamic> extraData;

  const MomentUser({
    required this.id,
    required this.account,
    required this.name,
    required this.role,
    this.extraData = const <String, dynamic>{},
  });

  bool get isAdmin => role == 'admin';

  String? get avatar {
    final value = extraData['avatar'];
    return value is String && value.isNotEmpty ? value : null;
  }

  factory MomentUser.fromJson(Map<String, dynamic> json) {
    return MomentUser(
      id: _asInt(json['id']),
      account: (json['account'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      role: (json['role'] ?? 'normal').toString(),
      extraData: _asMap(json['extra_data']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'account': account,
        'name': name,
        'role': role,
        'extra_data': extraData,
      };
}

/// 一条媒体（图片或视频），来自上传接口返回值。
class MomentMedia {
  final String key;
  final String url;
  final String? thumbnailUrl;
  final String type;

  const MomentMedia({
    required this.key,
    required this.url,
    this.thumbnailUrl,
    this.type = 'image',
  });

  bool get isVideo => type == 'video';

  factory MomentMedia.fromJson(Map<String, dynamic> json) {
    final key = (json['key'] ?? '').toString();
    final url = (json['url'] ?? '').toString();
    final mime = (json['mimeType'] ?? json['mime_type'] ?? '').toString();
    final type = (json['type'] ?? '').toString();
    return MomentMedia(
      key: key,
      // 兼容只存了 key 的旧数据：拼成服务端公开文件地址。
      url: url.isNotEmpty ? url : (key.isNotEmpty ? '/api/file/$key' : ''),
      thumbnailUrl: json['thumbnailUrl'] is String
          ? json['thumbnailUrl'] as String
          : null,
      type: type.isNotEmpty
          ? type
          : (mime.startsWith('video/') ? 'video' : 'image'),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'key': key,
        'url': url,
        'thumbnailUrl': thumbnailUrl,
        'type': type,
      };
}

/// 点赞记录。
class MomentLike {
  final int userId;
  final String userName;
  final String timestamp;

  const MomentLike({
    required this.userId,
    required this.userName,
    required this.timestamp,
  });

  factory MomentLike.fromJson(Map<String, dynamic> json) {
    return MomentLike(
      userId: _asInt(json['userId']),
      userName: (json['userName'] ?? '').toString(),
      timestamp: (json['timestamp'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'userId': userId,
        'userName': userName,
        'timestamp': timestamp,
      };
}

/// 评论。
class MomentComment {
  final dynamic id;
  final int userId;
  final String userName;
  final String content;
  final String timestamp;
  final String? avatar;

  const MomentComment({
    required this.id,
    required this.userId,
    required this.userName,
    required this.content,
    required this.timestamp,
    this.avatar,
  });

  factory MomentComment.fromJson(Map<String, dynamic> json) {
    return MomentComment(
      id: json['id'],
      userId: _asInt(json['userId']),
      userName: (json['userName'] ?? '').toString(),
      content: (json['content'] ?? '').toString(),
      timestamp: (json['timestamp'] ?? '').toString(),
      avatar: json['avatar'] is String ? json['avatar'] as String : null,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'userId': userId,
        'userName': userName,
        'content': content,
        'timestamp': timestamp,
        'avatar': avatar,
      };
}

/// 一条瞬间记录。
class MomentRecord {
  final int id;
  final int creatorId;
  final String creatorName;
  final String creatorAccount;
  final String contentText;
  final List<MomentMedia> medias;
  final Map<String, dynamic> extraData;
  final String createdAt;
  final String updatedAt;

  const MomentRecord({
    required this.id,
    required this.creatorId,
    required this.creatorName,
    required this.creatorAccount,
    required this.contentText,
    required this.medias,
    required this.extraData,
    required this.createdAt,
    required this.updatedAt,
  });

  List<MomentLike> get likes {
    final raw = extraData['likes'];
    if (raw is! List) return const <MomentLike>[];
    return raw
        .whereType<Map>()
        .map((e) => MomentLike.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  List<MomentComment> get comments {
    final raw = extraData['comments'];
    if (raw is! List) return const <MomentComment>[];
    return raw
        .whereType<Map>()
        .map((e) => MomentComment.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  bool likedBy(int userId) => likes.any((like) => like.userId == userId);

  /// 发布瞬间时写入 extra_data.avatar 的创建者头像。
  /// 记录列表接口不返回用户表头像，只能从记录自带的 extra_data 取。
  String? get creatorAvatar {
    final value = extraData['avatar'];
    return value is String && value.isNotEmpty ? value : null;
  }

  /// 本地乐观更新用：只替换 extra_data，其余字段保持不变。
  MomentRecord copyWithExtra(Map<String, dynamic> extra) {
    return MomentRecord(
      id: id,
      creatorId: creatorId,
      creatorName: creatorName,
      creatorAccount: creatorAccount,
      contentText: contentText,
      medias: medias,
      extraData: extra,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  factory MomentRecord.fromJson(Map<String, dynamic> json) {
    return MomentRecord(
      id: _asInt(json['id']),
      creatorId: _asInt(json['creator_id']),
      creatorName: (json['creator_name'] ?? '').toString(),
      creatorAccount: (json['creator_account'] ?? '').toString(),
      contentText: (json['content_text'] ?? '').toString(),
      medias: _parseMedias(json['content_media']),
      extraData: _asMap(json['extra_data']),
      createdAt: (json['created_at'] ?? '').toString(),
      updatedAt: (json['updated_at'] ?? '').toString(),
    );
  }
}

/// 分页结果。
class MomentPage {
  final List<MomentRecord> records;
  final int page;
  final int limit;
  final int total;
  final int pages;

  const MomentPage({
    required this.records,
    required this.page,
    required this.limit,
    required this.total,
    required this.pages,
  });

  bool get hasMore => page < pages;

  factory MomentPage.fromJson(Map<String, dynamic> json) {
    final rawRecords = json['records'];
    final pagination = _asMap(json['pagination']);
    return MomentPage(
      records: rawRecords is List
          ? rawRecords
              .whereType<Map>()
              .map((e) => MomentRecord.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const <MomentRecord>[],
      page: _asInt(pagination['page']),
      limit: _asInt(pagination['limit']),
      total: _asInt(pagination['total']),
      pages: _asInt(pagination['pages']),
    );
  }
}

/// 上传接口返回的文件信息。
class MomentUploadedFile {
  final String url;
  final String? thumbnailUrl;
  final String key;
  final String type;

  const MomentUploadedFile({
    required this.url,
    required this.thumbnailUrl,
    required this.key,
    required this.type,
  });

  MomentMedia toMedia() => MomentMedia(
        key: key,
        url: url,
        thumbnailUrl: thumbnailUrl,
        type: type,
      );

  factory MomentUploadedFile.fromJson(Map<String, dynamic> json) {
    final mime = (json['mimeType'] ?? '').toString();
    return MomentUploadedFile(
      url: (json['url'] ?? '').toString(),
      thumbnailUrl: json['thumbnailUrl'] is String
          ? json['thumbnailUrl'] as String
          : null,
      key: (json['key'] ?? '').toString(),
      type: mime.startsWith('video/') ? 'video' : 'image',
    );
  }
}

// ── 解析小工具 ─────────────────────────────────────────────────────
int _asInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}

Map<String, dynamic> _asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  if (value is String && value.isNotEmpty) {
    try {
      return _asMap(jsonDecode(value));
    } catch (_) {
      return <String, dynamic>{};
    }
  }
  return <String, dynamic>{};
}

List<MomentMedia> _parseMedias(dynamic value) {
  final parsed = _asList(value);
  return parsed
      .whereType<Map>()
      .map((e) => MomentMedia.fromJson(Map<String, dynamic>.from(e)))
      .toList();
}

List<dynamic> _asList(dynamic value) {
  if (value is List) return value;
  if (value is String && value.isNotEmpty) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is List) return decoded;
    } catch (_) {
      // 非法 JSON 当作没有媒体。
    }
  }
  return const <dynamic>[];
}
