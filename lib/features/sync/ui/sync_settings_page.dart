import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../core/storage/session.dart';
import '../../../core/storage/vault_database.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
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
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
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

    return RzScaffold(
      eyebrow: '模块 01 · 同步',
      title: '密码库同步',
      actions: [
        IconButton(
          tooltip: '解除密码库同步',
          icon: const Icon(Icons.link_off_rounded, size: 21),
          color: AppTheme.muted,
          onPressed: _busy ? null : _unbind,
        ),
      ],
      body: _loading
          ? const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const RzReveal(
                    delayMs: 0,
                    child: RzInfoNote(
                      text: '同步的是密码库加密后的文件，密钥永远留在手机上，云端只看到密文。\n'
                          '远程文件路径为 <服务器根目录>/<模块目录>/vault.db。',
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_accounts.isEmpty) ...[
                    const RzInfoNote(
                      tone: RzNoteTone.accent,
                      text: '还没有 WebDAV 服务器配置。请先在「设置 → WebDAV 服务器」添加，或点下面按钮直接添加。',
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('添加 WebDAV 服务器'),
                      onPressed: _addAccount,
                    ),
                  ] else ...[
                    RzReveal(
                      delayMs: 40,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          DropdownButtonFormField<String>(
                            value: _accountId,
                            dropdownColor: AppTheme.surface,
                            icon: const Icon(Icons.expand_more_rounded),
                            decoration: const InputDecoration(
                              labelText: '使用的 WebDAV 服务器',
                              prefixIcon: Icon(Icons.cloud_outlined, size: 18),
                            ),
                            items: _accounts
                                .map(
                                  (a) => DropdownMenuItem<String>(
                                    value: a.id,
                                    child: Text(
                                      a.displayName,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        color: AppTheme.ink,
                                      ),
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: _busy
                                ? null
                                : (v) async {
                                    setState(() => _accountId = v);
                                    final p =
                                        _resolvedPath(_accounts, v, _dirCtrl.text);
                                    final last = p == null
                                        ? null
                                        : await SecureStore.readSyncTime(p);
                                    if (mounted) setState(() => _lastSync = last);
                                  },
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _dirCtrl,
                            decoration: const InputDecoration(
                              labelText: '模块同步目录',
                              hintText: 'ranzhi',
                              prefixIcon: Icon(Icons.folder_outlined, size: 18),
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                          if (remotePath != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.fromLTRB(11, 8, 11, 9),
                              decoration: BoxDecoration(
                                color: AppTheme.surfaceAlt,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    '远程文件路径',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.muted,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  SelectableText(
                                    remotePath,
                                    style: const TextStyle(
                                      fontFamily: AppTheme.mono,
                                      fontSize: 11.5,
                                      color: AppTheme.inkSoft,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          RzSheet(
                            shadow: false,
                            child: SwitchListTile(
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                              dense: true,
                              title: const Text(
                                '解锁后自动同步',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.ink,
                                ),
                              ),
                              subtitle: const Text(
                                '开启后，每次解锁密码库会上传本地改动；冲突时不自动覆盖',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: AppTheme.muted,
                                  height: 1.45,
                                ),
                              ),
                              value: _autoSync,
                              onChanged: _busy
                                  ? null
                                  : (v) => setState(() => _autoSync = v),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  icon: const Icon(Icons.wifi_find, size: 17),
                                  label: const Text('测试连接'),
                                  onPressed: _busy ? null : _test,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  icon: const Icon(Icons.save_outlined, size: 17),
                                  label: const Text('保存配置'),
                                  onPressed: _busy ? null : _save,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ElevatedButton.icon(
                            icon: const Icon(Icons.sync_rounded, size: 18),
                            label: const Text('立即同步'),
                            onPressed: _busy ? null : _syncNow,
                          ),
                        ],
                      ),
                    ),
                    if (_busy) ...[
                      const SizedBox(height: 14),
                      const Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    ],
                    if (_status != null) ...[
                      const SizedBox(height: 12),
                      RzInfoNote(text: _status!),
                    ],
                    if (_lastSync != null) ...[
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.schedule_rounded,
                              size: 12, color: AppTheme.faint),
                          const SizedBox(width: 4),
                          Text(
                            '上次同步：${_lastSync!.toLocal()}',
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: AppTheme.faint,
                              fontFeatures: AppTheme.tabular,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ],
              ),
            ),
    );
  }
}
