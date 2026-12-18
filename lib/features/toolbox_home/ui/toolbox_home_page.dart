import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../core/storage/session.dart';
import '../../../core/storage/vault_database.dart';
import '../../../core/utils/screen_guard.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../../password_vault/data/vault_repository.dart';
import '../../password_vault/ui/unlock_page.dart';
import '../../password_vault/ui/vault_list_page.dart';
import '../../sync/data/sync_config.dart';
import '../../sync/data/sync_repository.dart';

/// 工具箱首页：模块入口。V1 只有密码库可用，其余模块占位。
/// 视觉：紧凑页头 + 一张钴蓝渐变的密码库主卡 + 三列「即将上线」小卡。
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
    final sameDay = now.year == t.year && now.month == t.month && now.day == t.day;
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
        _syncNote = time == null
            ? '云同步已开启 · 尚未同步过'
            : '云同步 · 上次成功 ${_fmtTime(time)}';
      });
    } catch (_) {
      // 读取失败不影响首页展示
    }
  }

  /// 若已配置密码库同步且开启自动同步（本次会话已解锁、内存有密钥），
  /// 静默同步一次本地改动。冲突时不弹窗、直接取消，交给用户手动处理；
  /// 无论成功失败都在首页显示状态，避免失败无感知。
  Future<void> _maybeAutoSync() async {
    final resolved = await SecureStore.resolveVaultSync();
    if (resolved == null || !resolved.autoSync) return;
    final dbKey = Session.dbKey;
    if (dbKey == null || !vaultDatabase.isOpen) return;
    final cfg = SyncConfig(
      serverUrl: resolved.account.serverUrl,
      username: resolved.account.username,
      password: resolved.account.password,
      remotePath: resolved.remotePath,
      autoSync: true,
    );
    final repo = SyncRepository(config: cfg, database: vaultDatabase);
    try {
      final result = await repo.sync(
        dbKey: dbKey,
        resolveConflict: () async => ConflictChoice.cancel,
      );
      debugPrint('[自动同步] ${result.message}');
      if (!mounted) return;
      setState(() {
        if (result.success) {
          _syncFailed = false;
          _syncNote = result.decision == SyncDecision.upToDate
              ? '云同步 · ${_fmtTime(DateTime.now())} 已是最新'
              : '云同步 · 上次成功 ${_fmtTime(DateTime.now())}';
        } else {
          _syncFailed = true;
          _syncNote = '自动同步失败：${result.message}';
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _syncFailed = true;
          _syncNote = '自动同步失败：$e';
        });
      }
    } finally {
      repo.close();
    }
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
        MaterialPageRoute(builder: (_) => VaultListPage(repository: _repo!)),
      );
      // 从列表返回后刷新条目数（可能在列表里做了增删改），并尝试自动同步。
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
        builder: (_) => UnlockPage(firstSetup: !masterSet),
      ),
    );
    // 解锁成功会 pushReplacement 到列表页；若用户中途返回则刷新卡片。
    _loadCount();
    _maybeAutoSync();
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
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Material(
            color: AppTheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: AppTheme.hairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _lock,
              child: const SizedBox(
                width: 38,
                height: 38,
                child: Icon(Icons.lock_outline_rounded,
                    size: 19, color: AppTheme.ink),
              ),
            ),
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
              children: const [
                Text(
                  '把常用工具，收进一个地方。',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.inkSoft,
                    letterSpacing: 0.1,
                  ),
                ),
                SizedBox(height: 3),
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
            delayMs: 160,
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
                  child: _buildUpcoming(
                      '记账', Icons.receipt_long_outlined, const Color(0xFF12B5A5)),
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

  /// 首页唯一的「钴蓝主卡」：承载唯一可用的密码库模块。
  Widget _buildVaultCard() {
    final hasCount = _count != null;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF3D6BFF), Color(0xFF1E45DB)],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x402E5BFF),
            offset: Offset(0, 8),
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
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppTheme.ink,
            ),
          ),
          const SizedBox(height: 1),
          const Text(
            '筹备中',
            style: TextStyle(fontSize: 10, color: AppTheme.faint),
          ),
        ],
      ),
    );
  }
}
