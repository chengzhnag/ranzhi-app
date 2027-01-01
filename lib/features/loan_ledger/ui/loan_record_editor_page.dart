import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/loan_models.dart';
import '../data/loan_store.dart';
import 'loan_widgets.dart';

/// 借款记录编辑页：新建/编辑一笔借出或借入，附带文本、图片与文件凭证。
class LoanRecordEditorPage extends StatefulWidget {
  final LoanStore store;
  final LoanRecord? record;
  final String? initialPersonId;

  const LoanRecordEditorPage({
    Key? key,
    required this.store,
    this.record,
    this.initialPersonId,
  }) : super(key: key);

  @override
  State<LoanRecordEditorPage> createState() => _LoanRecordEditorPageState();
}

class _LoanRecordEditorPageState extends State<LoanRecordEditorPage> {
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  String? _personId;
  LoanDirection _direction = LoanDirection.lend;
  LoanStatus _status = LoanStatus.unpaid;
  String _date = '';
  List<LoanAttachment> _attachments = [];
  bool _saving = false;
  bool _deleting = false;
  String? _error;
  String? _fileError;

  bool get _isEdit => widget.record != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.record;
    if (existing != null) {
      _personId = existing.personId;
      _direction = existing.direction;
      _status = existing.status;
      _amountCtrl.text = _formatAmountForInput(existing.amount);
      _noteCtrl.text = existing.note;
      _date = existing.date;
      _attachments = List<LoanAttachment>.from(existing.attachments);
    } else {
      _personId = widget.initialPersonId;
      _date = _todayDate();
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  String _formatAmountForInput(double amount) =>
      amount == amount.roundToDouble()
          ? amount.round().toString()
          : amount.toStringAsFixed(2);

  Future<void> _pickDate() async {
    final initial = DateTime.tryParse(_date) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      locale: const Locale('zh', 'CN'),
    );
    if (picked != null && mounted) {
      setState(() {
        _date = '${picked.year.toString().padLeft(4, '0')}-'
            '${picked.month.toString().padLeft(2, '0')}-'
            '${picked.day.toString().padLeft(2, '0')}';
      });
    }
  }

  Future<void> _pickFiles({required bool imagesOnly}) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: imagesOnly ? FileType.image : FileType.any,
        allowMultiple: true,
        withData: false,
      );
      if (result == null || result.files.isEmpty) return;
      final paths = result.files
          .map((f) => f.path)
          .whereType<String>()
          .where((p) => p.isNotEmpty)
          .toList();
      if (paths.isEmpty) return;
      final added = await widget.store.importAttachments(paths);
      if (mounted) {
        setState(() {
          _attachments.addAll(added);
          _fileError = null;
        });
      }
    } on LoanInputException catch (e) {
      if (mounted) setState(() => _fileError = e.message);
    } catch (e) {
      if (mounted) setState(() => _fileError = '选择附件失败：$e');
    }
  }

  Future<void> _addPersonQuick() async {
    final ctrl = TextEditingController();
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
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
                controller: ctrl,
                label: '姓名',
                hint: '请输入姓名',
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
                if (ctrl.text.trim().isEmpty) {
                  setDialog(() => error = '请填写姓名');
                  return;
                }
                final person = await widget.store.addPerson(name: ctrl.text);
                if (mounted) {
                  setState(() => _personId = person.id);
                  Navigator.of(ctx).pop(true);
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
    ctrl.dispose();
    if (ok == true && mounted) setState(() {});
  }

  Future<void> _save() async {
    if (_saving || _deleting) return;
    final amount = double.tryParse(_amountCtrl.text.trim());
    if (_personId == null || _personId!.isEmpty) {
      setState(() => _error = '请选择或新增借钱的人');
      return;
    }
    if (amount == null || amount <= 0) {
      setState(() => _error = '请填写大于 0 的金额');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final existing = widget.record;
      if (existing != null) {
        await widget.store.updateRecord(
          existing.copyWith(
            personId: _personId,
            direction: _direction,
            amount: amount,
            date: _date,
            note: _noteCtrl.text,
            status: _status,
            attachments: _attachments,
          ),
        );
      } else {
        await widget.store.addRecord(
          personId: _personId!,
          direction: _direction,
          amount: amount,
          date: _date,
          note: _noteCtrl.text,
          status: _status,
          attachments: _attachments,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } on LoanInputException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '保存失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmDelete() async {
    if (_saving || _deleting) return;
    final ok = await showLoanConfirm(
      context,
      title: '删除这笔记录？',
      message: '记录连同凭证附件会一起删除，无法恢复。',
      confirmLabel: '删除',
    );
    if (!ok || !mounted || widget.record == null) return;
    setState(() => _deleting = true);
    try {
      await widget.store.deleteRecord(widget.record!.id);
      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final people = widget.store.persons;
    return RzScaffold(
      title: _isEdit ? '编辑借款' : '记一笔借款',
      eyebrow: 'LOAN LEDGER',
      actions: [
        RzHeaderButton(
          icon: Icons.check_rounded,
          tooltip: '保存',
          color: AppTheme.primary,
          onTap: _saving || _deleting ? null : _save,
        ),
        if (_isEdit) ...[
          const SizedBox(width: 8),
          RzHeaderButton(
            icon: Icons.delete_outline_rounded,
            tooltip: '删除',
            color: AppTheme.error,
            onTap: _saving || _deleting ? null : _confirmDelete,
          ),
        ],
      ],
      body: RzTapToUnfocus(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                children: [
                  RzSheet(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '借钱的人',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.inkSoft,
                    ),
                  ),
                  const SizedBox(height: 7),
                  people.isEmpty
                      ? LoanSecondaryButton(
                          icon: Icons.person_add_alt_1_rounded,
                          label: '新增一个人',
                          onPressed: _addPersonQuick,
                        )
                      : Row(
                          children: [
                            Expanded(
                              child: RzSelectField<String>(
                                value: _personId,
                                options: people
                                    .map((p) =>
                                        RzSelectOption<String>(p.id, p.name))
                                    .toList(),
                                onChanged: (v) => setState(() => _personId = v),
                                label: '选择联系人',
                                icon: Icons.person_outline_rounded,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Material(
                              color: AppTheme.primaryWash,
                              borderRadius: BorderRadius.circular(11),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(11),
                                onTap: _addPersonQuick,
                                child: Container(
                                  width: 42,
                                  height: 42,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(11),
                                    border: Border.all(
                                      color: AppTheme.primary.withOpacity(0.42),
                                    ),
                                  ),
                                  child: Icon(Icons.add_rounded,
                                      size: 19, color: AppTheme.primary),
                                ),
                              ),
                            ),
                          ],
                        ),
                  const SizedBox(height: 16),
                  Text(
                    '方向',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.inkSoft,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      Expanded(
                        child: _ChoiceChip(
                          label: '借出 · 别人欠我',
                          active: _direction == LoanDirection.lend,
                          tone: AppTheme.primary,
                          onTap: () =>
                              setState(() => _direction = LoanDirection.lend),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ChoiceChip(
                          label: '借入 · 我欠别人',
                          active: _direction == LoanDirection.borrow,
                          tone: AppTheme.warn,
                          onTap: () =>
                              setState(() => _direction = LoanDirection.borrow),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  LoanTextField(
                    controller: _amountCtrl,
                    label: '金额（元）',
                    hint: '0.00',
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                          RegExp(r'^\d*\.?\d{0,2}')),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _TappedField(
                          label: '日期',
                          value: _date,
                          icon: Icons.calendar_today_outlined,
                          onTap: _pickDate,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '还款状态',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.inkSoft,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      Expanded(
                        child: _ChoiceChip(
                          label: '未还',
                          active: _status == LoanStatus.unpaid,
                          tone: AppTheme.warn,
                          onTap: () =>
                              setState(() => _status = LoanStatus.unpaid),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ChoiceChip(
                          label: '已还',
                          active: _status == LoanStatus.paid,
                          tone: AppTheme.success,
                          onTap: () =>
                              setState(() => _status = LoanStatus.paid),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            RzSheet(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '说明（选填）',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.inkSoft,
                    ),
                  ),
                  const SizedBox(height: 7),
                  LoanTextField(
                    controller: _noteCtrl,
                    label: '',
                    hint: '借钱事由、约定还款时间、转账方式…',
                    minLines: 3,
                    maxLines: null,
                    maxLength: 500,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            RzSheet(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '凭证附件（图片 / 文件）',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.inkSoft,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${_attachments.length} 个',
                        style: TextStyle(fontSize: 11, color: AppTheme.muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: LoanSecondaryButton(
                          icon: Icons.add_photo_alternate_outlined,
                          label: '图片',
                          onPressed: () => _pickFiles(imagesOnly: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: LoanSecondaryButton(
                          icon: Icons.attach_file_rounded,
                          label: '文件',
                          onPressed: () => _pickFiles(imagesOnly: false),
                        ),
                      ),
                    ],
                  ),
                  if (_fileError != null) ...[
                    const SizedBox(height: 8),
                    Text(_fileError!,
                        style: const TextStyle(
                            fontSize: 11.5, color: AppTheme.error)),
                  ],
                  if (_attachments.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    ..._attachments.asMap().entries.map((entry) {
                      final i = entry.key;
                      final a = entry.value;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: _AttachmentRow(
                          attachment: a,
                          attachmentsDir: widget.store.attachmentsDir.path,
                          onRemove: () =>
                              setState(() => _attachments.removeAt(i)),
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
                ],
              ),
            ),
            // 保存/删除与校验提示固定在底部，长表单无需滚到底即可提交。
            Container(
              decoration: BoxDecoration(
                color: AppTheme.surface,
                border: Border(top: BorderSide(color: AppTheme.hairline)),
              ),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_error != null) ...[
                    RzInfoNote(text: _error!, tone: RzNoteTone.warn),
                    const SizedBox(height: 8),
                  ],
                  LoanPrimaryButton(
                    label: _saving ? '保存中…' : (_isEdit ? '保存修改' : '保存借款'),
                    loading: _saving,
                    onPressed: _saving || _deleting ? null : _save,
                  ),
                  if (_isEdit) ...[
                    Center(
                      child: TextButton.icon(
                        onPressed: _saving || _deleting ? null : _confirmDelete,
                        icon: Icon(Icons.delete_outline_rounded,
                            size: 15,
                            color: _deleting ? AppTheme.error : AppTheme.faint),
                        label: Text(
                          _deleting ? '删除中…' : '删除这笔记录',
                          style: TextStyle(
                            fontSize: 12,
                            color: _deleting ? AppTheme.error : AppTheme.muted,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceChip extends StatelessWidget {
  final String label;
  final bool active;
  final Color tone;
  final VoidCallback onTap;

  const _ChoiceChip({
    Key? key,
    required this.label,
    required this.active,
    required this.tone,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        height: 40,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: active ? tone.withOpacity(0.10) : AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? tone.withOpacity(0.45) : AppTheme.hairline,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? tone : AppTheme.muted,
          ),
        ),
      ),
    );
  }
}

class _TappedField extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;

  const _TappedField({
    Key? key,
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppTheme.inkSoft,
            ),
          ),
        ),
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.hairlineStrong),
            ),
            child: Row(
              children: [
                Icon(icon, size: 16, color: AppTheme.faint),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    value,
                    style: TextStyle(fontSize: 13, color: AppTheme.ink),
                  ),
                ),
                Icon(Icons.chevron_right_rounded,
                    size: 16, color: AppTheme.faint),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _AttachmentRow extends StatelessWidget {
  final LoanAttachment attachment;
  final String attachmentsDir;
  final VoidCallback onRemove;

  const _AttachmentRow({
    Key? key,
    required this.attachment,
    required this.attachmentsDir,
    required this.onRemove,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final path = '$attachmentsDir/${attachment.file}';
    final exists = File(path).existsSync();
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          if (exists && attachment.isImage)
            GestureDetector(
              onTap: () => showLoanImagePreview(context, path),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.file(
                  File(path),
                  width: 36,
                  height: 36,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Icon(
                    Icons.image_outlined,
                    color: AppTheme.faint,
                  ),
                ),
              ),
            )
          else
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(
                exists
                    ? Icons.insert_drive_file_outlined
                    : Icons.cloud_off_outlined,
                size: 18,
                color: AppTheme.muted,
              ),
            ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  attachment.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.ink,
                  ),
                ),
                if (attachment.sizeLabel.isNotEmpty)
                  Text(
                    exists ? attachment.sizeLabel : '文件未同步到本地',
                    style: TextStyle(fontSize: 10.5, color: AppTheme.muted),
                  ),
              ],
            ),
          ),
          IconButton(
            onPressed: onRemove,
            icon: Icon(Icons.close_rounded, size: 17, color: AppTheme.faint),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

String _todayDate() {
  final now = DateTime.now();
  return '${now.year.toString().padLeft(4, '0')}-'
      '${now.month.toString().padLeft(2, '0')}-'
      '${now.day.toString().padLeft(2, '0')}';
}
