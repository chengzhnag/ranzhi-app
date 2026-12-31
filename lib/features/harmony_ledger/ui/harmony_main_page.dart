import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/harmony_models.dart';
import '../data/harmony_store.dart';
import 'harmony_ledgers_page.dart';
import 'harmony_records_page.dart';
import 'harmony_record_editor_page.dart';
import 'harmony_settings_page.dart';
import 'harmony_stats_page.dart';
import 'harmony_timeline_page.dart';
import 'harmony_widgets.dart';

/// 登录后主界面：外层统一头部（右侧设置）+ 底部 4 Tab（概览 / 礼簿 / 往来 / 统计）+ 全局「记一笔」。
class HarmonyMainPage extends StatefulWidget {
  final HarmonyStore store;

  const HarmonyMainPage({Key? key, required this.store}) : super(key: key);

  @override
  State<HarmonyMainPage> createState() => _HarmonyMainPageState();
}

class _HarmonyMainPageState extends State<HarmonyMainPage> {
  int _tab = 0;
  bool _refreshing = false;
  final ValueNotifier<int> _recordsSubTab = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    if (widget.store.lastSyncedAt == null) {
      widget.store.refresh(silent: true);
    }
  }

  @override
  void dispose() {
    _recordsSubTab.dispose();
    super.dispose();
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    final before = widget.store.lastSyncedAt;
    setState(() => _refreshing = true);
    await widget.store.refresh();
    if (!mounted) return;
    setState(() => _refreshing = false);
    // 登录态失效时会切回登录页，不再弹刷新结果。
    if (!widget.store.loggedIn) return;
    final error = widget.store.lastError;
    if (error != null) {
      _toast('刷新失败：$error');
    } else if (widget.store.lastSyncedAt != null &&
        widget.store.lastSyncedAt != before) {
      _toast('已刷新礼尚数据');
    } else {
      _toast('已是最新数据');
    }
  }

  /// 每个 Tab 的头部名称与描述各自不同，概览保留家庭上下文。
  static _HarmonyHeaderMeta _headerFor(int tab, HarmonyStore store) {
    switch (tab) {
      case 1:
        return const _HarmonyHeaderMeta(
          '礼簿',
          'LEDGERS',
          '按宴席归档，收送明细一目了然',
        );
      case 2:
        return const _HarmonyHeaderMeta(
          '往来',
          'RECORDS & CONTACTS',
          '按记录与联系人查人情往来',
        );
      case 3:
        return const _HarmonyHeaderMeta(
          '统计',
          'INSIGHTS',
          '收送趋势与事项分布，看清人情账',
        );
      default:
        return _HarmonyHeaderMeta(
          '礼尚账本',
          'HARMONY LEDGER',
          HarmonyOverviewTab.sessionCaption(store),
        );
    }
  }

  Future<void> _openNewRecord() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => HarmonyRecordEditorPage(store: widget.store),
      ),
    );
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HarmonySettingsPage(store: widget.store),
      ),
    );
  }

  Future<void> _openLedger(String ledgerId) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HarmonyLedgerDetailPage(
          store: widget.store,
          ledgerId: ledgerId,
        ),
      ),
    );
  }

  Future<void> _openTimeline() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HarmonyTimelinePage(store: widget.store),
      ),
    );
  }

  /// 跳转到「往来」Tab 的指定子页；0 = 往来记录，1 = 联系人。
  void _openRecords(int subTab) {
    _recordsSubTab.value = subTab;
    setState(() => _tab = 2);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.store,
      builder: (_, __) {
        final header = _headerFor(_tab, widget.store);
        return RzScaffold(
        header: false,
        body: Column(
          children: [
            RzHeader(
              title: header.title,
              eyebrow: header.eyebrow,
              caption: header.caption,
              showBack: ModalRoute.of(context)?.canPop ?? false,
              actions: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: RzHeaderButton(
                    icon: Icons.refresh_rounded,
                    tooltip: '刷新数据',
                    onTap: _refreshing || widget.store.initialLoading
                        ? null
                        : _refresh,
                  ),
                ),
                RzHeaderButton(
                  icon: Icons.settings_outlined,
                  tooltip: '设置',
                  onTap: _openSettings,
                ),
              ],
            ),
            Expanded(
              child: IndexedStack(
                index: _tab,
                children: [
                  HarmonyOverviewTab(
                    store: widget.store,
                    onViewAll: () => _openRecords(0),
                    onViewLedgers: () => setState(() => _tab = 1),
                    onViewContacts: () => _openRecords(1),
                    onOpenTimeline: _openTimeline,
                    onOpenLedger: _openLedger,
                    onNewRecord: _openNewRecord,
                  ),
                  HarmonyLedgersPage(store: widget.store),
                  HarmonyRecordsPage(
                    store: widget.store,
                    subTab: _recordsSubTab,
                  ),
                  HarmonyStatsPage(store: widget.store),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: BottomNavigationBar(
          type: BottomNavigationBarType.fixed,
          currentIndex: _tab,
          onTap: (i) => setState(() => _tab = i),
          backgroundColor: AppTheme.surface,
          selectedItemColor: AppTheme.primary,
          unselectedItemColor: AppTheme.muted,
          selectedFontSize: 11,
          unselectedFontSize: 10.5,
          elevation: 0,
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.home_outlined),
              activeIcon: Icon(Icons.home_rounded),
              label: '概览',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.menu_book_outlined),
              activeIcon: Icon(Icons.menu_book_rounded),
              label: '礼簿',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.swap_horiz_rounded),
              activeIcon: Icon(Icons.compare_arrows_rounded),
              label: '往来',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.bar_chart_rounded),
              activeIcon: Icon(Icons.insert_chart_rounded),
              label: '统计',
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _openNewRecord,
          backgroundColor: AppTheme.primary,
          foregroundColor: Colors.white,
          icon: const Icon(Icons.add_rounded),
          label: const Text('记一笔'),
        ),
        );
      },
    );
  }
}

/// 外层头部文案：每个 Tab 对应独立的名称、眉标与描述。
class _HarmonyHeaderMeta {
  final String title;
  final String eyebrow;
  final String caption;

  const _HarmonyHeaderMeta(this.title, this.eyebrow, this.caption);
}

/// 首页概览：结余主卡 + 总收/总送 + 最近活动 + 快捷入口。
/// 头部由外层 HarmonyMainPage 统一提供，按 Tab 切换标题与描述。
class HarmonyOverviewTab extends StatelessWidget {
  final HarmonyStore store;
  final VoidCallback onViewAll;
  final VoidCallback onViewLedgers;
  final VoidCallback onViewContacts;
  final Future<void> Function(String ledgerId) onOpenLedger;
  final VoidCallback onOpenTimeline;
  final VoidCallback onNewRecord;

  const HarmonyOverviewTab({
    Key? key,
    required this.store,
    required this.onViewAll,
    required this.onViewLedgers,
    required this.onViewContacts,
    required this.onOpenLedger,
    required this.onOpenTimeline,
    required this.onNewRecord,
  }) : super(key: key);

  Future<void> _openRecord(BuildContext context, HarmonyRecord record) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => HarmonyRecordEditorPage(
          store: store,
          record: record,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (store.initialLoading) {
      return const HarmonyLoadingState(message: '正在拉取礼尚数据…');
    }
    final recent = store.recentRecords;
    return RzScaffold(
      header: false,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 108),
        children: [
          HarmonyHeroCard(
            summary: store.summary,
            recordCount: recent.length,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _QuickEntryCard(
                  icon: Icons.menu_book_outlined,
                  label: '礼簿归档',
                  value: '${store.ledgers.length} 本',
                  hint: '按宴席查看',
                  onTap: () => onViewLedgers(),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _QuickEntryCard(
                  icon: Icons.contacts_rounded,
                  label: '常来常往',
                  value: '${store.contacts.length} 位',
                  hint: '按人查往来',
                  onTap: () => onViewContacts(),
                ),
              ),
            ],
          ),
          if (store.reminders.isNotEmpty) ...[
            const SizedBox(height: 10),
            _UpcomingReminders(
              reminders: store.reminders,
              onOpen: onOpenLedger,
            ),
          ],
          if (store.lastError != null) ...[
            const SizedBox(height: 10),
            RzInfoNote(
              text: '${store.lastError!}（已保留上次成功的数据）',
              tone: RzNoteTone.warn,
            ),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              const Expanded(
                child: RzSectionTitle(
                  title: '最近活动',
                  subtitle: '按时间倒序',
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: onOpenTimeline,
                child: Text(
                  '时间轴',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.primary,
                  ),
                ),
              ),
              if (recent.isNotEmpty)
                TextButton(
                  onPressed: onViewAll,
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
          const SizedBox(height: 8),
          if (recent.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 26),
              child: Column(
                children: [
                  const RzEmptyState(
                    icon: Icons.card_giftcard_rounded,
                    title: '还没有礼金记录',
                    hint: '参加宴席或办自家事时，随手记下第一笔',
                  ),
                  const SizedBox(height: 4),
                  HarmonySecondaryButton(
                    label: '记第一笔',
                    icon: Icons.add_rounded,
                    onPressed: onNewRecord,
                  ),
                ],
              ),
            )
          else
            ...recent.take(8).map(
                  (r) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: HarmonyRecordCard(
                      record: r,
                      onTap: () => _openRecord(context, r),
                    ),
                  ),
                ),
        ],
      ),
    );
  }

  /// 头部描述：直接用家庭名或用户名，避免「张三 的张三的家」这类重复拼接。
  static String sessionCaption(HarmonyStore store) {
    final family = store.familyName;
    final hasFamily = family.isNotEmpty && family != store.familyId;
    final name = hasFamily ? family : (store.session?.name ?? '');
    if (name.isEmpty) return '收送结余一目了然 · 数据存在你自己的礼尚服务';
    return '$name · 人情往来 · 数据存在你自己的礼尚服务';
  }
}

/// 概览页「即将到来」礼簿提醒卡（V2），点条目直接进对应礼簿详情。
class _UpcomingReminders extends StatelessWidget {
  final List<HarmonyReminder> reminders;
  final Future<void> Function(String ledgerId) onOpen;

  const _UpcomingReminders({
    Key? key,
    required this.reminders,
    required this.onOpen,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final list = reminders.take(2).toList();
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.event_available_outlined,
                  size: 14, color: HarmonyTone.give),
              const SizedBox(width: 6),
              Text(
                '即将到来',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.inkSoft,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...list.map(
            (r) => Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => onOpen(r.id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          r.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.ink,
                          ),
                        ),
                      ),
                      Text(
                        formatHarmonyDate(
                          DateTime.fromMillisecondsSinceEpoch(r.date),
                        ),
                        style: TextStyle(fontSize: 10.5, color: AppTheme.muted),
                      ),
                      Icon(Icons.chevron_right_rounded,
                          size: 15, color: AppTheme.faint),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 概览页快捷入口：把礼簿、联系人数量与跳转合在一张卡里，不与主卡数字重复。
class _QuickEntryCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final String hint;
  final VoidCallback onTap;

  const _QuickEntryCard({
    Key? key,
    required this.icon,
    required this.label,
    required this.value,
    required this.hint,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.hairline),
          ),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppTheme.primaryWash,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 15, color: AppTheme.primary),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.muted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      value,
                      style: TextStyle(
                        fontFamily: AppTheme.mono,
                        fontFeatures: AppTheme.tabular,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      hint,
                      style: TextStyle(fontSize: 10, color: AppTheme.faint),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded,
                  size: 15, color: AppTheme.faint),
            ],
          ),
        ),
      ),
    );
  }
}
