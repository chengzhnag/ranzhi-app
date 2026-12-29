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
import 'harmony_widgets.dart';

/// 登录后主界面：底部 4 Tab（概览 / 礼簿 / 往来 / 统计）+ 全局「记一笔」。
class HarmonyMainPage extends StatefulWidget {
  final HarmonyStore store;

  const HarmonyMainPage({Key? key, required this.store}) : super(key: key);

  @override
  State<HarmonyMainPage> createState() => _HarmonyMainPageState();
}

class _HarmonyMainPageState extends State<HarmonyMainPage> {
  int _tab = 0;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    if (widget.store.lastSyncedAt == null) {
      widget.store.refresh(silent: true);
    }
  }

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    await widget.store.refresh();
    if (mounted) setState(() => _refreshing = false);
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

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.store,
      builder: (_, __) => Scaffold(
        backgroundColor: AppTheme.background,
        body: IndexedStack(
          index: _tab,
          children: [
            HarmonyOverviewTab(
              store: widget.store,
              refreshing: _refreshing,
              onRefresh: _refresh,
              onSettings: _openSettings,
              onViewAll: () => setState(() => _tab = 2),
              onNewRecord: _openNewRecord,
            ),
            HarmonyLedgersPage(store: widget.store),
            HarmonyRecordsPage(store: widget.store),
            HarmonyStatsPage(store: widget.store),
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
      ),
    );
  }
}

/// 首页概览：结余主卡 + 总收/总送 + 最近活动 + 快捷入口。
class HarmonyOverviewTab extends StatelessWidget {
  final HarmonyStore store;
  final bool refreshing;
  final VoidCallback onRefresh;
  final VoidCallback onSettings;
  final VoidCallback onViewAll;
  final VoidCallback onNewRecord;

  const HarmonyOverviewTab({
    Key? key,
    required this.store,
    required this.refreshing,
    required this.onRefresh,
    required this.onSettings,
    required this.onViewAll,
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
    final recent = store.recentRecords;
    return RzScaffold(
      title: '礼尚账本',
      eyebrow: 'HARMONY LEDGER',
      caption: sessionCaption(store),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: RzHeaderButton(
            icon: Icons.refresh_rounded,
            tooltip: '刷新数据',
            onTap: refreshing ? null : onRefresh,
          ),
        ),
        RzHeaderButton(
          icon: Icons.settings_outlined,
          tooltip: '连接与账号',
          onTap: onSettings,
        ),
      ],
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
                child: HarmonySummaryCard(
                  label: '总收到',
                  value: formatHarmonyAmount(store.summary.totalReceived),
                  tone: AppTheme.success,
                  wash: AppTheme.successWash,
                  icon: Icons.arrow_downward_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: HarmonySummaryCard(
                  label: '总送出',
                  value: formatHarmonyAmount(store.summary.totalGiven),
                  tone: AppTheme.primary,
                  wash: AppTheme.primaryWash,
                  icon: Icons.arrow_upward_rounded,
                ),
              ),
            ],
          ),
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

  static String sessionCaption(HarmonyStore store) {
    final user = store.session?.name;
    if (user != null && user.isNotEmpty) {
      return '$user 的人情往来 · 数据存在你自己的礼尚服务';
    }
    return '收送结余一目了然';
  }
}
