import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../data/harmony_models.dart';
import 'harmony_widgets.dart';

/// 礼尚账本 V2 图表：月度收送双柱图 + 事项分布环形图。
/// 全部自绘，零第三方依赖，兼容 Flutter 3.0 / Dart 2.17，并随 4 套主题切换配色。

/// 分类图表色板：以当前主题主色为锚点，沿色相环均匀取色，避免撞色。
List<Color> harmonyChartPalette(int count) {
  if (count <= 0) return const <Color>[];
  final base = HSLColor.fromColor(AppTheme.primary);
  return List<Color>.generate(
    count,
    (i) => HSLColor.fromAHSL(
      1,
      (base.hue + i * (360.0 / math.max(count, 4))) % 360,
      math.min(0.55, math.max(0.38, base.saturation)),
      math.min(0.52, math.max(0.42, base.lightness)),
    ).toColor(),
  );
}

/// 月度收送双柱图：[trends] 按月份升序传入。
class HarmonyMonthlyBarChart extends StatelessWidget {
  final List<HarmonyMonthlyTrend> trends;
  final double height;

  const HarmonyMonthlyBarChart({
    Key? key,
    required this.trends,
    this.height = 136,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (trends.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(child: Text('暂无月度数据')),
      );
    }
    final max = trends.fold<double>(
      0,
      (m, t) => math.max(m, math.max(t.give, t.receive)),
    );
    final columns = <Widget>[];
    for (var i = 0; i < trends.length; i++) {
      final t = trends[i];
      final prev = i > 0 ? trends[i - 1].month : null;
      columns.add(
        Expanded(
          child: Column(
            children: [
              SizedBox(
                height: height,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _Bar(
                      value: t.receive,
                      max: max,
                      color: HarmonyTone.receive,
                    ),
                    const SizedBox(width: 3),
                    _Bar(
                      value: t.give,
                      max: max,
                      color: HarmonyTone.give,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 7),
              Text(
                harmonyMonthShortLabel(t.month, previousMonth: prev),
                maxLines: 1,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.muted,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _LegendDot(HarmonyTone.receive, '收到'),
            const SizedBox(width: 12),
            _LegendDot(HarmonyTone.give, '送出'),
            const Spacer(),
            Text(
              max > 0 ? '峰值 ${formatHarmonyAmount(max)}' : '暂无收送',
              style: TextStyle(fontSize: 10, color: AppTheme.faint),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.only(bottom: 4),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: AppTheme.hairline, width: 1),
            ),
          ),
          child: Row(children: columns),
        ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  final double value;
  final double max;
  final Color color;

  const _Bar({
    Key? key,
    required this.value,
    required this.max,
    required this.color,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final ratio = max > 0 ? (value / max).clamp(0.0, 1.0) : 0.0;
    return Container(
      width: 10,
      height: double.infinity,
      alignment: Alignment.bottomCenter,
      child: value <= 0
          ? Container(height: 3, width: 10, color: AppTheme.surfaceAlt)
          : FractionallySizedBox(
              heightFactor: math.max(0.04, ratio),
              child: Container(
                width: 10,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(4),
                  ),
                ),
              ),
            ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot(this.color, this.label, {Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 10.5, color: AppTheme.muted)),
      ],
    );
  }
}

/// 事项分布环形图 + 图例明细：中心显示总额，右侧展示分类占比。
class HarmonyCategoryDonutChart extends StatelessWidget {
  final List<HarmonyCategoryItem> items;
  final double size;

  const HarmonyCategoryDonutChart({
    Key? key,
    required this.items,
    this.size = 116,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Center(child: Text('暂无分类数据')),
      );
    }
    final total = items.fold<double>(0, (s, c) => s + c.value);
    final palette = harmonyChartPalette(items.length);
    final visible = items.take(6).toList();
    final shownColors = palette.take(visible.length).toList();
    final shownTotal = visible.fold<double>(0, (s, c) => s + c.value);
    final others = items.length > 6 ? total - shownTotal : 0.0;
    if (others > 0) {
      visible.add(HarmonyCategoryItem(name: 'other', value: others));
      shownColors.add(AppTheme.faint);
    }
    final radii = <Widget>[
      SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _DonutPainter(
            values: visible.map((e) => e.value).toList(),
            colors: shownColors,
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '合计',
                  style: TextStyle(fontSize: 10, color: AppTheme.muted),
                ),
                const SizedBox(height: 2),
                SizedBox(
                  width: size - 28,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      formatHarmonyAmount(total),
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: AppTheme.mono,
                        fontFeatures: AppTheme.tabular,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: visible.asMap().entries.map((entry) {
            final c = entry.value;
            final percent =
                total > 0 ? (c.value / total * 100).round() : 0;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: shownColors[entry.key],
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 38,
                    child: Text(
                      c.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.inkSoft,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '$percent%',
                    style: TextStyle(fontSize: 10.5, color: AppTheme.faint),
                  ),
                ],
              ),
            );
          }).toList(),
        ),
      ),
    ];
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: radii,
        ),
        const SizedBox(height: 10),
        Container(height: 1, color: AppTheme.hairline),
        const SizedBox(height: 10),
        ...items
            .take(6)
            .map(
              (c) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Icon(
                      harmonyEventIcon(c.name),
                      size: 13,
                      color: AppTheme.muted,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      c.label,
                      style: TextStyle(fontSize: 11, color: AppTheme.muted),
                    ),
                    const Spacer(),
                    Text(
                      formatHarmonyAmount(c.value),
                      style: TextStyle(
                        fontFamily: AppTheme.mono,
                        fontFeatures: AppTheme.tabular,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
            )
            .toList(),
      ],
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<double> values;
  final List<Color> colors;

  const _DonutPainter({required this.values, required this.colors});

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold<double>(0, (s, v) => s + v);
    if (total <= 0) return;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final stroke = radius * 0.32;
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      final sweep = values[i] / total * math.pi * 2;
      if (sweep <= 0) continue;
      final paint = Paint()
        ..color = colors[i % colors.length]
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(rect, start, sweep, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) =>
      old.values != values || old.colors != colors;
}
