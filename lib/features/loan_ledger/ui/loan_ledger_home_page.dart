import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/loan_models.dart';
import '../data/loan_store.dart';
import '../data/loan_sync.dart';
import 'loan_person_page.dart';
import 'loan_record_editor_page.dart';
import 'loan_sync_page.dart';
import 'loan_widgets.dart';

/// 借还账本首页：顶部三张汇总卡 + 按人列表 + 同步入口。
class LoanLedgerHomePage extends StatefulWidget {
  const LoanLedgerHomePage({Key? key}) : super(key: key);

  @override
  State<LoanLedgerHomePage> createState() => _LoanLedgerHomePageState();
}

class _LoanLedgerHomePageState extends State<LoanLedgerHomePage> {
  late final LoanStore _store;
  bool _syncing = false;
  String? _syncMessage;

  @override
  void initState() {
    super.initState();
    _store = LoanStore.instance;
    _store.addListener(_onStoreChanged);
  }

  @override
  void dispose() {
    _store.removeListener(_onStoreChanged);
    super.dispose();
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _openPerson(LoanPerson person) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LoanPersonPage(personId: person.id, store: _store),
      ),
    );
  }

  Future<void> _openAddPerson() async {
    final nameCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: Text(
            '新增借钱的人',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppTheme.ink,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LoanTextField(
                controller: nameCtrl,
                label: '姓名',
                hint: '如：张三、妈妈、室友小李',
                maxLength: 30,
                onChanged: (_) {
                  if (error != null) setDialog(() => error = null);
                },
              ),
              if (error != null) ...[
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(error!,
                      style: const TextStyle(
                          fontSize: 11.5, color: AppTheme.error)),
                ),
              ],
              const SizedBox(height: 12),
              LoanTextField(
                controller: noteCtrl,
                label: '备注（选填）',
                hint: '如：大学同学、手机号后四位',
                maxLength: 60,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('取消',
                  style: TextStyle(fontSize: 13, color: AppTheme.muted)),
            ),
            TextButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) {
                  setDialog(() => error = '请填写姓名');
                  return;
                }
                try {
                  await _store.addPerson(
                    name: nameCtrl.text,
                    note: noteCtrl.text,
                  );
                  if (mounted) Navigator.of(ctx).pop(true);
                } on LoanInputException catch (e) {
                  setDialog(() => error = e.message);
                }
              },
              child: Text(
                '添加',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.primary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    noteCtrl.dispose();
    if (ok == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已添加，接下来给它记一笔')));
    }
  }

  Future<void> _openNewRecord() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LoanRecordEditorPage(store: _store),
      ),
    );
  }

  Future<void> _openSync() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LoanSyncPage(store: _store),
      ),
    );
  }

  Future<void> _quickSync() async {
    setState(() {
      _syncing = true;
      _syncMessage = null;
    });
    final account = await LoanSyncService.resolveAccount();
    if (account == null) {
      setState(() {
        _syncing = false;
        _syncMessage = '尚未配置 WebDAV，请到同步设置里选择账号';
      });
      if (mounted) await _openSync();
      return;
    }
    final service = LoanSyncService(store: _store, account: account);
    try {
      final result = await service.sync(
        onConflict: () => showLoanSyncConflict(context),
      );
      if (mounted) {
        setState(() => _syncMessage = result.message);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(result.message)));
      }
    } finally {
      service.close();
      if (mounted) setState(() => _syncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = _store.summary;
    final people = _store.personSummaries;
    return RzScaffold(
      title: '借还账本',
      eyebrow: 'LOAN LEDGER',
      caption: '记清每一笔借出与借入，凭证随行',
      actions: [
        RzHeaderButton(
          icon: _syncing ? Icons.hourglass_top_rounded : Icons.sync_rounded,
          tooltip: 'WebDAV 同步',
          onTap: _syncing ? null : _quickSync,
        ),
        const SizedBox(width: 8),
        RzHeaderButton(
          icon: Icons.person_add_alt_1_rounded,
          tooltip: '新增借钱的人',
          onTap: _openAddPerson,
        ),
      ],
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 108),
        children: [
          if (_syncMessage != null) ...[
            RzInfoNote(text: _syncMessage!, tone: RzNoteTone.accent),
            const SizedBox(height: 12),
          ],
          _buildSummaryRow(summary),
          const SizedBox(height: 16),
          if (_syncing) ...[
            const Center(
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(height: 16),
          ],
          Row(
            children: [
              RzSectionTitle(
                title: '按人查看',
                subtitle: '${people.length} 位往来人',
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _openSync,
                icon: Icon(Icons.cloud_sync_outlined,
                    size: 14, color: AppTheme.primary),
                label: Text(
                  '同步设置',
                  style: TextStyle(fontSize: 11.5, color: AppTheme.primary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (people.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: RzEmptyState(
                icon: Icons.account_balance_wallet_outlined,
                title: '还没有往来记录',
                hint: '先添加一个人，再记下第一笔借款',
              ),
            )
          else
            ...people.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _PersonCard(
                  summary: item,
                  attachmentsDir: _store.attachmentsDir.path,
                  onTap: () => _openPerson(item.person),
                ),
              ),
            ),
          const SizedBox(height: 8),
          LoanPrimaryButton(
            label: '记一笔借款',
            onPressed: _openNewRecord,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openNewRecord,
        backgroundColor: AppTheme.primary,
        foregroundColor: AppTheme.onDarkAccent,
        icon: const Icon(Icons.add_rounded),
        label: const Text('记一笔'),
      ),
    );
  }

  Widget _buildSummaryRow(LoanSummary s) {
    return Row(
      children: [
        Expanded(
          child: _SummaryCard(
            label: '累计借出',
            value: formatLoanAmount(s.totalLent),
            tone: AppTheme.primary,
            wash: AppTheme.primaryWash,
            icon: Icons.arrow_upward_rounded,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _SummaryCard(
            label: '累计借入',
            value: formatLoanAmount(s.totalBorrowed),
            tone: AppTheme.warn,
            wash: AppTheme.warnWash,
            icon: Icons.arrow_downward_rounded,
          ),
        ),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final String label;
  final String value;
  final Color tone;
  final Color wash;
  final IconData icon;

  const _SummaryCard({
    Key? key,
    required this.label,
    required this.value,
    required this.tone,
    required this.wash,
    required this.icon,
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
                  color: wash,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 14, color: tone),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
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
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: tone,
            ),
          ),
        ],
      ),
    );
  }
}

class _PersonCard extends StatelessWidget {
  final PersonSummary summary;
  final String attachmentsDir;
  final VoidCallback onTap;

  const _PersonCard({
    Key? key,
    required this.summary,
    required this.attachmentsDir,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final p = summary.person;
    final net = summary.unpaidNet;
    final hasDebt = net.abs() > 0.001;
    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 13, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.hairline),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppTheme.primaryWash,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  p.name.isEmpty ? '?' : p.name.substring(0, 1),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primary,
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      summary.unpaidCount > 0
                          ? '${summary.unpaidCount} 笔未还 · 共 ${summary.recordCount} 笔'
                          : '已全部结清 · 共 ${summary.recordCount} 笔',
                      style: TextStyle(fontSize: 11, color: AppTheme.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    hasDebt
                        ? '${net > 0 ? '欠我 ' : '我欠 '}${formatLoanAmount(net)}'
                        : '已结清',
                    style: TextStyle(
                      fontFamily: AppTheme.mono,
                      fontFeatures: AppTheme.tabular,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: hasDebt
                          ? (net > 0 ? AppTheme.primary : AppTheme.warn)
                          : AppTheme.success,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Icon(Icons.chevron_right_rounded,
                      size: 15, color: AppTheme.faint),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
