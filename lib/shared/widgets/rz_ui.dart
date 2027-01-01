import 'dart:async';

import 'package:flutter/material.dart';

import '../theme.dart';

/// ── 共享组件（随主题配色切换）───────────────────────────────────────
/// 全 App 的页面骨架、页头、卡片、提示条、图标块与入场动效集中在这一层，
/// 各页面只负责内容与交互，视觉语言由这里统一保证。

/// 页面背景：浅色底 + 顶部极淡的主题色光晕。用 RepaintBoundary 隔离重绘。
class _BackdropPainter extends CustomPainter {
  final Color glowColor;

  const _BackdropPainter(this.glowColor);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final glow = Paint()
      ..shader = RadialGradient(
        colors: [glowColor, glowColor.withAlpha(0)],
        stops: const [0.0, 1.0],
      ).createShader(
        Rect.fromCircle(
          center: Offset(size.width * 0.92, -size.height * 0.02),
          radius: size.width * 0.78,
        ),
      );
    canvas.drawRect(rect, glow);
  }

  @override
  bool shouldRepaint(covariant _BackdropPainter oldDelegate) =>
      oldDelegate.glowColor != glowColor;
}

/// 点非输入区域自动收起键盘：以 HitTestBehavior.translucent 手势包在页面或弹窗
/// 内容外层，按钮、列表项、输入框等子组件仍优先响应自身点击，只有点到空白或
/// 不消费点击的区域时才让当前焦点失焦，避免键盘常驻挡住内容、返回要按两次。
/// 用 onTap 而非 onTapDown，滚动列表时不会误触发收键盘。
class RzTapToUnfocus extends StatelessWidget {
  final Widget child;

  const RzTapToUnfocus({Key? key, required this.child}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: child,
    );
  }
}

/// 页面骨架：统一冷白底纹 + 紧凑页头 + 内容区。
class RzScaffold extends StatelessWidget {
  final String? title;
  final String? eyebrow;
  final String? caption;
  final List<Widget> actions;
  final Widget body;
  final Widget? floatingActionButton;
  final Widget? bottomNavigationBar;
  final bool resizeToAvoidBottomInset;
  final bool extendBody;
  final bool header;
  final bool showBack;

  const RzScaffold({
    Key? key,
    this.title,
    this.eyebrow,
    this.caption,
    this.actions = const [],
    required this.body,
    this.floatingActionButton,
    this.bottomNavigationBar,
    this.resizeToAvoidBottomInset = true,
    this.extendBody = false,
    this.header = true,
    this.showBack = true,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    // 用当前路由自己的 canPop（ModalRoute 会随路由状态变化重建），
    // 不用 Navigator.canPop()：它看的是整个栈，首页在退场动画期间会被误判为可返回，
    // 导致从密码库回到首页后顶部残留返回按钮。
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    // 系统底部导航栏（三键/手势条）高度：内容区主动让出这块空间，
    // 三键导航机型上最后一项和底部按钮也不会被导航栏压住。
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;
    return Scaffold(
      backgroundColor: AppTheme.background,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      extendBody: extendBody,
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomNavigationBar,
      body: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _BackdropPainter(AppTheme.glow),
                ),
              ),
            ),
          ),
          // 点页头或内容区空白处自动失焦收键盘；按钮、输入控件优先响应自身点击。
          RzTapToUnfocus(
            child: Column(
              children: [
                if (header)
                  RzHeader(
                    title: title ?? '',
                    eyebrow: eyebrow,
                    caption: caption,
                    actions: actions,
                    showBack: showBack && canPop,
                  ),
                Expanded(
                  child: header
                      ? Padding(
                          padding: EdgeInsets.only(bottom: bottomInset),
                          child: body,
                        )
                      : body,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 紧凑页头：可选小眉标 + 20 号粗标题 + 说明 + 右侧动作。
/// 返回键视觉为 38 的圆形浅底按钮、触控热区 44，标题不居中、不画规则线。
class RzHeader extends StatelessWidget {
  final String title;
  final String? eyebrow;
  final String? caption;
  final List<Widget> actions;
  final bool showBack;
  final double topPadding;

  const RzHeader({
    Key? key,
    required this.title,
    this.eyebrow,
    this.caption,
    this.actions = const [],
    this.showBack = false,
    this.topPadding = 0,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final top = topPadding > 0 ? topPadding : MediaQuery.of(context).padding.top;
    return Padding(
      padding: EdgeInsets.only(top: top + 6),
      child: Padding(
        padding: EdgeInsets.fromLTRB(showBack ? 10 : 16, 0, 8, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (showBack)
              RzHeaderButton(
                icon: Icons.arrow_back_rounded,
                tooltip: '返回',
                onTap: () => Navigator.of(context).maybePop(),
              ),
            if (showBack) const SizedBox(width: 4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (eyebrow != null && eyebrow!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        eyebrow!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          letterSpacing: 0.9,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.primary,
                          height: 1.2,
                        ),
                      ),
                    ),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      height: 1.22,
                      color: AppTheme.ink,
                    ),
                  ),
                  if (caption != null && caption!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        caption!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.muted,
                          height: 1.4,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Row(mainAxisSize: MainAxisSize.min, children: actions),
          ],
        ),
      ),
    );
  }
}

/// 页头/工具条统一的 38×38 白底细边图标按钮（返回、锁定、指纹、设置、编辑等）。
class RzHeaderButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final Color? color;

  const RzHeaderButton({
    Key? key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.color,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      // 视觉保持 38 的紧凑圆形，触控热区扩到 44×44（Apple HIG 最小尺寸）。
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Material(
              color: AppTheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: AppTheme.hairline),
              ),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                width: 38,
                height: 38,
                child: Icon(
                  icon,
                  size: 19,
                  color: color ?? (enabled ? AppTheme.ink : AppTheme.faint),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 品牌标：圆角主题色渐变底 + 白色钥匙图标。
class RzBrandMark extends StatelessWidget {
  final double size;
  final IconData icon;

  const RzBrandMark({
    Key? key,
    this.size = 36,
    this.icon = Icons.key_rounded,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppTheme.brandStart, AppTheme.brandEnd],
        ),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primary.withOpacity(0.22),
            offset: const Offset(0, 4),
            blurRadius: 10,
          ),
        ],
      ),
      child: Icon(icon, color: Colors.white, size: size * 0.5),
    );
  }
}

/// 圆角图标块：列表行、功能入口、空态统一使用。
class RzIconBadge extends StatelessWidget {
  final IconData icon;
  final double size;
  final Color? color;
  final Color? background;

  const RzIconBadge({
    Key? key,
    required this.icon,
    this.size = 34,
    this.color,
    this.background,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppTheme.primary;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background ?? c.withOpacity(0.09),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(icon, size: size * 0.54, color: c),
    );
  }
}

/// 小节标题：主题色短竖条 + 13 号粗标题 + 可选说明。
class RzSectionTitle extends StatelessWidget {
  final String index;
  final String title;
  final String? subtitle;

  const RzSectionTitle({
    Key? key,
    this.index = '',
    required this.title,
    this.subtitle,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 3,
            height: 13,
            margin: const EdgeInsets.only(top: 1.5, right: 7),
            decoration: BoxDecoration(
              color: AppTheme.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.1,
                    color: AppTheme.ink,
                    height: 1.35,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppTheme.muted,
                      height: 1.45,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 白卡片：圆角 14、1px 细边框、极浅双层阴影。
class RzSheet extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final bool shadow;

  const RzSheet({
    Key? key,
    required this.child,
    this.padding,
    this.color,
    this.shadow = true,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: color ?? AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.hairline),
        boxShadow: shadow
            ? const [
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
              ]
            : null,
      ),
      child: child,
    );
  }
}

/// 设置类菜单行：圆角图标块 + 标题/摘要 + 右侧箭头，整体更紧凑。
class RzMenuRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final bool danger;
  final bool accent;

  const RzMenuRow({
    Key? key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.danger = false,
    this.accent = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final color = danger
        ? AppTheme.error
        : accent
            ? AppTheme.success
            : AppTheme.primary;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(
          children: [
            RzIconBadge(icon: icon, size: 34, color: color),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: danger ? AppTheme.errorDeep : AppTheme.ink,
                      letterSpacing: 0,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppTheme.muted,
                      height: 1.42,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: AppTheme.faint,
            ),
          ],
        ),
      ),
    );
  }
}

/// 提示条色调。
enum RzNoteTone { neutral, accent, success, warn }

/// 提示条：淡底圆角 + 小图标，比旧版左侧粗线更轻盈。
class RzInfoNote extends StatelessWidget {
  final String text;
  final RzNoteTone tone;
  final Widget? trailing;

  const RzInfoNote({
    Key? key,
    required this.text,
    this.tone = RzNoteTone.neutral,
    this.trailing,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    late final Color bg;
    late final Color fg;
    late final IconData icon;
    switch (tone) {
      case RzNoteTone.accent:
        bg = AppTheme.primaryWash;
        fg = AppTheme.primaryDeep;
        icon = Icons.info_rounded;
        break;
      case RzNoteTone.success:
        bg = AppTheme.successWash;
        fg = AppTheme.success;
        icon = Icons.check_circle_rounded;
        break;
      case RzNoteTone.warn:
        bg = AppTheme.warnWash;
        fg = AppTheme.warn;
        icon = Icons.warning_rounded;
        break;
      case RzNoteTone.neutral:
        bg = AppTheme.surfaceAlt;
        fg = AppTheme.muted;
        icon = Icons.info_rounded;
        break;
    }
    return Container(
      padding: EdgeInsets.fromLTRB(11, 9, trailing == null ? 12 : 4, 9),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1.5),
            child: Icon(icon, size: 14, color: fg),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.55,
                color: AppTheme.inkSoft,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// 小标签（分类等）：圆角胶囊、浅灰底，不给边框。
class RzTag extends StatelessWidget {
  final String text;
  final Color? color;

  const RzTag(this.text, {Key? key, this.color}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppTheme.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: c.withOpacity(0.10),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          height: 1.3,
          color: c,
          letterSpacing: 0.1,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// 入场动效容器：短促上浮 + 淡入（220ms），可设延迟做错峰。
/// 系统开启「减少动态效果」时直接呈现终态。
class RzReveal extends StatefulWidget {
  final Widget child;
  final int delayMs;
  final double dy;

  const RzReveal({
    Key? key,
    required this.child,
    this.delayMs = 0,
    this.dy = 8,
  }) : super(key: key);

  @override
  State<RzReveal> createState() => _RzRevealState();
}

class _RzRevealState extends State<RzReveal> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curve;
  Timer? _timer;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _curve = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_scheduled) return;
    _scheduled = true;
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduce) {
      _controller.value = 1;
      return;
    }
    if (widget.delayMs <= 0) {
      _controller.forward();
    } else {
      _timer = Timer(Duration(milliseconds: widget.delayMs), () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      child: widget.child,
      builder: (context, child) {
        return Opacity(
          opacity: _curve.value,
          child: Transform.translate(
            offset: Offset(0, widget.dy * (1 - _curve.value)),
            child: child,
          ),
        );
      },
    );
  }
}

/// 密码掩码圆点：固定 8 个圆点，不暴露真实密码长度，跨字体观感一致。
class RzMaskDots extends StatelessWidget {
  final int count;
  final double size;
  final double gap;
  final Color? color;

  const RzMaskDots({
    Key? key,
    this.count = 8,
    this.size = 4,
    this.gap = 3.5,
    this.color,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(
        count,
        (i) => Container(
          width: size,
          height: size,
          margin: EdgeInsets.only(right: i == count - 1 ? 0 : gap),
          decoration: BoxDecoration(
            color: color ?? AppTheme.muted,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

/// 下拉选择项。
class RzSelectOption<T> {
  final T value;
  final String label;

  const RzSelectOption(this.value, this.label);
}

/// 轻量下拉选择字段：字段外观与输入框一致，但弹出菜单是固定窄卡片
/// （默认 220 宽），不会像 Material 默认 Dropdown 那样铺满整行遮挡页面。
class RzSelectField<T> extends StatelessWidget {
  final T? value;
  final List<RzSelectOption<T>> options;
  final ValueChanged<T?>? onChanged;
  final String? label;
  final IconData? icon;
  final double menuWidth;

  const RzSelectField({
    Key? key,
    this.value,
    required this.options,
    this.onChanged,
    this.label,
    this.icon,
    this.menuWidth = 220,
  }) : super(key: key);

  Future<void> _open(BuildContext context) async {
    if (onChanged == null) return;
    // 打开菜单前先收起键盘，避免下拉被键盘顶起或遮挡。
    FocusScope.of(context).unfocus();

    final box = context.findRenderObject() as RenderBox?;
    final overlayState = Overlay.of(context);
    final overlayBox =
        overlayState?.context.findRenderObject() as RenderBox?;
    if (box == null || overlayBox == null || !box.hasSize) return;

    final rect = box.localToGlobal(Offset.zero, ancestor: overlayBox) & box.size;
    // 菜单宽度以 menuWidth 为下限，按最长选项自适应变宽（不超屏宽留边），
    // 避免较长的选项名称被省略号截断。
    double widestLabel = 0;
    for (final o in options) {
      final painter = TextPainter(
        text: TextSpan(
          text: o.label,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        maxLines: 1,
        textDirection: Directionality.of(context),
        textScaleFactor: MediaQuery.textScaleFactorOf(context),
      )..layout();
      if (painter.width > widestLabel) widestLabel = painter.width;
    }
    final maxMenuWidth = overlayBox.size.width - 24;
    final width = (widestLabel + 56)
        .clamp(menuWidth, maxMenuWidth < menuWidth ? menuWidth : maxMenuWidth)
        .toDouble();
    // 锚点紧贴字段下方；不传 initialValue，避免菜单自动上移盖住字段。
    final anchor = Rect.fromLTWH(rect.left, rect.bottom + 4, rect.width, 0.5);
    final position = RelativeRect.fromRect(anchor, Offset.zero & overlayBox.size);

    final picked = await showMenu<T>(
      context: context,
      position: position,
      constraints: BoxConstraints(minWidth: width, maxWidth: width),
      color: AppTheme.surface,
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppTheme.hairline),
      ),
      items: [
        for (final o in options)
          PopupMenuItem<T>(
            value: o.value,
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    o.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight:
                          o.value == value ? FontWeight.w600 : FontWeight.w400,
                      color: o.value == value ? AppTheme.primary : AppTheme.ink,
                    ),
                  ),
                ),
                if (o.value == value)
                  Icon(Icons.check_rounded, size: 15, color: AppTheme.primary),
              ],
            ),
          ),
      ],
    );
    if (picked != null) onChanged?.call(picked);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    String current = '';
    for (final o in options) {
      if (o.value == value) {
        current = o.label;
        break;
      }
    }
    return Semantics(
      button: true,
      enabled: enabled,
      label: label == null ? current : '$label，$current',
      // 不能给 Material 加 clipBehavior：浮动后的 label 会超出字段上边约 4px，
      // 被圆角裁剪后顶部显示不全。水波纹交给 InkWell 的 borderRadius 限制即可。
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: enabled ? () => _open(context) : null,
          child: InputDecorator(
            isEmpty: current.isEmpty,
            decoration: InputDecoration(
              labelText: label,
              prefixIcon: icon == null ? null : Icon(icon, size: 18),
              suffixIcon: Icon(
                Icons.expand_more_rounded,
                size: 20,
                color: enabled ? AppTheme.muted : AppTheme.faint,
              ),
            ),
            child: Text(
              current,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                color: enabled ? AppTheme.ink : AppTheme.faint,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 左滑露出固定宽度删除按钮（默认 76），不再出现整行大红块；
/// 点删除按钮触发回调，点卡片其余区域或向右滑回关闭。
class RzSwipeDelete extends StatefulWidget {
  final Widget child;
  final Future<void> Function() onDelete;
  final double actionWidth;

  const RzSwipeDelete({
    Key? key,
    required this.child,
    required this.onDelete,
    this.actionWidth = 76,
  }) : super(key: key);

  @override
  State<RzSwipeDelete> createState() => _RzSwipeDeleteState();
}

class _RzSwipeDeleteState extends State<RzSwipeDelete> {
  double _offset = 0;
  bool _dragging = false;

  void _onDragStart(DragStartDetails _) {
    setState(() => _dragging = true);
  }

  void _onDragUpdate(DragUpdateDetails d) {
    setState(() {
      _offset = (_offset + d.delta.dx).clamp(-widget.actionWidth, 0.0).toDouble();
    });
  }

  void _onDragEnd(DragEndDetails d) {
    final velocity = d.primaryVelocity ?? 0;
    final open = _offset <= -widget.actionWidth * 0.35 || velocity < -320;
    final close = velocity > 320;
    setState(() {
      _dragging = false;
      _offset = (open && !close) ? -widget.actionWidth : 0;
    });
  }

  void _close() {
    if (_offset == 0) return;
    setState(() => _offset = 0);
  }

  Future<void> _delete() async {
    await widget.onDelete();
    if (mounted) setState(() => _offset = 0);
  }

  @override
  Widget build(BuildContext context) {
    final open = _offset != 0;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // 右侧固定宽度的红色删除按钮，藏在卡片背后。
        Positioned.fill(
          child: Align(
            alignment: Alignment.centerRight,
            child: SizedBox(
              width: widget.actionWidth,
              height: double.infinity,
              child: Material(
                color: AppTheme.error,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _delete,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: const [
                      Icon(Icons.delete_outline_rounded,
                          color: Colors.white, size: 18),
                      SizedBox(height: 1),
                      Text(
                        '删除',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        GestureDetector(
          onHorizontalDragStart: _onDragStart,
          onHorizontalDragUpdate: _onDragUpdate,
          onHorizontalDragEnd: _onDragEnd,
          child: AnimatedContainer(
            duration: _dragging
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            transform: Matrix4.translationValues(_offset, 0, 0),
            child: widget.child,
          ),
        ),
        // 滑开后点卡片（非删除按钮区域）只收起，不触发条目点击。
        if (open)
          Positioned(
            left: 0,
            right: widget.actionWidth,
            top: 0,
            bottom: 0,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _close,
              onHorizontalDragStart: _onDragStart,
              onHorizontalDragUpdate: _onDragUpdate,
              onHorizontalDragEnd: _onDragEnd,
              child: const SizedBox.expand(),
            ),
          ),
      ],
    );
  }
}

/// 空态：主题淡色圆角图标块 + 标题 + 说明。
class RzEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? hint;

  const RzEmptyState({
    Key? key,
    this.icon = Icons.key_rounded,
    required this.title,
    this.hint,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RzIconBadge(icon: icon, size: 56),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
              ),
            ),
            if (hint != null) ...[
              const SizedBox(height: 4),
              Text(
                hint!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.muted,
                  height: 1.5,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 全 App 统一弹窗：收紧 Flutter 3.0 AlertDialog 默认的 24px 内边距与
/// buttonPadding 造成的底部大块空白，参数与 AlertDialog 保持一致可直接替换。
class RzDialog extends AlertDialog {
  const RzDialog({
    Key? key,
    Widget? title,
    EdgeInsetsGeometry? titlePadding,
    TextStyle? titleTextStyle,
    Widget? content,
    EdgeInsetsGeometry? contentPadding,
    TextStyle? contentTextStyle,
    List<Widget>? actions,
    EdgeInsetsGeometry? actionsPadding,
    MainAxisAlignment? actionsAlignment,
    OverflowBarAlignment? actionsOverflowAlignment,
    VerticalDirection? actionsOverflowDirection,
    double? actionsOverflowButtonSpacing,
    EdgeInsetsGeometry? buttonPadding,
    Color? backgroundColor,
    double? elevation,
    String? semanticLabel,
    EdgeInsets? insetPadding,
    Clip? clipBehavior,
    ShapeBorder? shape,
    AlignmentGeometry? alignment,
    bool? scrollable,
  }) : super(
          key: key,
          title: title,
          titlePadding: titlePadding ?? const EdgeInsets.fromLTRB(20, 16, 20, 8),
          titleTextStyle: titleTextStyle,
          content: content,
          contentPadding:
              contentPadding ?? const EdgeInsets.fromLTRB(20, 0, 20, 14),
          contentTextStyle: contentTextStyle,
          actions: actions,
          actionsPadding:
              actionsPadding ?? const EdgeInsets.fromLTRB(12, 0, 12, 8),
          actionsAlignment: actionsAlignment,
          actionsOverflowAlignment: actionsOverflowAlignment,
          actionsOverflowDirection: actionsOverflowDirection,
          actionsOverflowButtonSpacing: actionsOverflowButtonSpacing,
          // 仅保留水平间距，避免默认 8px 上下 padding 把弹窗底部撑空。
          buttonPadding:
              buttonPadding ?? const EdgeInsets.symmetric(horizontal: 4),
          backgroundColor: backgroundColor,
          elevation: elevation,
          semanticLabel: semanticLabel,
          insetPadding: insetPadding ??
              const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
          clipBehavior: clipBehavior ?? Clip.none,
          shape: shape,
          alignment: alignment,
          scrollable: scrollable ?? false,
        );
}
