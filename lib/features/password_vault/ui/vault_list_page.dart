import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

import '../../../core/storage/secure_store.dart';
import '../../../core/storage/session.dart';
import '../../../core/utils/secure_clipboard.dart';
import '../../../core/utils/screen_guard.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/vault_entry.dart';
import '../data/vault_repository.dart';
import 'entry_detail_page.dart';
import 'entry_editor_page.dart';
import 'vault_settings_page.dart';

/// 密码库列表页：搜索、条目列表、显示隐藏、一键复制、增删改入口。
/// 视觉：每条记录是一张带序号的纸签（细线边框 + 硬投影），左滑露出朱砂删除带。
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
            child: const Text(
              '删除',
              style: TextStyle(color: AppTheme.cinnabarDeep),
            ),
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
    return RzScaffold(
      eyebrow: '模块 01 · 密码库',
      title: '密码库',
      actions: [
        IconButton(
          tooltip: _biometricOn ? '关闭指纹/面容解锁' : '开启指纹/面容解锁',
          icon: Icon(
            _biometricOn ? Icons.fingerprint : Icons.fingerprint_outlined,
            color: _biometricOn ? AppTheme.cinnabar : AppTheme.inkSoft,
          ),
          onPressed: _toggleBiometric,
        ),
        IconButton(
          tooltip: '密码库设置',
          icon: const Icon(Icons.settings_outlined),
          color: AppTheme.inkSoft,
          onPressed: _openSettings,
        ),
      ],
      floatingActionButton: FloatingActionButton(
        tooltip: '新增密码',
        onPressed: () => _openEditor(),
        child: const Icon(Icons.add_rounded, size: 27),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 0),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: '搜索标题、账号或备注',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _keyword.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清空搜索',
                        icon: const Icon(Icons.close_rounded, size: 19),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
            child: Row(
              children: [
                Text(
                  _loading
                      ? '读取中…'
                      : (_keyword.isEmpty
                          ? '共 ${_entries.length} 条'
                          : '找到 ${_entries.length} 条'),
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.inkSoft,
                    letterSpacing: 0.6,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                const Text(
                  '最近修改在前 · 左滑删除',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppTheme.muted,
                    letterSpacing: 0.3,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    ),
                  )
                : _entries.isEmpty
                    ? _buildEmpty()
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(22, 4, 22, 96),
                        itemCount: _entries.length,
                        itemBuilder: (context, index) =>
                            _buildItem(_entries[index], index),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty() {
    return RzEmptyState(
      seal: _keyword.isEmpty ? '空' : '寻',
      title: _keyword.isEmpty ? '还没有密码记录' : '没有找到匹配的记录',
      hint: _keyword.isEmpty ? '点右下角 ＋ 添加第一条' : '换个关键词试试，或清空搜索框',
    );
  }

  Widget _buildItem(VaultEntry entry, int index) {
    final revealed = _revealed.contains(entry.id);
    final card = RzSheet(
      child: InkWell(
        onTap: () => _openDetail(entry),
        onLongPress: () => _confirmDelete(entry),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 11, 4, 11),
          child: Row(
            children: [
              // 每条记录一个宋体序号，像账册的页码
              SizedBox(
                width: 30,
                child: Text(
                  (index + 1).toString().padLeft(2, '0'),
                  style: AppTheme.serifText(
                    13,
                    color: AppTheme.muted,
                    letterSpacing: 0.5,
                    weight: FontWeight.w400,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            entry.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.ink,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        RzTag(
                          entry.category.isEmpty ? '其他' : entry.category,
                          color: AppTheme.muted,
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    if (entry.username.isNotEmpty)
                      Tooltip(
                        message: '点击复制账号',
                        child: InkWell(
                          onTap: () => _copyAccount(entry.username),
                          borderRadius: BorderRadius.circular(3),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    entry.username,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AppTheme.inkSoft,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                const Icon(
                                  Icons.copy_rounded,
                                  size: 12,
                                  color: AppTheme.muted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 1),
                    Text(
                      revealed ? entry.password : '••••••••',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: revealed ? AppTheme.cinnabarDeep : AppTheme.muted,
                        letterSpacing: revealed ? 0.6 : 2.2,
                        fontFamily: revealed ? AppTheme.mono : null,
                        fontWeight:
                            revealed ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 92,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: revealed ? '隐藏密码' : '显示密码',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                      icon: Icon(
                        revealed
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 20,
                        color: revealed ? AppTheme.cinnabar : AppTheme.muted,
                      ),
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
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                      icon: const Icon(
                        Icons.content_copy_rounded,
                        size: 20,
                        color: AppTheme.muted,
                      ),
                      onPressed: () async {
                        await SecureClipboard.copyWithAutoClear(entry.password);
                        HapticFeedback.lightImpact();
                        _toast('已复制密码，30 秒后自动清空剪贴板');
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    // 左滑删除（带确认），比长按更容易发现。
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Dismissible(
        key: ValueKey('entry_${entry.id}'),
        direction: DismissDirection.endToStart,
        confirmDismiss: (_) => _askDelete(entry),
        onDismissed: (_) => _deleteEntry(entry),
        background: Container(
          padding: const EdgeInsets.only(right: 20),
          alignment: Alignment.centerRight,
          decoration: BoxDecoration(
            color: AppTheme.cinnabarDeep,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Icon(Icons.delete_outline, color: AppTheme.surface, size: 20),
              SizedBox(width: 6),
              Text(
                '删除',
                style: TextStyle(
                  color: AppTheme.surface,
                  letterSpacing: 1.0,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        child: card,
      ),
    );
  }
}
