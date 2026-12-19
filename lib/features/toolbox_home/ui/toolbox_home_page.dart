import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../core/storage/session.dart';
import '../../../core/storage/vault_database.dart';
import '../../../core/utils/screen_guard.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../../moments/data/moments_store.dart';
import '../../moments/ui/moments_home_page.dart';
import '../../travel_guides/data/guide_store.dart';
import '../../cast/data/cast_store.dart';
import '../../cast/ui/cast_home_page.dart';
import '../../travel_guides/ui/guide_home_page.dart';
import '../../password_vault/data/vault_repository.dart';
import '../../password_vault/ui/unlock_page.dart';
import '../../password_vault/ui/vault_list_page.dart';
import '../../sync/data/auto_sync.dart';
import '../../sync/data/sync_repository.dart';

/// 工具箱首页：模块入口。V1 只有密码库可用，其余模块占位。
/// 视觉：紧凑页头 + 一张主题色渐变的密码库主卡 + 三列「即将上线」小卡。
class ToolboxHomePage extends StatefulWidget {
  final VaultRepository? repository;
  const ToolboxHomePage({Key? key, this.repository}) : super(key: key);

  @override
  State<ToolboxHomePage> createState() => _ToolboxHomePageState();
}

class _ToolboxHomePageState extends State<ToolboxHomePage> {
  VaultRepository? _repo;
  int? _count;

  /// 首页显示的同步状态：成功/失败/上次同步时间，避免自动同步失败用户毫无感知。
  String? _syncNote;
  bool _syncFailed = false;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ??
        (vaultDatabase.isOpen ? VaultRepository(vaultDatabase) : null);
    _loadCount();
    _loadSyncInfo();
    _maybeAutoSync();
    _loadMoments();
    _loadGuides();
    _loadCast();
    // 自动锁定（切后台超时）会在任意页面触发，这里同步清掉首页的会话状态。
    Session.lockTick.addListener(_onLocked);
  }

  @override
  void dispose() {
    Session.lockTick.removeListener(_onLocked);
    super.dispose();
  }

  void _onLocked() {
    if (!mounted) return;
    setState(() {
      _repo = null;
      _count = null;
    });
  }

  String _fmtTime(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    final now = DateTime.now();
    final sameDay =
        now.year == t.year && now.month == t.month && now.day == t.day;
    final hm = '${two(t.hour)}:${two(t.minute)}';
    return sameDay ? hm : '${t.month}-${t.day} $hm';
  }

  /// 读取已配置同步时的上次成功时间，先给首页一个静态状态。
  Future<void> _loadSyncInfo() async {
    try {
      final resolved = await SecureStore.resolveVaultSync();
      if (resolved == null) return;
      final time = await SecureStore.readSyncTime(resolved.remotePath);
      if (!mounted) return;
      setState(() {
        _syncFailed = false;
        _syncNote =
            time == null ? '云同步已开启 · 尚未同步过' : '云同步 · 上次成功 ${_fmtTime(time)}';
      });
    } catch (_) {
      // 读取失败不影响首页展示
    }
  }

  /// 若已配置密码库同步且开启自动同步（本次会话已解锁、内存有密钥），
  /// 静默同步一次本地改动。冲突时不弹窗、直接取消，并在首页明确提示；
  /// 无论成功失败都在首页显示状态，避免失败无感知。
  Future<void> _maybeAutoSync() async {
    final result = await AutoSync.runIfEnabled();
    if (result == null || !mounted) return;
    debugPrint('[自动同步] ${result.message}');
    setState(() {
      if (result.decision == SyncDecision.conflict) {
        // 冲突取消不算成功：明确告诉用户去哪里处理。
        _syncFailed = true;
        _syncNote = '云同步存在冲突，请到密码库设置 → 同步里处理';
      } else if (result.success) {
        _syncFailed = false;
        _syncNote = result.decision == SyncDecision.upToDate
            ? '云同步 · ${_fmtTime(DateTime.now())} 已是最新'
            : '云同步 · 上次成功 ${_fmtTime(DateTime.now())}';
      } else {
        _syncFailed = true;
        _syncNote = result.message.startsWith('自动同步失败')
            ? result.message
            : '自动同步失败：${result.message}';
      }
    });
  }

  Future<void> _loadCount() async {
    final repo = _repo;
    if (repo == null) return;
    try {
      final c = await repo.count();
      if (mounted) setState(() => _count = c);
    } catch (_) {
      // 数据库未打开或已被锁定，忽略即可（卡片会提示"点击解锁"）。
    }
  }

  /// 点密码库卡片：本次会话已解锁就直接进列表，否则进解锁页
  /// （首次=设置主密码，之后=主密码/指纹解锁）。
  Future<void> _openVault() async {
    // 本次会话已解锁（内存有密钥且库已打开）→ 直接进列表。
    if (vaultDatabase.isOpen && Session.dbKey != null && _repo != null) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          settings: const RouteSettings(name: 'vault/list'),
          builder: (_) => VaultListPage(repository: _repo!),
        ),
      );
      // 从列表返回后刷新条目数（可能在列表里做了增删改），并尝试自动同步。
      if (mounted) setState(() {});
      _loadCount();
      _maybeAutoSync();
      return;
    }

    // 未解锁 → 判断是否首次设置，进解锁页。
    bool masterSet = true;
    try {
      masterSet = await SecureStore.isMasterSet();
    } catch (_) {
      masterSet = true; // 读不到时也当作"已设置"，走解锁而非重置。
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'vault/unlock'),
        builder: (_) => UnlockPage(firstSetup: !masterSet),
      ),
    );
    // 解锁成功会 pushReplacement 到列表页；若用户中途返回则刷新卡片。
    if (mounted) setState(() {});
    _loadCount();
    _maybeAutoSync();
  }

  Future<void> _loadMoments() async {
    try {
      await MomentsStore.instance.ensureLoaded();
      if (mounted) setState(() {});
    } catch (_) {
      // 时光记数据加载失败不影响首页其他模块。
    }
  }

  Future<void> _openMoments() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const MomentsHomePage()),
    );
    if (mounted) setState(() {});
  }

  Future<void> _loadGuides() async {
    try {
      await TravelGuideStore.instance.ensureLoaded();
      if (mounted) setState(() {});
    } catch (_) {
      // 旅游攻略数据加载失败不影响首页其他模块。
    }
  }

  Future<void> _openGuides() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const GuideHomePage()),
    );
    if (mounted) setState(() {});
  }

  Future<void> _loadCast() async {
    try {
      await CastStore.instance.ensureLoaded();
      if (mounted) setState(() {});
    } catch (_) {
      // 投屏排播数据加载失败不影响首页其他模块。
    }
  }

  Future<void> _openCast() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const CastHomePage()),
    );
    if (mounted) setState(() {});
  }

  /// 锁定：关闭数据库、清内存密钥，停留在工具箱首页（下次点密码库需重新解锁）。
  Future<void> _lock() async {
    await Session.lockVault();
    ScreenGuard.enable();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已锁定，下次进入密码库需重新解锁')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      title: '然之',
      eyebrow: '私人工具箱',
      actions: [
        // 只有本次会话已解锁时才显示锁定按钮，未解锁时不展示无效按钮。
        if (vaultDatabase.isOpen && Session.dbKey != null)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: RzHeaderButton(
              icon: Icons.lock_outline_rounded,
              tooltip: '锁定密码库',
              onTap: _lock,
            ),
          ),
      ],
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 108),
        children: [
          RzReveal(
            delayMs: 0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '把常用工具，收进一个地方。',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.inkSoft,
                    letterSpacing: 0.1,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '数据只存在本机，安全由你掌控',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.muted,
                  ),
                ),
              ],
            ),
          ),
          if (_syncNote != null) ...[
            const SizedBox(height: 10),
            RzReveal(delayMs: 50, child: _buildSyncStatus()),
          ],
          const SizedBox(height: 14),
          RzReveal(delayMs: 100, child: _buildVaultCard()),
          const SizedBox(height: 22),
          const RzReveal(
            delayMs: 140,
            child: RzSectionTitle(
              title: '更多模块',
              subtitle: '时光记、旅游攻略DIY、投屏排播 已上线',
            ),
          ),
          RzReveal(
            delayMs: 170,
            child: AnimatedBuilder(
              animation: MomentsStore.instance,
              builder: (context, _) => _buildMomentsCard(),
            ),
          ),
          const SizedBox(height: 10),
          RzReveal(
            delayMs: 190,
            child: AnimatedBuilder(
              animation: TravelGuideStore.instance,
              builder: (context, _) => _buildGuidesCard(),
            ),
          ),
          const SizedBox(height: 10),
          RzReveal(
            delayMs: 205,
            child: AnimatedBuilder(
              animation: CastStore.instance,
              builder: (context, _) => _buildCastCard(),
            ),
          ),
          const SizedBox(height: 22),
          const RzReveal(
            delayMs: 200,
            child: RzSectionTitle(
              title: '即将上线',
              subtitle: '更多模块正在筹备中',
            ),
          ),
          const SizedBox(height: 2),
          RzReveal(
            delayMs: 210,
            child: Row(
              children: [
                Expanded(
                  child: _buildUpcoming(
                      '备忘录', Icons.note_alt_outlined, const Color(0xFF7C5CFC)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildUpcoming('记账', Icons.receipt_long_outlined,
                      const Color(0xFF12B5A5)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildUpcoming(
                      '待办', Icons.checklist_rounded, const Color(0xFFF59E0B)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 「时光记」模块入口卡片：白底细边，和上方主题色大卡形成主次。
  Widget _buildMomentsCard() {
    final store = MomentsStore.instance;
    final themeCount = store.loaded ? store.themes.length : 0;
    final subtitle =
        themeCount > 0 ? '$themeCount 个主题 · 拍下每一次变化' : '拍下每一次变化，照片只留在本机';
    return RzSheet(
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: _openMoments,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 13, 10, 13),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(13),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        AppTheme.primaryWash,
                        AppTheme.primary.withOpacity(0.16),
                      ],
                    ),
                    border: Border.all(color: AppTheme.hairline),
                  ),
                  child: Icon(
                    Icons.photo_camera_back_outlined,
                    size: 21,
                    color: AppTheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '时光记',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.ink,
                              letterSpacing: 0.1,
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(width: 7),
                          const RzTag('已上线', color: AppTheme.success),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.muted,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: AppTheme.faint,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 「旅游攻略DIY」模块入口卡片。
  Widget _buildGuidesCard() {
    final store = TravelGuideStore.instance;
    final count = store.loaded ? store.guides.length : 0;
    final subtitle =
        count > 0 ? '$count 份攻略 · 把想去的地方拼成自己的行程' : '粘贴攻略文字，点选想去的地方';
    return RzSheet(
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: _openGuides,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 13, 10, 13),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(13),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        AppTheme.primaryWash,
                        AppTheme.primary.withOpacity(0.16),
                      ],
                    ),
                    border: Border.all(color: AppTheme.hairline),
                  ),
                  child: Icon(
                    Icons.map_outlined,
                    size: 21,
                    color: AppTheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '旅游攻略DIY',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.ink,
                              letterSpacing: 0.1,
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(width: 7),
                          const RzTag('已上线', color: AppTheme.success),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.muted,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: AppTheme.faint,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 「投屏排播」模块入口卡片。
  Widget _buildCastCard() {
    final store = CastStore.instance;
    final videoCount = store.loaded ? store.videos.length : 0;
    final adCount = store.loaded ? store.ads.length : 0;
    final subtitle = videoCount > 0
        ? '$videoCount 个视频 · $adCount 条广告 · 按间隔自动插播'
        : '多个视频投到电视连播，按间隔自动插广告';
    return RzSheet(
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: _openCast,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 13, 10, 13),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(13),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        AppTheme.primaryWash,
                        AppTheme.primary.withOpacity(0.16),
                      ],
                    ),
                    border: Border.all(color: AppTheme.hairline),
                  ),
                  child: Icon(
                    Icons.cast_connected_rounded,
                    size: 21,
                    color: AppTheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '投屏排播',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.ink,
                              letterSpacing: 0.1,
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(width: 7),
                          const RzTag('已上线', color: AppTheme.success),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.muted,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: AppTheme.faint,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSyncStatus() {
    return Row(
      children: [
        Icon(
          _syncFailed ? Icons.cloud_off_rounded : Icons.cloud_done_rounded,
          size: 14,
          color: _syncFailed ? AppTheme.error : AppTheme.success,
        ),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            _syncNote!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.4,
              fontWeight: FontWeight.w500,
              color: _syncFailed ? AppTheme.error : AppTheme.muted,
            ),
          ),
        ),
      ],
    );
  }

  /// 首页唯一的「主题色主卡」：承载唯一可用的密码库模块。
  Widget _buildVaultCard() {
    final hasCount = _count != null;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppTheme.brandStart, AppTheme.brandEnd],
        ),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primary.withOpacity(0.28),
            offset: const Offset(0, 8),
            blurRadius: 22,
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _openVault,
          child: Stack(
            children: [
              // 右上角半透明圆，给主卡一点层次
              Positioned(
                right: -34,
                top: -44,
                child: Container(
                  width: 150,
                  height: 150,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withOpacity(0.07),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.16),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.key_rounded,
                              color: Colors.white, size: 19),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '密码库',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                letterSpacing: 0.1,
                                height: 1.25,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              '模块 01 · 已启用',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: Colors.white.withOpacity(0.72),
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        Container(
                          width: 32,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.14),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.call_made_rounded,
                              color: Colors.white, size: 17),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (hasCount) ...[
                          Text(
                            '$_count',
                            style: const TextStyle(
                              fontSize: 38,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              height: 1.0,
                              letterSpacing: -0.5,
                              fontFeatures: AppTheme.tabular,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(left: 6, bottom: 5),
                            child: Text(
                              '条记录',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Colors.white.withOpacity(0.78),
                              ),
                            ),
                          ),
                        ] else
                          const Text(
                            '还没有记录',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              height: 1.1,
                            ),
                          ),
                        const Spacer(),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            hasCount ? '点击进入' : '点击解锁并进入',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: Colors.white.withOpacity(0.86),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUpcoming(String title, IconData icon, Color color) {
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          RzIconBadge(icon: icon, size: 30, color: color),
          const SizedBox(height: 10),
          Text(
            title,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppTheme.ink,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            '筹备中',
            style: TextStyle(fontSize: 10, color: AppTheme.faint),
          ),
        ],
      ),
    );
  }
}
