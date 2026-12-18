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
/// 视觉构成：宋体宣言式标题 + 破格的大字「然」水印 + 墨色密码库主卡 + 细线占位列表。
/// 架构上以后加模块只需在这里加一张卡片 + 一个 feature 文件夹。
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
      eyebrow: '私人工具箱 · PRIVATE TOOLBOX',
      actions: [
        IconButton(
          tooltip: '锁定密码库',
          icon: const Icon(Icons.lock_outline_rounded),
          color: AppTheme.ink,
          onPressed: _lock,
        ),
      ],
      body: Stack(
        children: [
          // 破格元素：巨大的「然」字水印从右侧冲出纸面，只在首页出现。
          Positioned(
            right: -36,
            top: -14,
            child: IgnorePointer(
              child: Text(
                '然',
                style: AppTheme.serifText(
                  236,
                  color: AppTheme.ink.withOpacity(0.045),
                  letterSpacing: 0,
                  height: 1.0,
                ),
              ),
            ),
          ),
          ListView(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 112),
            children: [
              RzReveal(
                delayMs: 0,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '把重要的事，\n收进一方私印。',
                      style: AppTheme.serifText(30, height: 1.4, letterSpacing: 1.8),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      '数据只存在本机，安全由你掌控',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.muted,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ],
                ),
              ),
              if (_syncNote != null) ...[
                const SizedBox(height: 16),
                RzReveal(delayMs: 70, child: _buildSyncStatus()),
              ],
              const SizedBox(height: 24),
              RzReveal(delayMs: 130, child: _buildVaultCard()),
              const SizedBox(height: 28),
              RzReveal(
                delayMs: 200,
                child: Row(
                  children: const [
                    SealDot(size: 5),
                    SizedBox(width: 6),
                    Text(
                      '即将上线 / 更多模块',
                      style: TextStyle(
                        fontSize: 10.5,
                        letterSpacing: 1.6,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              RzReveal(
                delayMs: 260,
                child: _buildUpcoming('02', '备忘录', Icons.note_alt_outlined),
              ),
              RzReveal(
                delayMs: 320,
                child: _buildUpcoming('03', '记账', Icons.receipt_long_outlined),
              ),
              RzReveal(
                delayMs: 380,
                child: _buildUpcoming('04', '待办', Icons.checklist_rounded),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSyncStatus() {
    return Row(
      children: [
        Icon(
          _syncFailed ? Icons.cloud_off_outlined : Icons.cloud_done_outlined,
          size: 15,
          color: _syncFailed ? AppTheme.error : AppTheme.jade,
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            _syncNote!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              color: _syncFailed ? AppTheme.error : AppTheme.muted,
              letterSpacing: 0.2,
            ),
          ),
        ),
      ],
    );
  }

  /// 主页唯一的「墨色大卡」：与下方细线占位行形成强对比，突出唯一可用模块。
  Widget _buildVaultCard() {
    final hasCount = _count != null;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        boxShadow: const [
          BoxShadow(color: Color(0x2E1C1A17), offset: Offset(0, 4), blurRadius: 0),
        ],
      ),
      child: Material(
        color: AppTheme.ink,
        borderRadius: BorderRadius.circular(6),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _openVault,
          child: Container(
            height: 180,
            padding: const EdgeInsets.fromLTRB(20, 18, 18, 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF27231D), Color(0xFF161411)],
              ),
            ),
            child: Stack(
              children: [
                // 淡墨大字「密」压在右下角，像暗纹
                Positioned(
                  right: -8,
                  bottom: -26,
                  child: Text(
                    '密',
                    style: AppTheme.serifText(
                      126,
                      color: AppTheme.surface.withOpacity(0.05),
                      letterSpacing: 0,
                      height: 1.0,
                    ),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(width: 20, height: 2, color: AppTheme.cinnabar),
                        const SizedBox(width: 8),
                        Text(
                          '模块 01 · 已启用',
                          style: TextStyle(
                            fontSize: 10.5,
                            letterSpacing: 1.6,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.surface.withOpacity(0.72),
                          ),
                        ),
                        const Spacer(),
                        const SealMark(text: '密', size: 32),
                      ],
                    ),
                    const Spacer(),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          hasCount ? '$_count' : '密码库',
                          style: hasCount
                              ? AppTheme.serifText(
                                  54,
                                  color: AppTheme.surface,
                                  letterSpacing: 0,
                                  height: 0.95,
                                )
                              : AppTheme.serifText(
                                  30,
                                  color: AppTheme.surface,
                                  letterSpacing: 2,
                                  height: 1.0,
                                ),
                        ),
                        if (hasCount)
                          Padding(
                            padding: const EdgeInsets.only(left: 8, bottom: 8),
                            child: Text(
                              '条记录',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.surface.withOpacity(0.65),
                                letterSpacing: 0.6,
                              ),
                            ),
                          ),
                        const Spacer(),
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: Icon(
                            Icons.call_made_rounded,
                            color: AppTheme.cinnabar,
                            size: 26,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      hasCount ? '密码库 · 点击进入' : '点击解锁并进入',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.surface.withOpacity(0.84),
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUpcoming(String index, String title, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 15),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppTheme.hairline)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 32,
            child: Text(
              index,
              style: AppTheme.serifText(13, color: AppTheme.muted, letterSpacing: 1.0),
            ),
          ),
          Icon(icon, size: 19, color: AppTheme.inkSoft),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppTheme.inkSoft,
                letterSpacing: 0.8,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              border: Border.all(color: AppTheme.hairline),
              borderRadius: BorderRadius.circular(3),
            ),
            child: const Text(
              '筹备中',
              style: TextStyle(
                fontSize: 10.5,
                color: AppTheme.muted,
                letterSpacing: 0.6,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
