import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/aura_models.dart';
import '../data/aura_store.dart';
import 'aura_markdown_view.dart';
import 'aura_overview_tab.dart' show auraShortTime;
import 'aura_task_editor_page.dart';
import 'aura_widgets.dart';

/// 任务详情卡（V2）：执行成功率、最近执行结果、完整 Markdown 内容预览。
/// 从任务列表点「详情」进入，底部常驻触发与编辑操作。
class AuraTaskDetailPage extends StatefulWidget {
  final AuraStore store;
  final AuraTask task;

  const AuraTaskDetailPage({
    Key? key,
    required this.store,
    required this.task,
  }) : super(key: key);

  @override
  State<AuraTaskDetailPage> createState() => _AuraTaskDetailPageState();
}

class _AuraTaskDetailPageState extends State<AuraTaskDetailPage> {
  late AuraTask _task;
  AuraTaskStats _stats = const AuraTaskStats();
  List<AuraLog> _recentLogs = const [];
  bool _loading = true;
  String? _error;
  bool _busy = false;
  bool _showRaw = false;

  @override
  void initState() {
    super.initState();
    _task = widget.task;
    _loadStats();
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _loadStats() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // 一次拉取即可同时得出成功率与最近 5 条，避免重复请求同一接口。
      final page = await widget.store.loadLogs(
        taskId: _task.id,
        page: 1,
        pageSize: 50,
      );
      if (!mounted) return;
      setState(() {
        _stats = AuraTaskStats.fromLogs(page.items);
        _recentLogs = page.items.take(5).toList();
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  String _channelName(int id) {
    for (final c in widget.store.channels) {
      if (c.id == id) return c.name;
    }
    return '渠道 #$id';
  }

  Future<void> _trigger() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await widget.store.triggerTask(_task.id);
      if (!mounted) return;
      await showAuraSendResultDialog(
        context,
        title: '已手动触发「${_task.name}」',
        summary: result.summaryText,
        results: result.results,
      );
      await _loadStats();
    } catch (e) {
      _toast(e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final next = await widget.store.toggleTask(_task.id);
      if (!mounted) return;
      setState(() => _task = _copyTask(status: next));
      _toast(next == 'active' ? '任务已启用' : '任务已暂停');
    } catch (e) {
      _toast(e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  AuraTask _copyTask({String? status}) {
    return AuraTask(
      id: _task.id,
      name: _task.name,
      description: _task.description,
      title: _task.title,
      content: _task.content,
      taskType: _task.taskType,
      executeDate: _task.executeDate,
      startDate: _task.startDate,
      endDate: _task.endDate,
      frequency: _task.frequency,
      channelIds: _task.channelIds,
      dateTypes: _task.dateTypes,
      status: status ?? _task.status,
      createdAt: _task.createdAt,
      updatedAt: _task.updatedAt,
    );
  }

  Future<void> _edit() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => AuraTaskEditorPage(
          store: widget.store,
          task: _task,
          channels: widget.store.channels,
        ),
      ),
    );
    if (saved == true && mounted) {
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _finish() async {
    if (_busy || _task.isFinished) return;
    final ok = await showAuraConfirm(
      context,
      title: '结束通知任务',
      message: '确定把「${_task.name}」设为已结束吗？结束后将不再定时触发，也不能再启用。',
      confirmLabel: '设为已结束',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.store.finishTask(_task.id);
      if (mounted) {
        setState(() => _task = _copyTask(status: 'finished'));
        _toast('任务已结束');
      }
    } catch (e) {
      _toast(e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showAuraConfirm(
      context,
      title: '删除通知任务',
      message: '确定删除「${_task.name}」吗？已有的执行日志会保留。',
      confirmLabel: '删除',
    );
    if (!ok || !mounted) return;
    try {
      await widget.store.deleteTask(_task.id);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      _toast(e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final times = _task.frequencyList()..sort();
    final channels = _task.channelIdList().map(_channelName).toList();
    return RzScaffold(
      title: '任务详情',
      eyebrow: 'TASK DETAIL',
      caption: _task.name,
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: RzInfoNote(text: _error!, tone: RzNoteTone.warn),
                  ),
                // 首屏操作条：启停与删除不该藏在长列表最底部；删除收进菜单防误触。
                Row(
                  children: [
                    AuraStatusChip.task(_task.status),
                    const Spacer(),
                    if (!_task.isFinished)
                      AuraSecondaryButton(
                        label: _task.isActive ? '暂停' : '启用',
                        icon: _task.isActive
                            ? Icons.pause_outlined
                            : Icons.play_arrow_outlined,
                        loading: _busy,
                        height: 36,
                        onPressed: _busy ? null : _toggle,
                      ),
                    const SizedBox(width: 4),
                    PopupMenuButton<String>(
                      tooltip: '更多操作',
                      color: AppTheme.surface,
                      icon:
                          Icon(Icons.more_horiz_rounded, color: AppTheme.muted),
                      onSelected: (value) {
                        if (value == 'finish') _finish();
                        if (value == 'delete') _delete();
                      },
                      itemBuilder: (_) => [
                        if (!_task.isFinished)
                          PopupMenuItem<String>(
                            value: 'finish',
                            child: Row(
                              children: [
                                Icon(Icons.flag_outlined,
                                    size: 16, color: AppTheme.muted),
                                const SizedBox(width: 8),
                                Text(
                                  '设为已结束',
                                  style: TextStyle(
                                      fontSize: 13, color: AppTheme.ink),
                                ),
                              ],
                            ),
                          ),
                        PopupMenuItem<String>(
                          value: 'delete',
                          child: Row(
                            children: const [
                              Icon(Icons.delete_outline_rounded,
                                  size: 16, color: AppTheme.error),
                              SizedBox(width: 8),
                              Text(
                                '删除任务',
                                style: TextStyle(
                                    fontSize: 13, color: AppTheme.error),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // 1. 执行成功率卡（视觉中心）
                RzSheet(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '执行成功率',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.ink,
                              ),
                            ),
                          ),
                          Text(
                            '近 ${_stats.total} 次',
                            style:
                                TextStyle(fontSize: 11, color: AppTheme.faint),
                          ),
                          const SizedBox(width: 4),
                          Tooltip(
                            message: '刷新执行统计',
                            child: InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: _loading ? null : _loadStats,
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(Icons.refresh_rounded,
                                    size: 16, color: AppTheme.primary),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (_loading && !_stats.hasRecords)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: AuraInlineLoading(message: '正在统计执行结果…'),
                        )
                      else
                        Row(
                          children: [
                            SizedBox(
                              width: 82,
                              height: 82,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  SizedBox(
                                    width: 82,
                                    height: 82,
                                    child: CircularProgressIndicator(
                                      value: _stats.successRate,
                                      strokeWidth: 7,
                                      backgroundColor: AppTheme.surfaceAlt,
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        _stats.failed > 0 &&
                                                _stats.successRate < 0.8
                                            ? AppTheme.warn
                                            : AppTheme.primary,
                                      ),
                                    ),
                                  ),
                                  Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '${_stats.successPercent}%',
                                        style: TextStyle(
                                          fontSize: 19,
                                          fontWeight: FontWeight.w800,
                                          color: AppTheme.ink,
                                          fontFeatures: AppTheme.tabular,
                                        ),
                                      ),
                                      Text(
                                        '成功率',
                                        style: TextStyle(
                                            fontSize: 10,
                                            color: AppTheme.muted),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: _StatCell(
                                          label: '成功',
                                          value: '${_stats.success}',
                                          color: AppTheme.success,
                                        ),
                                      ),
                                      Expanded(
                                        child: _StatCell(
                                          label: '失败',
                                          value: '${_stats.failed}',
                                          color: _stats.failed > 0
                                              ? AppTheme.error
                                              : AppTheme.ink,
                                        ),
                                      ),
                                      Expanded(
                                        child: _StatCell(
                                          label: '总计',
                                          value: '${_stats.total}',
                                          color: AppTheme.ink,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      _stats.lastExecutedAt.isEmpty
                                          ? '暂无执行记录'
                                          : '最近执行 ${auraShortTime(_stats.lastExecutedAt)}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.muted,
                                      ),
                                    ),
                                  ),
                                  if (_stats.lastStatus.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child:
                                          AuraStatusChip.log(_stats.lastStatus),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // 2. 执行计划卡
                RzSheet(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _sectionTitle('执行计划'),
                      const SizedBox(height: 10),
                      _InfoRow(
                        label: '任务类型',
                        value:
                            '${_task.taskTypeLabel} · ${_task.dateTypeLabel}',
                      ),
                      _InfoRow(
                        label: '执行日期',
                        value: _task.taskType == 'single'
                            ? _task.executeDate
                            : (_task.taskType == 'recurring'
                                ? '${_task.startDate} ~ ${_task.endDate}'
                                : '长期有效'),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '执行时间点（${times.length} 个）',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.muted),
                      ),
                      const SizedBox(height: 6),
                      if (times.isEmpty)
                        Text('未设置时间点',
                            style:
                                TextStyle(fontSize: 12, color: AppTheme.faint))
                      else
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: times
                              .map(
                                (t) => Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryWash,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    t,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.primary,
                                      fontFeatures: AppTheme.tabular,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      const SizedBox(height: 10),
                      Text(
                        '推送渠道（${channels.length} 个）',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.muted),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        channels.isEmpty ? '未关联渠道' : channels.join('、'),
                        style:
                            TextStyle(fontSize: 12.5, color: AppTheme.inkSoft),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // 3. 通知内容（Markdown 预览）
                RzSheet(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: _sectionTitle('通知内容')),
                          TextButton.icon(
                            onPressed: () =>
                                setState(() => _showRaw = !_showRaw),
                            icon: Icon(
                              _showRaw
                                  ? Icons.visibility_outlined
                                  : Icons.code_outlined,
                              size: 14,
                            ),
                            label: Text(
                              _showRaw ? '预览效果' : '查看原文',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            style: TextButton.styleFrom(
                              primary: AppTheme.primary,
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 6),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (_task.title.isNotEmpty) ...[
                        Text(
                          _task.title,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.ink,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceAlt,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppTheme.hairline),
                        ),
                        child: _showRaw
                            ? Text(
                                _task.content.isEmpty ? '（无内容）' : _task.content,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  height: 1.6,
                                  color: AppTheme.inkSoft,
                                ),
                              )
                            : AuraMarkdownView(data: _task.content),
                      ),
                      if (_task.description.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          '备注：${_task.description}',
                          style:
                              TextStyle(fontSize: 11.5, color: AppTheme.muted),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // 4. 最近执行结果
                RzSheet(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _sectionTitle('最近执行结果'),
                      const SizedBox(height: 6),
                      if (_recentLogs.isEmpty)
                        AuraEmptyState(
                          icon: Icons.history_rounded,
                          title: '还没有执行记录',
                          hint: _task.isFinished
                              ? '这个任务已结束，可以在任务列表重新创建'
                              : '点下方「立即触发」可以马上试发一次',
                        )
                      else
                        ..._recentLogs.map(
                          (log) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                AuraStatusChip.log(log.status),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        log.displayChannel,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: AppTheme.ink,
                                        ),
                                      ),
                                      if (!log.isSuccess &&
                                          log.errorMessage.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          log.errorMessage,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: AppTheme.error,
                                            height: 1.4,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                Text(
                                  auraShortTime(log.executedAt),
                                  style: TextStyle(
                                      fontSize: 10.5, color: AppTheme.faint),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          AuraStickyActionBar(
            label: _task.isFinished ? '任务已结束' : '立即触发',
            icon:
                _task.isFinished ? Icons.task_alt_rounded : Icons.bolt_rounded,
            loading: _busy,
            onPressed: _busy || _task.isFinished ? null : _trigger,
            secondaryLabel: '编辑任务',
            secondaryIcon: Icons.edit_outlined,
            onSecondary: _edit,
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: AppTheme.ink,
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _StatCell({
    Key? key,
    required this.label,
    required this.value,
    required this.color,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: color,
            fontFeatures: AppTheme.tabular,
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(fontSize: 10.5, color: AppTheme.muted)),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({Key? key, required this.label, required this.value})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(
              label,
              style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.inkSoft,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
