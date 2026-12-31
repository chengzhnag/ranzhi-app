import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/aura_models.dart';
import '../data/aura_store.dart';
import 'aura_markdown_view.dart';
import 'aura_time_grid_picker.dart';
import 'aura_widgets.dart';

/// 新建 / 编辑通知任务：字段与后端 /api/tasks 一一对应。
/// frequency 与 channel_ids 在后端都是 JSON 字符串，这里负责序列化。
class AuraTaskEditorPage extends StatefulWidget {
  final AuraStore store;
  final AuraTask? task;
  final List<AuraChannel> channels;

  const AuraTaskEditorPage({
    Key? key,
    required this.store,
    this.task,
    required this.channels,
  }) : super(key: key);

  @override
  State<AuraTaskEditorPage> createState() => _AuraTaskEditorPageState();
}

class _AuraTaskEditorPageState extends State<AuraTaskEditorPage> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _contentCtrl = TextEditingController();
  final TextEditingController _executeDateCtrl = TextEditingController();
  final TextEditingController _startDateCtrl = TextEditingController();
  final TextEditingController _endDateCtrl = TextEditingController();
  final TextEditingController _timeCtrl = TextEditingController();

  late String _taskType;
  late String _dateTypes;
  late bool _status;
  List<String> _times = const <String>[];
  List<int> _channelIds = const <int>[];
  bool _saving = false;
  bool _previewContent = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final t = widget.task;
    _nameCtrl.text = t?.name ?? '';
    _descCtrl.text = t?.description ?? '';
    _titleCtrl.text = t?.title ?? '';
    _contentCtrl.text = t?.content ?? '';
    _executeDateCtrl.text = t?.executeDate ?? '';
    _startDateCtrl.text = t?.startDate ?? '';
    _endDateCtrl.text = t?.endDate ?? '';
    _taskType = (t == null || !AuraConst.taskTypes.containsKey(t.taskType))
        ? 'permanent'
        : t.taskType;
    _dateTypes = (t == null || !AuraConst.dateTypes.containsKey(t.dateTypes))
        ? 'all'
        : t.dateTypes;
    _status = t == null ? true : t.status == 'active';
    _times = t == null ? <String>['09:00'] : t.frequencyList();
    _channelIds = t == null
        ? widget.channels.where((c) => c.isActive).map((c) => c.id).toList()
        : t.channelIdList();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _titleCtrl.dispose();
    _contentCtrl.dispose();
    _executeDateCtrl.dispose();
    _startDateCtrl.dispose();
    _endDateCtrl.dispose();
    _timeCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate(TextEditingController ctrl) async {
    final now = DateTime.now();
    final initial = DateTime.tryParse(ctrl.text) ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 5),
    );
    if (picked != null) {
      setState(() {
        ctrl.text =
            '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      });
    }
  }

  void _addTime() {
    final raw = _timeCtrl.text.trim();
    if (!RegExp(r'^\d{1,2}:\d{2}$').hasMatch(raw)) {
      setState(() => _error = '时间格式请写成 09:00 或 14:30');
      return;
    }
    final parts = raw.split(':');
    final h = int.parse(parts[0]);
    final m = int.parse(parts[1]);
    if (h > 23 || m > 59) {
      setState(() => _error = '时间超出范围，请用 00:00 ~ 23:59');
      return;
    }
    final normalized =
        '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
    setState(() {
      if (!_times.contains(normalized)) _times = [..._times, normalized];
      _timeCtrl.clear();
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_nameCtrl.text.trim().isEmpty ||
        _titleCtrl.text.trim().isEmpty ||
        _contentCtrl.text.trim().isEmpty) {
      setState(() => _error = '任务名称、通知标题与通知内容均为必填');
      return;
    }
    if (_times.isEmpty) {
      setState(() => _error = '请至少添加一个执行时间点');
      return;
    }
    if (_channelIds.isEmpty) {
      setState(() => _error = '请至少选择一个推送渠道');
      return;
    }
    if (_taskType == 'single' && _executeDateCtrl.text.trim().isEmpty) {
      setState(() => _error = '单次任务请选择执行日期');
      return;
    }
    if (_taskType == 'recurring' &&
        (_startDateCtrl.text.trim().isEmpty ||
            _endDateCtrl.text.trim().isEmpty)) {
      setState(() => _error = '周期任务请选择开始与结束日期');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final sortedTimes = List<String>.from(_times)..sort();
    final body = <String, dynamic>{
      'name': _nameCtrl.text.trim(),
      'description': _descCtrl.text.trim(),
      'title': _titleCtrl.text.trim(),
      'content': _contentCtrl.text.trim(),
      'task_type': _taskType,
      'frequency': jsonEncode(sortedTimes),
      'channel_ids': jsonEncode(_channelIds),
      'date_types': _dateTypes,
      'status': _status ? 'active' : 'inactive',
      if (_taskType == 'single') 'execute_date': _executeDateCtrl.text.trim(),
      if (_taskType == 'recurring') ...{
        'start_date': _startDateCtrl.text.trim(),
        'end_date': _endDateCtrl.text.trim(),
      },
    };
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.store.saveTask(id: widget.task?.id, body: body);
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      title: widget.task == null ? '新建通知任务' : '编辑通知任务',
      eyebrow: 'TASK EDITOR',
      caption: '设定好时间与渠道，剩下的交给你的服务',
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              children: [
                RzSheet(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AuraTextField(
                        controller: _nameCtrl,
                        label: '任务名称 *',
                        hint: '如：每日站会提醒',
                        maxLength: 100,
                      ),
                      const SizedBox(height: 12),
                      AuraTextField(
                        controller: _descCtrl,
                        label: '任务描述（选填）',
                        hint: '给自己备注一下用途',
                        maxLength: 200,
                      ),
                      const SizedBox(height: 14),
                      _sectionLabel('任务类型 *'),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: AuraConst.taskTypes.entries.map((entry) {
                          final selected = _taskType == entry.key;
                          return AuraChoiceChip(
                            label: entry.value,
                            selected: selected,
                            onSelected: (_) =>
                                setState(() => _taskType = entry.key),
                          );
                        }).toList(),
                      ),
                      if (_taskType == 'single') ...[
                        const SizedBox(height: 14),
                        _DateField(
                          controller: _executeDateCtrl,
                          label: '执行日期 *',
                          onPick: () => _pickDate(_executeDateCtrl),
                        ),
                      ] else if (_taskType == 'recurring') ...[
                        const SizedBox(height: 14),
                        _DateField(
                          controller: _startDateCtrl,
                          label: '开始日期 *',
                          onPick: () => _pickDate(_startDateCtrl),
                        ),
                        const SizedBox(height: 12),
                        _DateField(
                          controller: _endDateCtrl,
                          label: '结束日期 *',
                          onPick: () => _pickDate(_endDateCtrl),
                        ),
                      ],
                      const SizedBox(height: 14),
                      AuraTimeGridPicker(
                        selected: _times.toSet(),
                        onChanged: (v) =>
                            setState(() => _times = v.toList()..sort()),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 38,
                              child: TextField(
                                controller: _timeCtrl,
                                keyboardType: TextInputType.datetime,
                                style: TextStyle(
                                    fontSize: 13, color: AppTheme.ink),
                                decoration: InputDecoration(
                                  hintText: '手动输入精确时间，如 09:15',
                                  hintStyle: TextStyle(
                                      fontSize: 12, color: AppTheme.faint),
                                  filled: true,
                                  fillColor: AppTheme.surfaceAlt,
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 12),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide:
                                        BorderSide(color: AppTheme.hairline),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide(
                                        color: AppTheme.primary, width: 1.3),
                                  ),
                                ),
                                onSubmitted: (_) => _addTime(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          AuraSecondaryButton(
                            label: '添加时间',
                            icon: Icons.add_rounded,
                            height: 38,
                            onPressed: _addTime,
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _sectionLabel('按哪些日期执行'),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: AuraConst.dateTypes.entries.map((entry) {
                          final selected = _dateTypes == entry.key;
                          return AuraChoiceChip(
                            label: entry.value,
                            selected: selected,
                            onSelected: (_) =>
                                setState(() => _dateTypes = entry.key),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                RzSheet(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AuraTextField(
                        controller: _titleCtrl,
                        label: '通知标题 *',
                        hint: '如：站会提醒',
                        maxLength: 120,
                      ),
                      const SizedBox(height: 12),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '通知内容 *（支持 Markdown）',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.muted,
                              ),
                            ),
                          ),
                          AuraChoiceChip(
                            label: '编辑',
                            selected: !_previewContent,
                            onSelected: (_) =>
                                setState(() => _previewContent = false),
                          ),
                          const SizedBox(width: 6),
                          AuraChoiceChip(
                            label: '预览',
                            selected: _previewContent,
                            onSelected: (_) =>
                                setState(() => _previewContent = true),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (_previewContent)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceAlt,
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(color: AppTheme.hairline),
                          ),
                          child: AuraMarkdownView(data: _contentCtrl.text),
                        )
                      else
                        TextField(
                          key: const ValueKey<String>(
                              'aura_field_通知内容 *（支持 Markdown）'),
                          controller: _contentCtrl,
                          minLines: 3,
                          maxLines: 8,
                          style: TextStyle(
                              fontSize: 13.5, color: AppTheme.ink, height: 1.5),
                          decoration: InputDecoration(
                            hintText: '要推送的具体内容',
                            hintStyle: TextStyle(
                                fontSize: 12.5, color: AppTheme.faint),
                            filled: true,
                            fillColor: AppTheme.surfaceAlt,
                            counterText: '',
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(11),
                              borderSide: BorderSide(color: AppTheme.hairline),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(11),
                              borderSide: BorderSide(
                                  color: AppTheme.primary, width: 1.4),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                RzSheet(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _sectionLabel('关联推送渠道 *（至少选 1 个）'),
                      const SizedBox(height: 8),
                      if (widget.channels.isEmpty)
                        const Text(
                          '还没有渠道，请先到「渠道」Tab 添加一个',
                          style: TextStyle(fontSize: 12, color: AppTheme.warn),
                        )
                      else
                        Column(
                          children: widget.channels.map((channel) {
                            final selected = _channelIds.contains(channel.id);
                            return CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              value: selected,
                              activeColor: AppTheme.primary,
                              title: Text(
                                channel.name,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.ink,
                                ),
                              ),
                              subtitle: Text(
                                channel.typeLabel,
                                style: TextStyle(
                                    fontSize: 11, color: AppTheme.muted),
                              ),
                              onChanged: (on) {
                                setState(() {
                                  if (on == true) {
                                    _channelIds = [..._channelIds, channel.id];
                                  } else {
                                    _channelIds = _channelIds
                                        .where((id) => id != channel.id)
                                        .toList();
                                  }
                                });
                              },
                            );
                          }).toList(),
                        ),
                      const Divider(height: 16),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: _status,
                        activeColor: AppTheme.primary,
                        title: Text(
                          widget.task == null ? '创建后立即启用' : '保存后立即启用',
                          style: TextStyle(fontSize: 13, color: AppTheme.ink),
                        ),
                        onChanged: (v) => setState(() => _status = v),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // 保存与校验提示固定在底部，长表单不必滚到底才能看到错误或提交。
          AuraStickyActionBar(
            error: _error,
            label: widget.task == null ? '保存任务' : '保存修改',
            icon: Icons.check_rounded,
            loading: _saving,
            onPressed: _save,
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        color: AppTheme.muted,
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final VoidCallback onPick;

  const _DateField({
    Key? key,
    required this.controller,
    required this.label,
    required this.onPick,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: AppTheme.muted,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 40,
                child: TextField(
                  key: ValueKey<String>('aura_field_$label'),
                  controller: controller,
                  keyboardType: TextInputType.datetime,
                  style: TextStyle(fontSize: 13, color: AppTheme.ink),
                  decoration: InputDecoration(
                    hintText: 'YYYY-MM-DD',
                    hintStyle: TextStyle(fontSize: 12, color: AppTheme.faint),
                    filled: true,
                    fillColor: AppTheme.surfaceAlt,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: AppTheme.hairline),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide:
                          BorderSide(color: AppTheme.primary, width: 1.3),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            AuraSecondaryButton(
              label: '选择',
              icon: Icons.calendar_today_outlined,
              height: 40,
              onPressed: onPick,
            ),
          ],
        ),
      ],
    );
  }
}
