import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// ── 「纸墨朱印」共享组件 ────────────────────────────────────────────
/// 全 App 的页面骨架、标题、印章、纸面卡片、提示条、入场动效都在这里，
/// 各页面只负责内容与交互，视觉语言由这一层统一保证。

/// 纸面底纹：右上角极淡的朱砂晕染 + 左下角墨晕 + 固定种子的稀疏纸颗粒。
/// 用 RepaintBoundary 包住，只在尺寸变化时重绘，不影响滚动性能。
class _PaperPainter extends CustomPainter {
  const _PaperPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // 右上：朱砂淡晕（像印泥在纸上蹭开的一点暖色）
    final warm = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0x16B23A2B), Color(0x00B23A2B)],
        stops: [0.0, 1.0],
      ).createShader(
        Rect.fromCircle(
          center: Offset(size.width * 0.96, size.height * 0.02),
          radius: size.width * 0.62,
        ),
      );
    canvas.drawRect(rect, warm);

    // 左下：墨色淡晕（压住整页的轻浮感）
    final inkWash = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0x121C1A17), Color(0x001C1A17)],
        stops: [0.0, 1.0],
      ).createShader(
        Rect.fromCircle(
          center: Offset(size.width * 0.02, size.height * 0.98),
          radius: size.width * 0.7,
        ),
      );
    canvas.drawRect(rect, inkWash);

    // 纸颗粒：固定种子，低透明度的小墨点
    final grain = Paint();
    final rnd = math.Random(20241218);
    for (var i = 0; i < 150; i++) {
      final dx = rnd.nextDouble() * size.width;
      final dy = rnd.nextDouble() * size.height;
      final alpha = 0.015 + rnd.nextDouble() * 0.03;
      grain.color = Color.fromRGBO(28, 26, 23, alpha);
      canvas.drawCircle(Offset(dx, dy), 0.5 + rnd.nextDouble() * 0.9, grain);
    }
  }

  @override
  bool shouldRepaint(covariant _PaperPainter oldDelegate) => false;
}

/// 页面骨架：统一纸面底纹 + 可选编辑风页头（眉标 / 宋体标题 / 右侧动作 / 朱砂短线规则）。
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
    final canPop = Navigator.of(context).canPop();
    return Scaffold(
      backgroundColor: AppTheme.paper,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      extendBody: extendBody,
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomNavigationBar,
      body: Stack(
        children: [
          const Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(child: CustomPaint(painter: _PaperPainter())),
            ),
          ),
          Column(
            children: [
              if (header)
                RzHeader(
                  title: title ?? '',
                  eyebrow: eyebrow,
                  caption: caption,
                  actions: actions,
                  showBack: showBack && canPop,
                ),
              Expanded(child: body),
            ],
          ),
        ],
      ),
    );
  }
}

/// 编辑风页头：小眉标 + 宋体大标题 + 右侧动作 + 「朱砂短线 + 发丝线」规则线。
class RzHeader extends StatelessWidget {
  final String title;
  final String? eyebrow;
  final String? caption;
  final List<Widget> actions;
  final bool showBack;

  const RzHeader({
    Key? key,
    required this.title,
    this.eyebrow,
    this.caption,
    this.actions = const [],
    this.showBack = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return Padding(
      padding: EdgeInsets.only(top: top + 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (showBack)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: IconButton(
                    tooltip: '返回',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                    icon: const Icon(Icons.arrow_back_rounded, size: 21),
                    color: AppTheme.ink,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    left: showBack ? 2 : 22,
                    right: 8,
                    top: 2,
                    bottom: 2,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (eyebrow != null && eyebrow!.isNotEmpty) ...[
                        Row(
                          children: [
                            const SealDot(),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                eyebrow!.toUpperCase(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  letterSpacing: 1.7,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.muted,
                                  height: 1.2,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                      ],
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.serifText(
                          25,
                          letterSpacing: 1.6,
                          height: 1.2,
                        ),
                      ),
                      if (caption != null && caption!.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          caption!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.muted,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: actions),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Row(
              children: [
                Container(width: 26, height: 2, color: AppTheme.cinnabar),
                const SizedBox(width: 6),
                Expanded(child: Container(height: 1, color: AppTheme.hairline)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 朱砂方印：App 的记忆点。用于品牌、模块、空态。
class SealMark extends StatelessWidget {
  final String text;
  final double size;
  final bool filled;

  const SealMark({
    Key? key,
    this.text = '然',
    this.size = 44,
    this.filled = true,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final fg = filled ? AppTheme.surface : AppTheme.cinnabar;
    final bg = filled ? AppTheme.cinnabar : AppTheme.cinnabarWash;
    final radius = BorderRadius.circular(size < 24 ? 2 : 3);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: radius,
        border: Border.all(
          color: filled ? AppTheme.cinnabarDeep : AppTheme.cinnabar,
          width: math.max(1, size * 0.035),
        ),
        boxShadow: filled
            ? const [
                BoxShadow(
                  color: Color(0x268E2519),
                  offset: Offset(0, 2),
                  blurRadius: 0,
                ),
              ]
            : null,
      ),
      padding: EdgeInsets.all(size * 0.1),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(1.5),
          border: Border.all(
            color: fg.withOpacity(size >= 30 ? 0.65 : 0),
            width: 0.8,
          ),
        ),
        child: FittedBox(
          fit: BoxFit.contain,
          child: Text(
            text,
            style: AppTheme.serifText(
              size * 0.56,
              color: fg,
              letterSpacing: 0,
              height: 1.0,
            ),
          ),
        ),
      ),
    );
  }
}

/// 眉标前的小朱砂方块。
class SealDot extends StatelessWidget {
  final double size;
  const SealDot({Key? key, this.size = 6}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppTheme.cinnabar,
        borderRadius: BorderRadius.circular(1),
      ),
    );
  }
}

/// 带编号的小节标题：「01 / 安全」+ 说明。
class RzSectionTitle extends StatelessWidget {
  final String index;
  final String title;
  final String? subtitle;

  const RzSectionTitle({
    Key? key,
    required this.index,
    required this.title,
    this.subtitle,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12, top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2, right: 10),
            child: Text(
              index,
              style: AppTheme.serifText(
                12,
                color: AppTheme.cinnabar,
                letterSpacing: 1.2,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTheme.serifText(17, letterSpacing: 1.3),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.muted,
                      height: 1.5,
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

/// 纸面卡片：细线边框 + 硬投影（印刷品的「压痕」），不用大圆角。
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
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppTheme.hairline),
        boxShadow: shadow
            ? const [
                BoxShadow(
                  color: Color(0x101C1A17),
                  offset: Offset(0, 2),
                  blurRadius: 0,
                ),
              ]
            : null,
      ),
      child: child,
    );
  }
}

/// 设置类菜单行：方形图标底 + 标题/摘要 + 右侧箭头。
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
    final iconColor = danger
        ? AppTheme.cinnabarDeep
        : accent
            ? AppTheme.jade
            : AppTheme.ink;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: danger
                    ? AppTheme.cinnabarWash
                    : accent
                        ? AppTheme.jadeWash
                        : AppTheme.paperDeep,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: danger
                      ? AppTheme.cinnabar.withOpacity(0.35)
                      : accent
                          ? AppTheme.jade.withOpacity(0.3)
                          : AppTheme.hairline,
                ),
              ),
              child: Icon(icon, size: 20, color: iconColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: danger ? AppTheme.cinnabarDeep : AppTheme.ink,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.muted,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            const Icon(
              Icons.chevron_right_rounded,
              size: 19,
              color: AppTheme.muted,
            ),
          ],
        ),
      ),
    );
  }
}

/// 提示条的色调。
enum RzNoteTone { neutral, accent, success, warn }

/// 提示条：淡染底 + 左侧粗竖线，替代通用圆角信息框。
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
    late final Color rule;
    switch (tone) {
      case RzNoteTone.accent:
        bg = AppTheme.cinnabarWash;
        rule = AppTheme.cinnabar;
        break;
      case RzNoteTone.success:
        bg = AppTheme.jadeWash;
        rule = AppTheme.jade;
        break;
      case RzNoteTone.warn:
        bg = AppTheme.ochreWash;
        rule = AppTheme.ochre;
        break;
      case RzNoteTone.neutral:
        bg = AppTheme.paperDeep;
        rule = AppTheme.inkSoft;
        break;
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: Container(
        color: bg,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 2.5, color: rule),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(12, 11, trailing == null ? 12 : 4, 11),
                  child: Text(
                    text,
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.65,
                      color: AppTheme.inkSoft,
                    ),
                  ),
                ),
              ),
              if (trailing != null)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: trailing,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 小标签（分类等）。
class RzTag extends StatelessWidget {
  final String text;
  final Color? color;

  const RzTag(this.text, {Key? key, this.color}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppTheme.inkSoft;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: c.withOpacity(0.45), width: 1),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          height: 1.3,
          color: c,
          letterSpacing: 0.4,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

/// 入场动效容器：一次编排好的错峰上浮 + 淡入（间隔 70~100ms）。
/// 系统开启「减少动态效果」时直接呈现终态。
class RzReveal extends StatefulWidget {
  final Widget child;
  final int delayMs;
  final double dy;

  const RzReveal({
    Key? key,
    required this.child,
    this.delayMs = 0,
    this.dy = 14,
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
      duration: const Duration(milliseconds: 420),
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

/// 空态：方印 + 标题 + 说明。
class RzEmptyState extends StatelessWidget {
  final String seal;
  final String title;
  final String? hint;

  const RzEmptyState({
    Key? key,
    this.seal = '空',
    required this.title,
    this.hint,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SealMark(text: seal, size: 58, filled: false),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTheme.serifText(18, letterSpacing: 1.3),
            ),
            if (hint != null) ...[
              const SizedBox(height: 6),
              Text(
                hint!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.muted,
                  height: 1.6,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
