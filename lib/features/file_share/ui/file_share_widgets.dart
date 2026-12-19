import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/file_share_models.dart';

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
      return AppTheme.error;
    case 'archive':
      return AppTheme.warn;
    default:
      return AppTheme.primary;
  }
}

/// 待传文件行：图标 + 文件名 + 大小 + 移除按钮。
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
    final meta = sizeText.isEmpty ? '大小未知' : sizeText;
    return RzSheet(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 9, 4, 9),
        child: Row(
          children: [
            RzIconBadge(
              icon: shareFileIcon(item),
              size: 36,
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
            if (onRemove != null)
              IconButton(
                tooltip: '移除',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                onPressed: onRemove,
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: AppTheme.faint,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
