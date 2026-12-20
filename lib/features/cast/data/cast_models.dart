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

/// 内部广告库里的一个广告（来源：手机本地添加或 WebDAV 下载）。
/// 「选择广告」只从广告库里勾选，不再直接引用散落在外的文件。
class CastLibraryItem {
  final String id;
  final String title;
  final String source; // 'local' | 'webdav'
  final String fileName; // WebDAV 素材存在手机里的文件名（本地广告为空）
  final String path; // WebDAV：本地文件完整路径；本地：content:// 地址
  final String remotePath; // WebDAV 上的相对路径（本地广告为空）
  final int sizeBytes;
  final int durationMs;
  final int remoteModifiedMs;

  const CastLibraryItem({
    required this.id,
    required this.title,
    this.source = 'webdav',
    required this.fileName,
    required this.path,
    required this.remotePath,
    this.sizeBytes = 0,
    this.durationMs = 0,
    this.remoteModifiedMs = 0,
  });

  bool get isWebDav => source == 'webdav';
  bool get isLocal => source == 'local';

  CastLibraryItem copyWith({
    String? path,
    int? sizeBytes,
    int? durationMs,
    int? remoteModifiedMs,
  }) {
    return CastLibraryItem(
      id: id,
      title: title,
      source: source,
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
        'source': source,
        'fileName': fileName,
        'path': path,
        'remotePath': remotePath,
        'sizeBytes': sizeBytes,
        'durationMs': durationMs,
        'remoteModifiedMs': remoteModifiedMs,
      };

  factory CastLibraryItem.fromJson(Map<String, dynamic> json) {
    final remotePath = (json['remotePath'] ?? '').toString();
    final rawSource = (json['source'] ?? '').toString();
    final source = rawSource == 'local' || rawSource == 'webdav'
        ? rawSource
        : (remotePath.isEmpty ? 'local' : 'webdav');
    return CastLibraryItem(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      source: source,
      fileName: (json['fileName'] ?? '').toString(),
      path: (json['path'] ?? '').toString(),
      remotePath: remotePath,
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

  /// 电视 RenderingControl 服务的控制地址；为空表示这台电视未声明音量服务。
  /// 音量指令仍走 controlUrl（原生层据此查 RC 端点），此字段仅用于 UI 判断是否显示音量入口。
  final String renderingControlUrl;

  const CastDevice({
    required this.id,
    required this.name,
    this.model = '',
    required this.controlUrl,
    this.renderingControlUrl = '',
  });

  /// 是否支持调节电视音量（发现阶段是否解析到 RenderingControl 服务）。
  bool get supportsVolume => renderingControlUrl.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'model': model,
        'controlUrl': controlUrl,
        'renderingControlUrl': renderingControlUrl,
      };

  factory CastDevice.fromJson(Map<String, dynamic> json) {
    return CastDevice(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      model: (json['model'] ?? '').toString(),
      controlUrl: (json['controlUrl'] ?? '').toString(),
      // 兼容旧数据：没有该字段时为空，UI 会隐藏音量入口。
      renderingControlUrl: (json['renderingControlUrl'] ?? '').toString(),
    );
  }
}

/// 判断一个 controlUrl 是否是可用的 http(s) 绝对地址。
///
/// 部分电视的 UPnP 描述不标准，会返回 urn:... 之类的值；这类地址不是
/// 合法的控制端点，传给原生层会导致 "no protocol" 错误。发现设备与开始
/// 投屏前都用它过滤，避免无效地址进入播放流程。
bool isCastableControlUrl(String? url) {
  if (url == null) return false;
  final u = url.trim().toLowerCase();
  return u.startsWith('http://') || u.startsWith('https://');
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

/// 电视当前音量状态（UPnP RenderingControl GetVolume / GetMute）。
class CastVolumeState {
  final int volume; // 0-100
  final bool muted;

  const CastVolumeState({this.volume = 0, this.muted = false});
}

/// 进度解析结果：本轮应展示的位置 + 当前片段是否已播完。
class CastProgressResolution {
  final int positionMs;
  final bool ended;
  const CastProgressResolution({
    required this.positionMs,
    required this.ended,
  });
}

/// 解析投屏进度：电视上报是位置的唯一真相源，本地时钟只做"两次上报之间"
/// 的有界平滑，绝不拿本地绝对计时覆盖电视上报。
///
/// 背景（避免历史问题反复）：
/// - 只信电视上报时，部分国产电视上报滞后画面，用户看到"电视快几秒"；
/// - 改用本地计时补偿后，本地起播基准与画面起点对不齐，握手早一点就一直
///   "快 2 秒"，且会随播放不断累积。
/// 两者都没有稳定的绝对精度。因此这里不再让本地计时决定位置，而是：
/// - 位置始终锚在电视上报 [tvPositionMs] 上；
/// - 本地时钟仅提供 [smoothLeadMs]（距上次上报变化的有界增量，上限 1 秒），
///   让进度条在两次上报之间平滑走动；上报值一变，调用方就把该增量清零重置。
///   这样本地时钟永远无法累积成相对画面的固定偏差（不会快 2 秒），
///   同时又能部分补偿电视上报的滞后（不会像纯上报那样慢几秒）。
/// - 起播保护窗（[justStarted]）内不加平滑增量，加载期报 0 就停在 0 防抢跑。
/// - 电视完全未上报（[tvPositionMs] < 0）：用本地计时兜底，避免进度条不动。
///
/// 结束判断以电视上报为准（STOPPED 或上报进度到末尾），避免本地平滑提前切断。
///
/// [localElapsedMs] 本地从起播基准算起的经过时长（仅电视不上报时兜底）。
/// [smoothLeadMs] 距上次上报变化的有界本地增量（0-1000ms）。
CastProgressResolution resolveCastProgress({
  required int tvPositionMs,
  required String tvState,
  required int durationMs,
  required int localElapsedMs,
  required bool justStarted,
  int smoothLeadMs = 0,
}) {
  late final int pos;
  if (tvPositionMs >= 0) {
    // 电视上报是真相源；本地时钟只提供有界平滑增量，起播保护窗内不加，
    // 防止加载期报 0 时抢跑。
    pos = justStarted ? tvPositionMs : tvPositionMs + (smoothLeadMs > 0 ? smoothLeadMs : 0);
  } else {
    // 电视完全没上报进度：用本地计时兜底。
    pos = localElapsedMs;
  }
  final clamped = durationMs > 0 && pos > durationMs ? durationMs : pos;

  // 结束判断以电视上报为准（上报为 -1 时用 clamped 即本地兜底）。
  final endBasis = tvPositionMs >= 0 ? tvPositionMs : clamped;
  var ended = false;
  if (!justStarted) {
    if (tvState == 'STOPPED' || tvState == 'NO_MEDIA_PRESENT') {
      ended = true;
    } else if (durationMs > 0 && endBasis >= durationMs - 1200) {
      ended = true;
    }
  } else if (durationMs > 0 && localElapsedMs >= durationMs + 4000) {
    // 起播即结束的极短片段（<2 秒）兜底。
    ended = true;
  }
  return CastProgressResolution(positionMs: clamped, ended: ended);
}
