import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../core/storage/session.dart';
import '../../../core/storage/vault_database.dart';
import '../../../shared/theme.dart';
import '../data/sync_config.dart';
import '../data/sync_repository.dart';

/// 同步设置页：配置 WebDAV、测试连接、立即同步、冲突处理。
class SyncSettingsPage extends StatefulWidget {
  const SyncSettingsPage({Key? key}) : super(key: key);

  @override
  State<SyncSettingsPage> createState() => _SyncSettingsPageState();
}

class _SyncSettingsPageState extends State<SyncSettingsPage> {
  final _serverCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _pathCtrl = TextEditingController(text: 'ranzhi/vault.db');

  bool _autoSync = false;
  bool _loading = true;
  bool _busy = false;
  String? _status;
  DateTime? _lastSync;

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  Future<void> _loadConfig() async {
    final cfg = await SecureStore.readWebDavConfig();
    _serverCtrl.text = cfg['server'] ?? '';
    _userCtrl.text = cfg['user'] ?? '';
    _passwordCtrl.text = cfg['password'] ?? '';
    _pathCtrl.text = cfg['remotePath'] ?? 'ranzhi/vault.db';
    _autoSync = cfg['autoSync'] == '1';
    _lastSync = await SecureStore.readSyncTime();
    if (mounted) setState(() => _loading = false);
  }

  SyncConfig _buildConfig() {
    return SyncConfig(
      serverUrl: _serverCtrl.text.trim(),
      username: _userCtrl.text.trim(),
      password: _passwordCtrl.text,
      remotePath: _pathCtrl.text.trim().isEmpty
          ? 'ranzhi/vault.db'
          : _pathCtrl.text.trim(),
      autoSync: _autoSync,
    );
  }

  Future<void> _save() async {
    final cfg = _buildConfig();
    if (!cfg.isValid) {
      _toast('请填写完整的服务器地址、账号、密码');
      return;
    }
    await SecureStore.saveWebDavConfig(
      server: cfg.serverUrl,
      user: cfg.username,
      password: cfg.password,
      remotePath: cfg.remotePath,
      autoSync: cfg.autoSync,
    );
    _toast('配置已保存（凭据存于系统保险箱）');
  }

  Future<void> _test() async {
    final cfg = _buildConfig();
    if (!cfg.isValid) {
      _toast('请先填写完整配置');
      return;
    }
    setState(() {
      _busy = true;
      _status = '正在测试连接…';
    });
    final repo = SyncRepository(config: cfg, database: vaultDatabase);
    try {
      final result = await repo.testConnection();
      setState(() => _status = result.message);
      _toast(result.message);
    } finally {
      repo.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 立即同步。冲突时弹窗让用户三选一。
  Future<void> _syncNow() async {
    final dbKey = Session.dbKey;
    if (dbKey == null) {
      _toast('请先解锁密码库再同步');
      return;
    }
    final cfg = _buildConfig();
    if (!cfg.isValid) {
      _toast('请先填写完整配置并保存');
      return;
    }
    setState(() {
      _busy = true;
      _status = '正在同步…';
    });
    final repo = SyncRepository(config: cfg, database: vaultDatabase);
    try {
      final result = await repo.sync(
        dbKey: dbKey,
        resolveConflict: _askConflict,
      );
      if (result.success) {
        _lastSync = await SecureStore.readSyncTime();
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

  Future<void> _clearConfig() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清除同步配置？'),
        content: const Text('将删除本机保存的 WebDAV 凭据与同步记录，本地密码库不受影响。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await SecureStore.clearWebDavConfig();
    _serverCtrl.clear();
    _userCtrl.clear();
    _passwordCtrl.clear();
    setState(() {
      _autoSync = false;
      _lastSync = null;
      _status = '已清除同步配置';
    });
    _toast('已清除同步配置');
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  @override
  void dispose() {
    _serverCtrl.dispose();
    _userCtrl.dispose();
    _passwordCtrl.dispose();
    _pathCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('WebDAV 同步'),
        actions: [
          IconButton(
            tooltip: '清除配置',
            icon: const Icon(Icons.delete_outline),
            onPressed: _busy ? null : _clearConfig,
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
                  _buildIntro(),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _serverCtrl,
                    decoration: const InputDecoration(
                      labelText: 'WebDAV 服务器地址',
                      hintText: 'https://dav.example.com/dav/',
                      prefixIcon: Icon(Icons.cloud_outlined),
                    ),
                    keyboardType: TextInputType.url,
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _userCtrl,
                    decoration: const InputDecoration(
                      labelText: '账号',
                      hintText: '邮箱或用户名',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                    keyboardType: TextInputType.emailAddress,
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _passwordCtrl,
                    decoration: const InputDecoration(
                      labelText: '密码 / 应用密码',
                      hintText: '坚果云等请填"应用密码"',
                      prefixIcon: Icon(Icons.key_outlined),
                    ),
                    obscureText: true,
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _pathCtrl,
                    decoration: const InputDecoration(
                      labelText: '远程文件路径',
                      hintText: 'ranzhi/vault.db',
                      prefixIcon: Icon(Icons.folder_outlined),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    title: const Text('解锁后自动同步'),
                    subtitle: const Text('开启后，每次解锁自动上传本地改动'),
                    value: _autoSync,
                    onChanged: (v) => setState(() => _autoSync = v),
                  ),
                  const SizedBox(height: 16),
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
                  const SizedBox(height: 16),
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
                      child: Text(
                        _status!,
                        style: const TextStyle(fontSize: 13),
                      ),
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
              ),
            ),
    );
  }

  Widget _buildIntro() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.primary.withOpacity(0.06),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Text(
        '同步的是"已加密"的数据库文件：密钥永远留在手机上，云端只看到密文。'
        '支持坚果云、Nextcloud、群晖 NAS 等任何 WebDAV 服务。'
        '多设备改动冲突时会让你自己选择，绝不自动合并。',
        style: TextStyle(fontSize: 13, height: 1.5),
      ),
    );
  }
}
