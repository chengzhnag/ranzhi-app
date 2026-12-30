import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../../photo_collage/data/collage_native.dart';
import '../data/harmony_models.dart';
import '../data/harmony_store.dart';
import 'harmony_ledger_export_page.dart';
import 'harmony_record_editor_page.dart';
import 'harmony_widgets.dart';

/// 往来时间轴（V3）：按年 / 月串起全部礼金记录，支持分页加载与导出长图。
/// 数据来自服务端 /api/records/timeline，附带关联礼簿信息。
class HarmonyTimelinePage extends StatefulWidget {
  final HarmonyStore store;

  const HarmonyTimelinePage({Key? key, required this.store}) : super(key: key);

  @override
  State<HarmonyTimelinePage> createState() => _HarmonyTimelinePageState();
}

class _HarmonyTimelinePageState extends State<HarmonyTimelinePage> {
  final ScrollController _scroll = ScrollController();
  List<HarmonyRecord> _records = const [];
  int _page = 1;
  int _totalPages = 1;
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  int _lastDataVersion = -1;

  @override
  void initState() {
    super.initState();
    _lastDataVersion = widget.store.dataVersion;
    widget.store.addListener(_onStoreChanged);
    _scroll.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void dispose() {
    widget.store.removeListener(_onStoreChanged);
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onStoreChanged() {
    final version = widget.store.dataVersion;
    if (_lastDataVersion < 0) {
      _lastDataVersion = version;
      return;
    }
    if (version == _lastDataVersion) return;
    _lastDataVersion = version;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load(reset: true);
    });
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 80) {
      _loadMore();
    }
  }

  Future<void> _load({required bool reset}) async {
    if (reset) {
      _page = 1;
      _totalPages = 1;
      _loading = true;
    } else {
      _loadingMore = true;
    }
    if (mounted) setState(() {});
    try {
      final result = await widget.store.fetchTimelinePage(
        page: reset ? 1 : _page + 1,
        limit: 30,
      );
      if (!mounted) return;
      _records = reset ? result.records : [..._records, ...result.records];
      _page = result.page;
      _totalPages = result.totalPages < 1 ? 1 : result.totalPages;
      _total = result.total > _records.length ? result.total : _records.length;
      _error = null;
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || _page >= _totalPages) return;
    await _load(reset: false);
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
    if (saved == true && mounted) _load(reset: true);
  }

  Future<void> _openExport() async {
    if (_loading) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HarmonyTimelineExportPage(
          records: _records,
          total: _total,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final received = _records
        .where((r) => r.type == HarmonyType.receive)
        .fold<double>(0, (s, r) => s + r.amount);
    final given = _records
        .where((r) => r.type == HarmonyType.give)
        .fold<double>(0, (s, r) => s + r.amount);
    final groups = groupTimelineByYearMonth(_records);

    return RzScaffold(
      title: '往来时间轴',
      eyebrow: 'TIMELINE',
      caption: '按年月串起全部人情往来',
      actions: [
        RzHeaderButton(
          icon: Icons.image_outlined,
          tooltip: '导出时间轴长图',
          onTap: _loading || _records.isEmpty ? null : _openExport,
        ),
      ],
      body: ListView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          RzSheet(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Row(
              children: [
                Expanded(
                    child: _cell('已载入', '${_records.length} 笔', AppTheme.ink)),
                Container(width: 1, height: 30, color: AppTheme.hairline),
                Expanded(
                  child: _cell('收到', formatHarmonyAmount(received),
                      HarmonyTone.receive),
                ),
                Container(width: 1, height: 30, color: AppTheme.hairline),
                Expanded(
                  child: _cell(
                      '送出', formatHarmonyAmount(given), HarmonyTone.give),
                ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            RzInfoNote(text: _error!, tone: RzNoteTone.warn),
          ],
          const SizedBox(height: 16),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 42),
              child: Center(
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (_records.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 36),
              child: RzEmptyState(
                icon: Icons.timeline_rounded,
                title: '还没有往来记录',
                hint: '记下第一笔礼金，时间轴就会自动排好',
              ),
            )
          else
            ...groups.entries.map(
              (year) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
                    child: Row(
                      children: [
                        Container(
                          width: 4,
                          height: 16,
                          decoration: BoxDecoration(
                            color: AppTheme.primary,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Text(
                          '${year.key} 年',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.ink,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${year.value.values.fold<int>(0, (s, list) => s + list.length)} 笔',
                          style:
                              TextStyle(fontSize: 11, color: AppTheme.muted),
                        ),
                      ],
                    ),
                  ),
                  ...year.value.entries.map(
                    (month) => _TimelineMonth(
                      month: month.key,
                      records: month.value,
                      onTap: _openRecord,
                    ),
                  ),
                ],
              ),
            ),
          if (_loadingMore)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (!_loading && _page < _totalPages)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: HarmonySecondaryButton(
                  label: '加载更多（$_total 笔）',
                  icon: Icons.expand_more_rounded,
                  onPressed: _loadMore,
                ),
              ),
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
        FittedBox(
          fit: BoxFit.scaleDown,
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
      ],
    );
  }
}

/// 按「年 → 月」分组，保持服务端返回的时间倒序。
Map<String, Map<String, List<HarmonyRecord>>> groupTimelineByYearMonth(
  List<HarmonyRecord> records,
) {
  final years = <String, Map<String, List<HarmonyRecord>>>{};
  for (final r in records) {
    final year = '${r.dateTime.year}';
    final month = r.monthKey.split('-').last;
    final months = years.putIfAbsent(year, () => <String, List<HarmonyRecord>>{});
    months.putIfAbsent(month, () => <HarmonyRecord>[]).add(r);
  }
  return years;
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
          padding: const EdgeInsets.fromLTRB(4, 2, 2, 8),
          child: Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: HarmonyTone.receive,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                '$month 月',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.muted,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: Container(height: 1, color: AppTheme.hairline)),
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

/// 时间轴长图导出页（V3）：预览并保存 / 系统分享全部往来明细。
class HarmonyTimelineExportPage extends StatefulWidget {
  final List<HarmonyRecord> records;
  final int total;

  const HarmonyTimelineExportPage({
    Key? key,
    required this.records,
    required this.total,
  }) : super(key: key);

  @override
  State<HarmonyTimelineExportPage> createState() =>
      _HarmonyTimelineExportPageState();
}

class _HarmonyTimelineExportPageState extends State<HarmonyTimelineExportPage> {
  final GlobalKey _cardKey = GlobalKey();
  bool _busy = false;

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final path = await renderHarmonyExportPng(_cardKey);
      if (path == null) throw const CollageNativeException('生成图片失败');
      await saveHarmonyExportPng(
        path: path,
        displayName: '礼尚-往来时间轴.png',
      );
      _toast('已保存到相册');
    } on CollageNativeException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('生成时间轴长图失败，请重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final path = await renderHarmonyExportPng(_cardKey);
      if (path == null) throw const CollageNativeException('生成图片失败');
      await shareHarmonyExportPng(
        path: path,
        title: '分享礼尚往来时间轴',
      );
    } on CollageNativeException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('分享时间轴失败，请重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      title: '导出往来时间轴',
      eyebrow: 'EXPORT TIMELINE',
      caption: '可保存相册或发给家人核对',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          RepaintBoundary(
            key: _cardKey,
            child: _TimelineExportCard(
              records: widget.records,
              total: widget.total,
            ),
          ),
          const SizedBox(height: 16),
          HarmonyPrimaryButton(
            label: '保存到相册',
            icon: Icons.save_alt_rounded,
            loading: _busy,
            onPressed: _busy ? null : _save,
          ),
          const SizedBox(height: 10),
          HarmonySecondaryButton(
            label: '系统分享这张长图',
            icon: Icons.share_outlined,
            fullWidth: true,
            loading: _busy,
            onPressed: _busy ? null : _share,
          ),
        ],
      ),
    );
  }
}

class _TimelineExportCard extends StatelessWidget {
  final List<HarmonyRecord> records;
  final int total;

  const _TimelineExportCard({
    Key? key,
    required this.records,
    required this.total,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final received = records
        .where((r) => r.type == HarmonyType.receive)
        .fold<double>(0, (s, r) => s + r.amount);
    final given = records
        .where((r) => r.type == HarmonyType.give)
        .fold<double>(0, (s, r) => s + r.amount);
    final groups = groupTimelineByYearMonth(records);

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.hairline),
      ),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.timeline_rounded,
                  size: 16, color: HarmonyTone.give),
              const SizedBox(width: 6),
              Text(
                '礼尚 · 往来时间轴',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: HarmonyTone.give,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '共 ${total > records.length ? total : records.length} 笔往来',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: AppTheme.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '生成于 ${formatHarmonyDateTime(DateTime.now())}',
            style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            decoration: BoxDecoration(
              color: AppTheme.surfaceAlt,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _stat('收到', formatHarmonyAmount(received),
                      HarmonyTone.receive),
                ),
                Expanded(
                  child: _stat(
                      '送出', formatHarmonyAmount(given), HarmonyTone.give),
                ),
                Expanded(
                  child: _stat('结余', formatHarmonySigned(received - given),
                      AppTheme.ink),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (records.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text(
                '还没有往来记录',
                style: TextStyle(fontSize: 12, color: AppTheme.faint),
              ),
            )
          else
            ...groups.entries.map(
              (year) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${year.key} 年',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.inkSoft,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ...year.value.entries.map(
                      (month) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${month.key} 月',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.muted,
                              ),
                            ),
                            const SizedBox(height: 4),
                            ...month.value.map(
                              (r) => Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: _ExportRow(record: r),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 10),
          Container(height: 1, color: AppTheme.hairline),
          const SizedBox(height: 10),
          Text(
            '由「然之 · 礼尚账本」生成',
            style: TextStyle(fontSize: 10, color: AppTheme.faint),
          ),
        ],
      ),
    );
  }

  Widget _stat(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 10.5, color: AppTheme.muted)),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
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
      ],
    );
  }
}

class _ExportRow extends StatelessWidget {
  final HarmonyRecord record;

  const _ExportRow({Key? key, required this.record}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isGive = record.type == HarmonyType.give;
    final color = isGive ? HarmonyTone.give : HarmonyTone.receive;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  record.personName.isEmpty ? '未填写姓名' : record.personName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${record.dateText} · ${harmonyEventLabel(record.eventType)}'
                  '${record.ledger?.title != null ? ' · ${record.ledger!.title}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: AppTheme.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            formatHarmonyFlow(record.amount, record.type),
            style: TextStyle(
              fontFamily: AppTheme.mono,
              fontFeatures: AppTheme.tabular,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
