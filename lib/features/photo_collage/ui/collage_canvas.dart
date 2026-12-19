import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../shared/theme.dart';
import '../data/collage_models.dart';

/// 拼图画布：把图片按几何布局铺成一张完整大图。
///
/// 用 RepaintBoundary + toImage 导出 PNG，逻辑画布固定 kCollageBase，
/// 导出时乘以清晰度 quality 得到像素尺寸。图片按槽位循环填充，
/// 不足时用背景占位；BoxFit.cover 保证不变形。
class CollageCanvas extends StatelessWidget {
  final CollageSettings settings;
  final List<CollageSourceImage> images;
  final bool exportMode;
  final ui.Image? Function(double pixelRatio)? onRender;

  const CollageCanvas({
    Key? key,
    required this.settings,
    required this.images,
    this.exportMode = false,
    this.onRender,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final geometry = computeCollageGeometry(settings, images.length);
    final bg = resolveCollageBackground(
      settings.background,
      brand: AppTheme.primaryWash,
    );

    final children = <Widget>[];
    for (final cell in geometry.cells) {
      final image = images.isEmpty
          ? null
          : images[cell.slot % images.length];
      children.add(
        Positioned(
          left: cell.left,
          top: cell.top,
          width: cell.size,
          height: cell.size,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(settings.radius),
            child: image == null
                ? Container(color: AppTheme.hairline)
                : Image.file(
                    File(image.path),
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.high,
                    errorBuilder: (_, __, ___) => Container(
                      color: AppTheme.surfaceAlt,
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: AppTheme.faint,
                        size: cell.size * 0.2,
                      ),
                    ),
                  ),
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: SizedBox(
        width: geometry.width,
        height: geometry.height,
        child: Container(
          color: bg,
          child: Stack(children: children),
        ),
      ),
    );
  }
}

/// 拼图导出辅助：从画布的 GlobalKey 截取 PNG 并写入 App 临时目录。
class CollageExporter {
  /// 把 [boundaryKey] 对应的画布渲染为 PNG，保存到缓存目录并返回路径。
  ///
  /// 返回 null 表示画布尚未准备好。
  static Future<String?> exportPng({
    required GlobalKey boundaryKey,
    required double quality,
    String prefix = 'collage',
  }) async {
    final context = boundaryKey.currentContext;
    if (context == null) return null;
    final boundary = context.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return null;

    final ui.Image image = await boundary.toImage(pixelRatio: quality);
    final ByteData? byteData =
        await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) return null;

    final temp = await getTemporaryDirectory();
    final dir = Directory(p.join(temp.path, '${prefix}_share'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File(
      p.join(
        dir.path,
        'ranzhi-$prefix-${DateTime.now().millisecondsSinceEpoch}.png',
      ),
    );
    await file.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
    // 只保留最新一张，避免缓存目录堆积（FileProvider 共享目录也干净）。
    try {
      await for (final ent in dir.list()) {
        if (ent is File && ent.path != file.path) {
          try {
            await ent.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
    return file.path;
  }
}
