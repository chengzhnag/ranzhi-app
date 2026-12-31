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

/// 带标签输入框，外观与项目其它表单统一。
class AuraTextField extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: AppTheme.muted,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          key: ValueKey<String>('aura_field_$label'),
          controller: controller,
          focusNode: focusNode,
          obscureText: obscureText,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          maxLength: maxLength,
          minLines: minLines,
          maxLines: obscureText ? 1 : maxLines,
          inputFormatters: inputFormatters,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          style: TextStyle(
            fontSize: 13.5,
            color: AppTheme.ink,
            height: 1.5,
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(fontSize: 12.5, color: AppTheme.faint),
            filled: true,
            fillColor: AppTheme.surfaceAlt,
            counterText: '',
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
          child: Text('取消',
              style: TextStyle(fontSize: 13, color: AppTheme.muted)),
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
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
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
      title: Text(
        title,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: AppTheme.ink,
        ),
      ),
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
                            color: r.success
                                ? AppTheme.success
                                : AppTheme.error,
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
            style: TextStyle(fontSize: 12, height: 1.6, color: AppTheme.inkSoft),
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

/// 复用项目已有的外链打开能力，避免重复实现 Android / iOS Intent。
void auraOpenUrl(String url) => didaOpenExternalUrl(url);
