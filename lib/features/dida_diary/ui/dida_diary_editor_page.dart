import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/dida_diary_api.dart';
import '../data/dida_diary_models.dart';
import '../data/dida_diary_store.dart';
import 'dida_diary_markdown.dart';
import 'dida_diary_polish_sheet.dart';
import 'dida_diary_widgets.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 日记编辑页：新建与编辑复用同一页。
/// 保存或删除成功后返回 true，列表页据此刷新。
class DidaDiaryEditorPage extends StatefulWidget {
  final DiaryEntry? entry;
  final VoidCallback onUnauthorized;

  const DidaDiaryEditorPage({
    Key? key,
    this.entry,
    required this.onUnauthorized,
  }) : super(key: key);

  @override
  State<DidaDiaryEditorPage> createState() => _DidaDiaryEditorPageState();
}

class _DidaDiaryEditorPageState extends State<DidaDiaryEditorPage> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _content = TextEditingController();
  final TextEditingController _categories = TextEditingController();
  final TextEditingController _tags = TextEditingController();
  late String _date;
  late bool _isMarkdown;
  bool _saving = false;
  bool _deleting = false;
  bool _preview = false;
  String? _error;

  DidaDiaryStore get _store => DidaDiaryStore.instance;

  bool get _isEdit => widget.entry != null;

  @override
  void initState() {
    super.initState();
    // 正文输入时实时刷新字数统计与 AI 润色按钮可用态。
    _content.addListener(_onContentChanged);
    final entry = widget.entry;
    if (entry != null) {
      // 与网页版 EditorPage 一致：标题原样回填，不做「无题」特判。
      _title.text = entry.title;
      _content.text = entry.content;
      _categories.text = entry.categories.join('，');
      _tags.text = entry.tags.join('，');
      _date = entry.date.isNotEmpty ? entry.date : _today();
      _isMarkdown = entry.isMarkdown;
    } else {
      _date = _today();
      _isMarkdown = false;
    }
  }

  void _onContentChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _content.removeListener(_onContentChanged);
    _title.dispose();
    _content.dispose();
    _categories.dispose();
    _tags.dispose();
    super.dispose();
  }

  static String _today() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
  }

  List<String> _split(String raw) {
    return raw
        .split(RegExp(r'[,，、\s]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
  }

  Future<void> _pickDate() async {
    final parsed = DateTime.tryParse(_date);
    final picked = await showDatePicker(
      context: context,
      initialDate: parsed ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _date = '${picked.year.toString().padLeft(4, '0')}-'
          '${picked.month.toString().padLeft(2, '0')}-'
          '${picked.day.toString().padLeft(2, '0')}';
    });
  }

  Future<void> _save() async {
    final content = _content.text.trim();
    final title = _title.text.trim();
    if (title.isEmpty && content.isEmpty) {
      setState(() => _error = '写点什么再保存吧');
      return;
    }
    final api = _store.api;
    if (api == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final payload = <String, dynamic>{
      'title': title.isEmpty ? DiaryEntry.defaultTitle(_date) : title,
      'content': content,
      'isMarkdown': _isMarkdown,
      'tags': _split(_tags.text),
      'categories': _split(_categories.text),
      'date': _date,
      'isLocked': true,
    };
    try {
      if (_isEdit) {
        await api.updateDiary(widget.entry!.id, payload);
      } else {
        await api.createDiary(
          title: payload['title'] as String,
          content: payload['content'] as String,
          isMarkdown: _isMarkdown,
          tags: payload['tags'] as List<String>,
          categories: payload['categories'] as List<String>,
          date: _date,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } on DidaDiaryApiException catch (e) {
      if (e.isUnauthorized) {
        widget.onUnauthorized();
      } else if (mounted) {
        setState(() => _error = e.message);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => RzDialog(
        title: Text(
          '删除这篇日记？',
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
            child: Text('取消',
                style: TextStyle(fontSize: 13, color: AppTheme.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              '删除',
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
    if (ok != true) return;
    final api = _store.api;
    if (api == null) return;
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await api.deleteDiary(widget.entry!.id);
      if (mounted) Navigator.of(context).pop(true);
    } on DidaDiaryApiException catch (e) {
      if (e.isUnauthorized) {
        widget.onUnauthorized();
      } else if (mounted) {
        setState(() => _error = e.message);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      title: _isEdit ? '编辑日记' : '写日记',
      eyebrow: 'DIDA DIARY',
      caption: _date,
      actions: [
        // 长文不必滚到底也能随手保存，与底部主按钮等价。
        // 保存与删除各自显示独立 loading，互不干扰。
        _EditorHeaderButton(
          icon: Icons.check_rounded,
          tooltip: '保存日记',
          color: AppTheme.primary,
          loading: _saving,
          onTap: _saving || _deleting ? null : _save,
        ),
        if (_isEdit) ...[
          const SizedBox(width: 8),
          _EditorHeaderButton(
            icon: Icons.delete_outline_rounded,
            tooltip: '删除日记',
            color: AppTheme.error,
            loading: _deleting,
            onTap: _deleting || _saving ? null : _confirmDelete,
          ),
        ],
      ],
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DidaTextField(
                  controller: _title,
                  label: '标题',
                  hint: '留空则自动命名为「${DiaryEntry.defaultTitle(_date)}」',
                ),
                const SizedBox(height: 14),
                _buildDateRow(),
                const SizedBox(height: 16),
                _buildContentToolbar(),
                const SizedBox(height: 8),
                if (_preview)
                  Container(
                    width: double.infinity,
                    // 给预览区一个最小高度，切换编辑/预览时页面不会明显跳动。
                    constraints: const BoxConstraints(minHeight: 210),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceAlt,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.hairline),
                    ),
                    child: DidaMarkdownView(markdown: _content.text),
                  )
                else
                  DidaTextField(
                    controller: _content,
                    label: '正文',
                    hint: '写下此刻的心情…（可换行，支持 Markdown）',
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    minLines: 8,
                    maxLines: null,
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.text_format_rounded,
                        size: 15, color: AppTheme.muted),
                    const SizedBox(width: 6),
                    Text(
                      'Markdown 格式',
                      style: TextStyle(fontSize: 12, color: AppTheme.inkSoft),
                    ),
                    const Spacer(),
                    Switch(
                      value: _isMarkdown,
                      onChanged: (v) => setState(() => _isMarkdown = v),
                      activeColor: AppTheme.primary,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                DidaTextField(
                  controller: _categories,
                  label: '分类',
                  hint: '多个用逗号分隔，例如 生活，随笔',
                ),
                const SizedBox(height: 14),
                DidaTextField(
                  controller: _tags,
                  label: '标签',
                  hint: '多个用逗号分隔，例如 心情，旅行',
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  RzInfoNote(text: _error!, tone: RzNoteTone.warn),
                ],
                const SizedBox(height: 18),
                DidaPrimaryButton(
                  label: _isEdit ? '保存修改' : '保存日记',
                  // 删除时底部保存按钮只禁用、不转圈，避免误以为在保存。
                  loading: _saving,
                  onPressed: _saving || _deleting ? null : _save,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 正文区工具条：AI 润色 + Markdown 预览切换（V2）。
  Widget _buildContentToolbar() {
    return Row(
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2),
          child: Text(
            '正文',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppTheme.inkSoft,
            ),
          ),
        ),
        const Spacer(),
        if (_content.text.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              '${_content.text.trim().length} 字',
              style: TextStyle(fontSize: 11, color: AppTheme.faint),
            ),
          ),
        _toolButton(
          icon: Icons.auto_awesome_rounded,
          label: 'AI 润色',
          highlight: true,
          enabled: _content.text.trim().isNotEmpty,
          onTap: _openPolish,
        ),
        const SizedBox(width: 6),
        _toolButton(
          icon: _preview ? Icons.edit_note_rounded : Icons.visibility_outlined,
          label: _preview ? '继续编辑' : '预览',
          onTap: () => setState(() => _preview = !_preview),
        ),
      ],
    );
  }

  Widget _toolButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool highlight = false,
    bool enabled = true,
  }) {
    final color = !enabled
        ? AppTheme.faint
        : highlight
            ? AppTheme.primary
            : AppTheme.muted;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: enabled ? onTap : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: enabled
              ? (highlight ? AppTheme.primaryWash : AppTheme.surfaceAlt)
              : AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openPolish() async {
    final api = _store.api;
    if (api == null) return;
    await showDidaPolishSheet(
      context,
      content: _content.text,
      api: api,
      onApply: (polished) {
        setState(() {
          _content.text = polished;
          _preview = false;
          _error = null;
        });
      },
      onUnauthorized: widget.onUnauthorized,
    );
  }

  Widget _buildDateRow() {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: _pickDate,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(Icons.calendar_today_outlined,
                size: 16, color: AppTheme.primary),
            const SizedBox(width: 8),
            Text(
              '日期',
              style: TextStyle(fontSize: 12, color: AppTheme.inkSoft),
            ),
            const Spacer(),
            Text(
              _date,
              style: TextStyle(
                fontFamily: AppTheme.mono,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 17, color: AppTheme.faint),
          ],
        ),
      ),
    );
  }
}

/// 编辑页顶部操作按钮：与 RzHeaderButton 同款外观，支持各自独立的 loading 指示。
class _EditorHeaderButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final Color color;
  final bool loading;

  const _EditorHeaderButton({
    Key? key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    required this.color,
    this.loading = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: AppTheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: AppTheme.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 38,
            height: 38,
            child: loading
                ? Center(
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: color,
                      ),
                    ),
                  )
                : Icon(
                    icon,
                    size: 19,
                    color: enabled ? color : AppTheme.faint,
                  ),
          ),
        ),
      ),
    );
  }
}
