import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../data/password_generator.dart';
import '../data/vault_repository.dart';

/// V2 统计页：密码库的分类分布 + 密码强度分布。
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
    return Scaffold(
      appBar: AppBar(title: const Text('统计')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _total == 0
              ? const Center(
                  child: Text('还没有密码记录，先去添加几条吧',
                      style: TextStyle(color: Colors.grey)),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _sectionTitle('分类分布'),
                      _categoryChart(),
                      const SizedBox(height: 28),
                      _sectionTitle('密码强度分布'),
                      _strengthChart(),
                      const SizedBox(height: 20),
                      _advice(),
                    ],
                  ),
                ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(
          text,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
      );

  /// 左：环形图；右：分类图例。
  Widget _categoryChart() {
    final entries = _byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            SizedBox(
              width: 150,
              height: 150,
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
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Text('总数', style: TextStyle(fontSize: 12)),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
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
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: _colorsFor(entries.length)[i],
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              entries[i].key,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                          Text(
                            '${entries[i].value}',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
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
      ),
    );
  }

  /// 强度分布条形图。
  Widget _strengthChart() {
    final labels = ['很弱', '弱', '一般', '强', '很强'];
    final max = _strengthBuckets.reduce(math.max).clamp(1, 999);
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            for (int i = 0; i < 5; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    SizedBox(width: 36, child: Text(labels[i], style: const TextStyle(fontSize: 12))),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: _strengthBuckets[i] / max,
                          minHeight: 14,
                          backgroundColor: Colors.grey.shade200,
                          valueColor: AlwaysStoppedAnimation(_strengthColor(i)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 24,
                      child: Text(
                        '${_strengthBuckets[i]}',
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _advice() {
    final weak = _strengthBuckets[0] + _strengthBuckets[1];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.primary.withOpacity(0.06),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        weak > 0
            ? '有 $weak 条密码强度偏弱，建议用「强密码生成器」重新生成并更新。'
            : '很好，所有密码强度都在一般以上。继续保持！',
        style: const TextStyle(fontSize: 13, height: 1.5),
      ),
    );
  }

  static const _palette = [
    Color(0xFF5B5FC7),
    Color(0xFF00BFA5),
    Color(0xFFFF8A65),
    Color(0xFF42A5F5),
    Color(0xFFAB47BC),
    Color(0xFFFFCA28),
    Color(0xFF66BB6A),
  ];

  List<Color> _colorsFor(int count) =>
      List.generate(count, (i) => _palette[i % _palette.length]);

  Color _strengthColor(int level) {
    switch (level) {
      case 0:
        return Colors.red.shade400;
      case 1:
        return Colors.orange.shade400;
      case 2:
        return Colors.amber.shade500;
      case 3:
        return Colors.lightGreen;
      default:
        return Colors.green.shade600;
    }
  }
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
    final radius = math.min(size.width, size.height) / 2 - 6;
    final strokeWidth = radius * 0.42;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    double start = -math.pi / 2;
    for (int i = 0; i < values.length; i++) {
      final sweep = 2 * math.pi * (values[i] / total);
      paint.color = colors[i % colors.length];
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius - strokeWidth / 2),
        start,
        sweep - 0.02, // 留一点缝隙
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
