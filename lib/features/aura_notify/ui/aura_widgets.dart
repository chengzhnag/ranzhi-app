import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../../dida_diary/ui/dida_diary_widgets.dart';
import '../data/aura_models.dart';

/// Aura Notify 通用组件：沿用云端瞬间 / 礼尚账本同一套视觉语言。

/// 主操作按钮：主题渐变，禁用态浅底清晰区分，loading 与文案同显。
class AuraPrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool loading;
  final VoidCallback? onPressed;
  final double height;

  const AuraPrimaryButton({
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

/// 次级按钮：浅色实底 + 清晰描边，不会被看成禁用态。
class AuraSecondaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool loading;
  final VoidCallback? onPressed;
  final Color? color;
  final double height;
  final bool fullWidth;

  const AuraSecondaryButton({
    Key? key,
    required this.label,
    this.icon,
    this.loading = false,
    this.onPressed,
    this.color,
    this.height = 44,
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
            alignment: Alignment.center,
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
                    child:
                        CircularProgressIndicator(strokeWidth: 2, color: tone),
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

/// 带标签输入框，外观与项目其它表单统一。
/// 密码类字段自带「显示 / 隐藏」切换，方便核对 Token、Secret 是否填对。
class AuraTextField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final TextInputType keyboardType;
  final TextInputAction? textInputAction;
  final bool obscureText;
  final int? maxLength;
  final int? minLines;
  final int? maxLines;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final FocusNode? focusNode;

  const AuraTextField({
    Key? key,
    required this.controller,
    required this.label,
    required this.hint,
    this.keyboardType = TextInputType.text,
    this.textInputAction,
    this.obscureText = false,
    this.maxLength,
    this.minLines,
    this.maxLines,
    this.inputFormatters,
    this.onChanged,
    this.onSubmitted,
    this.focusNode,
  }) : super(key: key);

  @override
  State<AuraTextField> createState() => _AuraTextFieldState();
}

class _AuraTextFieldState extends State<AuraTextField> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    final hidden = widget.obscureText && !_revealed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: AppTheme.muted,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          key: ValueKey<String>('aura_field_${widget.label}'),
          controller: widget.controller,
          focusNode: widget.focusNode,
          obscureText: hidden,
          keyboardType: widget.keyboardType,
          textInputAction: widget.textInputAction,
          maxLength: widget.maxLength,
          minLines: widget.minLines,
          maxLines: hidden ? 1 : widget.maxLines,
          inputFormatters: widget.inputFormatters,
          onChanged: widget.onChanged,
          onSubmitted: widget.onSubmitted,
          style: TextStyle(
            fontSize: 13.5,
            color: AppTheme.ink,
            height: 1.5,
          ),
          decoration: InputDecoration(
            hintText: widget.hint,
            hintStyle: TextStyle(fontSize: 12.5, color: AppTheme.faint),
            filled: true,
            fillColor: AppTheme.surfaceAlt,
            counterText: '',
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            suffixIcon: widget.obscureText
                ? Tooltip(
                    message: _revealed ? '隐藏内容' : '显示内容',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() => _revealed = !_revealed),
                      child: Icon(
                        _revealed
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 18,
                        color: AppTheme.muted,
                      ),
                    ),
                  )
                : null,
            suffixIconConstraints:
                const BoxConstraints(minWidth: 40, minHeight: 40),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(11),
              borderSide: BorderSide(color: AppTheme.hairline),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(11),
              borderSide: BorderSide(color: AppTheme.primary, width: 1.4),
            ),
          ),
        ),
      ],
    );
  }
}

/// 全模块统一的筛选 / 选择芯片：选中态实底品牌色，未选中态浅底细边，
/// 避免各 Tab 各写一套 ChoiceChip 造成描边与字重不一致。
class AuraChoiceChip extends StatelessWidget {
  final String label;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  final IconData? icon;

  const AuraChoiceChip({
    Key? key,
    required this.label,
    required this.selected,
    this.onSelected,
    this.icon,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppTheme.primary : AppTheme.surfaceAlt,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onSelected == null ? null : () => onSelected!(!selected),
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: selected ? AppTheme.primary : AppTheme.hairline,
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon,
                    size: 13, color: selected ? Colors.white : AppTheme.muted),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? Colors.white : AppTheme.inkSoft,
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 4),
                const Icon(Icons.check_rounded, size: 13, color: Colors.white),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 统一空态：图标块 + 标题 + 说明 + 可选行动按钮，替代单行灰字。
class AuraEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? hint;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  const AuraEmptyState({
    Key? key,
    required this.icon,
    required this.title,
    this.hint,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final label = actionLabel;
    final action = onAction;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RzEmptyState(icon: icon, title: title, hint: hint),
          if (label != null && action != null) ...[
            const SizedBox(height: 4),
            AuraSecondaryButton(
              label: label,
              icon: actionIcon,
              height: 38,
              onPressed: action,
            ),
          ],
        ],
      ),
    );
  }
}

/// 7 类推送渠道的小图标块，让列表可以靠图形快速识别渠道类型。
class AuraChannelIcon extends StatelessWidget {
  final String type;
  final double size;

  const AuraChannelIcon({
    Key? key,
    required this.type,
    this.size = 34,
  }) : super(key: key);

  static IconData iconFor(String type) {
    switch (type) {
      case 'dingtalk':
        return Icons.chat_bubble_outline_rounded;
      case 'feishu':
        return Icons.forum_outlined;
      case 'telegram':
        return Icons.send_rounded;
      case 'resend':
        return Icons.mail_outline_rounded;
      case 'wxpush':
      case 'wxpusher':
        return Icons.wechat_rounded;
      case 'pushme':
        return Icons.notifications_none_rounded;
      default:
        return Icons.notifications_active_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppTheme.primaryWash,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(
        iconFor(type),
        size: size * 0.52,
        color: AppTheme.primary,
      ),
    );
  }
}

/// 卡片底部操作条：主操作（左，浅底高亮）+ 编辑/删除（右，轻量），
/// 用 Flexible 吸收窄屏空间，避免 3 个带图标按钮挤在一起溢出。
class AuraCardActions extends StatelessWidget {
  final String? primaryLabel;
  final IconData? primaryIcon;
  final VoidCallback? onPrimary;
  final bool primaryBusy;
  final String? editLabel;
  final VoidCallback? onEdit;
  final String? deleteLabel;
  final VoidCallback? onDelete;

  const AuraCardActions({
    Key? key,
    this.primaryLabel,
    this.primaryIcon,
    this.onPrimary,
    this.primaryBusy = false,
    this.editLabel,
    this.onEdit,
    this.deleteLabel,
    this.onDelete,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final primary = primaryLabel;
    final primaryTap = onPrimary;
    final edit = editLabel;
    final editTap = onEdit;
    final del = deleteLabel;
    final delTap = onDelete;
    return Row(
      children: [
        if (primary != null && primaryTap != null)
          Flexible(
            flex: 3,
            child: AuraSecondaryButton(
              label: primary,
              icon: primaryIcon,
              height: 40,
              loading: primaryBusy,
              onPressed: primaryTap,
            ),
          ),
        const Spacer(),
        if (edit != null && editTap != null) ...[
          const SizedBox(width: 6),
          Flexible(
            flex: 2,
            child: _AuraInlineAction(
              label: edit,
              icon: Icons.edit_outlined,
              color: AppTheme.muted,
              onPressed: editTap,
            ),
          ),
        ],
        if (del != null && delTap != null) ...[
          const SizedBox(width: 6),
          Flexible(
            flex: 2,
            child: _AuraInlineAction(
              label: del,
              icon: Icons.delete_outline_rounded,
              color: AppTheme.error,
              onPressed: delTap,
            ),
          ),
        ],
      ],
    );
  }
}

class _AuraInlineAction extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onPressed;

  const _AuraInlineAction({
    Key? key,
    required this.label,
    required this.icon,
    required this.color,
    required this.onPressed,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onPressed,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: color,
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

/// 长表单底部常驻操作栏：出错时提示就地出现在保存按钮上方，
/// 不必把表单滚到最底才能看到校验结果；同时自动留出系统安全区。
class AuraStickyActionBar extends StatelessWidget {
  final String? error;
  final String? success;
  final String label;
  final IconData? icon;
  final bool loading;
  final VoidCallback? onPressed;
  final String? secondaryLabel;
  final IconData? secondaryIcon;
  final bool secondaryLoading;
  final VoidCallback? onSecondary;

  const AuraStickyActionBar({
    Key? key,
    this.error,
    this.success,
    required this.label,
    this.icon,
    this.loading = false,
    this.onPressed,
    this.secondaryLabel,
    this.secondaryIcon,
    this.secondaryLoading = false,
    this.onSecondary,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(top: BorderSide(color: AppTheme.hairline)),
      ),
      padding: EdgeInsets.fromLTRB(16, 8, 16, 8 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (error != null) ...[
            RzInfoNote(text: error!, tone: RzNoteTone.warn),
            const SizedBox(height: 8),
          ] else if (success != null) ...[
            RzInfoNote(text: success!, tone: RzNoteTone.success),
            const SizedBox(height: 8),
          ],
          AuraPrimaryButton(
            label: label,
            icon: icon,
            loading: loading,
            onPressed: loading || secondaryLoading ? null : onPressed,
          ),
          if (secondaryLabel != null && onSecondary != null) ...[
            const SizedBox(height: 8),
            AuraSecondaryButton(
              label: secondaryLabel!,
              icon: secondaryIcon,
              fullWidth: true,
              loading: secondaryLoading,
              onPressed: loading || secondaryLoading ? null : onSecondary,
            ),
          ],
        ],
      ),
    );
  }
}

/// 弹窗标题统一字号与字重，避免每个弹窗各写一份样式。
Widget auraDialogTitle(String text) {
  return Text(
    text,
    style: TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w700,
      color: AppTheme.ink,
    ),
  );
}

/// 统一弹窗：更宽、收紧底部空白，表单不拥挤。
Widget auraDialog({
  required Widget title,
  required Widget content,
  required List<Widget> actions,
}) {
  return Builder(
    builder: (ctx) {
      final width = MediaQuery.of(ctx).size.width;
      final side = width > 456 ? (width - 440) / 2 : 8.0;
      return AlertDialog(
        title: title,
        content: content,
        actions: actions,
        buttonPadding: EdgeInsets.zero,
        actionsAlignment: MainAxisAlignment.end,
        insetPadding: EdgeInsets.symmetric(horizontal: side, vertical: 24),
        titlePadding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        contentPadding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
        actionsPadding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
      );
    },
  );
}

Future<bool> showAuraConfirm(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '确定',
  bool danger = true,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => auraDialog(
      title: auraDialogTitle(title),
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

/// Tab 内部使用的轻量加载态（不会嵌套新的 RzScaffold）。
class AuraInlineLoading extends StatelessWidget {
  final String message;

  const AuraInlineLoading({
    Key? key,
    this.message = '正在加载…',
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(
              color: AppTheme.primary,
              strokeWidth: 2.2,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            message,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppTheme.muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// 首次加载态：避免先闪一屏全 0。
class AuraLoadingState extends StatelessWidget {
  final String message;

  const AuraLoadingState({
    Key? key,
    this.message = '正在加载…',
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      header: false,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 30,
              height: 30,
              child: CircularProgressIndicator(
                color: AppTheme.primary,
                strokeWidth: 2.4,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 状态徽标：启用 / 暂停 / 结束 / 成功 / 失败。
class AuraStatusChip extends StatelessWidget {
  final String label;
  final Color color;
  final Color background;

  const AuraStatusChip({
    Key? key,
    required this.label,
    required this.color,
    required this.background,
  }) : super(key: key);

  factory AuraStatusChip.task(String status) {
    switch (status) {
      case 'active':
        return const AuraStatusChip(
          label: '启用',
          color: AppTheme.success,
          background: AppTheme.successWash,
        );
      case 'finished':
        return AuraStatusChip(
          label: '已结束',
          color: AppTheme.muted,
          background: AppTheme.surfaceAlt,
        );
      default:
        return const AuraStatusChip(
          label: '已暂停',
          color: AppTheme.warn,
          background: AppTheme.warnWash,
        );
    }
  }

  factory AuraStatusChip.log(String status) {
    return status == 'success'
        ? const AuraStatusChip(
            label: '成功',
            color: AppTheme.success,
            background: AppTheme.successWash,
          )
        : const AuraStatusChip(
            label: '失败',
            color: AppTheme.error,
            background: AppTheme.errorWash,
          );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// 手动触发 / 快速通知的发送结果弹窗。
Future<void> showAuraSendResultDialog(
  BuildContext context, {
  required String title,
  required String summary,
  required List<AuraSendResult> results,
}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => auraDialog(
      title: auraDialogTitle(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            summary,
            style: TextStyle(fontSize: 12.5, color: AppTheme.inkSoft),
          ),
          if (results.isNotEmpty) ...[
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: SingleChildScrollView(
                child: Column(
                  children: results.map((r) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            r.success
                                ? Icons.check_circle_rounded
                                : Icons.cancel_rounded,
                            size: 16,
                            color:
                                r.success ? AppTheme.success : AppTheme.error,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  r.channelName.isNotEmpty
                                      ? r.channelName
                                      : AuraConst.channelLabel(r.channelType),
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.ink,
                                  ),
                                ),
                                if (!r.success && r.error.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    r.error,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppTheme.error,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            '知道了',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppTheme.primary,
            ),
          ),
        ),
      ],
    ),
  );
}

/// 开源项目说明卡：第一次打开模块时让用户明白「连的是什么」。
class AuraProjectInfoCard extends StatelessWidget {
  const AuraProjectInfoCard({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [AppTheme.brandStart, AppTheme.brandEnd],
                  ),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(Icons.notifications_active_rounded,
                    size: 19, color: Colors.white),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Aura Notify · 通知中心',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '自己的定时提醒与多渠道推送服务',
                      style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '它是你自己部署的 Aura Notify 服务，任务和推送记录都保存在你自己的'
            ' Cloudflare Worker / D1 数据库里；这个模块是它的手机客户端，'
            '填好服务地址并用管理员密码登录即可管理。',
            style:
                TextStyle(fontSize: 12, height: 1.6, color: AppTheme.inkSoft),
          ),
          const SizedBox(height: 10),
          AuraSecondaryButton(
            label: '查看开源项目与部署教程',
            icon: Icons.code_rounded,
            fullWidth: true,
            onPressed: () => auraOpenUrl(
              'https://github.com/chengzhnag/aura-notify-workers',
            ),
          ),
        ],
      ),
    );
  }
}

/// 首屏加载骨架屏：比转圈更贴近真实内容轮廓，避免数据到达时页面大幅跳动。
/// overview=true 用于概览 Tab，false 用于任务/渠道/日志列表 Tab。
class AuraSkeletonList extends StatefulWidget {
  final int count;
  final bool overview;
  final bool padded;

  const AuraSkeletonList({
    Key? key,
    this.count = 4,
    this.overview = false,
    this.padded = true,
  }) : super(key: key);

  @override
  State<AuraSkeletonList> createState() => _AuraSkeletonListState();
}

class _AuraSkeletonListState extends State<AuraSkeletonList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Color get _shade =>
      Color.lerp(AppTheme.surfaceAlt, AppTheme.hairline, _controller.value) ??
      AppTheme.surfaceAlt;

  Widget _bar(double width, {double height = 10}) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: _shade,
        borderRadius: BorderRadius.circular(height / 2),
      ),
    );
  }

  Widget _card({required double height, required List<Widget> children}) {
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: SizedBox(
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget content;
    if (widget.overview) {
      content = Column(
        children: [
          Row(
            children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: _card(
                    height: 56,
                    children: [
                      _bar(26, height: 8),
                      const SizedBox(height: 10),
                      _bar(38, height: 18),
                      const SizedBox(height: 6),
                      _bar(44, height: 8),
                    ],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          _card(
            height: 224,
            children: [
              _bar(80, height: 14),
              const SizedBox(height: 10),
              _bar(180, height: 9),
              const SizedBox(height: 16),
              _bar(double.infinity, height: 38),
              const SizedBox(height: 12),
              _bar(double.infinity, height: 76),
              const SizedBox(height: 12),
              _bar(160, height: 24),
            ],
          ),
          const SizedBox(height: 16),
          _card(
            height: 120,
            children: [
              _bar(72, height: 14),
              const SizedBox(height: 14),
              _bar(double.infinity, height: 10),
              const SizedBox(height: 12),
              _bar(double.infinity, height: 10),
              const SizedBox(height: 12),
              _bar(140, height: 10),
            ],
          ),
        ],
      );
    } else {
      content = Column(
        children: List<Widget>.generate(widget.count, (index) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _card(
              height: 110,
              children: [
                Row(
                  children: [
                    _bar(120, height: 14),
                    const Spacer(),
                    _bar(44, height: 20),
                  ],
                ),
                const SizedBox(height: 14),
                _bar(160, height: 10),
                const SizedBox(height: 10),
                _bar(double.infinity, height: 10),
                const SizedBox(height: 14),
                _bar(96, height: 24),
              ],
            ),
          );
        }),
      );
    }
    return widget.padded
        ? Padding(
            padding: widget.overview
                ? const EdgeInsets.fromLTRB(16, 12, 16, 28)
                : const EdgeInsets.fromLTRB(16, 8, 16, 28),
            child: content,
          )
        : content;
  }
}

/// 渠道候选项：快速发一条按渠道类型选，任务编辑器按具体渠道选，
/// 两者统一用同一套 Chip 交互（点选选中，再点取消）。
class AuraChannelOption {
  final String id;
  final String label;
  final String? subtitle;
  final IconData? icon;

  const AuraChannelOption({
    required this.id,
    required this.label,
    this.subtitle,
    this.icon,
  });
}

class AuraChannelSelector extends StatelessWidget {
  final String title;
  final String? hint;
  final List<AuraChannelOption> options;
  final Set<String> selected;
  final ValueChanged<String> onToggle;
  final VoidCallback? onSelectAll;
  final VoidCallback? onClear;

  const AuraChannelSelector({
    Key? key,
    required this.title,
    this.hint,
    required this.options,
    required this.selected,
    required this.onToggle,
    this.onSelectAll,
    this.onClear,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.muted,
                ),
              ),
            ),
            if (onSelectAll != null)
              TextButton(
                onPressed: onSelectAll,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                child: Text(
                  '全选',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primary,
                  ),
                ),
              ),
            if (onClear != null && selected.isNotEmpty)
              TextButton(
                onPressed: onClear,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                child: Text(
                  '清空',
                  style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                ),
              ),
          ],
        ),
        if (hint != null) ...[
          const SizedBox(height: 4),
          Text(
            hint!,
            style: TextStyle(fontSize: 11, color: AppTheme.faint),
          ),
        ],
        const SizedBox(height: 8),
        if (options.isEmpty)
          const Text(
            '还没有渠道，请先到「渠道」Tab 添加一个',
            style: TextStyle(fontSize: 12, color: AppTheme.warn),
          )
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: options.map((option) {
              final isSelected = selected.contains(option.id);
              final label = option.subtitle == null
                  ? option.label
                  : '${option.label} · ${option.subtitle}';
              return AuraChoiceChip(
                key: ValueKey<String>('aura_channel_option_${option.id}'),
                label: label,
                icon: option.icon,
                selected: isSelected,
                onSelected: (_) => onToggle(option.id),
              );
            }).toList(),
          ),
        const SizedBox(height: 4),
        Text(
          selected.isEmpty
              ? '点击渠道选中，再点一次可取消'
              : '已选 ${selected.length} 个 · 再点一次可取消',
          style: TextStyle(fontSize: 10.5, color: AppTheme.faint),
        ),
      ],
    );
  }
}

/// 复用项目已有的外链打开能力，避免重复实现 Android / iOS Intent。
void auraOpenUrl(String url) => didaOpenExternalUrl(url);
