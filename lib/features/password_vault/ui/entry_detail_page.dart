import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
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
            child: const Text(
              '删除',
              style: TextStyle(color: AppTheme.cinnabarDeep),
            ),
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
      child: RzScaffold(
        eyebrow: '模块 01 · 密码库',
        title: '记录详情',
        actions: [
          IconButton(
            tooltip: '编辑',
            icon: const Icon(Icons.edit_outlined),
            color: AppTheme.ink,
            onPressed: _openEditor,
          ),
        ],
        body: ListView(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 30),
          children: [
            // 标题区：分类标签 + 宋体大标题
            RzReveal(
              delayMs: 0,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      RzTag(e.category.isEmpty ? '其他' : e.category),
                      const SizedBox(width: 8),
                      Text(
                        '# ${e.id ?? '—'}',
                        style: AppTheme.serifText(
                          11,
                          color: AppTheme.muted,
                          letterSpacing: 1.0,
                          weight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    e.title,
                    style: AppTheme.serifText(27, height: 1.3, letterSpacing: 1.6),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            RzReveal(
              delayMs: 70,
              child: Column(
                children: [
                  _fieldSheet(
                    label: '账号 / ACCOUNT',
                    value: e.username.isEmpty ? '（未填写）' : e.username,
                    placeholder: e.username.isEmpty,
                    mono: true,
                    onCopy: e.username.isEmpty
                        ? null
                        : () => _copy(e.username, '账号'),
                  ),
                  const SizedBox(height: 12),
                  _fieldSheet(
                    label: '密码 / PASSWORD',
                    // 隐藏时固定显示 10 个圆点，不暴露密码长度，也不会因长密码换行。
                    value: _showPassword
                        ? e.password
                        : List.filled(10, '•').join(),
                    mono: _showPassword,
                    obscured: !_showPassword,
                    onToggle: () => setState(() => _showPassword = !_showPassword),
                    onCopy: () => _copy(e.password, '密码'),
                  ),
                  if (e.note.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _fieldSheet(
                      label: '备注 / NOTE',
                      value: e.note,
                      mono: false,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                const Icon(Icons.schedule_rounded, size: 13, color: AppTheme.muted),
                const SizedBox(width: 5),
                Text(
                  '最近修改 ${_formatTime(e.updatedAt)}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.muted,
                    letterSpacing: 0.4,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 28),
            RzReveal(
              delayMs: 130,
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _openEditor,
                      icon: const Icon(Icons.edit_outlined, size: 19),
                      label: const Text('编辑'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        primary: AppTheme.cinnabarDeep,
                        side: BorderSide(
                          color: AppTheme.cinnabar.withOpacity(0.55),
                        ),
                      ),
                      onPressed: _delete,
                      icon: const Icon(Icons.delete_outline, size: 19),
                      label: const Text('删除'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fieldSheet({
    required String label,
    required String value,
    required bool mono,
    bool obscured = false,
    bool placeholder = false,
    VoidCallback? onCopy,
    VoidCallback? onToggle,
  }) {
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(14, 11, 6, 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 10,
                    letterSpacing: 1.3,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.muted,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: obscured ? 14.5 : 15,
                    height: 1.5,
                    fontFamily: mono || obscured ? AppTheme.mono : null,
                    letterSpacing: obscured ? 2 : (mono ? 0.4 : 0.2),
                    color: placeholder ? AppTheme.muted : AppTheme.ink,
                    fontStyle: placeholder ? FontStyle.italic : FontStyle.normal,
                  ),
                ),
              ],
            ),
          ),
          if (onToggle != null)
            IconButton(
              tooltip: obscured ? '显示密码' : '隐藏密码',
              icon: Icon(
                obscured
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 20,
                color: obscured ? AppTheme.muted : AppTheme.cinnabar,
              ),
              onPressed: onToggle,
            ),
          if (onCopy != null)
            IconButton(
              tooltip: '复制${label.split(' / ').first}',
              icon: const Icon(Icons.copy_rounded, size: 19, color: AppTheme.muted),
              onPressed: onCopy,
            ),
        ],
      ),
    );
  }
}
