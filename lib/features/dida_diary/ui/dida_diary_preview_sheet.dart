import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/dida_diary_api.dart';
import '../data/dida_diary_models.dart';
import '../data/dida_diary_store.dart';
import 'dida_diary_markdown.dart';
import 'dida_diary_widgets.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 预览抽屉返回值：点击「编辑时光」进入编辑页，删除成功则刷新列表。
const String didaPreviewEdit = 'edit';
const String didaPreviewDeleted = 'deleted';

/// 打开日记底部预览抽屉（与网页版 DiaryPreviewDrawer 一致的交互顺序）：
/// 点击卡片先看全文，再决定编辑或抹除。
Future<String?> showDidaDiaryPreviewSheet(
  BuildContext context, {
  required DiaryEntry entry,
  required VoidCallback onUnauthorized,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (_) => _DidaDiaryPreviewSheet(
      entry: entry,
      onUnauthorized: onUnauthorized,
    ),
  );
}

class _DidaDiaryPreviewSheet extends StatefulWidget {
  final DiaryEntry entry;
  final VoidCallback onUnauthorized;

  const _DidaDiaryPreviewSheet({
    Key? key,
    required this.entry,
    required this.onUnauthorized,
  }) : super(key: key);

  @override
  State<_DidaDiaryPreviewSheet> createState() => _DidaDiaryPreviewSheetState();
}

class _DidaDiaryPreviewSheetState extends State<_DidaDiaryPreviewSheet> {
  bool _deleting = false;
  String? _error;

  DiaryEntry get _entry => widget.entry;

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.92;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 拖拽指示条
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 9, bottom: 4),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.hairlineStrong,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 14, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.calendar_today_outlined,
                                size: 12, color: AppTheme.primary),
                            const SizedBox(width: 5),
                            Text(
                              _formatDate(_entry.date),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _entry.displayTitle,
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            height: 1.3,
                            color: AppTheme.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded,
                        size: 20, color: AppTheme.muted),
                    tooltip: '关闭预览',
                  ),
                ],
              ),
            ),
            if (_entry.categories.isNotEmpty || _entry.tags.isNotEmpty) ...[
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ..._entry.categories.map(
                      (c) => _chip(c, filled: true),
                    ),
                    ..._entry.tags.map((t) => _chip('#$t')),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(15, 15, 15, 13),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceAlt,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.hairline),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_error != null) ...[
                        RzInfoNote(text: _error!, tone: RzNoteTone.warn),
                        const SizedBox(height: 12),
                      ],
                      if (_entry.isMarkdown)
                        DidaMarkdownView(markdown: _entry.content)
                      else
                        Text(
                          _entry.content.isEmpty ? '暂无内容…' : _entry.content,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.7,
                            color: _entry.content.isEmpty
                                ? AppTheme.faint
                                : AppTheme.inkSoft,
                          ),
                        ),
                      const SizedBox(height: 18),
                      Container(height: 1, color: AppTheme.hairlineStrong),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Icon(Icons.schedule_outlined,
                              size: 12, color: AppTheme.faint),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              _entry.createdLabel.isEmpty
                                  ? '记录时间未知'
                                  : '记录于 ${_entry.createdLabel}',
                              style: TextStyle(
                                  fontSize: 10.5, color: AppTheme.faint),
                            ),
                          ),
                          if (_entry.id.isNotEmpty)
                            Text(
                              'ID: ${_entry.id.substring(0, _entry.id.length > 8 ? 8 : _entry.id.length)}',
                              style: TextStyle(
                                fontFamily: AppTheme.mono,
                                fontSize: 10,
                                color: AppTheme.faint,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                border: Border(top: BorderSide(color: AppTheme.hairline)),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 108,
                    child: TextButton.icon(
                      onPressed: _deleting ? null : _confirmDelete,
                      icon: const Icon(Icons.delete_outline_rounded,
                          size: 16, color: AppTheme.error),
                      label: Text(
                        _deleting ? '抹除中…' : '抹除记忆',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.error,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DidaPrimaryButton(
                      label: '编辑时光',
                      loading: _deleting,
                      onPressed: () =>
                          Navigator.of(context).pop(didaPreviewEdit),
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

  Future<void> _confirmDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => RzDialog(
        title: Text(
          '抹除这段时光？',
          style: TextStyle(
              fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.ink),
        ),
        content: Text(
          '删除后无法恢复，确定要继续吗？',
          style: TextStyle(fontSize: 13, color: AppTheme.inkSoft),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('留着它',
                style: TextStyle(fontSize: 13, color: AppTheme.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              '确定抹除',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppTheme.error,
              ),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final api = DidaDiaryStore.instance.api;
    if (api == null) return;
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await api.deleteDiary(_entry.id);
      if (mounted) Navigator.of(context).pop(didaPreviewDeleted);
    } on DidaDiaryApiException catch (e) {
      if (e.isUnauthorized) {
        widget.onUnauthorized();
        if (mounted) Navigator.of(context).pop();
      } else if (mounted) {
        setState(() => _error = e.message);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  static String _formatDate(String date) {
    final parsed = DateTime.tryParse(date);
    if (parsed == null) return date;
    const names = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    return '${parsed.year}年${parsed.month}月${parsed.day}日 '
        '${names[parsed.weekday - 1]}';
  }

  Widget _chip(String text, {bool filled = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: filled ? AppTheme.primaryWash : AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          color: filled ? AppTheme.primary : AppTheme.muted,
        ),
      ),
    );
  }
}
