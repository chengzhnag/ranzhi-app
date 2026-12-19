import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/file_share_models.dart';

/// 文件类型的中文名（列表副标题里展示，比裸大小更好认）。
String shareFileTypeName(ShareFileItem item) {
  switch (item.category) {
    case 'image':
      return '照片';
    case 'video':
      return '视频';
    case 'audio':
      return '音乐';
    case 'pdf':
      return 'PDF';
    case 'text':
      return '文本';
    case 'archive':
      return '压缩包';
    case 'doc':
      return '文档';
    default:
      return '文件';
  }
}

/// 按文件类型选图标与颜色（列表里区分照片 / 视频 / 文档等）。
IconData shareFileIcon(ShareFileItem item) {
  switch (item.category) {
    case 'image':
      return Icons.image_outlined;
    case 'video':
      return Icons.movie_outlined;
    case 'audio':
      return Icons.music_note_outlined;
    case 'pdf':
      return Icons.picture_as_pdf_outlined;
    case 'text':
      return Icons.description_outlined;
    case 'archive':
      return Icons.folder_zip_outlined;
    case 'doc':
      return Icons.article_outlined;
    default:
      return Icons.insert_drive_file_outlined;
  }
}

Color shareFileColor(ShareFileItem item) {
  switch (item.category) {
    case 'image':
      return AppTheme.chartPalette[2];
    case 'video':
      return AppTheme.chartPalette[1];
    case 'audio':
      return AppTheme.chartPalette[3];
    case 'pdf':
      return AppTheme.chartPalette[4];
    case 'archive':
      return AppTheme.warn;
    default:
      return AppTheme.primary;
  }
}

/// 待传 / 可下载文件行：类型图标 + 文件名 + 类型与大小 + 操作区。
class ShareFileTile extends StatelessWidget {
  final ShareFileItem item;
  final VoidCallback? onRemove;
  final Widget? trailing;

  const ShareFileTile({
    Key? key,
    required this.item,
    this.onRemove,
    this.trailing,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final sizeText = formatShareSize(item.sizeBytes);
    final meta = sizeText.isEmpty
        ? '${shareFileTypeName(item)} · 大小未知'
        : '${shareFileTypeName(item)} · $sizeText';
    return RzSheet(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 9, 6, 9),
        child: Row(
          children: [
            RzIconBadge(
              icon: shareFileIcon(item),
              size: 38,
              color: shareFileColor(item),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.ink,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: AppTheme.muted,
                      height: 1.35,
                      fontFeatures: AppTheme.tabular,
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 6),
              trailing!,
            ],
            if (onRemove != null) ...[
              const SizedBox(width: 2),
              SizedBox(
                width: 34,
                height: 34,
                child: Material(
                  color: AppTheme.surfaceAlt,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onRemove,
                    child: Tooltip(
                      message: '移除',
                      child: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: AppTheme.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 三步流程引导：选文件 → 开传递 → 对方扫码 / 输网址。
class ShareStepStrip extends StatelessWidget {
  const ShareStepStrip({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _step('1', '选文件'),
        _link(),
        _step('2', '开传递'),
        _link(),
        _step('3', '扫码 / 输网址'),
      ],
    );
  }

  Widget _step(String no, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 16,
          height: 16,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppTheme.primaryWash,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            no,
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              color: AppTheme.primary,
              height: 1.1,
              fontFeatures: AppTheme.tabular,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: AppTheme.muted,
            height: 1.3,
          ),
        ),
      ],
    );
  }

  Widget _link() {
    return Container(
      width: 12,
      height: 1,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      color: AppTheme.hairlineStrong,
    );
  }
}

/// 虚线圆角容器：空态引导区用，和普通实线卡片区分开。
class ShareDashedBox extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final double radius;

  const ShareDashedBox({
    Key? key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(16),
    this.radius = 18,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A101828),
            offset: Offset(0, 1),
            blurRadius: 2,
          ),
          BoxShadow(
            color: Color(0x08101828),
            offset: Offset(0, 3),
            blurRadius: 10,
          ),
        ],
      ),
      // 虚线画在内容上层，否则会被白色卡片底遮住。
      child: CustomPaint(
        foregroundPainter: _DashedRRectPainter(
          color: AppTheme.primary.withOpacity(0.38),
          radius: radius,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Material(
            color: AppTheme.surface,
            child: InkWell(
              onTap: onTap,
              child: Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  final Color color;
  final double radius;

  const _DashedRRectPainter({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 0.75;
    final rect = (Offset.zero & size).deflate(inset);
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    const dash = 5.0;
    const gap = 4.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + dash).clamp(0.0, metric.length).toDouble();
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

/// 空态插画：三张文件小卡错落叠放，中间是「添加」主题色卡片。
class ShareEmptyArt extends StatelessWidget {
  const ShareEmptyArt({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 120,
      height: 60,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Transform.translate(
            offset: const Offset(-32, 7),
            child: Transform.rotate(
              angle: -0.18,
              child: _paper(
                Icons.image_outlined,
                AppTheme.chartPalette[2],
                size: 40,
              ),
            ),
          ),
          Transform.translate(
            offset: const Offset(32, 7),
            child: Transform.rotate(
              angle: 0.18,
              child: _paper(
                Icons.movie_outlined,
                AppTheme.chartPalette[1],
                size: 40,
              ),
            ),
          ),
          _paper(
            Icons.add_rounded,
            AppTheme.primary,
            size: 46,
            accent: true,
          ),
        ],
      ),
    );
  }

  Widget _paper(IconData icon, Color color, {double size = 40, bool accent = false}) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: accent ? AppTheme.primaryWash : AppTheme.surface,
        borderRadius: BorderRadius.circular(size * 0.3),
        border: Border.all(
          color: accent ? AppTheme.primary.withOpacity(0.30) : AppTheme.hairline,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14101828),
            offset: Offset(0, 3),
            blurRadius: 8,
          ),
        ],
      ),
      child: Icon(icon, size: size * 0.46, color: color),
    );
  }
}
