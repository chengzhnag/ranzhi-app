import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/harmony_models.dart';
import '../data/harmony_store.dart';
import 'harmony_contact_detail_page.dart';
import 'harmony_record_editor_page.dart';
import 'harmony_widgets.dart';

/// 记录与联系人页：双 Tab，支持按姓名搜索、送出/收到筛选与分页加载。
/// subTab 由外层传入，供首页「常来常往」直接切到联系人子 Tab。
class HarmonyRecordsPage extends StatefulWidget {
  final HarmonyStore store;
  final ValueNotifier<int>? subTab;

  const HarmonyRecordsPage({
    Key? key,
    required this.store,
    this.subTab,
  }) : super(key: key);

  @override
  State<HarmonyRecordsPage> createState() => _HarmonyRecordsPageState();
}

class _HarmonyRecordsPageState extends State<HarmonyRecordsPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;
  final TextEditingController _recordSearch = TextEditingController();
  final TextEditingController _contactSearch = TextEditingController();
  final ScrollController _scroll = ScrollController();
  Timer? _debounce;

  HarmonyType? _filter;
  List<HarmonyRecord> _records = const [];
  int _page = 1;
  int _totalPages = 1;
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  int _lastDataVersion = -1;

  @override
  void initState() {
    super.initState();
    _tab = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.subTab?.value == 1 ? 1 : 0,
    );
    _lastDataVersion = widget.store.dataVersion;
    widget.store.addListener(_onStoreChanged);
    widget.subTab?.addListener(_onSubTabChanged);
    _scroll.addListener(_onScroll);
    _loadRecords(reset: true);
  }

  @override
  void dispose() {
    widget.store.removeListener(_onStoreChanged);
    widget.subTab?.removeListener(_onSubTabChanged);
    _debounce?.cancel();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _tab.dispose();
    _recordSearch.dispose();
    _contactSearch.dispose();
    super.dispose();
  }

  /// 远端数据更新（例如从最近活动或礼簿详情删除了一笔）后重拉第一页，
  /// 避免这里继续展示已删除的记录。
  void _onStoreChanged() {
    final version = widget.store.dataVersion;
    if (_lastDataVersion < 0) {
      _lastDataVersion = version;
      return;
    }
    if (version == _lastDataVersion) return;
    _lastDataVersion = version;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadRecords(reset: true);
    });
  }

  void _onSubTabChanged() {
    final target = widget.subTab?.value;
    if (target == null || target == _tab.index) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && target >= 0 && target < 2) _tab.index = target;
    });
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 80) {
      _loadMore();
    }
  }

  void _scheduleSearch() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _loadRecords(reset: true);
    });
  }

  Future<void> _loadRecords({required bool reset}) async {
    if (reset) {
      _page = 1;
      _totalPages = 1;
      _loading = true;
    } else {
      _loadingMore = true;
    }
    if (mounted) setState(() {});
    try {
      final result = await widget.store.fetchRecordsPage(
        query: _recordSearch.text,
        type: _filter,
        page: reset ? 1 : _page + 1,
        limit: 30,
      );
      if (!mounted) return;
      _records = reset ? result.records : [..._records, ...result.records];
      _page = result.page;
      _totalPages = result.totalPages < 1 ? 1 : result.totalPages;
      _total = result.total;
      _error = null;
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

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || _page >= _totalPages) return;
    await _loadRecords(reset: false);
  }

  Future<void> _openRecord(HarmonyRecord record) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => HarmonyRecordEditorPage(
          store: widget.store,
          record: record,
        ),
      ),
    );
    if (saved == true && mounted) _loadRecords(reset: true);
  }

  Future<void> _addContact() async {
    final nameCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialog) => harmonyDialog(
          title: Text(
            '新建联系人',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppTheme.ink,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              HarmonyTextField(
                controller: nameCtrl,
                label: '姓名',
                hint: '如：王五、表哥',
                maxLength: 30,
                onChanged: (_) {
                  if (error != null) setDialog(() => error = null);
                },
              ),
              if (error != null) ...[
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(error!,
                      style: const TextStyle(
                          fontSize: 11.5, color: AppTheme.error)),
                ),
              ],
              const SizedBox(height: 6),
              HarmonyTextField(
                controller: noteCtrl,
                label: '备注（选填）',
                hint: '如：亲戚、同事',
                maxLength: 60,
              ),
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
                if (nameCtrl.text.trim().isEmpty) {
                  setDialog(() => error = '请填写姓名');
                  return;
                }
                try {
                  await widget.store.saveContact(
                    name: nameCtrl.text,
                    remarks: noteCtrl.text,
                  );
                  if (mounted) Navigator.of(ctx).pop(true);
                } catch (e) {
                  setDialog(() => error = e.toString());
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
    nameCtrl.dispose();
    noteCtrl.dispose();
    if (ok == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('联系人已添加')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.store,
      builder: (_, __) => Column(
        children: [
          TabBar(
            controller: _tab,
            indicatorColor: AppTheme.primary,
            indicatorWeight: 2.5,
            labelColor: AppTheme.primary,
            unselectedLabelColor: AppTheme.muted,
            labelStyle:
                const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            unselectedLabelStyle:
                const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            tabs: const [
              Tab(text: '往来记录'),
              Tab(text: '联系人'),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tab,
              children: [
                _buildRecordsTab(),
                _buildContactsTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecordsTab() {
    return RzScaffold(
      header: false,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: HarmonyTextField(
              controller: _recordSearch,
              label: '',
              hint: '按姓名搜索礼金记录',
              suffixIcon: _recordSearch.text.isNotEmpty
                  ? IconButton(
                      icon: Icon(Icons.clear_rounded,
                          size: 16, color: AppTheme.muted),
                      onPressed: () {
                        _recordSearch.clear();
                        _loadRecords(reset: true);
                      },
                    )
                  : Icon(Icons.search_rounded,
                      size: 18, color: AppTheme.muted),
              onChanged: (_) {
                _scheduleSearch();
                setState(() {});
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                _filterChip('全部', null),
                const SizedBox(width: 8),
                _filterChip('送出', HarmonyType.give),
                const SizedBox(width: 8),
                _filterChip('收到', HarmonyType.receive),
                const Spacer(),
                if (!_loading)
                  Text(
                    '$_total 笔',
                    style: TextStyle(fontSize: 11, color: AppTheme.faint),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 108),
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: RzInfoNote(text: _error!, tone: RzNoteTone.warn),
                  ),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else if (_records.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 42),
                    child: RzEmptyState(
                      icon: Icons.receipt_long_outlined,
                      title: _recordSearch.text.isNotEmpty
                          ? '没有匹配的记录'
                          : '还没有礼金记录',
                      hint: '点右下角「记一笔」开始记录',
                    ),
                  )
                else
                  ..._groupedRecords(),
                if (_loadingMore)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _groupedRecords() {
    final groups = <String, List<HarmonyRecord>>{};
    for (final r in _records) {
      groups.putIfEmpty(r.monthKey, () => <HarmonyRecord>[]).add(r);
    }
    final keys = groups.keys.toList()..sort((a, b) => b.compareTo(a));
    final out = <Widget>[];
    for (final key in keys) {
      final parts = key.split('-');
      final label = parts.length == 2 ? '${parts[0]} 年 ${int.parse(parts[1])} 月' : key;
      out.add(Padding(
        padding: const EdgeInsets.fromLTRB(2, 8, 2, 8),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: AppTheme.muted,
          ),
        ),
      ));
      for (final r in groups[key]!) {
        out.add(Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: HarmonyRecordCard(
            record: r,
            onTap: () => _openRecord(r),
          ),
        ));
      }
    }
    return out;
  }

  Widget _filterChip(String label, HarmonyType? value) {
    final active = _filter == value;
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: () {
        if (_filter == value) return;
        setState(() => _filter = value);
        _loadRecords(reset: true);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: active ? AppTheme.primaryWash : AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color:
                active ? AppTheme.primary.withOpacity(0.35) : AppTheme.hairline,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? AppTheme.primary : AppTheme.muted,
          ),
        ),
      ),
    );
  }

  Widget _buildContactsTab() {
    final all = widget.store.contacts;
    final q = _contactSearch.text.trim();
    final contacts = q.isEmpty
        ? all
        : all
            .where((c) =>
                c.name.contains(q) || c.remarks.contains(q))
            .toList();
    return RzScaffold(
      header: false,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: HarmonyTextField(
              controller: _contactSearch,
              label: '',
              hint: '搜索联系人',
              suffixIcon: _contactSearch.text.isNotEmpty
                  ? IconButton(
                      icon: Icon(Icons.clear_rounded,
                          size: 16, color: AppTheme.muted),
                      onPressed: () {
                        _contactSearch.clear();
                        FocusManager.instance.primaryFocus?.unfocus();
                        setState(() {});
                      },
                    )
                  : Icon(Icons.search_rounded,
                      size: 18, color: AppTheme.muted),
              onChanged: (_) => setState(() {}),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: RzSectionTitle(
                      title: '通讯录', subtitle: '${contacts.length} 人'),
                ),
                const Spacer(),
                HarmonySecondaryButton(
                  label: '新建联系人',
                  icon: Icons.person_add_alt_1_rounded,
                  onPressed: _addContact,
                ),
              ],
            ),
          ),
          Expanded(
            child: contacts.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 36),
                    child: RzEmptyState(
                      icon: Icons.contacts_rounded,
                      title: q.isEmpty ? '通讯录还是空的' : '没找到这个联系人',
                      hint: '记一笔时手填姓名，或点上方新建联系人',
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 108),
                    itemCount: contacts.length,
                    itemBuilder: (_, i) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _ContactCard(
                        contact: contacts[i],
                        store: widget.store,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _ContactCard extends StatelessWidget {
  final HarmonyContact contact;
  final HarmonyStore store;

  const _ContactCard({
    Key? key,
    required this.contact,
    required this.store,
  }) : super(key: key);

  Future<void> _open(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HarmonyContactDetailPage(
          store: store,
          contact: contact,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: () => _open(context),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: AppTheme.hairline),
          ),
          child: Row(
            children: [
              HarmonyAvatar(name: contact.name, size: 38),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      contact.name,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                      ),
                    ),
                    if (contact.remarks.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        contact.remarks,
                        style:
                            TextStyle(fontSize: 11, color: AppTheme.muted),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded,
                  size: 16, color: AppTheme.faint),
            ],
          ),
        ),
      ),
    );
  }
}

extension on Map<String, List<HarmonyRecord>> {
  List<HarmonyRecord> putIfEmpty(String key, List<HarmonyRecord> Function() make) {
    if (!containsKey(key)) this[key] = make();
    return this[key]!;
  }
}
