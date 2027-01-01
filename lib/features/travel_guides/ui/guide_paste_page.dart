import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/guide_models.dart';
import '../data/guide_store.dart';
import '../data/guide_text_exploder.dart';
import 'guide_detail_page.dart';
import 'guide_section_sheet.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 粘贴拆分页：整段粘贴攻略原文后「爆炸」成一小块一小块，
/// 点选或左右滑过选中想去的一段，拆成一节（地点名称 + 描述）。
///  - [guideId] 为 null：新建一份攻略（保存后进入详情页）；
///  - [guideId] 不为 null：把拆出的节追加到这份已有攻略末尾。
class GuidePastePage extends StatefulWidget {
  final String? guideId;

  const GuidePastePage({Key? key, this.guideId}) : super(key: key);

  @override
  State<GuidePastePage> createState() => _GuidePastePageState();
}

class _GuidePastePageState extends State<GuidePastePage> {
  final TravelGuideStore _store = TravelGuideStore.instance;
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _textCtrl = TextEditingController();
  final FocusNode _textFocus = FocusNode();
  final List<GuideSection> _draft = <GuideSection>[];

  /// true：显示原文输入框（粘贴/编辑）；false：显示爆炸后的可选小块。
  bool _rawEditing = true;
  bool _hasText = false;
  bool _saving = false;

  List<GuideTextBlock> _blocks = <GuideTextBlock>[];
  List<GlobalKey> _blockKeys = <GlobalKey>[];
  final Set<int> _selected = <int>{};

  // 按住左右滑过连选时的状态。
  Set<int> _dragBase = <int>{};
  int? _dragAnchor;

  bool get _isAppend => widget.guideId != null;

  @override
  void initState() {
    super.initState();
    _textCtrl.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _textCtrl.removeListener(_onTextChanged);
    _titleCtrl.dispose();
    _textCtrl.dispose();
    _textFocus.dispose();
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

  void _onTextChanged() {
    final hasText = _textCtrl.text.trim().isNotEmpty;
    if (hasText != _hasText && mounted) {
      setState(() => _hasText = hasText);
    }
  }

  /// 重新把原文爆炸成小块，并清空当前选择。
  void _rebuildBlocks() {
    final blocks = explodeGuideText(_textCtrl.text);
    _blocks = blocks;
    _blockKeys = List<GlobalKey>.generate(blocks.length, (_) => GlobalKey());
    _selected.clear();
    _dragBase = <int>{};
    _dragAnchor = null;
  }

  void _startExplode() {
    if (_saving) return;
    if (_textCtrl.text.trim().isEmpty) {
      _toast('先粘贴或输入攻略原文');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _rebuildBlocks();
      _rawEditing = false;
    });
  }

  void _editRaw() {
    setState(() => _rawEditing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _textFocus.requestFocus();
    });
  }

  int get _selectedChars {
    var count = 0;
    for (final index in _selected) {
      if (index >= 0 && index < _blocks.length) {
        count += _blocks[index].text.trim().length;
      }
    }
    return count;
  }

  List<GuideTextBlock> get _selectedBlocksInOrder {
    final list = <GuideTextBlock>[];
    for (final index in _selected) {
      if (index >= 0 && index < _blocks.length) list.add(_blocks[index]);
    }
    list.sort((a, b) => a.start.compareTo(b.start));
    return list;
  }

  void _toggleBlock(int index) {
    if (_saving) return;
    setState(() {
      if (!_selected.add(index)) _selected.remove(index);
    });
    HapticFeedback.selectionClick();
  }

  /// 根据屏幕坐标找到手指压在哪个小块上（用于左右滑过连选）。
  int? _blockAt(Offset globalPosition) {
    for (var i = 0; i < _blockKeys.length; i++) {
      final ctx = _blockKeys[i].currentContext;
      final box = ctx?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (rect.contains(globalPosition)) return i;
    }
    return null;
  }

  void _onDragStart(DragStartDetails details) {
    final index = _blockAt(details.globalPosition);
    if (index == null) {
      _dragAnchor = null;
      return;
    }
    _dragAnchor = index;
    _dragBase = Set<int>.from(_selected);
    setState(() {
      _selected
        ..clear()
        ..addAll(_dragBase)
        ..add(index);
    });
    HapticFeedback.selectionClick();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final anchor = _dragAnchor;
    if (anchor == null) return;
    final index = _blockAt(details.globalPosition);
    if (index == null) return;
    final from = anchor < index ? anchor : index;
    final to = anchor < index ? index : anchor;
    setState(() {
      _selected
        ..clear()
        ..addAll(_dragBase);
      for (var i = from; i <= to; i++) {
        _selected.add(i);
      }
    });
  }

  void _onDragEnd() {
    _dragAnchor = null;
    _dragBase = <int>{};
  }

  Future<void> _splitSelected() async {
    if (_saving) return;
    final blocks = _selectedBlocksInOrder;
    if (blocks.isEmpty) {
      _toast('先点选或滑过想拆出的文字');
      return;
    }
    final selectedRaw = blocks.map((b) => b.text).join('\n');
    final defaults = deriveSectionFromSelection(selectedRaw);
    final defaultName = defaults['name'] ?? '';
    if (defaultName.isEmpty) {
      _toast('所选内容为空，请重新选择');
      return;
    }
    FocusScope.of(context).unfocus();
    final result = await showGuideSectionSheet(
      context,
      section: GuideSection(
        id: newGuideId('s'),
        name: defaultName,
        description: defaults['description'] ?? '',
      ),
      title: '拆出一节',
      confirmLabel: '拆出此节',
    );
    if (!mounted) return;
    final section = result?.section;
    if (section == null) return;

    // 把选中的块从原文里移走，剩下的内容继续以小块形式展示，方便接着选。
    final next = removeGuideBlocks(_textCtrl.text, blocks);
    _textCtrl.value = TextEditingValue(
      text: next,
      selection: const TextSelection.collapsed(offset: 0),
    );
    setState(() {
      _draft.add(section);
      _rebuildBlocks();
      // 原文全部拆完时回到输入态，方便继续粘贴新文本。
      if (next.trim().isEmpty) _rawEditing = true;
    });
    HapticFeedback.selectionClick();
  }

  Future<void> _addManualSection() async {
    FocusScope.of(context).unfocus();
    final result = await showGuideSectionSheet(
      context,
      title: '添加一节',
      confirmLabel: '添加',
    );
    final section = result?.section;
    if (!mounted || section == null) return;
    setState(() => _draft.add(section));
  }

  Future<void> _editDraft(int index) async {
    if (index < 0 || index >= _draft.length) return;
    FocusScope.of(context).unfocus();
    final current = _draft[index];
    final result = await showGuideSectionSheet(
      context,
      section: current,
      title: '编辑地点',
      confirmLabel: '保存',
    );
    final section = result?.section;
    if (!mounted || section == null) return;
    setState(() => _draft[index] = section);
  }

  /// 从系统剪贴板读取文字，插入到光标处后立刻爆炸分段。
  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final clip = data?.text ?? '';
    if (clip.trim().isEmpty) {
      _toast('剪贴板里没有可粘贴的文字');
      return;
    }
    final cur = _textCtrl.text;
    final sel = _textCtrl.selection;
    final start = sel.isValid ? sel.start.clamp(0, cur.length) : cur.length;
    final end = sel.isValid ? sel.end.clamp(0, cur.length) : cur.length;
    final next = cur.replaceRange(start, end, clip);
    _textCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    FocusScope.of(context).unfocus();
    setState(() {
      _rebuildBlocks();
      _rawEditing = false;
    });
    _toast('已粘贴并分段，点选或滑过想去的一段');
  }

  /// 清空原文，附带撤销，避免误点丢失粘贴好的长攻略。
  void _clearRawText() {
    final oldText = _textCtrl.text;
    if (oldText.isEmpty) return;
    _textCtrl.value = const TextEditingValue(
      text: '',
      selection: TextSelection.collapsed(offset: 0),
    );
    setState(() {
      _rawEditing = true;
      _rebuildBlocks();
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('已清空原文'),
          duration: const Duration(seconds: 3),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () {
              if (!mounted) return;
              _textCtrl.value = TextEditingValue(
                text: oldText,
                selection: const TextSelection.collapsed(offset: 0),
              );
            },
          ),
        ),
      );
  }

  void _removeDraft(int index) {
    if (index < 0 || index >= _draft.length) return;
    final removed = _draft.removeAt(index);
    setState(() {});
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已移除「${removed.name}」'),
          duration: const Duration(seconds: 3),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () {
              if (!mounted) return;
              setState(() {
                final at = index.clamp(0, _draft.length);
                _draft.insert(at, removed);
              });
            },
          ),
        ),
      );
  }

  /// 离开前提醒：已拆出的节和没拆完的原文都不会保存。
  Future<bool> _handleWillPop() async {
    if (_saving) return false;
    final hasDraft = _draft.isNotEmpty;
    final hasRemaining = _textCtrl.text.trim().isNotEmpty;
    if (!hasDraft && !hasRemaining) return true;
    final String content;
    if (hasDraft && hasRemaining) {
      content = '已拆出的 ${_draft.length} 节和还没拆完的原文都不会保存，确定离开吗？';
    } else if (hasDraft) {
      content = '已拆出的 ${_draft.length} 节还没有保存，确定离开吗？';
    } else {
      content = '粘贴的原文还没拆成节，返回后不会保留，确定离开吗？';
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: const Text('离开这次拆节？'),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('继续编辑'),
          ),
          TextButton(
            style: TextButton.styleFrom(primary: AppTheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('离开'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<bool> _confirmDiscardRemaining(int remainingChars) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: const Text('还有未拆出的文字'),
        content: Text(
          '原文里还有 $remainingChars 个字没有拆出，保存后这些文字不会保留。要继续保存吗？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('返回检查'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('仍然保存'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_draft.isEmpty) {
      _toast('至少拆出一节再保存');
      return;
    }
    FocusScope.of(context).unfocus();
    final remaining = _textCtrl.text.trim();
    if (remaining.isNotEmpty) {
      final ok = await _confirmDiscardRemaining(remaining.length);
      if (!ok || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      if (_isAppend) {
        await _store.addSections(widget.guideId!, _draft);
        if (!mounted) return;
        Navigator.of(context).pop(true);
      } else {
        final now = DateTime.now();
        final rawTitle = _titleCtrl.text.trim();
        final title =
            rawTitle.isEmpty ? '我的攻略 ${now.month}-${now.day}' : rawTitle;
        final guide = await _store.createGuide(
          title: title,
          sections: _draft,
        );
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => GuideDetailPage(guideId: guide.id),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast('保存失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final appendGuide = _isAppend ? _store.guideById(widget.guideId!) : null;
    final blockMode = !_rawEditing;
    final hasSelection = blockMode && _selected.isNotEmpty;
    final rawActive = _rawEditing && _hasText;
    final bool actionActive = hasSelection || rawActive;
    final String actionLabel;
    if (_rawEditing) {
      actionLabel = _hasText ? '分段选择，点选想去的一段' : '先粘贴攻略原文';
    } else if (hasSelection) {
      actionLabel = '拆成这一节（已选 $_selectedChars 字）';
    } else {
      actionLabel = '点选或左右滑过想拆出的文字';
    }
    return WillPopScope(
      onWillPop: _handleWillPop,
      child: RzScaffold(
        eyebrow: '行迹攻略',
        title: _isAppend ? '继续添加地点' : '粘贴攻略文本',
        caption: _isAppend
            ? '已有 ${appendGuide?.sections.length ?? 0} 节 · 拆出的节会追加到「${appendGuide?.title ?? '攻略'}」末尾'
            : '整段粘贴文字，点选想去的部分拆成一节节',
        body: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                children: [
                  if (!_isAppend) ...[
                    const RzSectionTitle(
                      title: '攻略名称',
                      subtitle: '可留空，默认用「我的攻略 + 日期」',
                    ),
                    TextField(
                      controller: _titleCtrl,
                      maxLength: 40,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        hintText: '给这份攻略起个名字',
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  const RzInfoNote(
                    tone: RzNoteTone.accent,
                    text:
                        '粘贴攻略原文后点下方「分段选择」，文字会分成一小段一小段；点一下选中想去的地方，按住左右滑过可以连选，再点「拆成这一节」确认名称和描述。',
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: RzSectionTitle(
                          title: '攻略原文',
                          subtitle: _rawEditing
                              ? 'AI 生成的、网上找的攻略都可以直接整段粘贴'
                              : '分成了 ${_blocks.length} 段 · 点一下选中，按住左右滑过可连选',
                        ),
                      ),
                      if (_rawEditing)
                        TextButton.icon(
                          onPressed: _saving
                              ? null
                              : (_hasText
                                  ? _clearRawText
                                  : _pasteFromClipboard),
                          icon: Icon(
                            _hasText
                                ? Icons.clear_all_rounded
                                : Icons.content_paste_rounded,
                            size: 17,
                          ),
                          label: Text(_hasText ? '清空' : '粘贴剪贴板'),
                        )
                      else
                        TextButton.icon(
                          onPressed: _saving ? null : _editRaw,
                          icon: const Icon(Icons.edit_outlined, size: 16),
                          label: const Text('编辑原文'),
                        ),
                    ],
                  ),
                  if (_rawEditing)
                    TextField(
                      controller: _textCtrl,
                      focusNode: _textFocus,
                      minLines: 8,
                      maxLines: null,
                      keyboardType: TextInputType.multiline,
                      decoration: const InputDecoration(
                        hintText: '把攻略文字粘贴到这里，再点下方「分段选择」…',
                      ),
                    )
                  else
                    _buildBlocksArea(),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: RzSectionTitle(
                          title: '已拆出的节（${_draft.length}）',
                          subtitle: _draft.isEmpty
                              ? '拆出的地点会先放在这里，可点进去修改'
                              : '按拆出顺序排列，保存后可在详情页拖动排序',
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _saving ? null : _addManualSection,
                        icon: const Icon(Icons.add_rounded, size: 17),
                        label: const Text('手动新增'),
                      ),
                    ],
                  ),
                  if (_draft.isEmpty)
                    RzSheet(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 18,
                      ),
                      child: Row(
                        children: [
                          RzIconBadge(
                            icon: Icons.auto_awesome_rounded,
                            size: 34,
                            color: AppTheme.faint,
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Text(
                              _rawEditing
                                  ? '还没有拆出内容。先在上面的原文框粘贴攻略文字，再点下方「分段选择」。'
                                  : '还没有拆出内容。点选上面任一小块文字，再点下方「拆成这一节」。',
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.5,
                                color: AppTheme.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    for (var i = 0; i < _draft.length; i++) ...[
                      _DraftSectionCard(
                        index: i,
                        section: _draft[i],
                        onTap: _saving ? null : () => _editDraft(i),
                        onRemove: _saving ? null : () => _removeDraft(i),
                      ),
                      const SizedBox(height: 8),
                    ],
                ],
              ),
            ),
            // 操作区放在 body 内，键盘弹出时也会被顶在键盘上方。
            Container(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              decoration: BoxDecoration(
                color: AppTheme.background,
                border: Border(
                  top: BorderSide(color: AppTheme.hairline),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                      primary: actionActive ? AppTheme.primary : AppTheme.muted,
                      side: BorderSide(
                        color: actionActive
                            ? AppTheme.primary.withOpacity(0.55)
                            : AppTheme.hairlineStrong,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _saving
                        ? null
                        : (_rawEditing ? _startExplode : _splitSelected),
                    icon: Icon(
                      _rawEditing
                          ? Icons.auto_awesome_rounded
                          : Icons.content_cut_rounded,
                      size: 17,
                      color: actionActive ? AppTheme.primary : AppTheme.faint,
                    ),
                    label: Text(actionLabel),
                  ),
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(Colors.white),
                            ),
                          )
                        : const Icon(Icons.save_outlined, size: 18),
                    label: Text(
                      _saving ? '保存中…' : '保存攻略（已拆 ${_draft.length} 节）',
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

  /// 爆炸后的可选块区域：点一下选中/取消，按住左右滑过可连续选一段。
  Widget _buildBlocksArea() {
    if (_blocks.isEmpty) {
      return RzSheet(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const RzIconBadge(
                  icon: Icons.auto_awesome_rounded,
                  size: 34,
                  color: AppTheme.success,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    '原文已经全部拆完。可以保存这 ${_draft.length} 节，或继续粘贴新的攻略文本。',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.5,
                      color: AppTheme.muted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _saving ? null : _editRaw,
              icon: const Icon(Icons.content_paste_rounded, size: 17),
              label: const Text('粘贴 / 编辑原文'),
            ),
          ],
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _selected.isEmpty
                      ? '点一下小块即可选中，按住左右滑过可连选多块'
                      : '已选 ${_selected.length} 段 · $_selectedChars 字',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    fontWeight:
                        _selected.isEmpty ? FontWeight.w400 : FontWeight.w600,
                    color: _selected.isEmpty
                        ? AppTheme.muted
                        : AppTheme.primaryDeep,
                  ),
                ),
              ),
              if (_selected.isNotEmpty)
                TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => setState(_selected.clear),
                  child: const Text('取消选择'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          // 所有小块像「大爆炸」一样按阅读顺序流式排列，点选或左右滑过连选。
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            dragStartBehavior: DragStartBehavior.down,
            onHorizontalDragStart: _onDragStart,
            onHorizontalDragUpdate: _onDragUpdate,
            onHorizontalDragEnd: (_) => _onDragEnd(),
            onHorizontalDragCancel: _onDragEnd,
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < _blocks.length; i++) _buildBlockChip(i),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBlockChip(int index) {
    final block = _blocks[index];
    final selected = _selected.contains(index);
    return GestureDetector(
      key: _blockKeys[index],
      behavior: HitTestBehavior.opaque,
      onTap: () => _toggleBlock(index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? AppTheme.primary : AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? AppTheme.primary : AppTheme.hairline,
            width: 1,
          ),
        ),
        child: Text(
          block.text,
          style: TextStyle(
            fontSize: 13,
            height: 1.35,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? Colors.white : AppTheme.ink,
          ),
        ),
      ),
    );
  }
}

class _DraftSectionCard extends StatelessWidget {
  final int index;
  final GuideSection section;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  const _DraftSectionCard({
    Key? key,
    required this.index,
    required this.section,
    this.onTap,
    this.onRemove,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final desc = section.description.trim();
    return RzSheet(
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppTheme.primaryWash,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${index + 1}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primary,
                    fontFeatures: AppTheme.tabular,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      section.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                        height: 1.3,
                      ),
                    ),
                    if (desc.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        desc,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.45,
                          color: AppTheme.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: '移除这一节',
                onPressed: onRemove,
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: AppTheme.faint,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
