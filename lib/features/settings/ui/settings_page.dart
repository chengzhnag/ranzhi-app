import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../shared/theme.dart';
import '../../sync/data/webdav_account.dart';
import 'backup_page.dart';
import 'change_master_page.dart';
import '../../sync/ui/sync_settings_page.dart';
import '../../sync/ui/webdav_edit_page.dart';

/// 设置页：全局 WebDAV 服务器管理 + 各模块同步绑定。
class SettingsPage extends StatefulWidget {
  const SettingsPage({Key? key}) : super(key: key);

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  List<WebDavAccount> _accounts = [];
  VaultSyncBinding? _binding;
  int _autoLockSec = SecureStore.defaultAutoLockSeconds;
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
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600, height: 1.5),
            ),
          ),
          ...options.entries.map(
            (e) => RadioListTile<int>(
              value: e.key,
              groupValue: _autoLockSec,
              dense: true,
              title: Text(e.value),
              onChanged: (v) {
                Navigator.of(ctx).pop(v);
              },
            ),
          ),
        ],
      ),
    );
    if (picked == null) return;
    await SecureStore.saveAutoLockSeconds(picked);
    if (mounted) setState(() => _autoLockSec = picked);
  }

  Future<void> _editAccount([WebDavAccount? account]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => WebDavEditPage(account: account)),
    );
    _load();
  }

  Future<void> _openVaultSync() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const VaultSyncSettingsPage()),
    );
    _load();
  }

  String _vaultSubtitle() {
    final binding = _binding;
    if (binding == null) return '未配置，点击选择 WebDAV 和目录';
    WebDavAccount? acc;
    for (final a in _accounts) {
      if (a.id == binding.accountId) {
        acc = a;
        break;
      }
    }
    if (acc == null) return '绑定的 WebDAV 已被删除，点击重新配置';
    return '${acc.displayName} · 目录 ${binding.directory}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              // 底部留白，避免最后一项被悬浮 Tab 挡住。
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 110),
              children: [
                _sectionTitle(
                  '密码库安全',
                  '自动锁定、修改主密码、离线加密备份',
                ),
                Card(
                  elevation: 1,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.timer_outlined, color: AppTheme.primary),
                        title: const Text('后台自动锁定'),
                        subtitle: Text(_autoLockLabel(_autoLockSec)),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _pickAutoLock,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.lock_reset, color: AppTheme.primary),
                        title: const Text('修改主密码'),
                        subtitle: const Text('用新密码重新加密全部数据'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _openChangeMaster,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.backup_outlined, color: AppTheme.primary),
                        title: const Text('加密备份与恢复'),
                        subtitle: const Text('导出 .rzbak 文件，换机或误删时还原'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _openBackup,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                _sectionTitle(
                  'WebDAV 服务器',
                  '这里配置服务器和账号，可添加多个；各模块按需选用其中一个',
                ),
                if (_accounts.isEmpty)
                  _emptyCard('还没有 WebDAV 服务器，点击下方按钮添加')
                else
                  ..._accounts.map(_accountTile),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('添加 WebDAV 服务器'),
                  onPressed: () => _editAccount(),
                ),
                const SizedBox(height: 28),
                _sectionTitle(
                  '模块同步',
                  '模块选择全局 WebDAV 配置，并附加自己的同步目录',
                ),
                Card(
                  elevation: 1,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: ListTile(
                    leading: const Icon(Icons.lock_outline, color: AppTheme.primary),
                    title: const Text('密码库'),
                    subtitle: Text(_vaultSubtitle()),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _openVaultSync,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '当前只有密码库支持同步；以后新增的模块也会出现在这里，各自选择全局配置和独立目录。',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600, height: 1.5),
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

  Widget _emptyCard(String text) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(text, style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
    );
  }

  Widget _accountTile(WebDavAccount account) {
    final base = account.basePath.trim();
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ListTile(
        leading: const Icon(Icons.cloud_outlined, color: AppTheme.accent),
        title: Text(account.displayName),
        subtitle: Text(
          base.isEmpty ? account.serverUrl : '${account.serverUrl} · 根目录 $base',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _editAccount(account),
      ),
    );
  }
}
