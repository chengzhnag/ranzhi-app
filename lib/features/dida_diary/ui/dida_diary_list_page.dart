import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/dida_diary_api.dart';
import '../data/dida_diary_models.dart';
import '../data/dida_diary_store.dart';
import 'dida_diary_editor_page.dart';
import 'dida_diary_preview_sheet.dart';
import 'dida_diary_settings_page.dart';
import 'dida_diary_widgets.dart';

/// 日记列表页：搜索、日期区间筛选、分页加载、下拉刷新。
class DidaDiaryListPage extends StatefulWidget {
  final VoidCallback onSessionChanged;
  final VoidCallback onUnauthorized;

  const DidaDiaryListPage({
    Key? key,
    required this.onSessionChanged,
    required this.onUnauthorized,
  }) : super(key: key);

  @override
  State<DidaDiaryListPage> createState() => _DidaDiaryListPageState();
}

class _DidaDiaryListPageState extends State<DidaDiaryListPage> {
  final TextEditingController _search = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<DiaryEntry> _items = <DiaryEntry>[];
  int _page = 1;
  int _total = 0;
  bool _hasMore = false;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;
  String? _activeQuery;
  String? _startDate;
  String? _endDate;

  DidaDiaryStore get _store => DidaDiaryStore.instance;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < 180 &&
        _hasMore &&
        !_loadingMore &&
        !_loading) {
      _loadMore();
    }
  }

  Future<void> _load({bool reset = false}) async {
    final api = _store.api;
    if (api == null) return;
    if (reset) {
      _page = 1;
      _items.clear();
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await api.fetchDiaries(
        q: _activeQuery,
        startDate: _startDate,
        endDate: _endDate,
        page: _page,
      );
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(result.items);
        _total = result.total;
        _page = result.page;
        _hasMore = result.hasMore;
      });
    } on DidaDiaryApiException catch (e) {
      if (e.isUnauthorized) {
        widget.onUnauthorized();
        return;
      }
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    final api = _store.api;
    if (api == null || !_hasMore || _loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final result = await api.fetchDiaries(
        q: _activeQuery,
        startDate: _startDate,
        endDate: _endDate,
        page: _page + 1,
      );
      if (!mounted) return;
      setState(() {
        _items.addAll(result.items);
        _total = result.total;
        _page = result.page;
        _hasMore = result.hasMore;
      });
    } on DidaDiaryApiException catch (e) {
      if (e.isUnauthorized) {
        widget.onUnauthorized();
      } else if (mounted) {
        _error = e.message;
      }
    } catch (_) {
      // 加载更多失败静默，保留已加载内容，可下拉刷新重试。
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  /// 先弹底部抽屉预览全文，再按用户选择进入编辑或刷新列表（与网页逻辑一致）。
  Future<void> _openPreview(DiaryEntry entry) async {
    final action = await showDidaDiaryPreviewSheet(
      context,
      entry: entry,
      onUnauthorized: widget.onUnauthorized,
    );
    if (!mounted || action == null) return;
    if (action == didaPreviewEdit) {
      await _openEditor(entry);
    } else if (action == didaPreviewDeleted) {
      await _load(reset: true);
    }
  }

  Future<void> _openEditor([DiaryEntry? entry]) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => DidaDiaryEditorPage(
          entry: entry,
          onUnauthorized: widget.onUnauthorized,
        ),
      ),
    );
    if (changed == true && mounted) {
      await _load(reset: true);
    }
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DidaDiarySettingsPage(
          onSessionChanged: () {
            if (mounted) widget.onSessionChanged();
          },
          onDataChanged: () {
            if (mounted) _load(reset: true);
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openDateFilter() async {
    final picked = await showModalBottomSheet<_DateRange>(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => _DateRangeSheet(
        start: _startDate,
        end: _endDate,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _startDate = picked.start;
      _endDate = picked.end;
    });
    await _load(reset: true);
  }

  bool get _hasFilter =>
      (_activeQuery != null && _activeQuery!.isNotEmpty) ||
      _startDate != null ||
      _endDate != null;

  void _clearFilters() {
    _search.clear();
    _activeQuery = null;
    _startDate = null;
    _endDate = null;
    _load(reset: true);
  }

  /// 按年份插入分组头，与网页「时光长廊」的年份分隔保持一致。
  List<Widget> _buildCards() {
    final widgets = <Widget>[];
    String? currentYear;
    for (final entry in _items) {
      final year = entry.date.length >= 4 ? entry.date.substring(0, 4) : '';
      if (year.isNotEmpty && year != currentYear) {
        widgets.add(DidaYearHeader(year: year));
        currentYear = year;
      }
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DidaDiaryCard(
            entry: entry,
            onTap: () => _openPreview(entry),
          ),
        ),
      );
    }
    return widgets;
  }

  Widget _buildEmptyState() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 36, 16, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RzEmptyState(
            icon: Icons.menu_book_outlined,
            title: _hasFilter ? '没有符合条件的日记' : '还没有日记',
            hint: _hasFilter
                ? '换个关键词或清空日期筛选试试'
                : '把今天的心情记下来，慢慢攒成一本',
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: _hasFilter
                ? OutlinedButton(
                    onPressed: _clearFilters,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      side: BorderSide(color: AppTheme.hairlineStrong),
                    ),
                    child: Text(
                      '清空筛选',
                      style: TextStyle(fontSize: 13, color: AppTheme.inkSoft),
                    ),
                  )
                : DidaPrimaryButton(
                    label: '写第一篇日记',
                    onPressed: () => _openEditor(),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      title: '滴答日记',
      eyebrow: 'DIDA DIARY',
      caption: _hasFilter ? '共 $_total 篇筛选结果' : '共 $_total 篇日记',
      actions: [
        RzHeaderButton(
          icon: Icons.settings_outlined,
          tooltip: '设置',
          onTap: _openSettings,
        ),
      ],
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(),
        backgroundColor: AppTheme.primary,
        foregroundColor: Colors.white,
        elevation: 2,
        icon: const Icon(Icons.edit_rounded, size: 18),
        label: const Text(
          '写日记',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
      ),
      body: RefreshIndicator(
        color: AppTheme.primary,
        onRefresh: () => _load(reset: true),
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 108),
          children: [
            _buildSearchBar(),
            const SizedBox(height: 10),
            _buildFilterBar(),
            const SizedBox(height: 14),
            if (_error != null) ...[
              RzInfoNote(text: _error!, tone: RzNoteTone.warn),
              const SizedBox(height: 12),
            ],
            if (_loading && _items.isEmpty) ...[
              const DidaDiaryCardSkeleton(),
              const SizedBox(height: 12),
              const DidaDiaryCardSkeleton(),
              const SizedBox(height: 12),
              const DidaDiaryCardSkeleton(),
            ] else if (_items.isEmpty)
              _buildEmptyState()
            else ...[
              ..._buildCards(),
              if (_loadingMore)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppTheme.primary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '加载更多日记…',
                          style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                        ),
                      ],
                    ),
                  ),
                )
              else if (!_hasMore)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Row(
                    children: [
                      Expanded(
                        child: Divider(height: 1, color: AppTheme.hairline),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          '已全部加载 · 共 $_total 篇',
                          style:
                              TextStyle(fontSize: 11, color: AppTheme.faint),
                        ),
                      ),
                      Expanded(
                        child: Divider(height: 1, color: AppTheme.hairline),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSearchBar() {
    return TextField(
      controller: _search,
      textInputAction: TextInputAction.search,
      // 输入时实时刷新清除按钮，避免输完字后 ✕ 一直不出现。
      onChanged: (_) => setState(() {}),
      onSubmitted: (value) {
        _activeQuery = value.trim().isEmpty ? null : value.trim();
        _load(reset: true);
      },
      style: TextStyle(fontSize: 13.5, color: AppTheme.ink),
      decoration: InputDecoration(
        hintText: '搜索标题、内容或标签…',
        hintStyle: TextStyle(fontSize: 12.5, color: AppTheme.muted),
        filled: true,
        fillColor: AppTheme.surface,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        prefixIcon:
            Icon(Icons.search_rounded, size: 18, color: AppTheme.muted),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                icon:
                    Icon(Icons.close_rounded, size: 17, color: AppTheme.muted),
                onPressed: () {
                  _search.clear();
                  _activeQuery = null;
                  _load(reset: true);
                },
              ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: AppTheme.hairlineStrong),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: AppTheme.hairlineStrong),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: AppTheme.primary, width: 1.5),
        ),
      ),
    );
  }

  Widget _buildFilterBar() {
    final dateLabel = _startDate != null || _endDate != null
        ? '${_startDate ?? '不限'} ~ ${_endDate ?? '不限'}'
        : '日期筛选';
    return Row(
      children: [
        Flexible(
          child: _filterChip(
            icon: Icons.calendar_today_outlined,
            label: dateLabel,
            active: _startDate != null || _endDate != null,
            onTap: _openDateFilter,
          ),
        ),
        if (_hasFilter) ...[
          const SizedBox(width: 8),
          _filterChip(
            icon: Icons.clear_rounded,
            label: '清空筛选',
            active: false,
            onTap: _clearFilters,
          ),
        ],
      ],
    );
  }

  Widget _filterChip({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: active ? AppTheme.primaryWash : AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                size: 14, color: active ? AppTheme.primary : AppTheme.muted),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: active ? AppTheme.primary : AppTheme.inkSoft,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DateRange {
  final String? start;
  final String? end;

  const _DateRange(this.start, this.end);
}

/// 日期区间筛选抽屉：两个 yyyy-MM-dd 输入框，留空表示不限。
class _DateRangeSheet extends StatefulWidget {
  final String? start;
  final String? end;

  const _DateRangeSheet({Key? key, this.start, this.end}) : super(key: key);

  @override
  State<_DateRangeSheet> createState() => _DateRangeSheetState();
}

class _DateRangeSheetState extends State<_DateRangeSheet> {
  late final TextEditingController _start =
      TextEditingController(text: widget.start);
  late final TextEditingController _end =
      TextEditingController(text: widget.end);
  String? _error;

  static final RegExp _datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    super.dispose();
  }

  void _apply() {
    final start = _start.text.trim();
    final end = _end.text.trim();
    if ((start.isNotEmpty && !_datePattern.hasMatch(start)) ||
        (end.isNotEmpty && !_datePattern.hasMatch(end))) {
      setState(() => _error = '日期格式应为 yyyy-MM-dd，例如 2026-12-24');
      return;
    }
    if (start.isNotEmpty && end.isNotEmpty && start.compareTo(end) > 0) {
      setState(() => _error = '开始日期不能晚于结束日期');
      return;
    }
    Navigator.of(context).pop(
      _DateRange(
        start.isEmpty ? null : start,
        end.isEmpty ? null : end,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 18 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '按日期筛选',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppTheme.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '留空表示不限，格式 yyyy-MM-dd',
            style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
          ),
          const SizedBox(height: 14),
          DidaTextField(
            controller: _start,
            label: '开始日期',
            hint: '例如 2026-01-01',
            keyboardType: TextInputType.datetime,
          ),
          const SizedBox(height: 12),
          DidaTextField(
            controller: _end,
            label: '结束日期',
            hint: '例如 2026-12-31',
            keyboardType: TextInputType.datetime,
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            RzInfoNote(text: _error!, tone: RzNoteTone.warn),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () =>
                      Navigator.of(context).pop(const _DateRange(null, null)),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    side: BorderSide(color: AppTheme.hairlineStrong),
                  ),
                  child: Text('清空', style: TextStyle(color: AppTheme.inkSoft)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DidaPrimaryButton(label: '应用', onPressed: _apply),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
