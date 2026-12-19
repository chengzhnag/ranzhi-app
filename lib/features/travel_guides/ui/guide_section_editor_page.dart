import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/guide_models.dart';

/// 单节编辑页的返回结果：保存返回 [section]，删除返回 [deleted] = true。
class GuideSectionEditResult {
  final GuideSection? section;
  final bool deleted;

  const GuideSectionEditResult({
    this.section,
    this.deleted = false,
  });
}

/// 编辑一节「地点 + 描述」：新增、修改、粘贴拆节时都用这一页。
class GuideSectionEditorPage extends StatefulWidget {
  final GuideSection? section;
  final String pageTitle;
  final String confirmLabel;
  final bool allowDelete;

  const GuideSectionEditorPage({
    Key? key,
    this.section,
    this.pageTitle = '编辑地点',
    this.confirmLabel = '保存',
    this.allowDelete = false,
  }) : super(key: key);

  @override
  State<GuideSectionEditorPage> createState() => _GuideSectionEditorPageState();
}

class _GuideSectionEditorPageState extends State<GuideSectionEditorPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late final FocusNode _descFocus;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.section?.name ?? '');
    _descCtrl = TextEditingController(text: widget.section?.description ?? '');
    _descFocus = FocusNode();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _descFocus.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
      );
  }

  void _save() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      _toast('请填写地点名称');
      return;
    }
    final existing = widget.section;
    final id = (existing != null && existing.id.trim().isNotEmpty)
        ? existing.id
        : newGuideId('s');
    Navigator.of(context).pop(
      GuideSectionEditResult(
        section: GuideSection(
          id: id,
          name: name,
          description: _descCtrl.text.trim(),
        ),
      ),
    );
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这一节？'),
        content: Text(
          '「${_nameCtrl.text.trim().isEmpty ? '未命名地点' : _nameCtrl.text.trim()}」会从攻略里移除，删除后可在提示条里撤销。',
        ),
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
    if (ok != true || !mounted) return;
    Navigator.of(context).pop(const GuideSectionEditResult(deleted: true));
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '旅游攻略DIY',
      title: widget.pageTitle,
      caption: '名称是这一站的名字，描述写想去的原因、怎么玩、注意事项都可以',
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                const RzSectionTitle(
                  title: '地点名称',
                  subtitle: '必填，例如「西湖断桥」「京都清水寺」',
                ),
                TextField(
                  controller: _nameCtrl,
                  textInputAction: TextInputAction.next,
                  maxLength: 40,
                  decoration: const InputDecoration(
                    hintText: '这一站叫什么',
                    counterText: '',
                  ),
                  onSubmitted: (_) {
                    FocusScope.of(context).requestFocus(_descFocus);
                  },
                ),
                const SizedBox(height: 16),
                const RzSectionTitle(
                  title: '描述',
                  subtitle: '选填：想去的理由、路线、时间、避坑提醒等',
                ),
                TextField(
                  controller: _descCtrl,
                  focusNode: _descFocus,
                  minLines: 6,
                  maxLines: null,
                  keyboardType: TextInputType.multiline,
                  decoration: const InputDecoration(
                    hintText: '写点这一站的说明（可留空）',
                  ),
                ),
                const SizedBox(height: 16),
                const RzInfoNote(
                  tone: RzNoteTone.neutral,
                  text: '保存后会出现在攻略的节列表里，可以在详情页长按拖动调整顺序。',
                ),
              ],
            ),
          ),
          // 操作区跟随键盘上移，输入描述时也能直接点保存。
          Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            decoration: BoxDecoration(
              color: AppTheme.background,
              border: Border(
                top: BorderSide(color: AppTheme.hairline),
              ),
            ),
            child: Row(
              children: [
                if (widget.allowDelete) ...[
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 46),
                      primary: AppTheme.error,
                      side: BorderSide(
                        color: AppTheme.error.withOpacity(0.35),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _delete,
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: const Text('删除'),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _save,
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(widget.confirmLabel),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
