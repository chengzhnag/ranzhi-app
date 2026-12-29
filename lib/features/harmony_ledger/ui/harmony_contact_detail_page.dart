import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/harmony_models.dart';
import '../data/harmony_store.dart';
import 'harmony_charts.dart';
import 'harmony_record_editor_page.dart';
import 'harmony_widgets.dart';

/// 联系人详情（V2）：收送结余 + 月度趋势柱状图 + 事项分布环形图 + 往来时间轴。
class HarmonyContactDetailPage extends StatefulWidget {
  final HarmonyStore store;
  final HarmonyContact contact;

  const HarmonyContactDetailPage({
    Key? key,
    required this.store,
    required this.contact,
  }) : super(key: key);

  @override
  State<HarmonyContactDetailPage> createState() =>
      _HarmonyContactDetailPageState();
}

class _HarmonyContactDetailPageState extends State<HarmonyContactDetailPage> {
  List<HarmonyRecord> _records = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.store.fetchContactRecords(widget.contact.id);
      if (mounted) setState(() => _records = list);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openRecord(HarmonyRecord record) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => HarmonyRecordEditorPage(
          store: widget.store,
          record: record,
        ),
      ),
    );
    if (saved == true && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final received = _records
        .where((r) => r.type == HarmonyType.receive)
        .fold<double>(0, (s, r) => s + r.amount);
    final given = _records
        .where((r) => r.type == HarmonyType.give)
        .fold<double>(0, (s, r) => s + r.amount);
    final trends = harmonyMonthlyTrends(_records, months: 6);
    final categories = harmonyCategoryDistribution(_records);
    final groups = _groupByMonth(_records);

    return RzScaffold(
      title: widget.contact.name,
      eyebrow: 'CONTACT DETAIL',
      caption: widget.contact.remarks.isNotEmpty ? widget.contact.remarks : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          _ContactHeader(
            contact: widget.contact,
            received: received,
            given: given,
            count: _records.length,
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            RzInfoNote(text: _error!, tone: RzNoteTone.warn),
          ],
          const SizedBox(height: 18),
          const RzSectionTitle(
            title: '月度收送',
            subtitle: '最近 6 个月',
          ),
          const SizedBox(height: 8),
          RzSheet(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            child: _loading
                ? const _ChartSkeleton(height: 160)
                : HarmonyMonthlyBarChart(trends: trends),
          ),
          const SizedBox(height: 18),
          const RzSectionTitle(
            title: '事项分布',
            subtitle: '按礼金总额',
          ),
          const SizedBox(height: 8),
          RzSheet(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            child: _loading
                ? const _ChartSkeleton(height: 140)
                : HarmonyCategoryDonutChart(items: categories),
          ),
          const SizedBox(height: 18),
          RzSectionTitle(
            title: '往来时间轴',
            subtitle: '${_records.length} 笔',
          ),
          const SizedBox(height: 8),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (_records.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: RzEmptyState(
                icon: Icons.receipt_long_outlined,
                title: '还没有往来记录',
                hint: '记一笔时选这个联系人，或填相同姓名',
              ),
            )
          else
            ...groups.entries.map(
              (entry) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _TimelineMonth(
                  month: entry.key,
                  records: entry.value,
                  onTap: _openRecord,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 按月份分组，保持服务端返回的倒序。
  Map<String, List<HarmonyRecord>> _groupByMonth(List<HarmonyRecord> records) {
    final result = <String, List<HarmonyRecord>>{};
    for (final r in records) {
      result.putIfAbsent(r.monthKey, () => <HarmonyRecord>[]).add(r);
    }
    return result;
  }
}

class _ContactHeader extends StatelessWidget {
  final HarmonyContact contact;
  final double received;
  final double given;
  final int count;

  const _ContactHeader({
    Key? key,
    required this.contact,
    required this.received,
    required this.given,
    required this.count,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(
        children: [
          Row(
            children: [
              HarmonyAvatar(name: contact.name, size: 46),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      contact.name,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      contact.remarks.isNotEmpty
                          ? '${contact.remarks} · $count 笔往来'
                          : '$count 笔往来',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(height: 1, color: AppTheme.hairline),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _cell('收到', formatHarmonyAmount(received),
                    HarmonyTone.receive),
              ),
              Container(width: 1, height: 30, color: AppTheme.hairline),
              Expanded(
                child: _cell('送出', formatHarmonyAmount(given),
                    HarmonyTone.give),
              ),
              Container(width: 1, height: 30, color: AppTheme.hairline),
              Expanded(
                child: _cell(
                  '结余',
                  formatHarmonySigned(received - given),
                  AppTheme.ink,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _cell(String label, String value, Color color) {
    return Column(
      children: [
        Text(label, style: TextStyle(fontSize: 10.5, color: AppTheme.muted)),
        const SizedBox(height: 3),
        SizedBox(
          width: double.infinity,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.center,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                fontFamily: AppTheme.mono,
                fontFeatures: AppTheme.tabular,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TimelineMonth extends StatelessWidget {
  final String month;
  final List<HarmonyRecord> records;
  final Future<void> Function(HarmonyRecord) onTap;

  const _TimelineMonth({
    Key? key,
    required this.month,
    required this.records,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 4, 2, 8),
          child: Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: HarmonyTone.give,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                month.replaceFirst('-', '/'),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.muted,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(height: 1, color: AppTheme.hairline),
              ),
            ],
          ),
        ),
        ...records.map(
          (r) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: HarmonyRecordCard(
              record: r,
              onTap: () => onTap(r),
            ),
          ),
        ),
      ],
    );
  }
}

class _ChartSkeleton extends StatelessWidget {
  final double height;

  const _ChartSkeleton({Key? key, required this.height}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: const Center(
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
    );
  }
}
