import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

import '../../../core/storage/secure_store.dart';
import '../../../core/storage/session.dart';
import '../../../core/utils/secure_clipboard.dart';
import '../../../core/utils/screen_guard.dart';
import '../../../shared/theme.dart';
import '../data/vault_entry.dart';
import '../data/vault_repository.dart';
import 'entry_detail_page.dart';
import 'entry_editor_page.dart';
import 'vault_settings_page.dart';

/// 密码库列表页：搜索、条目列表、显示隐藏、一键复制、增删改入口。
class VaultListPage extends StatefulWidget {
  final VaultRepository repository;
  const VaultListPage({Key? key, required this.repository}) : super(key: key);

  @override
  State<VaultListPage> createState() => _VaultListPageState();
}

class _VaultListPageState extends State<VaultListPage> {
  final TextEditingController _searchController = TextEditingController();
  List<VaultEntry> _entries = [];
  String _keyword = '';
  bool _loading = true;
  bool _biometricOn = false;
  Timer? _searchDebounce;
  final Set<int> _revealed = {}; // 记录哪些条目的密码被临时显示
  final LocalAuthentication _localAuth = LocalAuthentication();

  @override
  void initState() {
    super.initState();
    ScreenGuard.enable();
    _load(showSpinner: true);
    _loadBiometricState();
  }

  Future<void> _loadBiometricState() async {
    final on = await SecureStore.isBiometricOn();
    if (mounted) setState(() => _biometricOn = on);
  }

  /// 开启/关闭指纹（面容）快捷解锁。
  Future<void> _toggleBiometric() async {
    if (_biometricOn) {
      await SecureStore.disableBiometric();
      if (mounted) {
        setState(() => _biometricOn = false);
        _toast('已关闭指纹/面容解锁');
      }
      return;
    }

    final dbKey = Session.dbKey;
    if (dbKey == null) {
      _toast('请先用主密码解锁后再开启');
      return;
    }
    try {
      final ok = await _localAuth.authenticate(
        localizedReason: '验证身份以开启指纹/面容解锁',
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
        ),
      );
      if (!ok) return;
      await SecureStore.saveDbKeyForBiometric(dbKey);
      if (mounted) {
        setState(() => _biometricOn = true);
        _toast('已开启指纹/面容解锁');
      }
    } on PlatformException catch (e) {
      _toast('开启失败：${e.message ?? e.code}');
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _copyAccount(String username) async {
    await Clipboard.setData(ClipboardData(text: username));
    HapticFeedback.lightImpact();
    _toast('已复制账号');
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  /// 加载列表。[showSpinner] 只在首次进入时显示整页加载，搜索时不闪烁。
  Future<void> _load({bool showSpinner = false}) async {
    if (showSpinner) setState(() => _loading = true);
    final list = await widget.repository.queryAll(keyword: _keyword);
    if (mounted) {
      setState(() {
        _entries = list;
        _loading = false;
      });
    }
  }

  /// 搜索输入防抖：停下来 150ms 再查，避免每敲一个字都刷新一次。
  void _onSearchChanged(String value) {
    _keyword = value;
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 150), () {
      if (mounted) _load();
    });
  }

  void _onResult(String? result) {
    if (result == null) return;
    _load();
    _toast(result == 'deleted' ? '已删除' : '已保存');
  }

  Future<void> _openEditor({VaultEntry? entry}) async {
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => EntryEditorPage(
          repository: widget.repository,
          entry: entry,
        ),
      ),
    );
    _onResult(result);
  }

  /// 点条目先看只读详情，详情页里再点编辑，避免一碰就改。
  Future<void> _openDetail(VaultEntry entry) async {
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => EntryDetailPage(
          repository: widget.repository,
          entry: entry,
        ),
      ),
    );
    _onResult(result);
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const VaultSettingsPage()),
    );
  }

  /// 弹确认框；确认返回 true。
  Future<bool> _askDelete(VaultEntry entry) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除记录'),
        content: Text('确定删除「${entry.title}」吗？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除', style: TextStyle(color: AppTheme.error)),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _deleteEntry(VaultEntry entry) async {
    if (entry.id == null) return;
    await widget.repository.delete(entry.id!);
    _load();
    _toast('已删除「${entry.title}」');
  }

  /// 长按删除：先确认再删。
  Future<void> _confirmDelete(VaultEntry entry) async {
    if (!await _askDelete(entry)) return;
    await _deleteEntry(entry);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // 同样不受指纹系统框/键盘引起的底部 inset 影响，避免列表页被整体压缩/顶起。
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: const Text('密码库'),
        actions: [
          IconButton(
            tooltip: _biometricOn ? '关闭指纹/面容解锁' : '开启指纹/面容解锁',
            icon: Icon(
              _biometricOn ? Icons.fingerprint : Icons.fingerprint_outlined,
              color: _biometricOn ? AppTheme.primary : null,
            ),
            onPressed: _toggleBiometric,
          ),
          IconButton(
            tooltip: '密码库设置',
            icon: const Icon(Icons.settings_outlined),
            onPressed: _openSettings,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: '搜索标题、账号或备注',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _keyword.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          _keyword = '';
                          setState(() {});
                          _load();
                        },
                      ),
              ),
              onChanged: _onSearchChanged,
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _entries.isEmpty
                    ? _buildEmpty()
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: _entries.length,
                        itemBuilder: (context, index) =>
                            _buildItem(_entries[index]),
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEditor(),
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lock_open_outlined, size: 64, color: Colors.grey.shade300),
          const SizedBox(height: 16),
          Text(
            _keyword.isEmpty ? '还没有密码记录' : '没有找到匹配的记录',
            style: TextStyle(fontSize: 16, color: Colors.grey.shade600),
          ),
          if (_keyword.isEmpty) ...[
            const SizedBox(height: 8),
            const Text('点右下角 ＋ 添加第一条',
                style: TextStyle(fontSize: 13, color: Colors.grey)),
          ],
        ],
      ),
    );
  }

  Widget _buildItem(VaultEntry entry) {
    final revealed = _revealed.contains(entry.id);
    final card = Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: AppTheme.primary.withOpacity(0.12),
          child: const Icon(Icons.key_rounded, color: AppTheme.primary, size: 20),
        ),
        title: Text(
          entry.title,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (entry.username.isNotEmpty)
              Row(
                children: [
                  Flexible(
                    child: Text(
                      entry.username,
                      style: const TextStyle(fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 4),
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => _copyAccount(entry.username),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(
                        Icons.copy_rounded,
                        size: 14,
                        color: Colors.grey.shade500,
                      ),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 2),
            Text(
              revealed ? entry.password : '••••••••',
              style: TextStyle(
                fontSize: 12,
                color: revealed ? AppTheme.error : Colors.grey,
                letterSpacing: revealed ? 0 : 2,
              ),
            ),
          ],
        ),
        isThreeLine: entry.username.isNotEmpty,
        onTap: () => _openDetail(entry),
        trailing: SizedBox(
          width: 96,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: revealed ? '隐藏' : '显示',
                icon: Icon(revealed ? Icons.visibility_off : Icons.visibility),
                onPressed: () {
                  setState(() {
                    if (revealed) {
                      _revealed.remove(entry.id);
                    } else {
                      _revealed.add(entry.id!);
                    }
                  });
                },
              ),
              IconButton(
                tooltip: '复制密码',
                icon: const Icon(Icons.copy_all_outlined),
                onPressed: () async {
                  await SecureClipboard.copyWithAutoClear(entry.password);
                  HapticFeedback.lightImpact();
                  _toast('已复制密码，30 秒后自动清空剪贴板');
                },
              ),
            ],
          ),
        ),
        onLongPress: () => _confirmDelete(entry),
      ),
    );

    // 左滑删除（带确认），比长按更容易发现。
    return Dismissible(
      key: ValueKey('entry_${entry.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => _askDelete(entry),
      onDismissed: (_) => _deleteEntry(entry),
      background: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 24),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(
          color: AppTheme.error,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Icon(Icons.delete_outline, color: Colors.white),
            SizedBox(width: 6),
            Text('删除', style: TextStyle(color: Colors.white)),
          ],
        ),
      ),
      child: card,
    );
  }
}
