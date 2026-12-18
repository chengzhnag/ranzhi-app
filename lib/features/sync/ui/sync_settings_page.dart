import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../core/storage/session.dart';
import '../../../core/storage/vault_database.dart';
import '../../../shared/theme.dart';
import '../data/sync_config.dart';
import '../data/sync_repository.dart';
import '../data/webdav_account.dart';
import '../data/webdav_client.dart';
import 'webdav_edit_page.dart';

/// 密码库模块的同步设置：选用哪个全局 WebDAV 配置 + 额外同步目录。
class VaultSyncSettingsPage extends StatefulWidget {
  const VaultSyncSettingsPage({Key? key}) : super(key: key);

  @override
  State<VaultSyncSettingsPage> createState() => _VaultSyncSettingsPageState();
}

class _VaultSyncSettingsPageState extends State<VaultSyncSettingsPage> {
  final _dirCtrl = TextEditingController(text: 'ranzhi');

  List<WebDavAccount> _accounts = [];
  String? _accountId;
  bool _autoSync = false;
  bool _loading = true;
  bool _busy = false;
  String? _status;
  DateTime? _lastSync;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _dirCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final accounts = await SecureStore.readWebDavAccounts();
    final binding = await SecureStore.readVaultSyncBinding();
    String? selected;
    if (binding != null &&
        accounts.any((a) => a.id == binding.accountId)) {
      selected = binding.accountId;
    } else if (accounts.isNotEmpty) {
      selected = accounts.first.id;
    }
    if (binding != null) {
      _dirCtrl.text = binding.directory;
      _autoSync = binding.autoSync;
    }
    final path = _resolvedPath(accounts, selected, _dirCtrl.text);
    final last = path == null ? null : await SecureStore.readSyncTime(path);
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _accountId = selected;
      _lastSync = last;
      _loading = false;
    });
  }

  WebDavAccount? _selectedAccount() {
    for (final a in _accounts) {
      if (a.id == _accountId) return a;
    }
    return null;
  }

  String? _resolvedPath(
    List<WebDavAccount> accounts,
    String? accountId,
    String dir,
  ) {
    WebDavAccount? acc;
    for (final a in accounts) {
      if (a.id == accountId) {
        acc = a;
        break;
      }
    }
    if (acc == null) return null;
    return joinRemotePath([acc.basePath, dir, 'vault.db']);
  }

  Future<void> _addAccount() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const WebDavEditPage()),
    );
    _load();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _save() async {
    final acc = _selectedAccount();
    if (acc == null) {
      _toast('请先选择或添加一个 WebDAV 服务器');
      return;
    }
    final dir = _dirCtrl.text.trim().isEmpty ? 'ranzhi' : _dirCtrl.text.trim();
    await SecureStore.saveVaultSyncBinding(
      VaultSyncBinding(
        accountId: acc.id,
        directory: dir,
        autoSync: _autoSync,
      ),
    );
    final path = joinRemotePath([acc.basePath, dir, 'vault.db']);
    final last = await SecureStore.readSyncTime(path);
    if (!mounted) return;
    setState(() {
      _dirCtrl.text = dir;
      _lastSync = last;
      _status = '配置已保存';
    });
    _toast('配置已保存');
  }

  Future<void> _unbind() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('解除密码库同步？'),
        content: const Text('只解除本机的同步绑定，不会删除云端文件，也不会影响全局 WebDAV 配置和本地密码库数据。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('解除'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await SecureStore.clearVaultSyncState();
    if (!mounted) return;
    _toast('已解除密码库同步');
    Navigator.of(context).pop();
  }

  Future<void> _test() async {
    final acc = _selectedAccount();
    if (acc == null) {
      _toast('请先选择或添加一个 WebDAV 服务器');
      return;
    }
    setState(() {
      _busy = true;
      _status = '正在测试连接…';
    });
    final client = WebDavClient(
      baseUrl: acc.serverUrl,
      username: acc.username,
      password: acc.password,
    );
    String message;
    try {
      await client.testConnection();
      message = '连接成功';
    } on WebDavException catch (e) {
      message = e.message;
    } catch (e) {
      message = '连接失败：$e';
    } finally {
      client.close();
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = message;
    });
    _toast(message);
  }

  Future<void> _syncNow() async {
    final dbKey = Session.dbKey;
    if (dbKey == null || !vaultDatabase.isOpen) {
      _toast('请先进入密码库并解锁，再回来同步');
      return;
    }
    final acc = _selectedAccount();
    if (acc == null) {
      _toast('请先选择或添加一个 WebDAV 服务器');
      return;
    }
    final dir = _dirCtrl.text.trim().isEmpty ? 'ranzhi' : _dirCtrl.text.trim();
    final remotePath = joinRemotePath([acc.basePath, dir, 'vault.db']);
    await SecureStore.saveVaultSyncBinding(
      VaultSyncBinding(accountId: acc.id, directory: dir, autoSync: _autoSync),
    );

    setState(() {
      _busy = true;
      _status = '正在同步…';
    });
    final cfg = SyncConfig(
      serverUrl: acc.serverUrl,
      username: acc.username,
      password: acc.password,
      remotePath: remotePath,
      autoSync: _autoSync,
    );
    final repo = SyncRepository(config: cfg, database: vaultDatabase);
    try {
      final result = await repo.sync(
        dbKey: dbKey,
        resolveConflict: _askConflict,
      );
      if (result.success) {
        final last = await SecureStore.readSyncTime(remotePath);
        if (mounted) setState(() => _lastSync = last);
      }
      if (mounted) setState(() => _status = result.message);
      _toast(result.message);
    } finally {
      repo.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 冲突弹窗：把选择交给用户，绝不自动合并密码条目。
  Future<ConflictChoice> _askConflict() async {
    if (!mounted) return ConflictChoice.cancel;
    final choice = await showDialog<ConflictChoice>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('检测到同步冲突'),
        content: const Text(
          '本机和其他设备都修改过密码库。请选择如何处理（不会自动合并，以免出错）：',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(ConflictChoice.cancel),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(ConflictChoice.remote),
            child: const Text('用云端覆盖'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(ConflictChoice.local),
            child: const Text('用本机覆盖'),
          ),
        ],
      ),
    );
    return choice ?? ConflictChoice.cancel;
  }

  @override
  Widget build(BuildContext context) {
    final acc = _selectedAccount();
    final dir = _dirCtrl.text.trim().isEmpty ? 'ranzhi' : _dirCtrl.text.trim();
    final remotePath = acc == null
        ? null
        : joinRemotePath([acc.basePath, dir, 'vault.db']);

    return Scaffold(
      appBar: AppBar(
        title: const Text('密码库同步'),
        actions: [
          IconButton(
            tooltip: '解除密码库同步',
            icon: const Icon(Icons.link_off),
            onPressed: _busy ? null : _unbind,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withOpacity(0.06),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      '同步的是密码库“已加密”的文件：密钥永远留在手机上，云端只看到密文。'
                      '密码库使用全局 WebDAV 配置，并追加自己的目录（默认 ranzhi），'
                      '远程文件为 <全局根目录>/<模块目录>/vault.db。',
                      style: TextStyle(fontSize: 13, height: 1.5),
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (_accounts.isEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        '还没有 WebDAV 服务器配置。请先在「设置 → WebDAV 服务器」添加，或点下面按钮直接添加。',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('添加 WebDAV 服务器'),
                      onPressed: _addAccount,
                    ),
                  ] else ...[
                    DropdownButtonFormField<String>(
                      value: _accountId,
                      decoration: const InputDecoration(
                        labelText: '使用的 WebDAV 服务器',
                        prefixIcon: Icon(Icons.cloud_outlined),
                      ),
                      items: _accounts
                          .map(
                            (a) => DropdownMenuItem<String>(
                              value: a.id,
                              child: Text(
                                a.displayName,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: _busy
                          ? null
                          : (v) async {
                              setState(() => _accountId = v);
                              final p = _resolvedPath(_accounts, v, _dirCtrl.text);
                              final last =
                                  p == null ? null : await SecureStore.readSyncTime(p);
                              if (mounted) setState(() => _lastSync = last);
                            },
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _dirCtrl,
                      decoration: const InputDecoration(
                        labelText: '额外配置目录（模块专用）',
                        hintText: 'ranzhi',
                        prefixIcon: Icon(Icons.folder_outlined),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 14),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('解锁后自动同步'),
                      subtitle: const Text('开启后，每次解锁密码库会上传本地改动；冲突时不自动覆盖'),
                      value: _autoSync,
                      onChanged: _busy
                          ? null
                          : (v) => setState(() => _autoSync = v),
                    ),
                    if (remotePath != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        '远程文件路径：$remotePath',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                      ),
                    ],
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.wifi_find),
                            label: const Text('测试连接'),
                            onPressed: _busy ? null : _test,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.save_outlined),
                            label: const Text('保存配置'),
                            onPressed: _busy ? null : _save,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.sync),
                      label: const Text('立即同步'),
                      onPressed: _busy ? null : _syncNow,
                    ),
                    if (_busy) ...[
                      const SizedBox(height: 12),
                      const Center(child: CircularProgressIndicator()),
                    ],
                    if (_status != null) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.accent.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(_status!, style: const TextStyle(fontSize: 13)),
                      ),
                    ],
                    if (_lastSync != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        '上次同步：${_lastSync!.toLocal()}',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                      ),
                    ],
                  ],
                ],
              ),
            ),
    );
  }
}
