import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../core/storage/session.dart';
import '../../../core/storage/vault_database.dart';
import '../../../core/utils/app_lock_watcher.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/home_order_store.dart';
import '../../moments/data/moments_store.dart';
import '../../moments/ui/moments_home_page.dart';
import '../../moments_cloud/ui/moments_cloud_home_page.dart';
import '../../dida_diary/ui/dida_diary_home_page.dart';
import '../../loan_ledger/data/loan_models.dart';
import '../../loan_ledger/data/loan_store.dart';
import '../../loan_ledger/ui/loan_ledger_home_page.dart';
import '../../harmony_ledger/data/harmony_models.dart';
import '../../harmony_ledger/data/harmony_store.dart';
import '../../harmony_ledger/ui/harmony_home_page.dart';
import '../../travel_guides/data/guide_store.dart';
import '../../cast/data/cast_store.dart';
import '../../cast/ui/cast_home_page.dart';
import '../../file_share/ui/file_share_home_page.dart';
import '../../photo_collage/ui/photo_collage_home_page.dart';
import '../../score_board/ui/score_home_page.dart';
import '../../travel_guides/ui/guide_home_page.dart';
import '../../password_vault/data/vault_repository.dart';
import '../../password_vault/ui/unlock_page.dart';
import '../../sync/data/auto_sync.dart';
import '../../sync/data/sync_repository.dart';

/// 工具箱首页：品牌封面 + 便当格（Bento）模块网格。
/// 视觉方向：杂志封面式的品牌区块打底，下方用大小错落的彩色信息卡展示
/// 全部十一个模块（时光记、行迹攻略、投屏排播、密码库、文件快传、拼图工坊、娱乐计分、云端瞬间、滴答日记、借还账本、礼尚账本），等权重呈现，
/// 密码库不展示任何未解锁状态。整体字号、图标与卡片尺寸放大，保证清晰锐利，
/// 颜色全部取自当前主题令牌，四套主题自动适配。
class ToolboxHomePage extends StatefulWidget {
  final VaultRepository? repository;
  const ToolboxHomePage({Key? key, this.repository}) : super(key: key);

  @override
  State<ToolboxHomePage> createState() => _ToolboxHomePageState();
}

class _ToolboxHomePageState extends State<ToolboxHomePage> {
  final HomeOrderStore _orderStore = HomeOrderStore.instance;
  VaultRepository? _repo;
  int? _count;

  /// 首页显示的同步状态：成功/失败/上次同步时间，避免自动同步失败用户毫无感知。
  String? _syncNote;
  bool _syncFailed = false;

  /// 上一次路由变化时是否停留在密码库模块内，用于识别「刚退出密码库」。
  bool _wasInVault = false;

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
    _loadLoanLedger();
    _loadHarmonyLedger();
    _loadCast();
    _orderStore.ensureLoaded().then((_) {
      if (mounted) setState(() {});
    });
    // 自动锁定（切后台超时）会在任意页面触发，这里同步清掉首页的会话状态。
    Session.lockTick.addListener(_onLocked);
    // 从密码库列表回到首页（含解锁后直接进入列表再返回）时刷新记录数。
    appRouteObserver.routeTick.addListener(_onRouteChanged);
  }

  /// 导航栈变化：退出密码库模块立即锁定；其余情况按需刷新记录数。
  void _onRouteChanged() {
    if (!mounted) return;
    final inVault = appRouteObserver.isInVault;
    final leftVault = _wasInVault && !inVault;
    _wasInVault = inVault;
    if (leftVault) {
      // 退出即清掉首页的明文条目数，再补一次自动同步并锁定会话。
      setState(() {
        _repo = null;
        _count = null;
      });
      _lockAfterLeavingVault();
      return;
    }
    if (vaultDatabase.isOpen && Session.dbKey != null) {
      if (!inVault) _loadCount();
    } else if (_count != null) {
      setState(() {
        _repo = null;
        _count = null;
      });
    }
  }

  /// 离开密码库后：先把本次改动同步一次，再锁库清空内存密钥。
  /// 同步期间用户若已重新解锁（epoch 变化）或已再次进入密码库，则不打断新会话。
  Future<void> _lockAfterLeavingVault() async {
    final epochAtExit = Session.epoch;
    if (Session.dbKey == null || !vaultDatabase.isOpen) return;
    await AutoSync.runIfEnabled();
    if (appRouteObserver.isInVault) return;
    await Session.lockIfSameEpoch(epochAtExit);
    if (!mounted) return;
    setState(() {
      _repo = null;
      _count = null;
    });
  }

  @override
  void dispose() {
    Session.lockTick.removeListener(_onLocked);
    appRouteObserver.routeTick.removeListener(_onRouteChanged);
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
    // 解锁后 vaultDatabase 才会打开，_repo 也要跟着重新取，不能只依赖 initState 的结果。
    final repo =
        _repo ?? (vaultDatabase.isOpen ? VaultRepository(vaultDatabase) : null);
    if (repo == null) {
      if (mounted && _count != null) setState(() => _count = null);
      return;
    }
    _repo = repo;
    try {
      final c = await repo.count();
      if (!mounted) return;
      if (c != _count) {
        setState(() => _count = c);
      }
    } catch (_) {
      // 数据库未打开或已被锁定，忽略即可。
    }
  }

  /// 点密码库卡片：每次进入都需要解锁（退出模块时已锁定并清空内存密钥），
  /// 首次=设置主密码，之后=主密码/指纹解锁。
  Future<void> _openVault() async {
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
    // 解锁成功会 pushReplacement 到列表页；退出模块时自动锁定，这里只兜底刷新卡片。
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

  Future<void> _loadLoanLedger() async {
    try {
      await LoanStore.ensureInitialized();
      if (mounted) setState(() {});
    } catch (_) {
      // 借还账本数据加载失败不影响首页其他模块。
    }
  }

  Future<void> _loadHarmonyLedger() async {
    try {
      await HarmonyStore.instance.load(refreshRemote: false);
      if (mounted) setState(() {});
    } catch (_) {
      // 礼尚账本会话读取失败不影响首页其他模块。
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

  Future<void> _openFileShare() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const FileShareHomePage()),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openPhotoCollage() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const PhotoCollageHomePage()),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openScoreBoard() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ScoreHomePage()),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openMomentsCloud() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const MomentsCloudHomePage()),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openDidaDiary() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const DidaDiaryHomePage()),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openLoanLedger() async {
    // 首次进入时解析账本目录并加载本地数据，保证页面打开即有内容。
    await LoanStore.ensureInitialized();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const LoanLedgerHomePage()),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openHarmonyLedger() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const HarmonyHomePage()),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    return RzScaffold(
      header: false,
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, topInset + 6, 16, 108),
        children: [
          RzReveal(delayMs: 0, child: _buildMasthead()),
          const SizedBox(height: 16),
          RzReveal(delayMs: 80, child: _buildSectionHeader()),
          const SizedBox(height: 10),
          _buildModuleGrid(),
        ],
      ),
    );
  }

  // ── 顶部品牌封面 ──────────────────────────────────────────────────────

  Widget _buildMasthead() {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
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
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.18),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.18),
                        ),
                      ),
                      child: const Text(
                        '然',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          height: 1.1,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '私人工具箱',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withOpacity(0.94),
                              letterSpacing: 0.4,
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
                              fontSize: 6,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withOpacity(0.62),
                              letterSpacing: 0.9,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 4,
                            height: 4,
                            decoration: BoxDecoration(
                              color: AppTheme.onDarkAccent,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '本机存储',
                            style: TextStyle(
                              fontSize: 7.5,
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
                const SizedBox(height: 16),
                const Text(
                  '然之',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: 1.6,
                    height: 1.05,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '把常用工具，收进一个地方。',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withOpacity(0.95),
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '数据只存在本机，安全由你掌控',
                  style: TextStyle(
                    fontSize: 8,
                    color: Colors.white.withOpacity(0.7),
                    height: 1.4,
                  ),
                ),
                if (_syncNote != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    height: 1,
                    color: Colors.white.withOpacity(0.12),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(
                        _syncFailed
                            ? Icons.cloud_off_rounded
                            : Icons.cloud_done_rounded,
                        size: 12,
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
                            fontSize: 8,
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
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: AppTheme.ink,
                letterSpacing: 0.2,
                height: 1.25,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: AppTheme.primaryWash,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                _orderStore.order.length.toString().padLeft(2, '0'),
                style: TextStyle(
                  fontFamily: AppTheme.mono,
                  fontSize: 7,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.primary,
                  height: 1.2,
                  letterSpacing: 0.4,
                ),
              ),
            ),
            const Spacer(),
            InkWell(
              onTap: _openOrderSheet,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.reorder_rounded,
                        size: 14, color: AppTheme.muted),
                    const SizedBox(width: 4),
                    Text(
                      '排序',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(height: 1, color: AppTheme.hairline),
      ],
    );
  }

  /// 按保存的顺序两列排布模块；卡片右上角编号随展示位置重新编号，
  /// 让调整后的网格始终保持 01、02… 的整齐顺序。
  Widget _buildModuleGrid() {
    final ids = _orderStore.order;
    final rows = <Widget>[];
    for (int i = 0; i < ids.length; i += 2) {
      final left = ids[i];
      final right = i + 1 < ids.length ? ids[i + 1] : null;
      rows.add(
        Padding(
          padding: EdgeInsets.only(top: rows.isEmpty ? 0 : 10),
          child: RzReveal(
            delayMs: 130 + (i ~/ 2) * 45,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _tileFor(left, i + 1)),
                const SizedBox(width: 10),
                Expanded(
                  child: right != null
                      ? _tileFor(right, i + 2)
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }

  Widget _tileFor(String id, int position) {
    final index = position.toString().padLeft(2, '0');
    switch (id) {
      case 'moments':
        return AnimatedBuilder(
          animation: MomentsStore.instance,
          builder: (_, __) => _buildMomentsTile(index: index),
        );
      case 'guides':
        return AnimatedBuilder(
          animation: TravelGuideStore.instance,
          builder: (_, __) => _buildGuidesTile(index: index),
        );
      case 'cast':
        return AnimatedBuilder(
          animation: CastStore.instance,
          builder: (_, __) => _buildCastTile(index: index),
        );
      case 'vault':
        return _buildVaultTile(index: index);
      case 'file_share':
        return _buildFileShareTile(index: index);
      case 'photo_collage':
        return _buildPhotoCollageTile(index: index);
      case 'score':
        return _buildScoreTile(index: index);
      case 'moments_cloud':
        return _buildMomentsCloudTile(index: index);
      case 'dida_diary':
        return _buildDidaDiaryTile(index: index);
      case 'loan_ledger':
        return _buildLoanLedgerTile(index: index);
      case 'harmony_ledger':
        return _buildHarmonyLedgerTile(index: index);
      default:
        return const SizedBox.shrink();
    }
  }

  Future<void> _openOrderSheet() async {
    await _orderStore.ensureLoaded();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => _HomeOrderSheet(
        initialOrder: _orderStore.order,
        onOrderChanged: (next) async {
          await _orderStore.saveOrder(next);
          if (mounted) setState(() {});
        },
      ),
    );
  }

  // ── 模块卡片 ──────────────────────────────────────────────────────────

  /// 时光记：2×2 网格卡。
  Widget _buildMomentsTile({required String index}) {
    final store = MomentsStore.instance;
    final themeCount = store.loaded ? store.themes.length : 0;
    return _buildTile(
      accent: AppTheme.primary,
      icon: Icons.photo_camera_back_outlined,
      index: index,
      title: '时光记',
      subtitle: '拍下变化，照片留本机',
      statValue: '$themeCount',
      statUnit: '个主题',
      onTap: _openMoments,
    );
  }

  /// 行迹攻略：2×2 网格卡。
  Widget _buildGuidesTile({required String index}) {
    final store = TravelGuideStore.instance;
    final count = store.loaded ? store.guides.length : 0;
    return _buildTile(
      accent: AppTheme.chartPalette[2],
      icon: Icons.map_outlined,
      index: index,
      title: '行迹攻略',
      subtitle: '粘贴攻略，点选景点',
      statValue: '$count',
      statUnit: '份攻略',
      onTap: _openGuides,
    );
  }

  /// 投屏排播：2×2 网格卡。
  Widget _buildCastTile({required String index}) {
    final store = CastStore.instance;
    final videoCount = store.loaded ? store.videos.length : 0;
    final adCount = store.loaded ? store.ads.length : 0;
    return _buildTile(
      accent: AppTheme.chartPalette[1],
      icon: Icons.cast_connected_rounded,
      index: index,
      title: '投屏排播',
      subtitle:
          videoCount > 0 ? '$videoCount 个视频 · $adCount 条广告' : '多视频连播，自动插广告',
      statValue: '$videoCount',
      statUnit: '个视频',
      onTap: _openCast,
    );
  }

  /// 密码库：2×2 网格卡，与其他模块一致的样式，不展示任何未解锁状态。
  Widget _buildVaultTile({required String index}) {
    final count = _count;
    return _buildTile(
      accent: AppTheme.chartPalette[3],
      icon: Icons.key_rounded,
      index: index,
      title: '密码库',
      subtitle: '本地加密，点开查看',
      statValue: count != null ? '$count' : '—',
      statUnit: '条记录',
      onTap: _openVault,
    );
  }

  /// 文件快传：2×2 网格卡（第 5 个模块，与前面卡片同宽）。
  Widget _buildFileShareTile({required String index}) {
    return _buildTile(
      accent: AppTheme.chartPalette[4],
      icon: Icons.swap_horiz_rounded,
      index: index,
      title: '文件快传',
      subtitle: '选文件开服务，局域网下载',
      statValue: 'Wi-Fi',
      statUnit: '直传',
      onTap: _openFileShare,
    );
  }

  /// 拼图工坊：第 6 个模块，补到第三行右格，凑满 2×3 网格。
  Widget _buildPhotoCollageTile({required String index}) {
    return _buildTile(
      accent: AppTheme.chartPalette[5],
      icon: Icons.auto_awesome_rounded,
      index: index,
      title: '拼图工坊',
      subtitle: '多图拼接，九宫格长图',
      statValue: '8',
      statUnit: '种版式',
      onTap: _openPhotoCollage,
    );
  }

  /// 娱乐计分：第 7 个模块，与其它模块同款的半宽标准卡。
  Widget _buildScoreTile({required String index}) {
    return _buildTile(
      accent: AppTheme.chartPalette[3],
      icon: Icons.scoreboard_rounded,
      index: index,
      title: '娱乐计分',
      subtitle: '同一 Wi-Fi 扫码实时计分',
      statValue: 'LAN',
      statUnit: '实时同步',
      onTap: _openScoreBoard,
    );
  }

  /// 云端瞬间：第 8 个模块，moments-workers 开源项目的手机客户端。
  Widget _buildMomentsCloudTile({required String index}) {
    return _buildTile(
      accent: AppTheme.chartPalette[1],
      icon: Icons.cloud_queue_rounded,
      index: index,
      title: '云端瞬间',
      subtitle: '连上自建服务，记录分享瞬间',
      statValue: 'WEB',
      statUnit: '自建服务',
      onTap: _openMomentsCloud,
    );
  }

  /// 滴答日记：第 9 个模块，dida-diary 开源项目的手机客户端。
  Widget _buildDidaDiaryTile({required String index}) {
    return _buildTile(
      accent: AppTheme.chartPalette[0],
      icon: Icons.menu_book_rounded,
      index: index,
      title: '滴答日记',
      subtitle: '双重密码，记下每一天',
      statValue: 'D1',
      statUnit: '私人日记',
      onTap: _openDidaDiary,
    );
  }

  /// 借还账本：第 10 个模块，按人记录借出/借入与凭证，支持 WebDAV 同步。
  Widget _buildLoanLedgerTile({required String index}) {
    final store = LoanStore.instanceOrNull;
    final unpaid =
        store != null && store.loaded ? formatLoanAmount(store.summary.unpaidNet) : '¥0';
    return _buildTile(
      accent: AppTheme.chartPalette[1],
      icon: Icons.account_balance_wallet_outlined,
      index: index,
      title: '借还账本',
      subtitle: '谁欠我多少，一清二楚',
      statValue: unpaid,
      statUnit: '未结清净额',
      onTap: _openLoanLedger,
    );
  }

  /// 礼尚账本：第 11 个模块，harmony-ledger-workers 开源项目的手机客户端。
  Widget _buildHarmonyLedgerTile({required String index}) {
    final store = HarmonyStore.instance;
    final hasBalance = store.loggedIn && store.lastSyncedAt != null;
    return _buildTile(
      accent: AppTheme.chartPalette[4],
      icon: Icons.card_giftcard_rounded,
      index: index,
      title: '礼尚账本',
      subtitle: '人情礼金，收送结余一目了然',
      statValue: hasBalance
          ? formatHarmonySigned(store.summary.netBalance)
          : 'WEB',
      statUnit: hasBalance ? '当前结余' : '自建服务',
      onTap: _openHarmonyLedger,
    );
  }

  Widget _buildTile({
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
      height: 132,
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
              size: 76,
              color: accent.withOpacity(0.05),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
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
                      child: Icon(icon, size: 18, color: accent),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withOpacity(0.13),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        index,
                        style: TextStyle(
                          fontFamily: AppTheme.mono,
                          fontSize: 7,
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
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.ink,
                    letterSpacing: 0.1,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 8.5,
                    color: AppTheme.muted,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      statValue,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: accent,
                        height: 1.0,
                        letterSpacing: -0.4,
                        fontFeatures: AppTheme.tabular,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        statUnit,
                        style: TextStyle(
                          fontSize: 7.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.muted,
                          height: 1.2,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: accent.withOpacity(0.13),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.arrow_forward_rounded,
                        size: 12,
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

class _OrderItem {
  final String id;
  final String label;
  final IconData icon;
  const _OrderItem(this.id, this.label, this.icon);
}

const _kOrderItems = <_OrderItem>[
  _OrderItem('moments', '时光记', Icons.photo_camera_back_outlined),
  _OrderItem('guides', '行迹攻略', Icons.map_outlined),
  _OrderItem('cast', '投屏排播', Icons.cast_connected_rounded),
  _OrderItem('vault', '密码库', Icons.key_rounded),
  _OrderItem('file_share', '文件快传', Icons.swap_horiz_rounded),
  _OrderItem('photo_collage', '拼图工坊', Icons.auto_awesome_rounded),
  _OrderItem('score', '娱乐计分', Icons.scoreboard_rounded),
  _OrderItem('moments_cloud', '云端瞬间', Icons.cloud_queue_rounded),
  _OrderItem('dida_diary', '滴答日记', Icons.menu_book_rounded),
  _OrderItem('loan_ledger', '借还账本', Icons.account_balance_wallet_outlined),
  _OrderItem('harmony_ledger', '礼尚账本', Icons.card_giftcard_rounded),
];

/// 首页模块排序抽屉：拖动排序，或用右侧上下箭头微调；改动即时保存并生效。
class _HomeOrderSheet extends StatefulWidget {
  final List<String> initialOrder;
  final ValueChanged<List<String>> onOrderChanged;

  const _HomeOrderSheet({
    Key? key,
    required this.initialOrder,
    required this.onOrderChanged,
  }) : super(key: key);

  @override
  State<_HomeOrderSheet> createState() => _HomeOrderSheetState();
}

class _HomeOrderSheetState extends State<_HomeOrderSheet> {
  late List<String> _order;

  @override
  void initState() {
    super.initState();
    _order = List<String>.from(widget.initialOrder);
  }

  void _apply(List<String> next) {
    setState(() => _order = next);
    widget.onOrderChanged(_order);
  }

  void _move(int from, int to) {
    if (to < 0 || to >= _order.length) return;
    final next = List<String>.from(_order);
    final item = next.removeAt(from);
    next.insert(to, item);
    _apply(next);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.75,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: AppTheme.hairlineStrong,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '调整模块顺序',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '长按整行拖动排序，或点右侧箭头上下移动',
                  style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                ),
              ],
            ),
          ),
          Expanded(
            child: ReorderableListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              itemCount: _order.length,
              buildDefaultDragHandles: false,
              onReorder: (oldIndex, newIndex) {
                if (newIndex > oldIndex) newIndex -= 1;
                final next = List<String>.from(_order);
                final item = next.removeAt(oldIndex);
                next.insert(newIndex, item);
                _apply(next);
              },
              itemBuilder: (_, index) => _buildOrderRow(_order[index], index),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, bottom + 14),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      primary: AppTheme.inkSoft,
                      side: BorderSide(color: AppTheme.hairlineStrong),
                    ),
                    onPressed: () => _apply(HomeOrderStore.defaultOrder),
                    child: const Text('恢复默认'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('完成'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderRow(String id, int index) {
    final meta = _kOrderItems.firstWhere((e) => e.id == id);
    // 整行用长按识别器：长按后优先于列表纵向滚动手势，按住即可上下拖动；
    // 若只在小手柄上用 Immediate 识别器，纵向拖动会被滚动手势抢走，
    // 必须横滑才能触发（用户遇到的「长按右滑才能拖」）。
    return ReorderableDelayedDragStartListener(
      key: ValueKey<String>(id),
      index: index,
      child: Container(
        height: 54,
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.hairline),
        ),
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Icon(
                Icons.drag_indicator_rounded,
                size: 18,
                color: AppTheme.faint,
              ),
            ),
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppTheme.primaryWash,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(meta.icon, size: 16, color: AppTheme.primary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                meta.label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.ink,
                ),
              ),
            ),
            IconButton(
              tooltip: '上移${meta.label}',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.keyboard_arrow_up_rounded,
                size: 20,
                color: index == 0 ? AppTheme.faint : AppTheme.muted,
              ),
              onPressed: index == 0 ? null : () => _move(index, index - 1),
            ),
            IconButton(
              tooltip: '下移${meta.label}',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 20,
                color: index == _order.length - 1
                    ? AppTheme.faint
                    : AppTheme.muted,
              ),
              onPressed: index == _order.length - 1
                  ? null
                  : () => _move(index, index + 1),
            ),
          ],
        ),
      ),
    );
  }
}
