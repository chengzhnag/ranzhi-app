import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../core/storage/vault_database.dart';
import '../../../shared/theme.dart';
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
        title: const Text('切到后台后自动锁定'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              '离开 App 超过所选时间后，密码库会自动上锁并清空内存里的密钥，回来需重新解锁。',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey.shade600,
                height: 1.5,
              ),
            ),
          ),
          ...options.entries.map(
            (e) => RadioListTile<int>(
              value: e.key,
              groupValue: _autoLockSec,
              dense: true,
              title: Text(e.value),
              onChanged: (v) => Navigator.of(ctx).pop(v),
            ),
          ),
        ],
      ),
    );
    if (picked == null) return;
    await SecureStore.saveAutoLockSeconds(picked);
    if (mounted) setState(() => _autoLockSec = picked);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('密码库设置')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                _sectionTitle('安全', '只对密码库模块生效'),
                Card(
                  elevation: 1,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.timer_outlined,
                            color: AppTheme.primary),
                        title: const Text('后台自动锁定'),
                        subtitle: Text(_autoLockLabel(_autoLockSec)),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _pickAutoLock,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.lock_reset,
                            color: AppTheme.primary),
                        title: const Text('修改主密码'),
                        subtitle: const Text('用新密码重新加密全部数据'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _openChangeMaster,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.backup_outlined,
                            color: AppTheme.primary),
                        title: const Text('加密备份与恢复'),
                        subtitle: const Text('导出 .rzbak 文件，换机或误删时还原'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _openBackup,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                _sectionTitle('同步', '为密码库选择全局 WebDAV 服务器和独立目录'),
                Card(
                  elevation: 1,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: ListTile(
                    leading: const Icon(Icons.cloud_sync_outlined,
                        color: AppTheme.accent),
                    title: const Text('密码库同步'),
                    subtitle: Text(_syncSubtitle()),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _openSync,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'WebDAV 服务器账号是全局配置，在底部「设置」里添加或修改；'
                  '这里只决定密码库用哪个服务器、同步到哪个目录。',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey.shade600,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 28),
                _sectionTitle('工具', '密码库模块常用工具'),
                Card(
                  elevation: 1,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.casino_outlined,
                            color: AppTheme.primary),
                        title: const Text('强密码生成器'),
                        subtitle: const Text('生成随机强密码，可复制使用'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _openGenerator,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.bar_chart_outlined,
                            color: AppTheme.primary),
                        title: const Text('统计'),
                        subtitle: const Text('按分类查看密码数量与强度分布'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _openStats,
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _sectionTitle(String title, String subtitle) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppTheme.primaryDark,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }
}
