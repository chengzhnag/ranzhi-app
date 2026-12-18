import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/password_generator.dart';
import '../data/vault_repository.dart';

/// 统计页：密码库的分类分布 + 密码强度分布。
/// 视觉：三张紧凑数据小卡 + 白卡环形图 / 强度条；CustomPainter 自绘，无额外依赖。
class StatsPage extends StatefulWidget {
  final VaultRepository repository;
  const StatsPage({Key? key, required this.repository}) : super(key: key);

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  bool _loading = true;
  Map<String, int> _byCategory = {};
  List<int> _strengthBuckets = List.filled(5, 0);
  int _total = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final byCategory = await widget.repository.countByCategory();
      final passwords = await widget.repository.allPasswords();
      final buckets = List<int>.filled(5, 0);
      for (final pwd in passwords) {
        final s = PasswordGenerator.strength(pwd).clamp(0, 4);
        buckets[s]++;
      }
      if (mounted) {
        setState(() {
          _byCategory = byCategory;
          _strengthBuckets = buckets;
          _total = passwords.length;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '模块 01 · 分析',
      title: '统计',
      body: _loading
          ? const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : _total == 0
              ? const RzEmptyState(
                  icon: Icons.bar_chart_rounded,
                  title: '还没有密码记录',
                  hint: '先去添加几条，这里会显示分类分布与密码强度',
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                  children: [
                    // 三个紧凑总览数据卡
                    RzReveal(
                      delayMs: 0,
                      child: Row(
                        children: [
                          Expanded(
                            child: _statCard('总数', '$_total', AppTheme.ink),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _statCard('分类', '${_byCategory.length}',
                                AppTheme.primary),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _statCard(
                              '偏弱',
                              '${_strengthBuckets[0] + _strengthBuckets[1]}',
                              (_strengthBuckets[0] + _strengthBuckets[1]) > 0
                                  ? AppTheme.warn
                                  : AppTheme.success,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    RzReveal(
                      delayMs: 50,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const RzSectionTitle(
                            title: '分类分布',
                            subtitle: '按条目所属分类统计数量',
                          ),
                          _categoryChart(),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    RzReveal(
                      delayMs: 100,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const RzSectionTitle(
                            title: '密码强度分布',
                            subtitle: '很弱 / 弱 / 一般 / 强 / 很强',
                          ),
                          _strengthChart(),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    RzReveal(delayMs: 140, child: _advice()),
                  ],
                ),
    );
  }

  Widget _statCard(String label, String value, Color color) {
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: AppTheme.muted,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              height: 1.05,
              color: color,
              letterSpacing: -0.3,
              fontFeatures: AppTheme.tabular,
            ),
          ),
        ],
      ),
    );
  }

  /// 左：环形图；右：分类图例。
  Widget _categoryChart() {
    final entries = _byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Row(
        children: [
          SizedBox(
            width: 116,
            height: 116,
            child: CustomPaint(
              painter: _DonutPainter(
                values: entries.map((e) => e.value).toList(),
                colors: _colorsFor(entries.length),
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$_total',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        height: 1.05,
                        color: AppTheme.ink,
                        fontFeatures: AppTheme.tabular,
                      ),
                    ),
                    const SizedBox(height: 1),
                    const Text(
                      '条记录',
                      style: TextStyle(fontSize: 9.5, color: AppTheme.muted),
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
              children: [
                for (int i = 0; i < entries.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: _colorsFor(entries.length)[i],
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            entries[i].key,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.inkSoft,
                            ),
                          ),
                        ),
                        Text(
                          '${entries[i].value}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.ink,
                            fontFeatures: AppTheme.tabular,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 强度分布条形图。
  Widget _strengthChart() {
    const labels = ['很弱', '弱', '一般', '强', '很强'];
    final max = _strengthBuckets.reduce(math.max).clamp(1, 999);
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        children: [
          for (int i = 0; i < 5; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  SizedBox(
                    width: 30,
                    child: Text(
                      labels[i],
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppTheme.inkSoft,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: _strengthBuckets[i] / max,
                        minHeight: 6,
                        backgroundColor: AppTheme.surfaceSunken,
                        valueColor:
                            AlwaysStoppedAnimation(_strengthColor(i)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 24,
                    child: Text(
                      '${_strengthBuckets[i]}',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: _strengthBuckets[i] == 0
                            ? AppTheme.faint
                            : AppTheme.ink,
                        fontFeatures: AppTheme.tabular,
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

  Widget _advice() {
    final weak = _strengthBuckets[0] + _strengthBuckets[1];
    return RzInfoNote(
      tone: weak > 0 ? RzNoteTone.warn : RzNoteTone.success,
      text: weak > 0
          ? '有 $weak 条密码强度偏弱，建议用「强密码生成器」重新生成并更新。'
          : '很好，所有密码强度都在一般以上。继续保持！',
    );
  }

  List<Color> _colorsFor(int count) => List.generate(
        count,
        (i) => AppTheme.chartPalette[i % AppTheme.chartPalette.length],
      );

  Color _strengthColor(int level) => AppTheme.strengthColor(level);
}

/// 环形图绘制器。
class _DonutPainter extends CustomPainter {
  final List<int> values;
  final List<Color> colors;
  _DonutPainter({required this.values, required this.colors});

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold<int>(0, (a, b) => a + b);
    if (total == 0) return;

    final rect = Offset.zero & size;
    final center = rect.center;
    final radius = math.min(size.width, size.height) / 2 - 3;
    final strokeWidth = radius * 0.34;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    double start = -math.pi / 2;
    for (int i = 0; i < values.length; i++) {
      final sweep = 2 * math.pi * (values[i] / total);
      paint.color = colors[i % colors.length];
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius - strokeWidth / 2),
        start,
        sweep - 0.03,
        false,
        paint,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) =>
      old.values.join() != values.join();
}
