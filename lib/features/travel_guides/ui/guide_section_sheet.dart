import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/guide_models.dart';

/// 从底部弹出的单节编辑面板：拆节、手动新增、修改草稿都走这里，
/// 不用离开当前页面，点选拆节的节奏更快、更连贯。
Future<GuideSectionEditResult?> showGuideSectionSheet(
  BuildContext context, {
  GuideSection? section,
  String title = '编辑地点',
  String confirmLabel = '保存',
}) {
  return showModalBottomSheet<GuideSectionEditResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (_) => _GuideSectionSheet(
      section: section,
      title: title,
      confirmLabel: confirmLabel,
    ),
  );
}

class _GuideSectionSheet extends StatefulWidget {
  final GuideSection? section;
  final String title;
  final String confirmLabel;

  const _GuideSectionSheet({
    Key? key,
    this.section,
    required this.title,
    required this.confirmLabel,
  }) : super(key: key);

  @override
  State<_GuideSectionSheet> createState() => _GuideSectionSheetState();
}

class _GuideSectionSheetState extends State<_GuideSectionSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  final FocusNode _descFocus = FocusNode();
  String? _error;

  @override
  void initState() {
    super.initState();
    final s = widget.section;
    _nameCtrl = TextEditingController(text: s?.name ?? '');
    _descCtrl = TextEditingController(text: s?.description ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _descFocus.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请填写地点名称');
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

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bottomInset = media.viewInsets.bottom;
    // 键盘弹出时按剩余可用高度限制面板高度，内容超出时在面板内部滚动。
    final maxHeight =
        ((media.size.height - bottomInset) * 0.9).clamp(220.0, 720.0);
    final isNew = widget.section == null;
    return RzTapToUnfocus(
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Container(
          constraints: BoxConstraints(maxHeight: maxHeight),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(height: 1, color: AppTheme.hairline),
                const SizedBox(height: 7),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppTheme.hairlineStrong,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 8, 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.title,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.ink,
                            letterSpacing: -0.1,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('取消'),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '地点名称',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.inkSoft,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _nameCtrl,
                          autofocus: isNew,
                          textInputAction: TextInputAction.next,
                          maxLength: 40,
                          decoration: InputDecoration(
                            hintText: '这一站叫什么，如「西湖断桥」',
                            counterText: '',
                            errorText: _error,
                          ),
                          onChanged: (_) {
                            if (_error != null) setState(() => _error = null);
                          },
                          onSubmitted: (_) =>
                              FocusScope.of(context).requestFocus(_descFocus),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          '描述（选填）',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.inkSoft,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _descCtrl,
                          focusNode: _descFocus,
                          minLines: 3,
                          maxLines: null,
                          keyboardType: TextInputType.multiline,
                          decoration: const InputDecoration(
                            hintText: '想去的理由、路线、时间、避坑提醒等，可留空',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _submit,
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(widget.confirmLabel),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
