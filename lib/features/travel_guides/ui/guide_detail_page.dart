import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/guide_models.dart';
import '../data/guide_store.dart';
import 'guide_image_preview_page.dart';
import 'guide_paste_page.dart';
import 'guide_rename_dialog.dart';
import 'guide_section_editor_page.dart';
import 'guide_sync_page.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 攻略详情：按节展示（地点 + 描述），长按拖动排序，
/// 可再粘贴文本追加、手动加一节、编辑/删除、导出成图片、重命名/删除攻略。
class GuideDetailPage extends StatefulWidget {
  final String guideId;

  const GuideDetailPage({Key? key, required this.guideId}) : super(key: key);

  @override
  State<GuideDetailPage> createState() => _GuideDetailPageState();
}

class _GuideDetailPageState extends State<GuideDetailPage> {
  final TravelGuideStore _store = TravelGuideStore.instance;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _store.ensureLoaded();
    if (!mounted) return;
    setState(() => _ready = true);
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
      );
  }

  Future<void> _pasteAdd() async {
    final ok = await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GuidePastePage(guideId: widget.guideId),
      ),
    );
    if (ok == true && mounted) _toast('已添加到攻略末尾');
  }

  Future<void> _addSection() async {
    final result = await Navigator.of(context).push<GuideSectionEditResult>(
      MaterialPageRoute(
        builder: (_) => const GuideSectionEditorPage(
          pageTitle: '添加一节',
          confirmLabel: '添加',
        ),
      ),
    );
    final section = result?.section;
    if (!mounted || section == null) return;
    await _store.addSections(widget.guideId, <GuideSection>[section]);
  }

  Future<void> _editSection(GuideSection section) async {
    final result = await Navigator.of(context).push<GuideSectionEditResult>(
      MaterialPageRoute(
        builder: (_) => GuideSectionEditorPage(
          section: section,
          pageTitle: '编辑地点',
          confirmLabel: '保存',
          allowDelete: true,
        ),
      ),
    );
    if (!mounted || result == null) return;
    if (result.deleted) {
      await _deleteSection(section.id);
      return;
    }
    if (result.section != null) {
      await _store.updateSection(widget.guideId, result.section!);
    }
  }

  Future<void> _deleteSection(String sectionId) async {
    final guide = _store.guideById(widget.guideId);
    if (guide == null) return;
    var index = -1;
    for (var i = 0; i < guide.sections.length; i++) {
      if (guide.sections[i].id == sectionId) {
        index = i;
        break;
      }
    }
    if (index < 0) return;
    final removed = await _store.deleteSection(widget.guideId, sectionId);
    if (removed == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已删除「${removed.name}」'),
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () {
              _store.insertSection(widget.guideId, index, removed);
            },
          ),
        ),
      );
  }

  Future<void> _rename() async {
    final guide = _store.guideById(widget.guideId);
    if (guide == null) return;
    final name = await showGuideRenameDialog(
      context,
      initialTitle: guide.title,
    );
    if (name == null || name.trim().isEmpty) return;
    await _store.renameGuide(widget.guideId, name);
  }

  Future<void> _deleteGuide() async {
    final guide = _store.guideById(widget.guideId);
    if (guide == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: const Text('删除这份攻略？'),
        content: Text(
          '「${guide.title}」和其中的 ${guide.sections.length} 节会被删除，删除后无法恢复；已经备份到云端的文件不会自动删除。',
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
    if (ok != true) return;
    await _store.deleteGuide(widget.guideId);
    if (!mounted) return;
    // 带结果返回，让上一页（首页）能弹出「撤销」提示条。
    Navigator.of(context).pop(true);
  }

  /// 把当前攻略拼成纯文本复制到剪贴板，方便直接粘贴发给同行的人。
  Future<void> _copyText() async {
    final guide = _store.guideById(widget.guideId);
    if (guide == null) return;
    if (guide.sections.isEmpty) {
      _toast('攻略里还没有地点，先添加一节再复制');
      return;
    }
    final b = StringBuffer(guide.title);
    for (var i = 0; i < guide.sections.length; i++) {
      final s = guide.sections[i];
      b.write('\n${i + 1}. ${s.name}');
      final desc = s.description.trim();
      if (desc.isNotEmpty) b.write('\n$desc');
    }
    await Clipboard.setData(ClipboardData(text: b.toString()));
    if (mounted) _toast('已复制攻略文字，可直接粘贴发给同行的人');
  }

  Future<void> _exportImage() async {
    final guide = _store.guideById(widget.guideId);
    if (guide == null) return;
    if (guide.sections.isEmpty) {
      _toast('先添加至少一节地点再导出图片');
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GuideImagePreviewPage(guideId: widget.guideId),
      ),
    );
  }

  Future<void> _openSync() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const GuideSyncPage()),
    );
  }

  Future<void> _onMenu(String action) async {
    switch (action) {
      case 'rename':
        await _rename();
        break;
      case 'copy':
        await _copyText();
        break;
      case 'sync':
        await _openSync();
        break;
      case 'delete':
        await _deleteGuide();
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _store,
      builder: (context, _) {
        final guide = _store.guideById(widget.guideId);
        final sections = guide?.sections ?? const <GuideSection>[];
        return RzScaffold(
          eyebrow: '行迹攻略',
          title: guide?.title ?? '攻略',
          caption: guide == null
              ? ''
              : sections.isEmpty
                  ? '还没有地点，点下方按钮添加'
                  : '共 ${sections.length} 节 · 长按卡片拖动排序',
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: RzHeaderButton(
                icon: Icons.image_outlined,
                tooltip: '导出成图片',
                onTap: guide == null ? null : _exportImage,
              ),
            ),
            _DetailMenu(enabled: guide != null, onSelected: _onMenu),
          ],
          bottomNavigationBar: guide == null
              ? null
              : SafeArea(
                  top: false,
                  minimum: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(46),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: _pasteAdd,
                          icon:
                              const Icon(Icons.content_paste_rounded, size: 17),
                          label: const Text('粘贴文本添加'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size.fromHeight(46),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: _addSection,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('添加一节'),
                        ),
                      ),
                    ],
                  ),
                ),
          body: !_ready
              ? const Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : guide == null
                  ? const Center(
                      child: RzEmptyState(
                        icon: Icons.map_outlined,
                        title: '这份攻略已不存在',
                        hint: '它可能已在其他页面被删除，返回首页看看其他攻略吧。',
                      ),
                    )
                  : sections.isEmpty
                      ? ListView(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                          children: const [
                            SizedBox(height: 26),
                            RzEmptyState(
                              icon: Icons.map_outlined,
                              title: '还没有地点',
                              hint:
                                  '点下方「添加一节」手动添加，或点「粘贴文本添加」\n把整段攻略文字点选着拆成一节节。',
                            ),
                          ],
                        )
                      : ReorderableListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                          itemCount: sections.length,
                          onReorder: (oldIndex, newIndex) {
                            HapticFeedback.selectionClick();
                            _store.reorderSections(
                              widget.guideId,
                              oldIndex,
                              newIndex,
                            );
                          },
                          proxyDecorator: (child, index, animation) => Material(
                            color: Colors.transparent,
                            elevation: 4,
                            borderRadius: BorderRadius.circular(14),
                            child: child,
                          ),
                          itemBuilder: (context, index) {
                            final section = sections[index];
                            return Padding(
                              key: ValueKey('guide-section-${section.id}'),
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _SectionCard(
                                index: index,
                                section: section,
                                onTap: () => _editSection(section),
                                onDelete: () => _deleteSection(section.id),
                              ),
                            );
                          },
                        ),
        );
      },
    );
  }
}

class _SectionCard extends StatelessWidget {
  final int index;
  final GuideSection section;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  const _SectionCard({
    Key? key,
    required this.index,
    required this.section,
    this.onTap,
    this.onDelete,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final desc = section.description.trim();
    return RzSheet(
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppTheme.primaryWash,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${index + 1}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.primary,
                      fontFeatures: AppTheme.tabular,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          section.name,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.ink,
                            height: 1.35,
                            letterSpacing: -0.1,
                          ),
                        ),
                        if (desc.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            desc,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.55,
                              color: AppTheme.muted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Icon(
                  Icons.drag_indicator_rounded,
                  size: 17,
                  color: AppTheme.faint,
                ),
                IconButton(
                  tooltip: '删除这一节',
                  onPressed: onDelete,
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: AppTheme.faint,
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

class _DetailMenu extends StatelessWidget {
  final bool enabled;
  final ValueChanged<String> onSelected;

  const _DetailMenu({
    Key? key,
    required this.enabled,
    required this.onSelected,
  }) : super(key: key);

  PopupMenuItem<String> _item(
    String value,
    IconData icon,
    String label,
    Color color,
  ) {
    return PopupMenuItem<String>(
      value: value,
      height: 40,
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 9),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fg = enabled ? AppTheme.ink : AppTheme.faint;
    return PopupMenuButton<String>(
      tooltip: '更多',
      enabled: enabled,
      padding: EdgeInsets.zero,
      offset: const Offset(0, 42),
      color: AppTheme.surface,
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppTheme.hairline),
      ),
      onSelected: onSelected,
      itemBuilder: (ctx) => [
        _item('rename', Icons.edit_outlined, '重命名攻略', AppTheme.ink),
        _item('copy', Icons.copy_all_rounded, '复制攻略文字', AppTheme.ink),
        _item('sync', Icons.cloud_outlined, '云同步与备份', AppTheme.ink),
        const PopupMenuDivider(height: 6),
        _item('delete', Icons.delete_outline_rounded, '删除攻略', AppTheme.error),
      ],
      child: Container(
        width: 38,
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.hairline),
        ),
        child: Icon(Icons.more_horiz_rounded, size: 19, color: fg),
      ),
    );
  }
}
