import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/aura_store.dart';
import 'aura_channels_tab.dart';
import 'aura_logs_tab.dart';
import 'aura_overview_tab.dart';
import 'aura_settings_page.dart';
import 'aura_tasks_tab.dart';

/// Aura Notify 主界面：外层统一头部（右侧刷新 + 设置）+ 4 个 Tab。
/// 不同 Tab 的头部标题、眉标与描述各自不同，避免固定文案造成误导。
class AuraMainPage extends StatefulWidget {
  final AuraStore store;

  const AuraMainPage({Key? key, required this.store}) : super(key: key);

  @override
  State<AuraMainPage> createState() => _AuraMainPageState();
}

class _AuraMainPageState extends State<AuraMainPage> {
  int _tab = 0;
  bool _refreshing = false;
  Timer? _relativeTimeTimer;
  final ValueNotifier<int> _dataVersion = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_onStoreChanged);
    if (widget.store.lastSyncedAt == null) {
      widget.store.refresh(silent: true);
    }
    // 「刚刚 / N 分钟前」会随时间失真，定时重算一次相对文案。
    _relativeTimeTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && widget.store.lastSyncedAt != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _relativeTimeTimer?.cancel();
    widget.store.removeListener(_onStoreChanged);
    _dataVersion.dispose();
    super.dispose();
  }

  void _onStoreChanged() {
    final version = widget.store.dataVersion;
    if (_dataVersion.value != version) {
      _dataVersion.value = version;
      // 启停任务、手动触发、清理日志等操作都会递增版本号，
      // 顺手刷新概览缓存，让「运行中任务」「最近执行」与操作结果保持一致。
      if (widget.store.loggedIn) {
        widget.store.refresh(silent: true);
      }
    }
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
    if (widget.store.lastError == null) {
      // 头部刷新同步通知各 Tab 重拉自己的分页列表。
      _dataVersion.value++;
    }
    if (!widget.store.loggedIn) return;
    final error = widget.store.lastError;
    if (error != null) {
      _toast('刷新失败：$error');
    } else if (widget.store.lastSyncedAt != null &&
        widget.store.lastSyncedAt != before) {
      _toast('已刷新 Aura Notify 数据');
    } else {
      _toast('已是最新数据');
    }
  }

  /// 上次同步时间的相对展示：1 分钟内「刚刚」，否则显示具体时分秒。
  static String _lastUpdatedText(DateTime? at) {
    if (at == null) return '等待首次同步';
    final diff = DateTime.now().difference(at).inMinutes;
    if (diff < 1) return '上次更新 · 刚刚';
    if (diff < 60) return '上次更新 · $diff 分钟前';
    final h = at.hour.toString().padLeft(2, '0');
    final m = at.minute.toString().padLeft(2, '0');
    return '上次更新 · $h:$m';
  }

  static _AuraHeaderMeta _headerFor(int tab) {
    switch (tab) {
      case 1:
        return const _AuraHeaderMeta(
          '通知任务',
          'TASKS',
          '单次 / 周期 / 长期提醒，随时启停与手动触发',
        );
      case 2:
        return const _AuraHeaderMeta(
          '推送渠道',
          'CHANNELS',
          '钉钉、飞书、Telegram、邮件等渠道集中管理',
        );
      case 3:
        return const _AuraHeaderMeta(
          '执行历史',
          'HISTORY',
          '每条推送的成功与失败都留有记录',
        );
      default:
        return const _AuraHeaderMeta(
          'Aura Notify',
          'AURA NOTIFY',
          '个人自动化通知中心 · 数据存在你自己的服务',
        );
    }
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AuraSettingsPage(store: widget.store),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.store,
      builder: (_, __) {
        final header = _headerFor(_tab);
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
                    child: _AuraRefreshButton(
                      spinning: _refreshing || widget.store.initialLoading,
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
              // 刷新过程的轻量进度条：常驻 2px 占位，避免头部高度跳动。
              SizedBox(
                height: 2,
                child: _refreshing || widget.store.initialLoading
                    ? LinearProgressIndicator(
                        backgroundColor: AppTheme.hairline,
                        valueColor:
                            AlwaysStoppedAnimation<Color>(AppTheme.primary),
                        minHeight: 2,
                      )
                    : Container(color: Colors.transparent),
              ),
              // 上次更新时间：常驻占位，避免刷新前后头部高度跳动。
              SizedBox(
                height: 22,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      _lastUpdatedText(widget.store.lastSyncedAt),
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AppTheme.faint,
                        fontFeatures: AppTheme.tabular,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: IndexedStack(
                  index: _tab,
                  children: [
                    AuraOverviewTab(
                      store: widget.store,
                      dataVersion: _dataVersion,
                      onOpenTasks: () => setState(() => _tab = 1),
                      onOpenChannels: () => setState(() => _tab = 2),
                      onOpenLogs: () => setState(() => _tab = 3),
                    ),
                    AuraTasksTab(
                      store: widget.store,
                      dataVersion: _dataVersion,
                    ),
                    AuraChannelsTab(
                      store: widget.store,
                      dataVersion: _dataVersion,
                    ),
                    AuraLogsTab(
                      store: widget.store,
                      dataVersion: _dataVersion,
                    ),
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
                icon: Icon(Icons.dashboard_outlined),
                activeIcon: Icon(Icons.dashboard_rounded),
                label: '概览',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.alarm_outlined),
                activeIcon: Icon(Icons.alarm_rounded),
                label: '任务',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.send_outlined),
                activeIcon: Icon(Icons.send_rounded),
                label: '渠道',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.list_alt_outlined),
                activeIcon: Icon(Icons.list_alt_rounded),
                label: '日志',
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 刷新按钮：刷新中切换为同步图标与主题浅底，配合头部 2px 进度条给出即时反馈。
class _AuraRefreshButton extends StatelessWidget {
  final bool spinning;
  final VoidCallback? onTap;

  const _AuraRefreshButton({
    Key? key,
    required this.spinning,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '刷新数据',
      child: Material(
        color: spinning ? AppTheme.primaryWash : AppTheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: spinning ? AppTheme.primary : AppTheme.hairline,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(
              spinning ? Icons.sync_rounded : Icons.refresh_rounded,
              size: 19,
              color: spinning
                  ? AppTheme.primary
                  : (onTap == null ? AppTheme.faint : AppTheme.ink),
            ),
          ),
        ),
      ),
    );
  }
}

class _AuraHeaderMeta {
  final String title;
  final String eyebrow;
  final String caption;

  const _AuraHeaderMeta(this.title, this.eyebrow, this.caption);
}
