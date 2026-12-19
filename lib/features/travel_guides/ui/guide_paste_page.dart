import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/guide_models.dart';
import '../data/guide_store.dart';
import 'guide_detail_page.dart';
import 'guide_section_sheet.dart';

/// 粘贴拆分页：整段粘贴攻略原文，手动划线选中想去的一段，拆成一节。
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

  TextSelection? _lastSelection;
  String _lastText = '';
  int _selectedChars = 0;
  bool _hasText = false;
  bool _saving = false;

  bool get _isAppend => widget.guideId != null;

  @override
  void initState() {
    super.initState();
    _textCtrl.addListener(_onTextChanged);
    _lastText = _textCtrl.text;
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

  /// 记录最近一次有效的划线选区：点底部按钮时即使输入框失去焦点，也能拿到范围。
  void _onTextChanged() {
    final text = _textCtrl.text;
    if (text != _lastText) {
      _lastText = text;
      _lastSelection = null;
    }
    final sel = _textCtrl.selection;
    if (sel.isValid &&
        !sel.isCollapsed &&
        sel.start >= 0 &&
        sel.end > sel.start &&
        sel.end <= text.length) {
      _lastSelection = sel;
    }
    final active = _activeSelection();
    final count = active == null ? 0 : (active.end - active.start);
    final hasText = text.trim().isNotEmpty;
    var changed = false;
    if (count != _selectedChars) {
      _selectedChars = count;
      changed = true;
    }
    if (hasText != _hasText) {
      _hasText = hasText;
      changed = true;
    }
    if (changed && mounted) setState(() {});
  }

  TextSelection? _activeSelection() {
    final text = _textCtrl.text;
    final sel = _textCtrl.selection;
    if (sel.isValid &&
        !sel.isCollapsed &&
        sel.start >= 0 &&
        sel.end > sel.start &&
        sel.end <= text.length) {
      return sel;
    }
    final last = _lastSelection;
    if (last != null &&
        last.start >= 0 &&
        last.end > last.start &&
        last.end <= text.length) {
      return last;
    }
    return null;
  }

  Future<void> _splitSelection() async {
    if (_saving) return;
    final sel = _activeSelection();
    if (sel == null) {
      _toast('请先在原文里长按划线选中想去的一段文字');
      return;
    }
    final text = _textCtrl.text;
    final start = sel.start.clamp(0, text.length);
    final end = sel.end.clamp(0, text.length);
    if (end <= start) {
      _toast('请先划线选中一段文字');
      return;
    }
    final selectedRaw = text.substring(start, end);
    final defaults = deriveSectionFromSelection(selectedRaw);
    final defaultName = defaults['name'] ?? '';
    if (defaultName.isEmpty) {
      _toast('选中的内容为空，请重新选择');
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

    // 把选中的文字从原文框移走，剩下的内容可以继续划线拆节。
    final cur = _textCtrl.text;
    final s = start.clamp(0, cur.length);
    final e = end.clamp(0, cur.length);
    if (e > s) {
      var next = cur.substring(0, s) + cur.substring(e);
      // 去掉拆分位置附近多余的空行，阅读更清爽。
      next = next.replaceAll(RegExp(r'\n{3,}'), '\n\n');
      final offset = s.clamp(0, next.length);
      _textCtrl.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: offset),
      );
      _lastSelection = null;
    }
    setState(() {
      _draft.add(section);
      _selectedChars = 0;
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

  /// 从系统剪贴板读取文字，插入到光标处（没有光标则追加到末尾）。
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
      selection: TextSelection.collapsed(offset: start + clip.length),
    );
    _toast('已粘贴 ${clip.trim().length} 个字，长按划线即可拆节');
  }

  /// 清空原文，附带撤销，避免误点丢失粘贴好的长攻略。
  void _clearRawText() {
    final oldText = _textCtrl.text;
    if (oldText.isEmpty) return;
    _textCtrl.value = const TextEditingValue(
      text: '',
      selection: TextSelection.collapsed(offset: 0),
    );
    _lastSelection = null;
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
      builder: (ctx) => AlertDialog(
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

  Future<bool> _confirmDiscardRemaining(int remainingChars) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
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
    final hasSelection = _selectedChars > 0;
    return WillPopScope(
      onWillPop: _handleWillPop,
      child: RzScaffold(
        eyebrow: '旅游攻略DIY',
        title: _isAppend ? '继续添加地点' : '粘贴攻略文本',
        caption: _isAppend
            ? '已有 ${appendGuide?.sections.length ?? 0} 节 · 拆出的节会追加到「${appendGuide?.title ?? '攻略'}」末尾'
            : '整段粘贴文字，划线选中想去的部分拆成一节节',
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
                        '整段粘贴攻略文字后，长按划线选中想去的一段，点下方「拆成这一节」；确认后这段文字会从原文移走，剩下的可以继续划线拆节。',
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Expanded(
                        child: RzSectionTitle(
                          title: '攻略原文',
                          subtitle: 'AI 生成的、网上找的攻略都可以直接整段粘贴',
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _saving
                            ? null
                            : (_hasText ? _clearRawText : _pasteFromClipboard),
                        icon: Icon(
                          _hasText
                              ? Icons.clear_all_rounded
                              : Icons.content_paste_rounded,
                          size: 17,
                        ),
                        label: Text(_hasText ? '清空' : '粘贴剪贴板'),
                      ),
                    ],
                  ),
                  TextField(
                    controller: _textCtrl,
                    focusNode: _textFocus,
                    onTap: () {
                      // 单击重新放置光标时取消旧选区，底部按钮回到未选状态。
                      if (_lastSelection != null) {
                        _lastSelection = null;
                        if (mounted) setState(() => _selectedChars = 0);
                      }
                    },
                    minLines: 10,
                    maxLines: null,
                    keyboardType: TextInputType.multiline,
                    decoration: const InputDecoration(
                      hintText: '把攻略文字粘贴到这里，然后长按划线选择想去的一段…',
                    ),
                  ),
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
                          horizontal: 14, vertical: 18),
                      child: Row(
                        children: [
                          RzIconBadge(
                            icon: Icons.content_cut_rounded,
                            size: 34,
                            color: AppTheme.faint,
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Text(
                              '还没有拆出内容。在上面的原文里长按划线选中一段文字试试。',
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
            // 操作区放在 body 内，键盘弹出时也会被顶在键盘上方，方便划选后直接拆节。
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
                      primary: hasSelection ? AppTheme.primary : AppTheme.muted,
                      side: BorderSide(
                        color: hasSelection
                            ? AppTheme.primary.withOpacity(0.55)
                            : AppTheme.hairlineStrong,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _saving ? null : _splitSelection,
                    icon: Icon(
                      Icons.content_cut_rounded,
                      size: 17,
                      color: hasSelection ? AppTheme.primary : AppTheme.faint,
                    ),
                    label: Text(
                      hasSelection
                          ? '拆成这一节（已选 $_selectedChars 字）'
                          : '先在原文里划线选中一段文字',
                    ),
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
