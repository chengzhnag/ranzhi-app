import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/harmony_models.dart';
import '../data/harmony_store.dart';
import 'harmony_ledger_export_page.dart';
import 'harmony_record_editor_page.dart';
import 'harmony_widgets.dart';

/// 礼簿列表页：一场宴席 / 一次活动的礼金集合，按日期倒序。
class HarmonyLedgersPage extends StatefulWidget {
  final HarmonyStore store;

  const HarmonyLedgersPage({Key? key, required this.store}) : super(key: key);

  @override
  State<HarmonyLedgersPage> createState() => _HarmonyLedgersPageState();
}

class _HarmonyLedgersPageState extends State<HarmonyLedgersPage> {
  Future<void> _openEditor({HarmonyLedger? existing}) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _LedgerEditorDialog(
        store: widget.store,
        existing: existing,
      ),
    );
    if (saved == true && mounted && existing != null) {
      // 列表数据由 store 通知刷新。
    }
  }

  Future<void> _openDetail(HarmonyLedger ledger) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HarmonyLedgerDetailPage(
          store: widget.store,
          ledgerId: ledger.id,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.store,
      builder: (_, __) {
        if (widget.store.initialLoading) {
          return const HarmonyLoadingState(message: '正在拉取礼簿…');
        }
        final ledgers = widget.store.ledgers;
        return RzScaffold(
          header: false,
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 108),
            children: [
              Row(
                children: [
                  Expanded(
                    child: RzSectionTitle(
                      title: '全部礼簿',
                      subtitle: '${ledgers.length} 本',
                    ),
                  ),
                  const Spacer(),
                  HarmonySecondaryButton(
                    label: '新建礼簿',
                    icon: Icons.add_rounded,
                    onPressed: () => _openEditor(),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (ledgers.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 28),
                  child: Column(
                    children: [
                      const RzEmptyState(
                        icon: Icons.menu_book_outlined,
                        title: '还没有礼簿',
                        hint: '办宴席或参加活动前建一本，把礼金归到一起',
                      ),
                      const SizedBox(height: 4),
                      HarmonySecondaryButton(
                        label: '新建第一本礼簿',
                        icon: Icons.add_rounded,
                        onPressed: () => _openEditor(),
                      ),
                    ],
                  ),
                )
              else
                ...ledgers.map(
                  (l) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _LedgerCard(
                      ledger: l,
                      onTap: () => _openDetail(l),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _LedgerCard extends StatelessWidget {
  final HarmonyLedger ledger;
  final VoidCallback onTap;

  const _LedgerCard({Key? key, required this.ledger, required this.onTap})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  RzIconBadge(
                    icon: Icons.menu_book_outlined,
                    size: 34,
                    color: AppTheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ledger.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(Icons.calendar_today_outlined,
                                size: 11, color: AppTheme.faint),
                            const SizedBox(width: 3),
                            Text(
                              ledger.dateText,
                              style:
                                  TextStyle(fontSize: 11, color: AppTheme.muted),
                            ),
                            if (ledger.description.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  ledger.description,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 11, color: AppTheme.faint),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded,
                      size: 16, color: AppTheme.faint),
                ],
              ),
              const SizedBox(height: 12),
              Container(height: 1, color: AppTheme.hairline),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _miniAmount(
                      '收到',
                      formatHarmonyAmount(ledger.totalReceived),
                      HarmonyTone.receive,
                    ),
                  ),
                  Container(width: 1, height: 26, color: AppTheme.hairline),
                  Expanded(
                    child: _miniAmount(
                      '送出',
                      formatHarmonyAmount(ledger.totalGiven),
                      HarmonyTone.give,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniAmount(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(label, style: TextStyle(fontSize: 10.5, color: AppTheme.muted)),
        const SizedBox(height: 3),
        Text(
          value,
          style: TextStyle(
            fontFamily: AppTheme.mono,
            fontFeatures: AppTheme.tabular,
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }
}

/// 礼簿详情：收/送汇总 + 记一笔到本礼簿 + 全部相关记录 + 编辑/删除礼簿。
class HarmonyLedgerDetailPage extends StatefulWidget {
  final HarmonyStore store;
  final String ledgerId;

  const HarmonyLedgerDetailPage({
    Key? key,
    required this.store,
    required this.ledgerId,
  }) : super(key: key);

  @override
  State<HarmonyLedgerDetailPage> createState() =>
      _HarmonyLedgerDetailPageState();
}

class _HarmonyLedgerDetailPageState extends State<HarmonyLedgerDetailPage> {
  List<HarmonyRecord> _records = const [];
  bool _loading = true;
  String? _error;
  bool _deleting = false;

  HarmonyLedger? get _ledger {
    for (final l in widget.store.ledgers) {
      if (l.id == widget.ledgerId) return l;
    }
    return null;
  }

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
      final page = await widget.store.fetchRecordsPage(
        ledgerId: widget.ledgerId,
        limit: 200,
      );
      if (mounted) setState(() => _records = page.records);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addRecord() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => HarmonyRecordEditorPage(
          store: widget.store,
          initialLedgerId: widget.ledgerId,
        ),
      ),
    );
    if (saved == true && mounted) _load();
  }

  Future<void> _editRecord(HarmonyRecord record) async {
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

  Future<void> _editLedger(HarmonyLedger ledger) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _LedgerEditorDialog(
        store: widget.store,
        existing: ledger,
      ),
    );
    if (saved == true && mounted) _load();
  }

  Future<void> _deleteLedger(HarmonyLedger ledger) async {
    final ok = await showHarmonyConfirm(
      context,
      title: '删除礼簿',
      message: '「${ledger.title}」及其下所有礼金记录会同时被删除，且不可恢复。确定继续吗？',
      confirmLabel: '删除礼簿',
    );
    if (!ok || !mounted) return;
    setState(() => _deleting = true);
    try {
      await widget.store.deleteLedger(ledger.id);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Future<void> _openExport(HarmonyLedger ledger) async {
    if (_loading) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HarmonyLedgerExportPage(
          ledger: ledger,
          records: _records,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.store,
      builder: (_, __) {
        final ledger = _ledger;
        if (ledger == null) {
          return const RzScaffold(
            title: '礼簿详情',
            body: RzEmptyState(
              icon: Icons.menu_book_outlined,
              title: '礼簿已被删除',
            ),
          );
        }
        return RzScaffold(
          title: ledger.title,
          eyebrow: 'LEDGER DETAIL',
          caption: '${ledger.dateText}${ledger.description.isNotEmpty ? ' · ${ledger.description}' : ''}',
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: RzHeaderButton(
                icon: Icons.image_outlined,
                tooltip: '导出长图',
                onTap: _deleting || _loading ? null : () => _openExport(ledger),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: RzHeaderButton(
                icon: Icons.edit_outlined,
                tooltip: '编辑礼簿',
                onTap: _deleting ? null : () => _editLedger(ledger),
              ),
            ),
            RzHeaderButton(
              icon: Icons.delete_outline_rounded,
              tooltip: '删除礼簿',
              color: AppTheme.error,
              onTap: _deleting ? null : () => _deleteLedger(ledger),
            ),
          ],
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              Row(
                children: [
                  Expanded(
                    child: HarmonySummaryCard(
                      label: '收到',
                      value: formatHarmonyAmount(ledger.totalReceived),
                      tone: HarmonyTone.receive,
                      wash: HarmonyTone.receiveWash,
                      icon: Icons.arrow_downward_rounded,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: HarmonySummaryCard(
                      label: '送出',
                      value: formatHarmonyAmount(ledger.totalGiven),
                      tone: HarmonyTone.give,
                      wash: HarmonyTone.giveWash,
                      icon: Icons.arrow_upward_rounded,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              HarmonySecondaryButton(
                label: '记一笔到本礼簿',
                icon: Icons.add_rounded,
                fullWidth: true,
                onPressed: _addRecord,
              ),
              const SizedBox(height: 18),
              RzSectionTitle(
                title: '礼簿记录',
                subtitle: '${_records.length} 笔',
              ),
              const SizedBox(height: 8),
              if (_error != null)
                RzInfoNote(text: _error!, tone: RzNoteTone.warn)
              else if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else if (_records.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: RzEmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: '这本礼簿还没有记录',
                    hint: '点上方按钮把往来礼金记进来',
                  ),
                )
              else
                ..._records.map(
                  (r) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: HarmonyRecordCard(
                      record: r,
                      onTap: () => _editRecord(r),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// 新建 / 编辑礼簿弹窗。
class _LedgerEditorDialog extends StatefulWidget {
  final HarmonyStore store;
  final HarmonyLedger? existing;

  const _LedgerEditorDialog({
    Key? key,
    required this.store,
    this.existing,
  }) : super(key: key);

  @override
  State<_LedgerEditorDialog> createState() => _LedgerEditorDialogState();
}

class _LedgerEditorDialogState extends State<_LedgerEditorDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _dateCtrl;
  late DateTime _date;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final l = widget.existing;
    _date = l != null && l.date > 0
        ? l.dateTime
        : DateTime.now();
    _titleCtrl = TextEditingController(text: l?.title ?? '');
    _descCtrl = TextEditingController(text: l?.description ?? '');
    _dateCtrl = TextEditingController(text: formatHarmonyDate(_date));
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _dateCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(DateTime.now().year + 2),
      helpText: '选择礼簿日期',
    );
    if (picked != null && mounted) {
      setState(() {
        _date = picked;
        _dateCtrl.text = formatHarmonyDate(picked);
      });
    }
  }

  Future<void> _save() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = '请填写礼簿标题');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.store.saveLedger(
        existing: widget.existing,
        title: title,
        date: _date.millisecondsSinceEpoch,
        description: _descCtrl.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return harmonyDialog(
      title: Text(
        widget.existing == null ? '新建礼簿' : '编辑礼簿',
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: AppTheme.ink,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            HarmonyTextField(
              controller: _titleCtrl,
              label: '标题',
              hint: '如：表哥婚礼、外婆寿宴',
              maxLength: 40,
            ),
            const SizedBox(height: 6),
            HarmonyTextField(
              controller: _dateCtrl,
              label: '日期',
              hint: '选择日期',
              keyboardType: TextInputType.none,
              suffixIcon: Icon(Icons.calendar_today_outlined,
                  size: 17, color: AppTheme.primary),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _pickDate,
                icon: Icon(Icons.edit_calendar_outlined,
                    size: 15, color: AppTheme.primary),
                label: Text('选择日期',
                    style: TextStyle(fontSize: 12, color: AppTheme.primary)),
              ),
            ),
            HarmonyTextField(
              controller: _descCtrl,
              label: '备注（选填）',
              hint: '如：宴会地点、随礼习惯',
              maxLength: 80,
            ),
            if (_error != null) ...[
              const SizedBox(height: 4),
              RzInfoNote(text: _error!, tone: RzNoteTone.warn),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text('取消',
              style: TextStyle(fontSize: 13, color: AppTheme.muted)),
        ),
        TextButton.icon(
          onPressed: _saving ? null : _save,
          icon: _saving
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(Icons.check_rounded, size: 16, color: AppTheme.primary),
          label: Text(
            '保存',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppTheme.primary,
            ),
          ),
        ),
      ],
    );
  }
}
