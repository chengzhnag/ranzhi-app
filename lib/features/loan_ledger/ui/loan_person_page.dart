import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/loan_models.dart';
import '../data/loan_store.dart';
import 'loan_record_editor_page.dart';
import 'loan_widgets.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 某个人的明细页：顶部该人借出/借入/未还汇总，下方逐笔记录。
class LoanPersonPage extends StatefulWidget {
  final String personId;
  final LoanStore store;

  const LoanPersonPage({
    Key? key,
    required this.personId,
    required this.store,
  }) : super(key: key);

  @override
  State<LoanPersonPage> createState() => _LoanPersonPageState();
}

class _LoanPersonPageState extends State<LoanPersonPage> {
  @override
  void initState() {
    super.initState();
    widget.store.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.store.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _openEditor([LoanRecord? record]) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LoanRecordEditorPage(
          store: widget.store,
          record: record,
          initialPersonId: widget.personId,
        ),
      ),
    );
  }

  Future<void> _editPerson(LoanPerson person) async {
    final nameCtrl = TextEditingController(text: person.name);
    final noteCtrl = TextEditingController(text: person.note);
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => RzDialog(
          title: Text(
            '编辑联系人',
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
                hint: '请填写姓名',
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
                hint: '关系、联系方式等',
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
                await widget.store.updatePerson(
                  person.id,
                  name: nameCtrl.text,
                  note: noteCtrl.text,
                );
                if (mounted) Navigator.of(ctx).pop(true);
              },
              child: Text(
                '保存',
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
          .showSnackBar(const SnackBar(content: Text('已保存')));
    }
  }

  Future<void> _deletePerson(LoanPerson person) async {
    final ok = await showLoanConfirm(
      context,
      title: '删除「${person.name}」？',
      message: '会同时删除 TA 名下所有借款记录和凭证附件，且无法恢复。',
      confirmLabel: '删除',
    );
    if (!ok || !mounted) return;
    await widget.store.deletePerson(person.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final summary = widget.store.summaryFor(widget.personId);
    if (summary == null) {
      return const RzScaffold(
        title: '往来明细',
        body: Center(
          child: RzEmptyState(
            icon: Icons.person_off_outlined,
            title: '这位联系人已不存在',
          ),
        ),
      );
    }
    final person = summary.person;
    final records = widget.store.recordsFor(widget.personId);
    return RzScaffold(
      title: person.name,
      eyebrow: '往来明细',
      caption: person.note.isEmpty ? null : person.note,
      actions: [
        RzHeaderButton(
          icon: Icons.edit_outlined,
          tooltip: '编辑联系人',
          onTap: () => _editPerson(person),
        ),
        const SizedBox(width: 8),
        RzHeaderButton(
          icon: Icons.delete_outline_rounded,
          tooltip: '删除联系人',
          color: AppTheme.error,
          onTap: () => _deletePerson(person),
        ),
      ],
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 108),
        children: [
          _buildPersonSummary(summary),
          const SizedBox(height: 16),
          RzSectionTitle(
            title: '借款记录',
            subtitle: '${records.length} 笔',
          ),
          const SizedBox(height: 8),
          if (records.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: RzEmptyState(
                icon: Icons.receipt_long_outlined,
                title: '还没有借款记录',
                hint: '点下方按钮给 TA 记第一笔',
              ),
            )
          else
            ...records.map(
              (r) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: LoanRecordCard(
                  record: r,
                  attachmentsDir: widget.store.attachmentsDir.path,
                  onTap: () => _openEditor(r),
                ),
              ),
            ),
          const SizedBox(height: 8),
          LoanPrimaryButton(
            label: '给「${person.name}」记一笔',
            onPressed: () => _openEditor(),
          ),
        ],
      ),
    );
  }

  Widget _buildPersonSummary(PersonSummary s) {
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '未结清净额',
                style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
              ),
              const Spacer(),
              Text(
                s.unpaidNet.abs() < 0.001
                    ? '已结清 ✓'
                    : '${s.unpaidNet > 0 ? 'TA 欠我 ' : '我欠 TA '}'
                        '${formatLoanAmount(s.unpaidNet)}',
                style: TextStyle(
                  fontFamily: AppTheme.mono,
                  fontFeatures: AppTheme.tabular,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: s.unpaidNet.abs() < 0.001
                      ? AppTheme.success
                      : (s.unpaidNet > 0 ? AppTheme.primary : AppTheme.warn),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child:
                    _mini('累计借出', formatLoanAmount(s.lent), AppTheme.primary),
              ),
              Expanded(
                child:
                    _mini('累计借入', formatLoanAmount(s.borrowed), AppTheme.warn),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _mini(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: AppTheme.muted)),
        const SizedBox(height: 3),
        Text(
          value,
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
