import 'dart:math';

/// 生成模块内用的 id。
String newCastId(String prefix) {
  final r = Random();
  return '$prefix-${DateTime.now().microsecondsSinceEpoch}-${r.nextInt(0x7fffffff)}';
}

/// 把毫秒时长格式化为 `mm:ss` 或 `h:mm:ss`。
String formatCastDuration(int ms) {
  if (ms <= 0) return '00:00';
  final totalSec = (ms / 1000).round();
  final h = totalSec ~/ 3600;
  final m = (totalSec % 3600) ~/ 60;
  final s = totalSec % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  if (h > 0) return '$h:${two(m)}:${two(s)}';
  return '${two(m)}:${two(s)}';
}

/// 把字节数格式化为可读大小。
String formatCastSize(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '${bytes}B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)}GB';
}

/// 按扩展名推断视频 MIME 类型（DLNA 播放协议用）。
String castMimeForName(String name) {
  final lower = name.toLowerCase();
  final dot = lower.lastIndexOf('.');
  final ext = dot < 0 ? '' : lower.substring(dot + 1);
  switch (ext) {
    case 'mp4':
    case 'm4v':
      return 'video/mp4';
    case 'mov':
      return 'video/quicktime';
    case 'mkv':
      return 'video/x-matroska';
    case 'webm':
      return 'video/webm';
    case 'avi':
      return 'video/x-msvideo';
    case '3gp':
      return 'video/3gpp';
    case 'ts':
      return 'video/mp2t';
    default:
      return 'video/mp4';
  }
}

/// 待播视频（来自手机本地选择器，带持久读取权限的 content:// 地址）。
class CastVideoItem {
  final String id;
  final String uri;
  final String name;
  final int sizeBytes;
  final int durationMs;

  const CastVideoItem({
    required this.id,
    required this.uri,
    required this.name,
    this.sizeBytes = 0,
    this.durationMs = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'uri': uri,
        'name': name,
        'sizeBytes': sizeBytes,
        'durationMs': durationMs,
      };

  factory CastVideoItem.fromJson(Map<String, dynamic> json) {
    return CastVideoItem(
      id: (json['id'] ?? '').toString(),
      uri: (json['uri'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      sizeBytes:
          (json['sizeBytes'] is num) ? (json['sizeBytes'] as num).toInt() : 0,
      durationMs:
          (json['durationMs'] is num) ? (json['durationMs'] as num).toInt() : 0,
    );
  }
}

/// 已选广告（来源：本地视频或 WebDAV 素材库）。
class CastAdItem {
  final String id;
  final String title;
  final String source; // 'local' | 'webdav'
  final String uri; // 本地文件路径（WebDAV 素材）或 content:// 地址（本地视频）
  final int durationMs;
  final int sizeBytes;
  final String? libraryId;

  const CastAdItem({
    required this.id,
    required this.title,
    required this.source,
    required this.uri,
    this.durationMs = 0,
    this.sizeBytes = 0,
    this.libraryId,
  });

  bool get isWebDav => source == 'webdav';

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'source': source,
        'uri': uri,
        'durationMs': durationMs,
        'sizeBytes': sizeBytes,
        if (libraryId != null) 'libraryId': libraryId,
      };

  factory CastAdItem.fromJson(Map<String, dynamic> json) {
    return CastAdItem(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      source: (json['source'] ?? 'local').toString(),
      uri: (json['uri'] ?? '').toString(),
      durationMs:
          (json['durationMs'] is num) ? (json['durationMs'] as num).toInt() : 0,
      sizeBytes:
          (json['sizeBytes'] is num) ? (json['sizeBytes'] as num).toInt() : 0,
      libraryId: json['libraryId']?.toString(),
    );
  }
}

/// WebDAV 下载到手机「广告素材库」里的一个视频。
class CastLibraryItem {
  final String id;
  final String title;
  final String fileName; // 存在素材库目录里的文件名
  final String path; // 素材库文件完整路径
  final String remotePath; // WebDAV 上的相对路径
  final int sizeBytes;
  final int durationMs;
  final int remoteModifiedMs;

  const CastLibraryItem({
    required this.id,
    required this.title,
    required this.fileName,
    required this.path,
    required this.remotePath,
    this.sizeBytes = 0,
    this.durationMs = 0,
    this.remoteModifiedMs = 0,
  });

  CastLibraryItem copyWith({
    String? path,
    int? sizeBytes,
    int? durationMs,
    int? remoteModifiedMs,
  }) {
    return CastLibraryItem(
      id: id,
      title: title,
      fileName: fileName,
      path: path ?? this.path,
      remotePath: remotePath,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      durationMs: durationMs ?? this.durationMs,
      remoteModifiedMs: remoteModifiedMs ?? this.remoteModifiedMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'fileName': fileName,
        'path': path,
        'remotePath': remotePath,
        'sizeBytes': sizeBytes,
        'durationMs': durationMs,
        'remoteModifiedMs': remoteModifiedMs,
      };

  factory CastLibraryItem.fromJson(Map<String, dynamic> json) {
    return CastLibraryItem(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      fileName: (json['fileName'] ?? '').toString(),
      path: (json['path'] ?? '').toString(),
      remotePath: (json['remotePath'] ?? '').toString(),
      sizeBytes:
          (json['sizeBytes'] is num) ? (json['sizeBytes'] as num).toInt() : 0,
      durationMs:
          (json['durationMs'] is num) ? (json['durationMs'] as num).toInt() : 0,
      remoteModifiedMs: (json['remoteModifiedMs'] is num)
          ? (json['remoteModifiedMs'] as num).toInt()
          : 0,
    );
  }
}

/// 局域网里发现的一台 DLNA 电视 / 盒子。
class CastDevice {
  final String id;
  final String name;
  final String model;
  final String controlUrl;

  const CastDevice({
    required this.id,
    required this.name,
    this.model = '',
    required this.controlUrl,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'model': model,
        'controlUrl': controlUrl,
      };

  factory CastDevice.fromJson(Map<String, dynamic> json) {
    return CastDevice(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      model: (json['model'] ?? '').toString(),
      controlUrl: (json['controlUrl'] ?? '').toString(),
    );
  }
}

/// 电视当前播放位置与状态（UPnP GetPositionInfo / GetTransportInfo 汇总）。
class CastPlaybackPosition {
  final int positionMs;
  final int durationMs;
  final String state; // PLAYING / PAUSED_PLAYBACK / STOPPED / ...

  const CastPlaybackPosition({
    this.positionMs = 0,
    this.durationMs = 0,
    this.state = '',
  });
}
