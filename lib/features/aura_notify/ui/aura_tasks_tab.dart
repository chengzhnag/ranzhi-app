import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/aura_models.dart';
import '../data/aura_store.dart';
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

  String _status = '';
  List<AuraTask> _items = const [];
  int _page = 1;
  int _totalPages = 1;
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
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
    widget.dataVersion.removeListener(_onDataVersion);
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onDataVersion() => _load(reset: true);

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

  Future<void> _load({required bool reset}) async {
    if (reset) {
      _page = 1;
      _totalPages = 1;
    } else {
      _loadingMore = true;
    }
    if (reset) {
      setState(() {
        _loading = true;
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
      if (!mounted) return;
      setState(() {
        _items = reset ? page.items : [..._items, ...page.items];
        _total = page.total;
        _totalPages = page.totalPages < 1 ? 1 : page.totalPages;
        _page = reset ? 1 : _page + 1;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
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
    if (_busyIds.contains(task.id)) return;
    setState(() => _busyIds.add(task.id));
    try {
      final next = await widget.store.toggleTask(task.id);
      if (mounted) {
        _toast(next == 'active' ? '任务已启用' : '任务已暂停');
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
                    controller: _searchCtrl,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _load(reset: true),
                    style: TextStyle(fontSize: 12.5, color: AppTheme.ink),
                    decoration: InputDecoration(
                      hintText: '搜索任务名称',
                      hintStyle:
                          TextStyle(fontSize: 12, color: AppTheme.faint),
                      filled: true,
                      fillColor: AppTheme.surfaceAlt,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 0),
                      prefixIcon: Icon(Icons.search_rounded,
                          size: 16, color: AppTheme.faint),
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
          child: _loading
              ? const AuraInlineLoading(message: '正在拉取通知任务…')
              : RefreshIndicator(
                  onRefresh: () => _load(reset: true),
                  child: ListView(
                    controller: _scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                    children: [
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child:
                              RzInfoNote(text: _error!, tone: RzNoteTone.warn),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          '共 $_total 个任务',
                          style:
                              TextStyle(fontSize: 11, color: AppTheme.faint),
                        ),
                      ),
                      if (_items.isEmpty)
                        RzSheet(
                          padding: const EdgeInsets.all(20),
                          child: Center(
                            child: Text(
                              '还没有通知任务，点右上角「新建」创建第一个',
                              style: TextStyle(
                                  fontSize: 12, color: AppTheme.muted),
                            ),
                          ),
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
                              onEdit: () => _openEditor(task),
                              onDelete: () => _delete(task),
                            ),
                          ),
                        ),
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
    final selected = _status == value;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? Colors.white : AppTheme.inkSoft,
          ),
        ),
        selected: selected,
        selectedColor: AppTheme.primary,
        backgroundColor: AppTheme.surfaceAlt,
        visualDensity: VisualDensity.compact,
        onSelected: (_) {
          setState(() => _status = value);
          _load(reset: true);
        },
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  final AuraTask task;
  final bool busy;
  final VoidCallback onToggle;
  final VoidCallback onTrigger;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _TaskCard({
    Key? key,
    required this.task,
    required this.busy,
    required this.onToggle,
    required this.onTrigger,
    required this.onEdit,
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
              const SizedBox(width: 8),
              AuraStatusChip.task(task.status),
              const SizedBox(width: 4),
              Switch(
                value: task.isActive,
                onChanged: busy ? null : (_) => onToggle(),
                activeColor: AppTheme.primary,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: busy ? null : onTrigger,
                icon: Icon(Icons.bolt_rounded,
                    size: 14, color: AppTheme.primary),
                label: Text('立即触发',
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primary)),
              ),
              TextButton.icon(
                onPressed: onEdit,
                icon: Icon(Icons.edit_outlined,
                    size: 14, color: AppTheme.muted),
                label: Text('编辑',
                    style: TextStyle(fontSize: 11.5, color: AppTheme.muted)),
              ),
              TextButton.icon(
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded,
                    size: 14, color: AppTheme.error),
                label: const Text('删除',
                    style: TextStyle(fontSize: 11.5, color: AppTheme.error)),
              ),
            ],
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
