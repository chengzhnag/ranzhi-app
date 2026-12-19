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

/// 工具箱首页：品牌封面 + 便当格（Bento）模块网格。
/// 视觉方向：杂志封面式的品牌区块打底，下方用大小错落的彩色信息卡展示
/// 全部四个模块（时光记、行迹攻略、投屏排播、密码库），四个模块等权重呈现，
/// 密码库不展示任何未解锁状态。整体字号、图标与卡片尺寸放大，保证清晰锐利，
/// 颜色全部取自当前主题令牌，四套主题自动适配。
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
    final topInset = MediaQuery.of(context).padding.top;
    return RzScaffold(
      header: false,
      body: ListView(
        padding: EdgeInsets.fromLTRB(18, topInset + 10, 18, 112),
        children: [
          RzReveal(delayMs: 0, child: _buildMasthead()),
          const SizedBox(height: 22),
          RzReveal(delayMs: 80, child: _buildSectionHeader()),
          const SizedBox(height: 14),
          RzReveal(
            delayMs: 130,
            child: AnimatedBuilder(
              animation: MomentsStore.instance,
              builder: (context, _) => _buildMomentsTile(),
            ),
          ),
          const SizedBox(height: 12),
          RzReveal(
            delayMs: 175,
            child: SizedBox(
              height: 192,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: AnimatedBuilder(
                      animation: TravelGuideStore.instance,
                      builder: (context, _) => _buildGuidesTile(),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AnimatedBuilder(
                      animation: CastStore.instance,
                      builder: (context, _) => _buildCastTile(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          RzReveal(delayMs: 220, child: _buildVaultTile()),
        ],
      ),
    );
  }

  // ── 顶部品牌封面 ──────────────────────────────────────────────────────

  Widget _buildMasthead() {
    final unlocked = vaultDatabase.isOpen && Session.dbKey != null;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppTheme.brandStart, AppTheme.brandEnd],
        ),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primary.withOpacity(0.26),
            offset: const Offset(0, 10),
            blurRadius: 26,
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _MastheadPatternPainter(accent: AppTheme.onDarkAccent),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.18),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.18),
                        ),
                      ),
                      child: const Text(
                        '然',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          height: 1.1,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '私人工具箱',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withOpacity(0.94),
                              letterSpacing: 0.6,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            'RANZHI · LOCAL FIRST',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTheme.mono,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withOpacity(0.62),
                              letterSpacing: 1.1,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (unlocked)
                      _buildMastheadLock()
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                color: AppTheme.onDarkAccent,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '本机存储',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Colors.white.withOpacity(0.88),
                                height: 1.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                const Text(
                  '然之',
                  style: TextStyle(
                    fontSize: 35,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: 2.4,
                    height: 1.05,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '把常用工具，收进一个地方。',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withOpacity(0.95),
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '数据只存在本机，安全由你掌控',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.white.withOpacity(0.7),
                    height: 1.4,
                  ),
                ),
                if (_syncNote != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    height: 1,
                    color: Colors.white.withOpacity(0.12),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(
                        _syncFailed
                            ? Icons.cloud_off_rounded
                            : Icons.cloud_done_rounded,
                        size: 14,
                        color: _syncFailed
                            ? const Color(0xFFFFB4B4)
                            : AppTheme.onDarkAccent,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _syncNote!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: _syncFailed
                                ? const Color(0xFFFFB4B4)
                                : Colors.white.withOpacity(0.78),
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMastheadLock() {
    return Tooltip(
      message: '锁定密码库',
      child: Material(
        color: Colors.white.withOpacity(0.14),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _lock,
          child: const SizedBox(
            width: 38,
            height: 38,
            child: Icon(
              Icons.lock_outline_rounded,
              size: 19,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              '全部模块',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppTheme.ink,
                letterSpacing: 0.2,
                height: 1.25,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
              decoration: BoxDecoration(
                color: AppTheme.primaryWash,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                '04',
                style: TextStyle(
                  fontFamily: AppTheme.mono,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.primary,
                  height: 1.2,
                  letterSpacing: 0.4,
                ),
              ),
            ),
            const Spacer(),
            Text(
              '点一下直接进入',
              style: TextStyle(
                fontSize: 11.5,
                color: AppTheme.muted,
                height: 1.3,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(height: 1, color: AppTheme.hairline),
      ],
    );
  }

  // ── 模块卡片 ──────────────────────────────────────────────────────────

  /// 时光记：横向通栏卡。
  Widget _buildMomentsTile() {
    final store = MomentsStore.instance;
    final themeCount = store.loaded ? store.themes.length : 0;
    return _buildWideTile(
      accent: AppTheme.primary,
      icon: Icons.photo_camera_back_outlined,
      index: '01',
      title: '时光记',
      subtitle: '拍下每一次变化，照片只留本机',
      statValue: '$themeCount',
      statUnit: '个主题',
      onTap: _openMoments,
    );
  }

  /// 行迹攻略：竖向半宽卡。
  Widget _buildGuidesTile() {
    final store = TravelGuideStore.instance;
    final count = store.loaded ? store.guides.length : 0;
    return _buildTallTile(
      accent: AppTheme.chartPalette[2],
      icon: Icons.map_outlined,
      index: '02',
      title: '行迹攻略',
      subtitle: '粘贴攻略，点选景点',
      statValue: '$count',
      statUnit: '份攻略',
      onTap: _openGuides,
    );
  }

  /// 投屏排播：竖向半宽卡。
  Widget _buildCastTile() {
    final store = CastStore.instance;
    final videoCount = store.loaded ? store.videos.length : 0;
    final adCount = store.loaded ? store.ads.length : 0;
    return _buildTallTile(
      accent: AppTheme.chartPalette[1],
      icon: Icons.cast_connected_rounded,
      index: '03',
      title: '投屏排播',
      subtitle:
          videoCount > 0 ? '$videoCount 个视频 · $adCount 条广告' : '多视频连播，自动插广告',
      statValue: '$videoCount',
      statUnit: '个视频',
      onTap: _openCast,
    );
  }

  /// 密码库：横向通栏卡，与其他模块一致的样式，不展示任何未解锁状态。
  Widget _buildVaultTile() {
    final count = _count;
    return _buildWideTile(
      accent: AppTheme.chartPalette[3],
      icon: Icons.key_rounded,
      index: '04',
      title: '密码库',
      subtitle: '本地加密保存，点开查看',
      statValue: count != null ? '$count' : '—',
      statUnit: '条记录',
      onTap: _openVault,
    );
  }

  Widget _buildWideTile({
    required Color accent,
    required IconData icon,
    required String index,
    required String title,
    required String subtitle,
    required String statValue,
    required String statUnit,
    required VoidCallback onTap,
  }) {
    return _PressTile(
      height: 124,
      onTap: onTap,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppTheme.surface,
            Color.alphaBlend(accent.withOpacity(0.12), AppTheme.surface),
          ],
        ),
        border: Border.all(color: accent.withOpacity(0.22)),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -28,
            bottom: -44,
            child: Container(
              width: 136,
              height: 136,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accent.withOpacity(0.06),
              ),
            ),
          ),
          Positioned(
            right: 18,
            top: 13,
            child: Text(
              index,
              style: TextStyle(
                fontFamily: AppTheme.mono,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: accent.withOpacity(0.65),
                letterSpacing: 0.5,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 15, 15, 15),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        accent.withOpacity(0.22),
                        accent.withOpacity(0.10),
                      ],
                    ),
                    border: Border.all(color: accent.withOpacity(0.20)),
                  ),
                  child: Icon(icon, size: 25, color: accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.ink,
                          letterSpacing: 0.1,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.muted,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      statValue,
                      style: TextStyle(
                        fontSize: 27,
                        fontWeight: FontWeight.w800,
                        color: accent,
                        height: 1.0,
                        letterSpacing: -0.4,
                        fontFeatures: AppTheme.tabular,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      statUnit,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.muted,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 10),
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: accent.withOpacity(0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.arrow_forward_rounded,
                    size: 16,
                    color: accent,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTallTile({
    required Color accent,
    required IconData icon,
    required String index,
    required String title,
    required String subtitle,
    required String statValue,
    required String statUnit,
    required VoidCallback onTap,
  }) {
    return _PressTile(
      onTap: onTap,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppTheme.surface,
            Color.alphaBlend(accent.withOpacity(0.15), AppTheme.surface),
          ],
        ),
        border: Border.all(color: accent.withOpacity(0.22)),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -18,
            bottom: -14,
            child: Icon(
              icon,
              size: 90,
              color: accent.withOpacity(0.05),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 15, 15, 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            accent.withOpacity(0.22),
                            accent.withOpacity(0.09),
                          ],
                        ),
                        border: Border.all(color: accent.withOpacity(0.20)),
                      ),
                      child: Icon(icon, size: 22, color: accent),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withOpacity(0.13),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        index,
                        style: TextStyle(
                          fontFamily: AppTheme.mono,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: accent,
                          height: 1.2,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18.5,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.ink,
                    letterSpacing: 0.1,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.muted,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      statValue,
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: accent,
                        height: 1.0,
                        letterSpacing: -0.4,
                        fontFeatures: AppTheme.tabular,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        statUnit,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.muted,
                          height: 1.2,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: accent.withOpacity(0.13),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.arrow_forward_rounded,
                        size: 15,
                        color: accent,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 品牌封面的底纹：右上角同心弧线 + 右下角点阵，用当前主题的浅强调色绘制。
class _MastheadPatternPainter extends CustomPainter {
  final Color accent;

  const _MastheadPatternPainter({required this.accent});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.9, -size.height * 0.08);
    final stroke = Paint()..style = PaintingStyle.stroke;
    const radii = [64.0, 98.0, 132.0, 166.0];
    for (var i = 0; i < radii.length; i++) {
      stroke
        ..strokeWidth = i == 1 ? 1.6 : 1.1
        ..color = accent.withOpacity(i == 1 ? 0.24 : 0.15);
      canvas.drawCircle(center, radii[i], stroke);
    }
    final dot = Paint()..color = accent.withOpacity(0.22);
    for (var row = 0; row < 3; row++) {
      for (var col = 0; col < 4; col++) {
        canvas.drawCircle(
          Offset(
            size.width - 22 - col * 9.0,
            size.height - 20 - row * 9.0,
          ),
          1.5,
          dot,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MastheadPatternPainter oldDelegate) =>
      oldDelegate.accent != accent;
}

/// 可按压的卡片容器：按下轻微缩小，松开回弹，带水波纹与柔和投影。
class _PressTile extends StatefulWidget {
  final Widget child;
  final BoxDecoration decoration;
  final VoidCallback onTap;
  final double? height;

  const _PressTile({
    Key? key,
    required this.child,
    required this.decoration,
    required this.onTap,
    this.height,
  }) : super(key: key);

  @override
  State<_PressTile> createState() => _PressTileState();
}

class _PressTileState extends State<_PressTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _pressed ? 0.975 : 1.0,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: Container(
        height: widget.height,
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.all(Radius.circular(22)),
          boxShadow: [
            BoxShadow(
              color: Color(0x0D101828),
              offset: Offset(0, 4),
              blurRadius: 14,
            ),
            BoxShadow(
              color: Color(0x080F172A),
              offset: Offset(0, 1),
              blurRadius: 3,
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(22),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: widget.decoration,
            child: InkWell(
              onTap: widget.onTap,
              onHighlightChanged: (v) {
                if (v != _pressed) setState(() => _pressed = v);
              },
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}
