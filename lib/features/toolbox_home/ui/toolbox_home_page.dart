import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../core/storage/session.dart';
import '../../../core/storage/vault_database.dart';
import '../../../core/utils/screen_guard.dart';
import '../../../shared/theme.dart';
import '../../password_vault/data/vault_repository.dart';
import '../../password_vault/ui/unlock_page.dart';
import '../../password_vault/ui/vault_list_page.dart';
import '../../sync/data/sync_config.dart';
import '../../sync/data/sync_repository.dart';
import '../../sync/ui/sync_settings_page.dart';

/// 工具箱首页：模块入口。V1 只有密码库可用，其余模块占位。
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
  bool _syncConfigured = false;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ??
        (vaultDatabase.isOpen ? VaultRepository(vaultDatabase) : null);
    _loadCount();
    _loadSyncState();
  }

  Future<void> _loadSyncState() async {
    final configured = await SecureStore.isSyncConfigured();
    if (mounted) setState(() => _syncConfigured = configured);

    // 若开启自动同步且本次是主密码解锁（内存有密钥），静默上传一次本地改动。
    final cfgMap = await SecureStore.readWebDavConfig();
    if (cfgMap['autoSync'] == '1' && configured) {
      final dbKey = Session.dbKey;
      if (dbKey != null && vaultDatabase.isOpen) {
        final cfg = SyncConfig(
          serverUrl: cfgMap['server'] ?? '',
          username: cfgMap['user'] ?? '',
          password: cfgMap['password'] ?? '',
          remotePath: cfgMap['remotePath'] ?? 'ranzhi/vault.db',
        );
        final repo = SyncRepository(config: cfg, database: vaultDatabase);
        try {
          final result = await repo.sync(
            dbKey: dbKey,
            // 自动同步遇冲突不弹窗：直接取消，交给用户手动处理，绝不擅自覆盖。
            resolveConflict: () async => ConflictChoice.cancel,
          );
          debugPrint('[自动同步] ${result.message}');
        } finally {
          repo.close();
        }
      }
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
      // 从列表返回后刷新条目数（可能在列表里做了增删改）。
      _loadCount();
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
  }

  /// 打开同步设置页（需要已解锁的内存密钥）。
  void _openSync() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const SyncSettingsPage()),
    );
  }

  /// 锁定：关闭数据库、清内存密钥，停留在工具箱首页（下次点密码库需重新解锁）。
  Future<void> _lock() async {
    await vaultDatabase.close();
    Session.clear();
    ScreenGuard.enable();
    if (!mounted) return;
    setState(() {
      _repo = null;
      _count = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已锁定，下次进入密码库需重新解锁')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('然之'),
        actions: [
          IconButton(
            tooltip: '锁定密码库',
            icon: const Icon(Icons.lock_outline),
            onPressed: _lock,
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '你的私人工具箱',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: AppTheme.primaryDark,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '数据只存在本机，安全由你掌控',
              style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 24),
            Expanded(
              child: GridView.count(
                crossAxisCount: 2,
                crossAxisSpacing: 16,
                mainAxisSpacing: 16,
                children: [
                  _ModuleCard(
                    icon: Icons.password,
                    title: '密码库',
                    subtitle: _count == null ? '点击查看' : '共 $_count 条记录',
                    enabled: true,
                    color: AppTheme.primary,
                    onTap: _openVault,
                  ),
                  const _ModuleCard(
                    icon: Icons.note_alt_outlined,
                    title: '备忘录',
                    subtitle: '即将上线',
                    enabled: false,
                    color: Colors.grey,
                  ),
                  const _ModuleCard(
                    icon: Icons.calculate_outlined,
                    title: '记账',
                    subtitle: '即将上线',
                    enabled: false,
                    color: Colors.grey,
                  ),
                  _ModuleCard(
                    icon: Icons.cloud_done_outlined,
                    title: '云同步',
                    subtitle: _syncConfigured ? '已配置 WebDAV' : '点击设置',
                    enabled: true,
                    color: AppTheme.accent,
                    onTap: _openSync,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 单个模块卡片。
class _ModuleCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool enabled;
  final Color color;
  final VoidCallback? onTap;

  const _ModuleCard({
    Key? key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.color,
    this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: enabled ? 3 : 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 40, color: enabled ? color : Colors.grey.shade400),
              const Spacer(),
              Text(
                title,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: enabled ? Colors.black87 : Colors.grey,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
