import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../core/storage/vault_database.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../../sync/data/webdav_account.dart';
import '../../sync/ui/sync_settings_page.dart';
import '../data/vault_repository.dart';
import 'backup_page.dart';
import 'change_master_page.dart';
import 'generator_page.dart';
import 'stats_page.dart';

/// 密码库模块自己的设置页（从密码列表右上角进入）。
/// 这里只放「只属于密码库」的配置：后台自动锁、主密码、备份、同步绑定；
/// 全局的 WebDAV 服务器账号统一放在外层「设置」Tab。
class VaultSettingsPage extends StatefulWidget {
  const VaultSettingsPage({Key? key}) : super(key: key);

  @override
  State<VaultSettingsPage> createState() => _VaultSettingsPageState();
}

class _VaultSettingsPageState extends State<VaultSettingsPage> {
  int _autoLockSec = SecureStore.defaultAutoLockSeconds;
  List<WebDavAccount> _accounts = [];
  VaultSyncBinding? _binding;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final accounts = await SecureStore.readWebDavAccounts();
    final binding = await SecureStore.readVaultSyncBinding();
    final autoLock = await SecureStore.readAutoLockSeconds();
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _binding = binding;
      _autoLockSec = autoLock;
      _loading = false;
    });
  }

  Future<void> _openChangeMaster() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ChangeMasterPage()),
    );
  }

  Future<void> _openBackup() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const BackupPage()),
    );
  }

  Future<void> _openGenerator() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const GeneratorPage(canReturn: false)),
    );
  }

  Future<void> _openStats() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StatsPage(repository: VaultRepository(vaultDatabase)),
      ),
    );
  }

  Future<void> _openSync() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const VaultSyncSettingsPage()),
    );
    _load();
  }

  String _syncSubtitle() {
    final binding = _binding;
    if (binding == null) return '未配置，点击选择 WebDAV 服务器和目录';
    WebDavAccount? acc;
    for (final a in _accounts) {
      if (a.id == binding.accountId) {
        acc = a;
        break;
      }
    }
    if (acc == null) return '绑定的 WebDAV 服务器已被删除，点击重新配置';
    return '${acc.displayName} · 目录 ${binding.directory}';
  }

  String _autoLockLabel(int sec) {
    if (sec < 0) return '从不自动锁定';
    if (sec == 0) return '切到后台立即锁定';
    if (sec < 60) return '切到后台 $sec 秒后锁定';
    return '切到后台 ${sec ~/ 60} 分钟后锁定';
  }

  /// 选择切到后台多久后自动锁定密码库。
  Future<void> _pickAutoLock() async {
    const options = <int, String>{
      0: '立即（离开 App 即锁定）',
      30: '30 秒',
      60: '1 分钟（推荐）',
      180: '3 分钟',
      300: '5 分钟',
      -1: '从不（只手动锁定）',
    };
    final picked = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('切到后台后自动锁定', style: AppTheme.serifText(18)),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
            child: Text(
              '离开 App 超过所选时间后，密码库会自动上锁并清空内存里的密钥，回来需重新解锁。',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey.shade600,
                height: 1.6,
              ),
            ),
          ),
          ...options.entries.map(
            (e) => RadioListTile<int>(
              value: e.key,
              groupValue: _autoLockSec,
              dense: true,
              title: Text(
                e.value,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: e.key == _autoLockSec
                      ? FontWeight.w600
                      : FontWeight.w400,
                  color: AppTheme.ink,
                ),
              ),
              onChanged: (v) => Navigator.of(ctx).pop(v),
            ),
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
    if (picked == null) return;
    await SecureStore.saveAutoLockSeconds(picked);
    if (mounted) setState(() => _autoLockSec = picked);
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '模块 01 · 设置',
      title: '密码库设置',
      caption: '以下配置只属于密码库模块',
      body: _loading
          ? const Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 36),
              children: [
                const RzReveal(
                  delayMs: 0,
                  child: RzSectionTitle(
                    index: '01',
                    title: '安全',
                    subtitle: '自动锁定、主密码与离线备份',
                  ),
                ),
                RzReveal(
                  delayMs: 60,
                  child: RzSheet(
                    child: Column(
                      children: [
                        RzMenuRow(
                          icon: Icons.timer_outlined,
                          title: '后台自动锁定',
                          subtitle: _autoLockLabel(_autoLockSec),
                          onTap: _pickAutoLock,
                        ),
                        const Divider(height: 1, indent: 64),
                        RzMenuRow(
                          icon: Icons.lock_reset_rounded,
                          title: '修改主密码',
                          subtitle: '用新密码重新加密全部数据',
                          onTap: _openChangeMaster,
                        ),
                        const Divider(height: 1, indent: 64),
                        RzMenuRow(
                          icon: Icons.backup_outlined,
                          title: '加密备份与恢复',
                          subtitle: '导出 .rzbak 文件，换机或误删时还原',
                          onTap: _openBackup,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 26),
                const RzReveal(
                  delayMs: 120,
                  child: RzSectionTitle(
                    index: '02',
                    title: '同步',
                    subtitle: '为密码库选择全局 WebDAV 服务器和独立目录',
                  ),
                ),
                RzReveal(
                  delayMs: 170,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      RzSheet(
                        child: RzMenuRow(
                          icon: Icons.cloud_sync_outlined,
                          title: '密码库同步',
                          subtitle: _syncSubtitle(),
                          accent: true,
                          onTap: _openSync,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 3),
                            child: Icon(Icons.info_outline,
                                size: 13, color: AppTheme.muted),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'WebDAV 服务器账号是全局配置，在底部「设置」里添加或修改；这里只决定密码库用哪个服务器、同步到哪个目录。',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey.shade600,
                                height: 1.6,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 26),
                const RzReveal(
                  delayMs: 220,
                  child: RzSectionTitle(
                    index: '03',
                    title: '工具',
                    subtitle: '密码库模块常用工具',
                  ),
                ),
                RzReveal(
                  delayMs: 270,
                  child: RzSheet(
                    child: Column(
                      children: [
                        RzMenuRow(
                          icon: Icons.casino_outlined,
                          title: '强密码生成器',
                          subtitle: '生成随机强密码，可复制使用',
                          onTap: _openGenerator,
                        ),
                        const Divider(height: 1, indent: 64),
                        RzMenuRow(
                          icon: Icons.bar_chart_outlined,
                          title: '统计',
                          subtitle: '按分类查看密码数量与强度分布',
                          onTap: _openStats,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
