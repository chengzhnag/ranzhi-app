import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../shared/theme.dart';
import '../../sync/data/webdav_account.dart';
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
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final accounts = await SecureStore.readWebDavAccounts();
    final binding = await SecureStore.readVaultSyncBinding();
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _binding = binding;
      _loading = false;
    });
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
