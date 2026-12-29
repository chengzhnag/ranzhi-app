import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/harmony_models.dart';
import '../data/harmony_store.dart';
import 'harmony_widgets.dart';

/// 统计概览页：结余 + 总收/总送 + 最常事项 / 最大单笔 + 轻量月度趋势与分类占比。
/// 完整图表留给 V2；V1 用横向条形，零额外依赖、兼容 Flutter 3.0。
class HarmonyStatsPage extends StatefulWidget {
  final HarmonyStore store;

  const HarmonyStatsPage({Key? key, required this.store}) : super(key: key);

  @override
  State<HarmonyStatsPage> createState() => _HarmonyStatsPageState();
}

class _HarmonyStatsPageState extends State<HarmonyStatsPage> {
  @override
  void initState() {
    super.initState();
    if (widget.store.loggedIn && widget.store.lastSyncedAt == null) {
      widget.store.refresh(silent: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.store,
      builder: (_, __) {
        final s = widget.store.summary;
        final d = widget.store.detailed;
        return RzScaffold(
          title: '统计',
          eyebrow: 'STATISTICS',
          caption: '看看这些年的人情往来',
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 108),
            children: [
              _CompactStatsStrip(summary: s),
              const SizedBox(height: 18),
              const RzSectionTitle(title: '关键数字'),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _InfoCard(
                      icon: Icons.star_outline_rounded,
                      label: '最常往来事项',
                      value: d.topEventType.isEmpty
                          ? '—'
                          : harmonyEventLabel(d.topEventType),
                      color: AppTheme.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _InfoCard(
                      icon: Icons.trending_up_rounded,
                      label: '最大单笔礼金',
                      value: d.maxAmount > 0
                          ? formatHarmonyAmount(d.maxAmount)
                          : '—',
                      color: AppTheme.warn,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  const Expanded(
                    child: RzSectionTitle(
                      title: '月度趋势',
                      subtitle: '最近 6 个月收送对比',
                    ),
                  ),
                  _buildLegend(),
                ],
              ),
              const SizedBox(height: 8),
              RzSheet(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                child: d.monthlyTrends.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 18),
                        child: Center(
                          child: Text('暂无月度数据'),
                        ),
                      )
                    : Column(
                        children: [
                          ...d.monthlyTrends.map(
                            (t) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _TrendRow(trend: t),
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 18),
              const RzSectionTitle(
                title: '事项分布',
                subtitle: '按礼金总额统计',
              ),
              const SizedBox(height: 8),
              RzSheet(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                child: d.categoryDistribution.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 18),
                        child: Center(child: Text('暂无分类数据')),
                      )
                    : Column(
                        children: () {
                          final max = d.categoryDistribution.fold<double>(
                            0,
                            (m, c) => c.value > m ? c.value : m,
                          );
                          return d.categoryDistribution
                              .map((c) => _CategoryRow(item: c, maxValue: max))
                              .toList();
                        }(),
                      ),
              ),
              if (widget.store.reminders.isNotEmpty) ...[
                const SizedBox(height: 18),
                const RzSectionTitle(
                  title: '最近礼簿',
                  subtitle: '来自服务端的礼簿提醒',
                ),
                const SizedBox(height: 8),
                RzSheet(
                  child: Column(
                    children: widget.store.reminders
                        .map(
                          (r) => Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            child: Row(
                              children: [
                                Icon(Icons.event_note_outlined,
                                    size: 15, color: AppTheme.primary),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    r.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: AppTheme.ink,
                                    ),
                                  ),
                                ),
                                Text(
                                  formatHarmonyDate(
                                    DateTime.fromMillisecondsSinceEpoch(r.date),
                                  ),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppTheme.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildLegend() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _legendDot(HarmonyTone.receive, '收到'),
        const SizedBox(width: 10),
        _legendDot(HarmonyTone.give, '送出'),
      ],
    );
  }

  Widget _legendDot(Color color, String label) {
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

/// 统计页紧凑摘要条：三项核心数字并排，把首屏空间让给趋势与分布。
class _CompactStatsStrip extends StatelessWidget {
  final HarmonySummary summary;

  const _CompactStatsStrip({Key? key, required this.summary}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(8, 13, 8, 13),
      child: Row(
        children: [
          Expanded(
            child: _cell(
              '当前结余',
              formatHarmonySigned(summary.netBalance),
              AppTheme.ink,
            ),
          ),
          Container(width: 1, height: 34, color: AppTheme.hairline),
          Expanded(
            child: _cell(
              '总收到',
              formatHarmonyAmount(summary.totalReceived),
              HarmonyTone.receive,
            ),
          ),
          Container(width: 1, height: 34, color: AppTheme.hairline),
          Expanded(
            child: _cell(
              '总送出',
              formatHarmonyAmount(summary.totalGiven),
              HarmonyTone.give,
            ),
          ),
        ],
      ),
    );
  }

  Widget _cell(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 10.5, color: AppTheme.muted),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: AppTheme.mono,
            fontFeatures: AppTheme.tabular,
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const _InfoCard({
    Key? key,
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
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
                  color: color.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 14, color: color),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                ),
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
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _TrendRow extends StatelessWidget {
  final HarmonyMonthlyTrend trend;

  const _TrendRow({Key? key, required this.trend}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final max = trend.give > trend.receive ? trend.give : trend.receive;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              trend.month,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppTheme.inkSoft,
              ),
            ),
            const Spacer(),
            Text(
              '收 ${formatHarmonyAmount(trend.receive)}',
              style:
                  TextStyle(fontSize: 10.5, color: HarmonyTone.receive),
            ),
            const SizedBox(width: 8),
            Text(
              '送 ${formatHarmonyAmount(trend.give)}',
              style: TextStyle(fontSize: 10.5, color: HarmonyTone.give),
            ),
          ],
        ),
        const SizedBox(height: 6),
        _bar(trend.receive, max, HarmonyTone.receive),
        const SizedBox(height: 4),
        _bar(trend.give, max, HarmonyTone.give),
      ],
    );
  }

  Widget _bar(double value, double max, Color color) {
    final ratio = max > 0 ? (value / max).clamp(0.0, 1.0) : 0.0;
    return Container(
      height: 6,
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: ratio > 0 ? ratio : 0.001,
          child: Container(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  final HarmonyCategoryItem item;
  final double maxValue;

  const _CategoryRow({
    Key? key,
    required this.item,
    required this.maxValue,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(harmonyEventIcon(item.name),
              size: 15, color: AppTheme.primary),
          const SizedBox(width: 7),
          SizedBox(
            width: 44,
            child: Text(
              item.label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.inkSoft,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              height: 7,
              decoration: BoxDecoration(
                color: AppTheme.surfaceAlt,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: maxValue > 0
                      ? (item.value / maxValue).clamp(0.0, 1.0)
                      : 0.001,
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withOpacity(0.65),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            formatHarmonyAmount(item.value),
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
    );
  }
}
