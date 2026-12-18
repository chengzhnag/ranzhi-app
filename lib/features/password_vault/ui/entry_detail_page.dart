import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import '../data/vault_entry.dart';
import '../data/vault_repository.dart';
import 'entry_editor_page.dart';

/// 条目详情页（只读）：点击列表里的条目先看详情，避免一碰就进编辑误改。
/// 右上角或底部「编辑」进入编辑页；也支持复制账号/密码、删除。
class EntryDetailPage extends StatefulWidget {
  final VaultRepository repository;
  final VaultEntry entry;

  const EntryDetailPage({
    Key? key,
    required this.repository,
    required this.entry,
  }) : super(key: key);

  @override
  State<EntryDetailPage> createState() => _EntryDetailPageState();
}

class _EntryDetailPageState extends State<EntryDetailPage> {
  bool _showPassword = false;

  Future<void> _copy(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.lightImpact();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已复制$label'),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _openEditor() async {
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => EntryEditorPage(
          repository: widget.repository,
          entry: widget.entry,
        ),
      ),
    );
    if (result != null && mounted) {
      // 编辑页已完成保存/删除：把结果带回列表页刷新。
      Navigator.of(context).pop(result);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除记录'),
        content: Text('确定删除「${widget.entry.title}」吗？此操作不可撤销。'),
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
    if (ok != true) return;
    final id = widget.entry.id;
    if (id == null) return;
    await widget.repository.delete(id);
    if (!mounted) return;
    Navigator.of(context).pop('deleted');
  }

  String _formatTime(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    return WillPopScope(
      onWillPop: () async {
        // 从列表点进来，返回时不带结果表示「没改动」。
        Navigator.of(context).pop();
        return false;
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        appBar: AppBar(
          title: Text(e.title),
          actions: [
            IconButton(
              tooltip: '编辑',
              icon: const Icon(Icons.edit_outlined),
              onPressed: _openEditor,
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: AppTheme.primary.withOpacity(0.12),
                    child: const Icon(Icons.key_rounded,
                        color: AppTheme.primary, size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e.title,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.primary.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            e.category.isEmpty ? '其他' : e.category,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppTheme.primaryDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              _fieldCard(
                label: '账号',
                value: e.username.isEmpty ? '（未填写）' : e.username,
                mono: e.username.isNotEmpty,
                onCopy: e.username.isEmpty
                    ? null
                    : () => _copy(e.username, '账号'),
              ),
              const SizedBox(height: 14),
              _fieldCard(
                label: '密码',
                value: _showPassword
                    ? e.password
                    : List.filled(e.password.length, '•').join(),
                mono: true,
                obscured: !_showPassword,
                onToggle: () => setState(() => _showPassword = !_showPassword),
                onCopy: () => _copy(e.password, '密码'),
              ),
              if (e.note.isNotEmpty) ...[
                const SizedBox(height: 14),
                _fieldCard(
                  label: '备注',
                  value: e.note,
                  mono: false,
                ),
              ],
              const SizedBox(height: 20),
              Text(
                '最近修改：${_formatTime(e.updatedAt)}',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
              ),
              const SizedBox(height: 28),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _openEditor,
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('编辑'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        primary: AppTheme.error,
                      ),
                      onPressed: _delete,
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('删除'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fieldCard({
    required String label,
    required String value,
    required bool mono,
    bool obscured = false,
    VoidCallback? onCopy,
    VoidCallback? onToggle,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: mono ? 15 : 14,
                    height: 1.4,
                    fontFamily: mono ? 'monospace' : null,
                    letterSpacing: obscured ? 2 : 0,
                    color: Colors.black87,
                  ),
                ),
              ],
            ),
          ),
          if (onToggle != null)
            IconButton(
              tooltip: obscured ? '显示密码' : '隐藏密码',
              icon: Icon(obscured
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined),
              onPressed: onToggle,
            ),
          if (onCopy != null)
            IconButton(
              tooltip: '复制$label',
              icon: const Icon(Icons.copy_rounded, size: 20),
              onPressed: onCopy,
            ),
        ],
      ),
    );
  }
}
