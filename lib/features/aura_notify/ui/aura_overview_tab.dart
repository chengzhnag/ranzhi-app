import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/aura_models.dart';
import '../data/aura_store.dart';
import 'aura_markdown_view.dart';
import 'aura_template_dialog.dart';
import 'aura_widgets.dart';

/// 概览 Tab：活跃/总任务与渠道数字 + 快速发一条即时通知 + 最近执行日志。
class AuraOverviewTab extends StatefulWidget {
  final AuraStore store;
  final ValueListenable<int> dataVersion;
  final VoidCallback onOpenTasks;
  final VoidCallback onOpenChannels;
  final VoidCallback onOpenLogs;

  const AuraOverviewTab({
    Key? key,
    required this.store,
    required this.dataVersion,
    required this.onOpenTasks,
    required this.onOpenChannels,
    required this.onOpenLogs,
  }) : super(key: key);

  @override
  State<AuraOverviewTab> createState() => _AuraOverviewTabState();
}

class _AuraOverviewTabState extends State<AuraOverviewTab> {
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _contentCtrl = TextEditingController();
  final Set<String> _selectedTypes = <String>{};
  bool _sending = false;
  bool _previewContent = false;
  String? _error;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _contentCtrl.dispose();
    super.dispose();
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
    );
  }

  /// 从模板一键填入标题、内容与渠道选择。
  Future<void> _openTemplates() async {
    final tpl = await showAuraTemplatePicker(
      context,
      widget.store.templates,
      onDelete: widget.store.deleteTemplate,
    );
    if (tpl == null || !mounted) return;
    setState(() {
      _titleCtrl.text = tpl.title;
      _contentCtrl.text = tpl.content;
      _selectedTypes
        ..clear()
        ..addAll(tpl.channels.where(AuraConst.channelTypes.containsKey));
      _previewContent = false;
      _error = null;
    });
    _toast('已填入模板「${tpl.name}」');
  }

  Future<void> _saveTemplate() async {
    final title = _titleCtrl.text.trim();
    final content = _contentCtrl.text.trim();
    if (title.isEmpty && content.isEmpty) {
      setState(() => _error = '先填写标题或内容，再存为模板');
      return;
    }
    final name = await showAuraTemplateSaveDialog(
      context,
      defaultName: title.isNotEmpty ? title : '未命名模板',
    );
    if (name == null || name.trim().isEmpty) return;
    try {
      await widget.store.saveTemplate(
        name: name,
        title: title,
        content: content,
        channels: _selectedTypes.toList(),
      );
      if (mounted) _toast('已存为模板「${name.trim()}」');
    } catch (e) {
      _toast(e.toString());
    }
  }

  Future<void> _send() async {
    final title = _titleCtrl.text.trim();
    final content = _contentCtrl.text.trim();
    if (title.isEmpty && content.isEmpty) {
      setState(() => _error = '标题和内容至少填一项');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final results = await widget.store.sendQuickNotice(
        title: title,
        content: content,
        channels: _selectedTypes.isEmpty ? null : _selectedTypes.toList(),
      );
      if (!mounted) return;
      final ok = results.where((r) => r.success).length;
      final failed = results.length - ok;
      await showAuraSendResultDialog(
        context,
        title: '即时通知已发送',
        summary: '成功 $ok / 共 ${results.length} 个渠道'
            '${failed > 0 ? '，失败 $failed 个' : ''}',
        results: results,
      );
      _titleCtrl.clear();
      _contentCtrl.clear();
      if (mounted) setState(() => _selectedTypes.clear());
      // 即时通知也会产生执行日志，顺手拉一次概览缓存让统计与最近执行同步。
      if (mounted) await widget.store.refresh(silent: true);
    } catch (e) {
      _toast(e.toString());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: widget.dataVersion,
      builder: (_, __, ___) {
        final store = widget.store;
        if (store.initialLoading) {
          return const AuraInlineLoading(message: '正在拉取 Aura Notify 数据…');
        }
        final recent = store.recentLogs.take(5).toList();
        return RefreshIndicator(
          onRefresh: () async {
            await widget.store.refresh();
            if (mounted) setState(() {});
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              if (store.lastError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child:
                      RzInfoNote(text: store.lastError!, tone: RzNoteTone.warn),
                ),
              Row(
                children: [
                  Expanded(
                    child: _MetricCard(
                      label: '运行中任务',
                      value: '${store.activeCount}',
                      accent: true,
                      onTap: widget.onOpenTasks,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MetricCard(
                      label: '全部任务',
                      value: '${store.totalTasks}',
                      onTap: widget.onOpenTasks,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MetricCard(
                      label: '推送渠道',
                      value: '${store.channels.length}',
                      onTap: widget.onOpenChannels,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              RzSheet(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.bolt_rounded,
                            size: 16, color: AppTheme.primary),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '快速发一条',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.ink,
                            ),
                          ),
                        ),
                        AuraSecondaryButton(
                          label: '模板',
                          icon: Icons.bookmark_border_rounded,
                          height: 36,
                          onPressed: _openTemplates,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '不建任务，直接给已启用的渠道发一条即时通知',
                      style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                    ),
                    const SizedBox(height: 12),
                    AuraTextField(
                      controller: _titleCtrl,
                      label: '通知标题',
                      hint: '如：服务器提醒',
                      maxLength: 100,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '通知内容（支持 Markdown）',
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
                            'aura_field_通知内容（支持 Markdown）'),
                        controller: _contentCtrl,
                        minLines: 2,
                        maxLines: 5,
                        style: TextStyle(
                            fontSize: 13.5, color: AppTheme.ink, height: 1.5),
                        decoration: InputDecoration(
                          hintText: '写点要发送的内容…',
                          hintStyle:
                              TextStyle(fontSize: 12.5, color: AppTheme.faint),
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
                            borderSide:
                                BorderSide(color: AppTheme.primary, width: 1.4),
                          ),
                        ),
                      ),
                    const SizedBox(height: 10),
                    Text(
                      '发送渠道（不选则发全部已启用渠道）',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.muted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: AuraConst.channelTypes.entries.map((entry) {
                        final selected = _selectedTypes.contains(entry.key);
                        return AuraChoiceChip(
                          label: entry.value,
                          selected: selected,
                          onSelected: (on) {
                            setState(() {
                              if (on) {
                                _selectedTypes.add(entry.key);
                              } else {
                                _selectedTypes.remove(entry.key);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      RzInfoNote(text: _error!, tone: RzNoteTone.warn),
                    ],
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: _saveTemplate,
                        icon: Icon(Icons.bookmark_add_outlined,
                            size: 15, color: AppTheme.primary),
                        label: Text(
                          '存为模板',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primary,
                          ),
                        ),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    AuraPrimaryButton(
                      label: '立即发送',
                      icon: Icons.send_rounded,
                      loading: _sending,
                      onPressed: _sending ? null : _send,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '最近执行',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: widget.onOpenLogs,
                    child: Text(
                      '查看全部',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (recent.isEmpty)
                const RzSheet(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: AuraEmptyState(
                    icon: Icons.history_rounded,
                    title: '还没有执行记录',
                    hint: '用上面的「快速发一条」发送第一条通知试试',
                  ),
                )
              else
                RzSheet(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
                  child: Column(
                    children: recent.map((log) {
                      return InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: widget.onOpenLogs,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 9),
                          child: Row(
                            children: [
                              AuraStatusChip.log(log.status),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      log.displayTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppTheme.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${log.displayChannel} · ${auraShortTime(log.executedAt)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: AppTheme.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _MetricCard extends StatelessWidget {
  final String label;
  final String value;
  final bool accent;
  final VoidCallback onTap;

  const _MetricCard({
    Key? key,
    required this.label,
    required this.value,
    this.accent = false,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: accent
                  ? AppTheme.primary.withOpacity(0.35)
                  : AppTheme.hairline,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 18,
                height: 3,
                margin: const EdgeInsets.only(bottom: 7),
                decoration: BoxDecoration(
                  color: accent ? AppTheme.primary : AppTheme.hairlineStrong,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Text(
                value,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: accent ? AppTheme.primary : AppTheme.ink,
                  fontFeatures: AppTheme.tabular,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, color: AppTheme.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 把后端时间 "YYYY-MM-DD HH:mm:ss" 压成简短展示。
String auraShortTime(String raw) {
  if (raw.isEmpty) return '';
  final normalized = raw.replaceFirst('T', ' ');
  final parts = normalized.split(' ');
  if (parts.length < 2) return normalized;
  final date = parts[0].split('-');
  final time = parts[1].split(':');
  if (date.length >= 3 && time.length >= 2) {
    return '${date[1]}-${date[2]} ${time[0]}:${time[1]}';
  }
  return normalized;
}
