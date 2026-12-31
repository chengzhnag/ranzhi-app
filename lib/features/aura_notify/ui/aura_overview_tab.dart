import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/aura_models.dart';
import '../data/aura_store.dart';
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
          return const AuraLoadingState(message: '正在拉取 Aura Notify 数据…');
        }
        final recent = store.recentLogs.take(5).toList();
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            if (store.lastError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: RzInfoNote(
                    text: store.lastError!, tone: RzNoteTone.warn),
              ),
            Row(
              children: [
                Expanded(
                  child: _MetricCard(
                    label: '运行中任务',
                    value: '${store.activeCount}',
                    color: AppTheme.primary,
                    onTap: widget.onOpenTasks,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _MetricCard(
                    label: '全部任务',
                    value: '${store.totalTasks}',
                    color: AppTheme.chartPalette[1],
                    onTap: widget.onOpenTasks,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _MetricCard(
                    label: '推送渠道',
                    value: '${store.channels.length}',
                    color: AppTheme.chartPalette[4],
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
                  AuraTextField(
                    controller: _contentCtrl,
                    label: '通知内容（支持 Markdown）',
                    hint: '写点要发送的内容…',
                    minLines: 2,
                    maxLines: 5,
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
                      return ChoiceChip(
                        label: Text(
                          entry.value,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: selected
                                ? Colors.white
                                : AppTheme.inkSoft,
                          ),
                        ),
                        selected: selected,
                        selectedColor: AppTheme.primary,
                        backgroundColor: AppTheme.surfaceAlt,
                        visualDensity: VisualDensity.compact,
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
                  const SizedBox(height: 12),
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
              RzSheet(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: Text(
                    '还没有执行记录，发一条通知试试',
                    style: TextStyle(fontSize: 12, color: AppTheme.muted),
                  ),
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
        );
      },
    );
  }
}

class _MetricCard extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final VoidCallback onTap;

  const _MetricCard({
    Key? key,
    required this.label,
    required this.value,
    required this.color,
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
            border: Border.all(color: AppTheme.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: color,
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
