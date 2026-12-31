import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../../dida_diary/ui/dida_diary_widgets.dart';
import '../data/harmony_models.dart';

/// 礼尚账本通用组件：沿用借还账本 / 云端瞬间同一套视觉语言。

/// 收 / 送方向语义色：送出用品牌主色、收到用暖金色，
/// 在默认「松烟墨绿」主题下对比鲜明；赤陶主题主色本身偏暖，
/// 收到改用稳健绿，避免两种方向撞色。
class HarmonyTone {
  HarmonyTone._();

  static Color get give => AppTheme.primary;
  static Color get giveWash => AppTheme.primaryWash;
  static Color get receive =>
      AppTheme.palette.id == 'terracotta' ? AppTheme.success : AppTheme.warn;
  static Color get receiveWash =>
      AppTheme.palette.id == 'terracotta'
          ? AppTheme.successWash
          : AppTheme.warnWash;
}

/// 主操作按钮：主题渐变、纯白字，禁用态灰底灰字，loading 时 spinner 与文案同显。
class HarmonyPrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool loading;
  final VoidCallback? onPressed;
  final double height;

  const HarmonyPrimaryButton({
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

/// 次级按钮：浅色实底 + 清晰描边，与禁用态明确区分。
class HarmonySecondaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool loading;
  final VoidCallback? onPressed;
  final Color? color;
  final double height;
  final bool fullWidth;

  const HarmonySecondaryButton({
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
class HarmonyTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final TextInputType keyboardType;
  final TextInputAction? textInputAction;
  final bool obscureText;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final int? maxLength;
  final int? minLines;
  final int? maxLines;
  final List<TextInputFormatter>? inputFormatters;
  final TextStyle? style;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final GestureTapCallback? onTap;
  final FocusNode? focusNode;

  const HarmonyTextField({
    Key? key,
    required this.controller,
    required this.label,
    required this.hint,
    this.keyboardType = TextInputType.text,
    this.textInputAction,
    this.obscureText = false,
    this.prefixIcon,
    this.suffixIcon,
    this.maxLength,
    this.minLines,
    this.maxLines = 1,
    this.inputFormatters,
    this.style,
    this.onChanged,
    this.onSubmitted,
    this.onTap,
    this.focusNode,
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
          focusNode: focusNode,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          obscureText: obscureText,
          minLines: minLines,
          maxLines: obscureText ? 1 : maxLines,
          maxLength: maxLength,
          inputFormatters: inputFormatters,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          onTap: onTap,
          style: style ?? TextStyle(fontSize: 13, color: AppTheme.ink),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(fontSize: 12.5, color: AppTheme.faint),
            prefixIcon: prefixIcon,
            suffixIcon: suffixIcon,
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

/// 姓名稳定配色头像（按码点累加，跨重启配色一致）。
class HarmonyAvatar extends StatelessWidget {
  final String name;
  final double size;

  const HarmonyAvatar({
    Key? key,
    required this.name,
    this.size = 38,
  }) : super(key: key);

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

/// 送出 / 收到方向标签：箭头 + 撞色区分，附同色细描边。
class HarmonyDirectionTag extends StatelessWidget {
  final HarmonyType type;

  const HarmonyDirectionTag({Key? key, required this.type}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isGive = type == HarmonyType.give;
    final color = isGive ? HarmonyTone.give : HarmonyTone.receive;
    final bg = isGive ? HarmonyTone.giveWash : HarmonyTone.receiveWash;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withOpacity(0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isGive ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
            size: 11,
            color: color,
          ),
          const SizedBox(width: 2),
          Text(
            type.label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// 品牌渐变主卡：当前结余是唯一视觉焦点，下方用「收送比例条」代替重复的双卡。
class HarmonyHeroCard extends StatelessWidget {
  final HarmonySummary summary;
  final int recordCount;

  const HarmonyHeroCard({
    Key? key,
    required this.summary,
    this.recordCount = 0,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final total = summary.totalReceived + summary.totalGiven;
    final receiveRatio = total > 0 ? summary.totalReceived / total : 0.0;
    final receiveTone =
        Color.lerp(HarmonyTone.receive, Colors.white, 0.42) ??
            const Color(0xFFF3C478);
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [AppTheme.brandStart, AppTheme.brandEnd],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
          ),
          Positioned(
            right: -38,
            top: -52,
            child: Container(
              width: 156,
              height: 156,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    Colors.white.withOpacity(0.18),
                    Colors.white.withOpacity(0),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: -24,
            bottom: -46,
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    Colors.white.withOpacity(0.08),
                    Colors.white.withOpacity(0),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.card_giftcard_rounded,
                        size: 15, color: AppTheme.onDarkAccent),
                    const SizedBox(width: 6),
                    Text(
                      '当前结余',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.onDarkAccent.withOpacity(0.85),
                      ),
                    ),
                    const Spacer(),
                    if (recordCount > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.16),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '最近 $recordCount 笔',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.onDarkAccent,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  formatHarmonySigned(summary.netBalance),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: AppTheme.mono,
                    fontFeatures: AppTheme.tabular,
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    height: 1.15,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  summary.netBalance > 0
                      ? '收的礼比送出的多，人情结余为正'
                      : summary.netBalance < 0
                          ? '送出的礼比收到的多，记得回看往来'
                          : '收送持平，记下第一笔开始统计',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.onDarkAccent.withOpacity(0.9),
                  ),
                ),
                const SizedBox(height: 13),
                Container(height: 1, color: Colors.white.withOpacity(0.18)),
                const SizedBox(height: 11),
                Row(
                  children: [
                    Expanded(
                      child: _heroMini(
                        '总收到',
                        formatHarmonyAmount(summary.totalReceived),
                        receiveTone,
                      ),
                    ),
                    Expanded(
                      child: _heroMini(
                        '总送出',
                        formatHarmonyAmount(summary.totalGiven),
                        Colors.white.withOpacity(0.82),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                Container(
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.16),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: total > 0 ? receiveRatio : 0.0,
                        child: Container(color: receiveTone),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _heroMini(String label, String value, Color tone) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: tone,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                color: AppTheme.onDarkAccent.withOpacity(0.8),
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: AppTheme.mono,
            fontFeatures: AppTheme.tabular,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: tone,
          ),
        ),
      ],
    );
  }
}

/// 次级汇总卡（总收到 / 总送出等）。
class HarmonySummaryCard extends StatelessWidget {
  final String label;
  final String value;
  final Color tone;
  final Color wash;
  final IconData icon;

  const HarmonySummaryCard({
    Key? key,
    required this.label,
    required this.value,
    required this.tone,
    required this.wash,
    required this.icon,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: wash,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 14, color: tone),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.mono,
              fontFeatures: AppTheme.tabular,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: tone,
            ),
          ),
        ],
      ),
    );
  }
}

/// 单条礼金记录卡（最近活动 / 礼簿详情 / 往来列表共用）。
class HarmonyRecordCard extends StatelessWidget {
  final HarmonyRecord record;
  final VoidCallback onTap;

  const HarmonyRecordCard({
    Key? key,
    required this.record,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isGive = record.type == HarmonyType.give;
    final amountColor = isGive ? HarmonyTone.give : HarmonyTone.receive;
    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 13, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.hairline),
          ),
          child: Row(
            children: [
              HarmonyAvatar(name: record.personName),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            record.personName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.ink,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        HarmonyDirectionTag(type: record.type),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Icon(harmonyEventIcon(record.eventType),
                            size: 12, color: AppTheme.faint),
                        const SizedBox(width: 3),
                        Text(
                          harmonyEventLabel(record.eventType),
                          style:
                              TextStyle(fontSize: 11, color: AppTheme.muted),
                        ),
                        const SizedBox(width: 8),
                        Icon(Icons.calendar_today_outlined,
                            size: 11, color: AppTheme.faint),
                        const SizedBox(width: 3),
                        Text(
                          record.dateText,
                          style:
                              TextStyle(fontSize: 11, color: AppTheme.muted),
                        ),
                      ],
                    ),
                    if (record.description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        record.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.4,
                          color: AppTheme.muted,
                        ),
                      ),
                    ],
                    if (record.ledger?.title != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(Icons.menu_book_outlined,
                              size: 11, color: AppTheme.faint),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              record.ledger!.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 10.5, color: AppTheme.faint),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatHarmonyFlow(record.amount, record.type),
                    style: TextStyle(
                      fontFamily: AppTheme.mono,
                      fontFeatures: AppTheme.tabular,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: amountColor,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Icon(Icons.chevron_right_rounded,
                      size: 15, color: AppTheme.faint),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 通用二次确认弹窗。
/// 礼尚账本统一弹窗：更宽、内边距减半，避免窄弹窗里表单拥挤。
Widget harmonyDialog({
  required Widget title,
  required Widget content,
  required List<Widget> actions,
}) {
  return Builder(
    builder: (ctx) {
      final width = MediaQuery.of(ctx).size.width;
      // 手机上左右只留 8（默认 40），宽屏最大 440。
      final side = width > 456 ? (width - 440) / 2 : 8.0;
      return AlertDialog(
        title: title,
        content: content,
        actions: actions,
        // AlertDialog 默认会在 actionsPadding 外再叠加一层四周 8 的 spacing，
        // 加上 TextButton 36 的高度，底部会显空。这里归零 buttonPadding 并收紧留白。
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

/// 首次进入模块的统一加载态：进度指示 + 文案，避免先闪一屏全 0。
class HarmonyLoadingState extends StatelessWidget {
  final String message;

  const HarmonyLoadingState({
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

Future<bool> showHarmonyConfirm(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '确定',
  bool danger = true,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => harmonyDialog(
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

/// 开源项目说明卡：第一次打开模块时让用户明白「连的是什么」。
class HarmonyProjectInfoCard extends StatelessWidget {
  const HarmonyProjectInfoCard({Key? key}) : super(key: key);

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
                child: const Icon(Icons.card_giftcard_rounded,
                    size: 19, color: Colors.white),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '礼尚账本 · Harmony Ledger',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '记清人情往来，收送结余一目了然',
                      style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '它是你自己部署的礼尚服务，礼金记录存在你自己的数据库里；'
            '这个模块是它的手机客户端，填好服务地址并用邮箱登录即可开始记。',
            style: TextStyle(fontSize: 12, height: 1.6, color: AppTheme.inkSoft),
          ),
          const SizedBox(height: 10),
          HarmonySecondaryButton(
            label: '查看开源项目与部署教程',
            icon: Icons.code_rounded,
            onPressed: () => didaOpenExternalUrl(
              'https://github.com/chengzhnag/harmony-ledger-workers',
            ),
          ),
        ],
      ),
    );
  }
}

/// 直接复用项目已有的外链打开能力，避免重复实现 Android / iOS Intent。
void harmonyOpenUrl(String url) => didaOpenExternalUrl(url);
