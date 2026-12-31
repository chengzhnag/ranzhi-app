import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/aura_models.dart';
import '../data/aura_store.dart';
import 'aura_overview_tab.dart';
import 'aura_widgets.dart';

/// 执行历史 Tab：按成功/失败筛选、分页查看响应与错误详情、批量清理日志。
class AuraLogsTab extends StatefulWidget {
  final AuraStore store;
  final ValueListenable<int> dataVersion;

  const AuraLogsTab({
    Key? key,
    required this.store,
    required this.dataVersion,
  }) : super(key: key);

  @override
  State<AuraLogsTab> createState() => _AuraLogsTabState();
}

class _AuraLogsTabState extends State<AuraLogsTab> {
  final ScrollController _scrollCtrl = ScrollController();
  String _status = '';
  List<AuraLog> _items = const [];
  int _page = 1;
  int _totalPages = 1;
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.dataVersion.addListener(_reload);
    _scrollCtrl.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void dispose() {
    widget.dataVersion.removeListener(_reload);
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _reload() => _load(reset: true);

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
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      setState(() => _loadingMore = true);
    }
    try {
      final page = await widget.store.loadLogs(
        page: _page,
        pageSize: 20,
        status: _status.isEmpty ? null : _status,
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

  Future<void> _clear() async {
    final picked = await showDialog<String>(
      context: context,
      builder: (_) => auraDialog(
        title: Text(
          '清理执行日志',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: AppTheme.ink,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '选择要清理的范围（至少选一项）',
              style: TextStyle(fontSize: 12.5, color: AppTheme.inkSoft),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                '仅失败',
                '30天前',
                '全部',
              ].map((label) {
                return ActionChip(
                  label: Text(label,
                      style:
                          TextStyle(fontSize: 12, color: AppTheme.inkSoft)),
                  onPressed: () => Navigator.of(context).pop(label),
                );
              }).toList(),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('取消',
                style: TextStyle(fontSize: 13, color: AppTheme.muted)),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    final before = picked == '30天前'
        ? DateTime.now()
            .subtract(const Duration(days: 30))
            .toIso8601String()
            .substring(0, 10)
        : null;
    final ok = await showAuraConfirm(
      context,
      title: '确认清理日志',
      message: picked == '全部'
          ? '将清空所有执行日志，确定继续吗？'
          : '将清理「$picked」的执行日志，确定继续吗？',
      confirmLabel: '清理',
    );
    if (!ok || !mounted) return;
    try {
      final deleted = await widget.store.clearLogs(
        status: picked == '仅失败' ? 'failed' : null,
        before: before,
      );
      if (mounted) {
        _toast('已清理 $deleted 条日志');
        _load(reset: true);
      }
    } catch (e) {
      _toast(e.toString());
    }
  }

  Future<void> _deleteOne(AuraLog log) async {
    final ok = await showAuraConfirm(
      context,
      title: '删除这条日志',
      message: '确定删除「${log.displayTitle}」在 ${auraShortTime(log.executedAt)} 的执行记录吗？',
      confirmLabel: '删除',
    );
    if (!ok || !mounted) return;
    try {
      await widget.store.deleteLog(log.id);
      _toast('日志已删除');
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
                child: Text(
                  '共 $_total 条记录',
                  style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                ),
              ),
              AuraSecondaryButton(
                label: '清理',
                icon: Icons.cleaning_services_outlined,
                height: 36,
                onPressed: _clear,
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
              _filterChip('成功', 'success'),
              _filterChip('失败', 'failed'),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const AuraInlineLoading(message: '正在拉取执行历史…')
              : RefreshIndicator(
                  onRefresh: () => _load(reset: true),
                  child: ListView(
                    controller: _scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                    children: [
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: RzInfoNote(
                              text: _error!, tone: RzNoteTone.warn),
                        ),
                      if (_items.isEmpty)
                        RzSheet(
                          padding: const EdgeInsets.all(20),
                          child: Center(
                            child: Text(
                              '还没有执行记录',
                              style: TextStyle(
                                  fontSize: 12, color: AppTheme.muted),
                            ),
                          ),
                        )
                      else
                        ..._items.map(
                          (log) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _LogCard(
                              log: log,
                              onDelete: () => _deleteOne(log),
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

class _LogCard extends StatelessWidget {
  final AuraLog log;
  final VoidCallback onDelete;

  const _LogCard({
    Key? key,
    required this.log,
    required this.onDelete,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AuraStatusChip.log(log.status),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  log.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${log.displayChannel} · ${auraShortTime(log.executedAt)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
          ),
          if (log.errorMessage.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              decoration: BoxDecoration(
                color: AppTheme.errorWash,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                log.errorMessage,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppTheme.errorDeep,
                  height: 1.45,
                ),
              ),
            ),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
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
}
