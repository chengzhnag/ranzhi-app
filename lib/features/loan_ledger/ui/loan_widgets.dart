import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import '../../moments/data/moments_native.dart';
import '../data/loan_models.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 借还账本通用组件：保持与 App 其它模块同一套视觉语言。

/// 主操作按钮（主题渐变、纯白字、自带 loading 与可选图标）。
class LoanPrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool loading;
  final VoidCallback? onPressed;
  final double height;

  const LoanPrimaryButton({
    Key? key,
    required this.label,
    this.icon,
    this.loading = false,
    this.onPressed,
    this.height = 44,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null && !loading;
    return SizedBox(
      width: double.infinity,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: disabled
              ? null
              : LinearGradient(
                  colors: [AppTheme.brandStart, AppTheme.brandEnd],
                ),
          color: disabled ? AppTheme.surfaceAlt : null,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: loading ? null : onPressed,
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (loading) ...[
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ] else if (icon != null) ...[
                    Icon(icon, size: 18, color: Colors.white),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: disabled ? AppTheme.faint : Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 次级按钮：浅色实底 + 清晰描边，明确表达「可点击」，
/// 不与禁用态混淆（禁用时才会变灰底灰字）。
class LoanSecondaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool loading;
  final VoidCallback? onPressed;
  final Color? color;
  final double height;
  final bool fullWidth;

  const LoanSecondaryButton({
    Key? key,
    required this.label,
    this.icon,
    this.loading = false,
    this.onPressed,
    this.color,
    this.height = 42,
    this.fullWidth = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null && !loading;
    final tone = disabled ? AppTheme.faint : (color ?? AppTheme.primary);
    final bg = disabled ? AppTheme.surfaceAlt : tone.withOpacity(0.09);
    return SizedBox(
      width: fullWidth ? double.infinity : null,
      height: height,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: loading ? null : onPressed,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              border:
                  Border.all(color: tone.withOpacity(disabled ? 0.18 : 0.42)),
            ),
            child: Row(
              mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (loading) ...[
                  SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2, color: tone),
                  ),
                  const SizedBox(width: 6),
                ] else if (icon != null) ...[
                  Icon(icon, size: 16, color: tone),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: tone,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 带标签的输入框，外观与项目其它表单统一（白底细边、聚焦主色描边）。
class LoanTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final TextInputType keyboardType;
  final int? minLines;
  final int? maxLines;
  final int? maxLength;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;

  const LoanTextField({
    Key? key,
    required this.controller,
    required this.label,
    required this.hint,
    this.keyboardType = TextInputType.text,
    this.minLines,
    this.maxLines = 1,
    this.maxLength,
    this.inputFormatters,
    this.onChanged,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppTheme.inkSoft,
              ),
            ),
          ),
        ],
        TextField(
          controller: controller,
          keyboardType: keyboardType,
          minLines: minLines,
          maxLines: maxLines,
          maxLength: maxLength,
          inputFormatters: inputFormatters,
          onChanged: onChanged,
          style: TextStyle(fontSize: 13, color: AppTheme.ink),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(fontSize: 12.5, color: AppTheme.faint),
            filled: true,
            fillColor: AppTheme.surface,
            counterText: '',
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppTheme.hairlineStrong),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppTheme.hairlineStrong),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppTheme.primary, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }
}

/// 往来人头像：按姓名稳定取色（浅底 + 同色系首字），多人一眼可分。
class LoanAvatar extends StatelessWidget {
  final String name;
  final double size;

  const LoanAvatar({
    Key? key,
    required this.name,
    this.size = 40,
  }) : super(key: key);

  /// 用码点累加而非 hashCode，保证跨进程、跨重启配色稳定。
  static Color toneFor(String name) {
    final palette = AppTheme.palette.chartPalette;
    var sum = 0;
    for (final unit in name.codeUnits) {
      sum += unit;
    }
    return palette[sum % palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final tone = toneFor(name);
    final initial = name.isEmpty ? '?' : name.substring(0, 1);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tone.withOpacity(0.13),
        borderRadius: BorderRadius.circular(size * 0.3),
        border: Border.all(color: tone.withOpacity(0.2)),
      ),
      child: Text(
        initial,
        style: TextStyle(
          fontSize: size * 0.4,
          fontWeight: FontWeight.w700,
          color: tone,
        ),
      ),
    );
  }
}

/// 方向标签：借出用主色浅底、借入用琥珀浅底，一眼区分钱往哪边走。
class LoanDirectionTag extends StatelessWidget {
  final LoanDirection direction;

  const LoanDirectionTag({Key? key, required this.direction}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isLend = direction == LoanDirection.lend;
    final color = isLend ? AppTheme.primary : AppTheme.warn;
    final bg = isLend ? AppTheme.primaryWash : AppTheme.warnWash;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withOpacity(0.18)),
      ),
      child: Text(
        direction.label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

/// 还款状态标签：未还琥珀、已还绿。
class LoanStatusTag extends StatelessWidget {
  final LoanStatus status;

  const LoanStatusTag({Key? key, required this.status}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final paid = status == LoanStatus.paid;
    final color = paid ? AppTheme.success : AppTheme.warn;
    final bg = paid ? AppTheme.successWash : AppTheme.warnWash;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withOpacity(0.18)),
      ),
      child: Text(
        status.label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

/// 借还账本的记录卡片（人员明细页使用）。
class LoanRecordCard extends StatelessWidget {
  final LoanRecord record;
  final String attachmentsDir;
  final VoidCallback onTap;

  const LoanRecordCard({
    Key? key,
    required this.record,
    required this.attachmentsDir,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isLend = record.direction == LoanDirection.lend;
    final amountColor = isLend ? AppTheme.primary : AppTheme.warn;
    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  LoanDirectionTag(direction: record.direction),
                  const SizedBox(width: 6),
                  LoanStatusTag(status: record.status),
                  const Spacer(),
                  Text(
                    formatLoanAmount(record.amount),
                    style: TextStyle(
                      fontFamily: AppTheme.mono,
                      fontFeatures: AppTheme.tabular,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: amountColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Row(
                children: [
                  Icon(Icons.calendar_today_outlined,
                      size: 12.5, color: AppTheme.faint),
                  const SizedBox(width: 4),
                  Text(
                    record.date,
                    style: TextStyle(fontSize: 11, color: AppTheme.muted),
                  ),
                  if (record.attachments.isNotEmpty) ...[
                    const Spacer(),
                    Icon(Icons.attach_file_rounded,
                        size: 12.5, color: AppTheme.faint),
                    const SizedBox(width: 2),
                    Text(
                      '${record.attachments.length}',
                      style: TextStyle(fontSize: 11, color: AppTheme.muted),
                    ),
                  ],
                ],
              ),
              if (record.note.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  record.note,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: AppTheme.inkSoft,
                  ),
                ),
              ],
              if (record.attachments.isNotEmpty) ...[
                const SizedBox(height: 9),
                SizedBox(
                  height: 46,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: record.attachments.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (_, i) {
                      final a = record.attachments[i];
                      return _AttachmentThumb(
                        attachment: a,
                        attachmentsDir: attachmentsDir,
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AttachmentThumb extends StatelessWidget {
  final LoanAttachment attachment;
  final String attachmentsDir;

  const _AttachmentThumb({
    Key? key,
    required this.attachment,
    required this.attachmentsDir,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final stored = attachment.file.isEmpty
        ? null
        : File('$attachmentsDir/${attachment.file}');
    final exists = stored != null && stored.existsSync();
    return GestureDetector(
      onTap: exists ? () => _open(context, stored) : null,
      child: Container(
        width: 46,
        height: 46,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.hairline),
        ),
        child: exists && attachment.isImage
            ? Image.file(stored,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) =>
                    Icon(Icons.image_outlined, size: 18, color: AppTheme.faint))
            : Center(
                child: Icon(
                  exists
                      ? (attachment.isImage
                          ? Icons.image_outlined
                          : Icons.insert_drive_file_outlined)
                      : Icons.cloud_off_outlined,
                  size: 18,
                  color: AppTheme.muted,
                ),
              ),
      ),
    );
  }

  /// 与编辑页一致：图片全屏预览，文件调起系统分享/打开。
  Future<void> _open(BuildContext context, File file) async {
    if (attachment.isImage) {
      showLoanImagePreview(context, file.path);
      return;
    }
    try {
      await MomentsNative.shareFile(
        path: file.path,
        mimeType: _mimeType(attachment.name),
        title: attachment.name,
      );
    } catch (_) {
      // 系统无法打开该文件时静默返回，不打断浏览。
    }
  }

  static String _mimeType(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.txt') || lower.endsWith('.md')) return 'text/plain';
    if (lower.endsWith('.doc') || lower.endsWith('.docx')) {
      return 'application/msword';
    }
    if (lower.endsWith('.xls') || lower.endsWith('.xlsx')) {
      return 'application/vnd.ms-excel';
    }
    return '*/*';
  }
}

/// 确认弹窗（删除记录/人员、同步冲突选边复用）。
Future<bool> showLoanConfirm(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '确定',
  bool danger = true,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => RzDialog(
      title: Text(
        title,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: AppTheme.ink,
        ),
      ),
      content: Text(
        message,
        style: TextStyle(fontSize: 13, height: 1.5, color: AppTheme.inkSoft),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child:
              Text('取消', style: TextStyle(fontSize: 13, color: AppTheme.muted)),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(
            confirmLabel,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: danger ? AppTheme.error : AppTheme.primary,
            ),
          ),
        ),
      ],
    ),
  );
  return ok == true;
}

/// 图片全屏查看（点缩略图放大，点空白或返回键关闭）。
void showLoanImagePreview(BuildContext context, String path) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _LoanImagePreviewPage(path: path),
    ),
  );
}

class _LoanImagePreviewPage extends StatelessWidget {
  final String path;

  const _LoanImagePreviewPage({Key? key, required this.path}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Center(
        child: InteractiveViewer(
          minScale: 0.5,
          maxScale: 4,
          child: Image.file(File(path), fit: BoxFit.contain),
        ),
      ),
    );
  }
}
