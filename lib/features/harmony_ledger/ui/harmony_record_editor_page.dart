import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/harmony_models.dart';
import '../data/harmony_store.dart';
import 'harmony_widgets.dart';

/// 记一笔 / 编辑记录页。
/// 后端 PATCH /api/records/:id 不修改 timestamp，因此编辑态日期只读展示，
/// 只有新建时可以选择日期，避免出现「改了却没保存」的假交互。
class HarmonyRecordEditorPage extends StatefulWidget {
  final HarmonyStore store;
  final HarmonyRecord? record;
  final String? initialLedgerId;

  const HarmonyRecordEditorPage({
    Key? key,
    required this.store,
    this.record,
    this.initialLedgerId,
  }) : super(key: key);

  @override
  State<HarmonyRecordEditorPage> createState() =>
      _HarmonyRecordEditorPageState();
}

class _HarmonyRecordEditorPageState extends State<HarmonyRecordEditorPage> {
  late HarmonyType _type;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _noteCtrl;
  late final TextEditingController _dateCtrl;
  late String _eventType;
  String? _ledgerId;
  String? _contactId;
  DateTime _date = DateTime.now();

  bool _saving = false;
  bool _deleting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final r = widget.record;
    _type = r?.type ?? HarmonyType.give;
    _eventType = (r?.eventType != null && r!.eventType.isNotEmpty)
        ? r.eventType
        : 'wedding';
    _ledgerId = r?.ledgerId ?? widget.initialLedgerId;
    _contactId = r?.contactId;
    _date = r != null && r.timestamp > 0
        ? r.dateTime
        : DateTime.now();
    _amountCtrl = TextEditingController(
      text: r != null ? _cleanAmount(r.amount) : '',
    );
    _nameCtrl = TextEditingController(text: r?.personName ?? '');
    _noteCtrl = TextEditingController(text: r?.description ?? '');
    _dateCtrl = TextEditingController(text: formatHarmonyDate(_date));
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _nameCtrl.dispose();
    _noteCtrl.dispose();
    _dateCtrl.dispose();
    super.dispose();
  }

  static String _cleanAmount(double value) =>
      value == value.roundToDouble()
          ? value.toInt().toString()
          : value.toStringAsFixed(2);

  Future<void> _pickDate() async {
    if (widget.record != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(DateTime.now().year + 2),
      helpText: '选择礼金日期',
    );
    if (picked != null && mounted) {
      setState(() {
        _date = picked;
        _dateCtrl.text = formatHarmonyDate(picked);
      });
    }
  }

  Future<void> _pickContact() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final contacts = widget.store.contacts;
    if (contacts.isEmpty) {
      setState(() => _error = '还没有联系人，可以直接在下方手填姓名');
      return;
    }
    final picked = await showModalBottomSheet<HarmonyContact>(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: AppTheme.hairlineStrong,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Text(
                '选择联系人',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.ink,
                ),
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: contacts.length,
                itemBuilder: (_, i) {
                  final c = contacts[i];
                  return ListTile(
                    leading: HarmonyAvatar(name: c.name, size: 34),
                    title: Text(
                      c.name,
                      style: TextStyle(
                          fontSize: 13.5, color: AppTheme.ink),
                    ),
                    subtitle: c.remarks.isEmpty
                        ? null
                        : Text(c.remarks,
                            style: TextStyle(
                                fontSize: 11.5, color: AppTheme.muted)),
                    onTap: () => Navigator.of(context).pop(c),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _nameCtrl.text = picked.name;
        _contactId = picked.id;
        _error = null;
      });
    }
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amountCtrl.text.trim());
    final name = _nameCtrl.text.trim();
    if (amount == null || amount <= 0) {
      setState(() => _error = '请填写大于 0 的金额');
      return;
    }
    if (name.isEmpty) {
      setState(() => _error = '请填写对方姓名');
      return;
    }
    // 手填姓名与已选联系人不一致时，不强行关联旧 contactId。
    final effectiveContactId = _contactId != null &&
            widget.store.contacts.any(
                  (c) => c.id == _contactId && c.name == name,
                )
        ? _contactId
        : null;

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.store.saveRecord(
        existing: widget.record,
        type: _type,
        amount: amount,
        personName: name,
        eventType: _eventType,
        description: _noteCtrl.text,
        timestamp: widget.record != null
            ? widget.record!.timestamp
            : _date.millisecondsSinceEpoch,
        ledgerId: _ledgerId,
        contactId: effectiveContactId,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final record = widget.record;
    if (record == null) return;
    final ok = await showHarmonyConfirm(
      context,
      title: '删除这笔记录',
      message: '删除后不可恢复，礼簿统计也会同步更新。确定要删除吗？',
      confirmLabel: '删除',
    );
    if (!ok || !mounted) return;
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await widget.store.deleteRecord(record.id);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.record != null;
    return RzScaffold(
      title: isEdit ? '编辑礼金' : '记一笔',
      eyebrow: 'HARMONY LEDGER',
      caption: isEdit ? '修改这笔人情往来' : '送出或收到，随手记下',
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              children: [
                _buildTypeRow(),
          const SizedBox(height: 16),
          HarmonyTextField(
            controller: _amountCtrl,
            label: '金额（元）',
            hint: '如：600',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
            ],
            prefixIcon: Padding(
              padding: const EdgeInsets.only(left: 12, right: 2),
              child: Text(
                '¥',
                style: TextStyle(
                  fontFamily: AppTheme.mono,
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.primary,
                ),
              ),
            ),
            style: TextStyle(
              fontFamily: AppTheme.mono,
              fontFeatures: AppTheme.tabular,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: AppTheme.ink,
            ),
          ),
          const SizedBox(height: 16),
          const RzSectionTitle(title: '事项类型', subtitle: '选一个最贴近的'),
          const SizedBox(height: 8),
          _buildEventGrid(),
          const SizedBox(height: 16),
          HarmonyTextField(
            controller: _nameCtrl,
            label: '姓名',
            hint: '输入新姓名会自动建联系人，或从通讯录选',
            maxLength: 30,
            suffixIcon: IconButton(
              tooltip: '从通讯录选择',
              icon: Icon(Icons.contacts_rounded,
                  size: 19, color: AppTheme.primary),
              onPressed: _pickContact,
            ),
            onChanged: (_) {
              if (_contactId != null) {
                setState(() => _contactId = null);
              }
            },
          ),
          const SizedBox(height: 16),
          const RzSectionTitle(title: '关联礼簿', subtitle: '不选则作为独立记录'),
          const SizedBox(height: 8),
          RzSelectField<String?>(
            value: _ledgerId,
            label: '礼簿',
            icon: Icons.menu_book_outlined,
            options: <RzSelectOption<String?>>[
              const RzSelectOption<String?>(null, '独立记录'),
              for (final l in widget.store.ledgers)
                RzSelectOption<String?>(l.id, l.title),
            ],
            onChanged: (v) => setState(() => _ledgerId = v),
          ),
          const SizedBox(height: 16),
          AbsorbPointer(
            absorbing: isEdit,
            child: HarmonyTextField(
              controller: _dateCtrl,
              label: '日期',
              hint: '点击选择日期',
              keyboardType: TextInputType.none,
              suffixIcon: Icon(
                Icons.calendar_today_outlined,
                size: 17,
                color: isEdit ? AppTheme.faint : AppTheme.primary,
              ),
              onTap: isEdit ? null : _pickDate,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              isEdit
                  ? '编辑时日期不可修改（服务端暂不支持改期）'
                  : '点击上方日期框可另选日期',
              style: TextStyle(fontSize: 10.5, color: AppTheme.faint),
            ),
          ),
          const SizedBox(height: 16),
          HarmonyTextField(
            controller: _noteCtrl,
            label: '备注（选填）',
            hint: '如：婚礼礼金、随礼 600',
            maxLength: 120,
            minLines: 2,
            maxLines: 4,
          ),
              ],
            ),
          ),
          // 保存/删除固定在底部，长表单无需滚到底即可提交或看到校验提示。
          Container(
            decoration: BoxDecoration(
              color: AppTheme.surface,
              border: Border(top: BorderSide(color: AppTheme.hairline)),
            ),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_error != null) ...[
                  RzInfoNote(text: _error!, tone: RzNoteTone.warn),
                  const SizedBox(height: 8),
                ],
                HarmonyPrimaryButton(
                  label: isEdit ? '保存修改' : '保存记录',
                  icon: Icons.check_rounded,
                  loading: _saving,
                  onPressed: _deleting ? null : _save,
                ),
                if (isEdit) ...[
                  const SizedBox(height: 8),
                  HarmonySecondaryButton(
                    label: '删除这笔记录',
                    icon: Icons.delete_outline_rounded,
                    color: AppTheme.error,
                    fullWidth: true,
                    loading: _deleting,
                    onPressed: _saving ? null : _delete,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTypeRow() {
    return Row(
      children: [
        Expanded(child: _typeChip(HarmonyType.give)),
        const SizedBox(width: 10),
        Expanded(child: _typeChip(HarmonyType.receive)),
      ],
    );
  }

  Widget _typeChip(HarmonyType type) {
    final active = _type == type;
    final color = type == HarmonyType.give
        ? HarmonyTone.give
        : HarmonyTone.receive;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _type = type),
      child: Container(
        height: 62,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: active ? color.withOpacity(0.10) : AppTheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? color.withOpacity(0.55) : AppTheme.hairlineStrong,
            width: active ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Icon(
                  type == HarmonyType.give
                      ? Icons.arrow_upward_rounded
                      : Icons.arrow_downward_rounded,
                  size: 15,
                  color: active ? color : AppTheme.muted,
                ),
                const SizedBox(width: 5),
                Text(
                  type.label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: active ? color : AppTheme.ink,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              type.description,
              style: TextStyle(
                fontSize: 10.5,
                color: active ? color.withOpacity(0.85) : AppTheme.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEventGrid() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: harmonyEvents.map((e) {
        final active = _eventType == e.key;
        return InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _eventType = e.key),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: active ? AppTheme.primaryWash : AppTheme.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: active
                    ? AppTheme.primary.withOpacity(0.45)
                    : AppTheme.hairlineStrong,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  e.icon,
                  size: 14,
                  color: active ? AppTheme.primary : AppTheme.muted,
                ),
                const SizedBox(width: 5),
                Text(
                  e.label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? AppTheme.primary : AppTheme.inkSoft,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}
