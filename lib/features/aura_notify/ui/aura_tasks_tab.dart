import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/aura_models.dart';
import '../data/aura_store.dart';
import 'aura_task_detail_page.dart';
import 'aura_task_editor_page.dart';
import 'aura_widgets.dart';

/// 通知任务 Tab：筛选、搜索、分页、启停、手动触发、新建与编辑。
class AuraTasksTab extends StatefulWidget {
  final AuraStore store;
  final ValueListenable<int> dataVersion;

  const AuraTasksTab({
    Key? key,
    required this.store,
    required this.dataVersion,
  }) : super(key: key);

  @override
  State<AuraTasksTab> createState() => _AuraTasksTabState();
}

class _AuraTasksTabState extends State<AuraTasksTab> {
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  Timer? _searchDebounce;

  String _status = '';
  List<AuraTask> _items = const [];
  int _page = 1;
  int _totalPages = 1;
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _switching = false;
  String? _error;
  int _loadSeq = 0;
  final Set<int> _busyIds = <int>{};

  @override
  void initState() {
    super.initState();
    widget.dataVersion.addListener(_onDataVersion);
    _scrollCtrl.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    widget.dataVersion.removeListener(_onDataVersion);
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onDataVersion() => _load(reset: true);

  /// 输入即搜（300ms 防抖），清空时立即刷新，不必再点键盘搜索键。
  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    if (value.trim().isEmpty) {
      _load(reset: true);
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) _load(reset: true);
    });
  }

  void _onScroll() {
    if (_loading || _loadingMore || _page >= _totalPages) return;
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 160) {
      _load(reset: false);
    }
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _load({required bool reset, bool skeleton = false}) async {
    final seq = ++_loadSeq;
    if (reset) {
      _page = 1;
      _totalPages = 1;
    } else {
      _loadingMore = true;
    }
    if (reset) {
      setState(() {
        _loading = true;
        _switching = skeleton;
        _error = null;
      });
    } else {
      setState(() => _loadingMore = true);
    }
    try {
      final page = await widget.store.loadTasks(
        page: _page,
        pageSize: 20,
        status: _status.isEmpty ? null : _status,
        keyword: _searchCtrl.text.trim().isEmpty ? null : _searchCtrl.text,
      );
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _items = reset ? page.items : [..._items, ...page.items];
        _total = page.total;
        _totalPages = page.totalPages < 1 ? 1 : page.totalPages;
        _page = reset ? 1 : _page + 1;
        _error = null;
      });
    } catch (e) {
      if (mounted && seq == _loadSeq) setState(() => _error = e.toString());
    } finally {
      if (mounted && seq == _loadSeq) {
        setState(() {
          _loading = false;
          _loadingMore = false;
          _switching = false;
        });
      }
    }
  }

  Future<void> _openDetail(AuraTask task) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => AuraTaskDetailPage(
          store: widget.store,
          task: task,
        ),
      ),
    );
    if (changed == true && mounted) _load(reset: true);
  }

  Future<void> _openEditor([AuraTask? task]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => AuraTaskEditorPage(
          store: widget.store,
          task: task,
          channels: widget.store.channels,
        ),
      ),
    );
    if (saved == true && mounted) _load(reset: true);
  }

  Future<void> _toggle(AuraTask task) async {
    if (_busyIds.contains(task.id) || task.isFinished) return;
    setState(() => _busyIds.add(task.id));
    try {
      final next = await widget.store.toggleTask(task.id);
      if (mounted) {
        // 先就地反映新状态，再重拉当前筛选结果，避免开关回弹或列表残留旧值。
        setState(() {
          _items = _items
              .map(
                (item) => item.id == task.id
                    ? AuraTask(
                        id: item.id,
                        name: item.name,
                        description: item.description,
                        title: item.title,
                        content: item.content,
                        taskType: item.taskType,
                        executeDate: item.executeDate,
                        startDate: item.startDate,
                        endDate: item.endDate,
                        frequency: item.frequency,
                        channelIds: item.channelIds,
                        dateTypes: item.dateTypes,
                        status: next,
                        createdAt: item.createdAt,
                        updatedAt: item.updatedAt,
                      )
                    : item,
              )
              .toList();
        });
        _toast(next == 'active' ? '任务已启用' : '任务已暂停');
        await _load(reset: true);
      }
    } catch (e) {
      _toast(e.toString());
    } finally {
      if (mounted) setState(() => _busyIds.remove(task.id));
    }
  }

  Future<void> _finish(AuraTask task) async {
    if (_busyIds.contains(task.id) || task.isFinished) return;
    final ok = await showAuraConfirm(
      context,
      title: '结束通知任务',
      message: '确定把「${task.name}」设为已结束吗？结束后将不再定时触发，也不能再启用。',
      confirmLabel: '设为已结束',
    );
    if (!ok || !mounted) return;
    setState(() => _busyIds.add(task.id));
    try {
      await widget.store.finishTask(task.id);
      if (mounted) {
        _toast('任务已结束');
        await _load(reset: true);
      }
    } catch (e) {
      _toast(e.toString());
    } finally {
      if (mounted) setState(() => _busyIds.remove(task.id));
    }
  }

  Future<void> _trigger(AuraTask task) async {
    if (_busyIds.contains(task.id)) return;
    setState(() => _busyIds.add(task.id));
    try {
      final result = await widget.store.triggerTask(task.id);
      if (!mounted) return;
      await showAuraSendResultDialog(
        context,
        title: '已手动触发「${task.name}」',
        summary: result.summaryText,
        results: result.results,
      );
    } catch (e) {
      _toast(e.toString());
    } finally {
      if (mounted) setState(() => _busyIds.remove(task.id));
    }
  }

  Future<void> _delete(AuraTask task) async {
    final ok = await showAuraConfirm(
      context,
      title: '删除通知任务',
      message: '确定删除「${task.name}」吗？已有的执行日志会保留。',
      confirmLabel: '删除',
    );
    if (!ok || !mounted) return;
    try {
      await widget.store.deleteTask(task.id);
      _toast('任务已删除');
    } catch (e) {
      _toast(e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: TextField(
                    key: const ValueKey<String>('aura_task_search'),
                    controller: _searchCtrl,
                    textInputAction: TextInputAction.search,
                    onChanged: _onSearchChanged,
                    onSubmitted: (_) {
                      _searchDebounce?.cancel();
                      _load(reset: true);
                    },
                    style: TextStyle(fontSize: 12.5, color: AppTheme.ink),
                    decoration: InputDecoration(
                      hintText: '搜索任务名称',
                      hintStyle: TextStyle(fontSize: 12, color: AppTheme.faint),
                      filled: true,
                      fillColor: AppTheme.surfaceAlt,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 0),
                      prefixIcon: Icon(Icons.search_rounded,
                          size: 16, color: AppTheme.faint),
                      suffixIcon: _searchCtrl.text.isEmpty
                          ? null
                          : Tooltip(
                              message: '清空搜索',
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () {
                                  _searchCtrl.clear();
                                  _searchDebounce?.cancel();
                                  _load(reset: true);
                                },
                                child: Icon(Icons.close_rounded,
                                    size: 16, color: AppTheme.muted),
                              ),
                            ),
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
                label: '新建',
                icon: Icons.add_rounded,
                height: 36,
                onPressed: () => _openEditor(),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 34,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            children: [
              _filterChip('全部', ''),
              _filterChip('启用', 'active'),
              _filterChip('已暂停', 'inactive'),
              _filterChip('已结束', 'finished'),
            ],
          ),
        ),
        Expanded(
          // 下拉刷新与写操作重拉时保留现有列表，只有首屏无数据才显示加载态。
          child: RefreshIndicator(
            onRefresh: () => _load(reset: true),
            child: ListView(
              controller: _scrollCtrl,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: RzInfoNote(text: _error!, tone: RzNoteTone.warn),
                  ),
                if ((_loading && _items.isEmpty) || _switching)
                  const AuraSkeletonList(count: 4, padded: false)
                else ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      '共 $_total 个任务',
                      style: TextStyle(fontSize: 11, color: AppTheme.faint),
                    ),
                  ),
                  if (_items.isEmpty)
                    RzSheet(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: _emptyState(),
                    )
                  else
                    ..._items.map(
                      (task) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _TaskCard(
                          task: task,
                          busy: _busyIds.contains(task.id),
                          onToggle: () => _toggle(task),
                          onTrigger: () => _trigger(task),
                          onOpenDetail: () => _openDetail(task),
                          onEdit: () => _openEditor(task),
                          onFinish: () => _finish(task),
                          onDelete: () => _delete(task),
                        ),
                      ),
                    ),
                ],
                if (_loadingMore)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _filterChip(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: AuraChoiceChip(
        label: label,
        selected: _status == value,
        onSelected: (_) => _switchStatus(value),
      ),
    );
  }

  void _switchStatus(String value) {
    if (_status == value) return;
    setState(() => _status = value);
    _load(reset: true, skeleton: true);
  }

  /// 不同筛选态的空兜底：只有「全部且无搜索」才引导创建任务，
  /// 已暂停 / 已结束等状态改为回到全部列表，避免误导用户新建任务。
  Widget _emptyState() {
    final keyword = _searchCtrl.text.trim();
    if (keyword.isNotEmpty) {
      return AuraEmptyState(
        icon: Icons.search_off_rounded,
        title: '没有找到匹配的任务',
        hint: '换个关键词试试，或清空搜索查看全部',
        actionLabel: '清空搜索',
        actionIcon: Icons.close_rounded,
        onAction: () {
          _searchCtrl.clear();
          _searchDebounce?.cancel();
          _load(reset: true);
        },
      );
    }
    switch (_status) {
      case 'inactive':
        return AuraEmptyState(
          icon: Icons.pause_circle_outlined,
          title: '暂无已暂停的任务',
          hint: '启用中的任务暂停后会显示在这里',
          actionLabel: '查看全部任务',
          actionIcon: Icons.list_alt_rounded,
          onAction: () => _switchStatus(''),
        );
      case 'finished':
        return AuraEmptyState(
          icon: Icons.flag_outlined,
          title: '暂无已结束的任务',
          hint: '在任务列表或详情中设为已结束后会显示在这里',
          actionLabel: '查看全部任务',
          actionIcon: Icons.list_alt_rounded,
          onAction: () => _switchStatus(''),
        );
      case 'active':
        return AuraEmptyState(
          icon: Icons.alarm_outlined,
          title: '暂无启用中的任务',
          hint: '新建任务或启用暂停的任务后会显示在这里',
          actionLabel: '查看全部任务',
          actionIcon: Icons.list_alt_rounded,
          onAction: () => _switchStatus(''),
        );
      default:
        return AuraEmptyState(
          icon: Icons.alarm_outlined,
          title: '还没有通知任务',
          hint: '建好任务后，你的服务会按设定时间自动推送',
          actionLabel: '创建第一个任务',
          actionIcon: Icons.add_rounded,
          onAction: () => _openEditor(),
        );
    }
  }
}

class _TaskCard extends StatelessWidget {
  final AuraTask task;
  final bool busy;
  final VoidCallback onToggle;
  final VoidCallback onTrigger;
  final VoidCallback onOpenDetail;
  final VoidCallback onEdit;
  final VoidCallback onFinish;
  final VoidCallback onDelete;

  const _TaskCard({
    Key? key,
    required this.task,
    required this.busy,
    required this.onToggle,
    required this.onTrigger,
    required this.onOpenDetail,
    required this.onEdit,
    required this.onFinish,
    required this.onDelete,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: onOpenDetail,
                  borderRadius: BorderRadius.circular(6),
                  child: Text(
                    task.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.ink,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AuraStatusChip.task(task.status),
              if (!task.isFinished)
                Tooltip(
                  message: '设为已结束',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: busy ? null : onFinish,
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(Icons.flag_outlined,
                          size: 16,
                          color: busy ? AppTheme.faint : AppTheme.muted),
                    ),
                  ),
                ),
              Tooltip(
                message: '查看详情与成功率',
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: onOpenDetail,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.chevron_right_rounded,
                        size: 18, color: AppTheme.muted),
                  ),
                ),
              ),
              const SizedBox(width: 2),
              Tooltip(
                message: task.isFinished
                    ? '已结束的任务无法切换状态'
                    : (task.isActive ? '暂停任务' : '启用任务'),
                child: SizedBox(
                  width: 44,
                  height: 36,
                  child: busy
                      ? Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: AppTheme.primary),
                          ),
                        )
                      : Switch(
                          value: task.isActive,
                          onChanged: task.isFinished ? null : (_) => onToggle(),
                          activeColor: AppTheme.primary,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                        ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _tag(task.taskTypeLabel),
              _tag(task.dateTypeLabel),
              _tag('${task.channelIdList().length} 个渠道'),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            task.scheduleCaption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
          ),
          if (task.title.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '标题：${task.title}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: AppTheme.inkSoft),
            ),
          ],
          const SizedBox(height: 10),
          AuraCardActions(
            primaryLabel: task.isFinished ? null : '立即触发',
            primaryIcon: Icons.bolt_rounded,
            primaryBusy: busy,
            onPrimary: task.isFinished ? null : onTrigger,
            editLabel: '编辑',
            onEdit: onEdit,
            deleteLabel: '删除',
            onDelete: onDelete,
          ),
        ],
      ),
    );
  }

  Widget _tag(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10.5, color: AppTheme.muted),
      ),
    );
  }
}
