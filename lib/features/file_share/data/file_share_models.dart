/// 把字节数格式化为可读大小（空 / 0 显示为空串）。
String formatShareSize(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '${bytes}B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)}KB';
  }
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)}GB';
}

/// 文件快传里的一个待分享文件（地址来自系统文件选择器授予的 content://）。
class ShareFileItem {
  final String id;
  final String uri;
  final String name;
  final int sizeBytes;
  final String mimeType;

  const ShareFileItem({
    required this.id,
    required this.uri,
    required this.name,
    this.sizeBytes = 0,
    this.mimeType = 'application/octet-stream',
  });

  /// 所属大类，用于列表图标与 MIME 归一。
  String get category {
    final mime = mimeType.toLowerCase();
    if (mime.startsWith('image/')) return 'image';
    if (mime.startsWith('video/')) return 'video';
    if (mime.startsWith('audio/')) return 'audio';
    if (mime == 'application/pdf') return 'pdf';
    if (mime.startsWith('text/')) return 'text';
    final lower = name.toLowerCase();
    if (lower.endsWith('.zip') ||
        lower.endsWith('.rar') ||
        lower.endsWith('.7z') ||
        lower.endsWith('.tar') ||
        lower.endsWith('.gz')) {
      return 'archive';
    }
    if (lower.endsWith('.doc') ||
        lower.endsWith('.docx') ||
        lower.endsWith('.xls') ||
        lower.endsWith('.xlsx') ||
        lower.endsWith('.ppt') ||
        lower.endsWith('.pptx')) {
      return 'doc';
    }
    return 'other';
  }

  Map<String, dynamic> toNativeMap() => {
        'uri': uri,
        'name': name,
        'size': sizeBytes,
        'mime': mimeType,
      };

  factory ShareFileItem.fromNativeJson(Map<String, dynamic> json, int index) {
    final name = (json['name'] ?? '').toString().trim();
    return ShareFileItem(
      id: 'share-${DateTime.now().microsecondsSinceEpoch}-$index',
      uri: (json['uri'] ?? '').toString(),
      name: name.isEmpty ? '未命名文件' : name,
      sizeBytes:
          (json['size'] is num) ? (json['size'] as num).toInt() : 0,
      mimeType: (json['mime'] ?? 'application/octet-stream').toString(),
    );
  }
}
