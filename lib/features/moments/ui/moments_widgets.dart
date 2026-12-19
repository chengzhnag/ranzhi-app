import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../../shared/theme.dart';
import '../data/moment_models.dart';
import '../data/moments_native.dart';
import '../data/moments_store.dart';

/// 缩略图缓存管理：同一张照片只生成一次，并发请求复用同一个 Future。
/// 缩略图放在系统缓存目录，丢了会自动重新生成。
class MomentsThumbs {
  MomentsThumbs._();

  static final Map<String, Future<String?>> _inflight = <String, Future<String?>>{};

  static Future<String?> ensure(MomentEntry entry, String photoPath) async {
    String dst;
    try {
      dst = await MomentsStore.instance.thumbPathOf(entry);
    } catch (_) {
      return null;
    }
    if (dst.isEmpty) return null;
    if (await File(dst).exists()) return dst;
    final running = _inflight[dst];
    if (running != null) return running;
    final fut = _make(photoPath, dst);
    _inflight[dst] = fut;
    try {
      return await fut;
    } finally {
      _inflight.remove(dst);
    }
  }

  static Future<String?> _make(String src, String dst) async {
    try {
      if (!await File(src).exists()) return null;
      final dir = Directory(p.dirname(dst));
      if (!await dir.exists()) await dir.create(recursive: true);
      final out = await MomentsNative.makeThumb(
        srcPath: src,
        dstPath: dst,
        maxSize: 560,
      );
      if (out != null && await File(out).exists()) return out;
    } catch (_) {
      // 缩略图失败时界面会回退显示原图，不打断使用。
    }
    return null;
  }
}

/// 照片显示组件：列表/封面默认优先用缩略图（省内存、滚动顺滑），
/// 缩略图还没生成好时先显示原图（带解码尺寸限制），生成后自动切换。
class MomentsPhoto extends StatefulWidget {
  final MomentEntry entry;
  final String photoPath;
  final BoxFit fit;

  /// 回退显示原图时的解码宽度（物理像素），控制大图内存占用。
  final int? fallbackCacheWidth;
  final bool useThumb;

  const MomentsPhoto({
    Key? key,
    required this.entry,
    required this.photoPath,
    this.fit = BoxFit.cover,
    this.fallbackCacheWidth,
    this.useThumb = true,
  }) : super(key: key);

  @override
  State<MomentsPhoto> createState() => _MomentsPhotoState();
}

class _MomentsPhotoState extends State<MomentsPhoto> {
  String? _thumb;

  @override
  void initState() {
    super.initState();
    if (widget.useThumb) _resolve();
  }

  @override
  void didUpdateWidget(covariant MomentsPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.id != widget.entry.id ||
        oldWidget.photoPath != widget.photoPath ||
        oldWidget.useThumb != widget.useThumb) {
      _thumb = null;
      if (widget.useThumb) _resolve();
    }
  }

  Future<void> _resolve() async {
    final path = await MomentsThumbs.ensure(widget.entry, widget.photoPath);
    if (!mounted) return;
    if (path != null && path != _thumb) {
      setState(() => _thumb = path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      color: AppTheme.surfaceAlt,
      alignment: Alignment.center,
      child: Icon(
        Icons.image_not_supported_outlined,
        size: 22,
        color: AppTheme.faint,
      ),
    );
    final filePath = _thumb ?? widget.photoPath;
    if (filePath.isEmpty) return placeholder;
    return Image.file(
      File(filePath),
      fit: widget.fit,
      gaplessPlayback: true,
      // 缩略图已按 560 生成，无需再缩；原图回退时限制解码宽度。
      cacheWidth: _thumb == null ? widget.fallbackCacheWidth : null,
      errorBuilder: (_, __, ___) => placeholder,
    );
  }
}
