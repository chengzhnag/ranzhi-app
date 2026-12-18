import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/password_generator.dart';
import '../data/vault_repository.dart';

/// 统计页：密码库的分类分布 + 密码强度分布。
/// 视觉：大号宋体总数压顶，环形图与强度刻度都换成墨/朱/赭/青色板。
/// 用 CustomPainter 自绘，不引入 charts 依赖（保持体积与兼容性）。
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
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              ),
            )
          : _total == 0
              ? const RzEmptyState(
                  seal: '计',
                  title: '还没有密码记录',
                  hint: '先去添加几条，这里会显示分类分布与密码强度',
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 32),
                  children: [
                    // 总数：宋体大数字 + 细线
                    RzReveal(
                      delayMs: 0,
                      child: Column(
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '$_total',
                                style: AppTheme.serifText(
                                  62,
                                  letterSpacing: 0,
                                  height: 0.95,
                                ),
                              ),
                              const Padding(
                                padding: EdgeInsets.only(left: 8, bottom: 9),
                                child: Text(
                                  '条记录',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: AppTheme.muted,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ),
                              const Spacer(),
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    RzTag('${_byCategory.length} 个分类',
                                        color: AppTheme.inkSoft),
                                    const SizedBox(height: 5),
                                    const Text(
                                      '总览 / OVERVIEW',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        letterSpacing: 1.4,
                                        fontWeight: FontWeight.w600,
                                        color: AppTheme.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Container(
                                width: 26,
                                height: 2,
                                color: AppTheme.cinnabar,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Container(
                                    height: 1, color: AppTheme.hairline),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    RzReveal(
                      delayMs: 70,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const RzSectionTitle(
                            index: '01',
                            title: '分类分布',
                            subtitle: '按条目所属分类统计数量',
                          ),
                          _categoryChart(),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    RzReveal(
                      delayMs: 130,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const RzSectionTitle(
                            index: '02',
                            title: '密码强度分布',
                            subtitle: '很弱 / 弱 / 一般 / 强 / 很强',
                          ),
                          _strengthChart(),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    RzReveal(delayMs: 190, child: _advice()),
                  ],
                ),
    );
  }

  /// 左：环形图；右：分类图例。
  Widget _categoryChart() {
    final entries = _byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
      child: Row(
        children: [
          SizedBox(
            width: 138,
            height: 138,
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
                      '${entries.length}',
                      style: AppTheme.serifText(26, letterSpacing: 0, height: 1.0),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      '个分类',
                      style: TextStyle(fontSize: 10.5, color: AppTheme.muted),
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
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: _colorsFor(entries.length)[i],
                            borderRadius: BorderRadius.circular(1),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            entries[i].key,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppTheme.inkSoft,
                            ),
                          ),
                        ),
                        Text(
                          '${entries[i].value}',
                          style: AppTheme.serifText(
                            13,
                            letterSpacing: 0,
                            color: AppTheme.ink,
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

  /// 强度分布条形图（细条 + 宋体数字）。
  Widget _strengthChart() {
    const labels = ['很弱', '弱', '一般', '强', '很强'];
    final max = _strengthBuckets.reduce(math.max).clamp(1, 999);
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(
        children: [
          for (int i = 0; i < 5; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  SizedBox(
                    width: 36,
                    child: Text(
                      labels[i],
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.inkSoft,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(1),
                      child: LinearProgressIndicator(
                        value: _strengthBuckets[i] / max,
                        minHeight: 6,
                        backgroundColor: AppTheme.hairline,
                        valueColor: AlwaysStoppedAnimation(_strengthColor(i)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 26,
                    child: Text(
                      '${_strengthBuckets[i]}',
                      textAlign: TextAlign.right,
                      style: AppTheme.serifText(
                        13,
                        letterSpacing: 0,
                        color: _strengthBuckets[i] == 0
                            ? AppTheme.muted
                            : AppTheme.ink,
                        weight: FontWeight.w400,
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
      tone: weak > 0 ? RzNoteTone.accent : RzNoteTone.success,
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
    final radius = math.min(size.width, size.height) / 2 - 4;
    final strokeWidth = radius * 0.4;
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
        sweep - 0.022, // 留一点缝隙，像分段印泥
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
