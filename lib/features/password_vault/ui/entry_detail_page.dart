import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/secure_clipboard.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/vault_entry.dart';
import '../data/vault_repository.dart';
import 'entry_editor_page.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 条目详情页（只读）：点击列表里的条目先看详情，避免一碰就进编辑误改。
/// 右上角或底部「编辑」进入编辑页；也支持复制账号/密码（密码定时清空剪贴板）、删除。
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
  bool _deleting = false;

  Future<void> _copy(String text, String label, {bool secure = false}) async {
    if (secure) {
      await SecureClipboard.copyWithAutoClear(text);
    } else {
      await Clipboard.setData(ClipboardData(text: text));
    }
    HapticFeedback.lightImpact();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(secure ? '已复制密码，30 秒后自动清空剪贴板' : '已复制$label'),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _openEditor() async {
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'vault/entry-editor'),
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
    if (_deleting) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: const Text('删除记录'),
        content: Text('确定删除「${widget.entry.title}」吗？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(primary: AppTheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final id = widget.entry.id;
    if (id == null) return;
    setState(() => _deleting = true);
    try {
      await widget.repository.delete(id);
      if (!mounted) return;
      Navigator.of(context).pop('deleted');
    } catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('删除失败：$e'), duration: const Duration(seconds: 2)),
        );
    }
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
        eyebrow: '模块 01',
        title: '记录详情',
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: RzHeaderButton(
              tooltip: '编辑',
              icon: Icons.edit_outlined,
              onTap: _openEditor,
            ),
          ),
        ],
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            // 标题区
            RzReveal(
              delayMs: 0,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RzTag(e.category.isEmpty ? '其他' : e.category),
                  const SizedBox(height: 7),
                  Text(
                    e.title,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      height: 1.3,
                      color: AppTheme.ink,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            RzReveal(
              delayMs: 50,
              child: RzSheet(
                child: Column(
                  children: [
                    _fieldRow(
                      label: '账号',
                      value: e.username.isEmpty ? '未填写' : e.username,
                      placeholder: e.username.isEmpty,
                      mono: true,
                      onCopy: e.username.isEmpty
                          ? null
                          : () => _copy(e.username, '账号'),
                    ),
                    const Divider(height: 1, indent: 12),
                    _fieldRow(
                      label: '密码',
                      // 隐藏时固定显示 8 个圆点，不暴露密码长度，也不会因长密码换行。
                      value: _showPassword ? e.password : '',
                      mono: _showPassword,
                      obscured: !_showPassword,
                      onToggle: () =>
                          setState(() => _showPassword = !_showPassword),
                      onCopy: () => _copy(e.password, '密码', secure: true),
                    ),
                    if (e.note.isNotEmpty) ...[
                      const Divider(height: 1, indent: 12),
                      _fieldRow(
                        label: '备注',
                        value: e.note,
                        mono: false,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.schedule_rounded,
                    size: 12, color: AppTheme.faint),
                const SizedBox(width: 4),
                Text(
                  '最近修改 ${_formatTime(e.updatedAt)}',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: AppTheme.faint,
                    fontFeatures: AppTheme.tabular,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            RzReveal(
              delayMs: 110,
              child: Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _openEditor,
                      icon: const Icon(Icons.edit_outlined, size: 17),
                      label: const Text('编辑'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        primary: AppTheme.error,
                        side: const BorderSide(color: Color(0x66E5484D)),
                      ),
                      onPressed: _delete,
                      icon: const Icon(Icons.delete_outline_rounded, size: 17),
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

  Widget _fieldRow({
    required String label,
    required String value,
    required bool mono,
    bool obscured = false,
    bool placeholder = false,
    VoidCallback? onCopy,
    VoidCallback? onToggle,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 9, 4, 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.muted,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(height: 3),
                if (obscured)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 5),
                    child: RzMaskDots(size: 5, gap: 4),
                  )
                else
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.5,
                      fontFamily: mono ? AppTheme.mono : null,
                      letterSpacing: mono ? 0.2 : 0,
                      color: placeholder ? AppTheme.faint : AppTheme.ink,
                      fontStyle:
                          placeholder ? FontStyle.italic : FontStyle.normal,
                    ),
                  ),
              ],
            ),
          ),
          if (onToggle != null)
            IconButton(
              tooltip: obscured ? '显示密码' : '隐藏密码',
              constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
              padding: EdgeInsets.zero,
              icon: Icon(
                obscured
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 19,
                color: obscured ? AppTheme.muted : AppTheme.primary,
              ),
              onPressed: onToggle,
            ),
          if (onCopy != null)
            IconButton(
              tooltip: '复制$label',
              constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
              padding: EdgeInsets.zero,
              icon: Icon(Icons.copy_rounded,
                  size: 17, color: AppTheme.muted),
              onPressed: onCopy,
            ),
        ],
      ),
    );
  }
}
