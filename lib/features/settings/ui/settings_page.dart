import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../shared/theme.dart';
import '../../sync/data/webdav_account.dart';
import '../../sync/ui/webdav_edit_page.dart';

/// 外层「设置」Tab：只放全局配置（WebDAV 服务器账号）。
/// 各模块自己的设置（密码库的自动锁定、主密码、备份、同步目录等）
/// 放在模块内部的设置页里，入口在模块页面右上角。
class SettingsPage extends StatefulWidget {
  const SettingsPage({Key? key}) : super(key: key);

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  List<WebDavAccount> _accounts = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final accounts = await SecureStore.readWebDavAccounts();
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _loading = false;
    });
  }

  Future<void> _editAccount([WebDavAccount? account]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => WebDavEditPage(account: account)),
    );
    _load();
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
                  '全局配置，可添加多个；各模块在模块内设置里自行选用并指定目录',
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
                const SizedBox(height: 24),
                Text(
                  '模块自己的配置（同步目录、自动锁定、主密码、备份等）请进入对应模块，点右上角设置图标。',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey.shade600,
                    height: 1.5,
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

  Widget _emptyCard(String text) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
      ),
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
