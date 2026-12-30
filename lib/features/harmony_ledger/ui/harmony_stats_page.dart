import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/harmony_models.dart';
import '../data/harmony_store.dart';
import 'harmony_charts.dart';
import 'harmony_ledgers_page.dart';
import 'harmony_widgets.dart';

/// 统计概览页（V2）：结余 + 关键数字 + 月度收送双柱图 + 事项分布环形图 + 礼簿提醒。
class HarmonyStatsPage extends StatefulWidget {
  final HarmonyStore store;

  const HarmonyStatsPage({Key? key, required this.store}) : super(key: key);

  @override
  State<HarmonyStatsPage> createState() => _HarmonyStatsPageState();
}

class _HarmonyStatsPageState extends State<HarmonyStatsPage> {
  Future<void> _openLedger(String ledgerId) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HarmonyLedgerDetailPage(
          store: widget.store,
          ledgerId: ledgerId,
        ),
      ),
    );
  }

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
        if (widget.store.initialLoading) {
          return const HarmonyLoadingState(message: '正在拉取礼尚数据…');
        }
        final s = widget.store.summary;
        final d = widget.store.detailed;
        return RzScaffold(
          header: false,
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
              const RzSectionTitle(
                title: '月度趋势',
                subtitle: '最近 6 个月收送对比',
              ),
              const SizedBox(height: 8),
              RzSheet(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                child: HarmonyMonthlyBarChart(trends: d.monthlyTrends),
              ),
              const SizedBox(height: 18),
              const RzSectionTitle(
                title: '事项分布',
                subtitle: '按礼金总额统计',
              ),
              const SizedBox(height: 8),
              RzSheet(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                child: HarmonyCategoryDonutChart(
                    items: d.categoryDistribution),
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
                          (r) => Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: () => _openLedger(r.id),
                              child: Padding(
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
                                        DateTime.fromMillisecondsSinceEpoch(
                                            r.date),
                                      ),
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.muted,
                                      ),
                                    ),
                                    Icon(Icons.chevron_right_rounded,
                                        size: 15, color: AppTheme.faint),
                                  ],
                                ),
                              ),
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
