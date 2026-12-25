import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/dida_diary_api.dart';
import '../data/dida_diary_models.dart';
import 'dida_diary_widgets.dart';

/// 自定义提示词的 3 个示例，与网页版一致，方便不懂提示词的用户直接套用。
const List<Map<String, String>> kDidaPolishExamples = <Map<String, String>>[
  <String, String>{
    'title': '古文言风格',
    'prompt':
        '你是一位古代文人。请用古文言的方式重写输入的内容，使用典雅的文言词汇和句式。根据语义适当添加换行符。仅输出重写后的内容，不要包含任何解释。',
  },
  <String, String>{
    'title': '科技术语风格',
    'prompt':
        '你是一位技术博客作者。请用专业的科技术语和现代表达重写输入的内容。根据语义适当添加换行符。仅输出重写后的内容，不要包含任何解释。',
  },
  <String, String>{
    'title': '儿童故事风格',
    'prompt':
        '你是一位儿童文学作家。请用简单有趣的语言重写输入的内容，让小朋友容易理解。根据语义适当添加换行符。仅输出重写后的内容，不要包含任何解释。',
  },
];

/// 打开 AI 润色底部抽屉（V2）。
/// 润色成功后点「应用」把结果回填到正文输入框。
Future<void> showDidaPolishSheet(
  BuildContext context, {
  required String content,
  required DidaDiaryApi api,
  required ValueChanged<String> onApply,
  required VoidCallback onUnauthorized,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (_) => DidaPolishSheet(
      content: content,
      api: api,
      onApply: onApply,
      onUnauthorized: onUnauthorized,
    ),
  );
}

class DidaPolishSheet extends StatefulWidget {
  final String content;
  final DidaDiaryApi api;
  final ValueChanged<String> onApply;
  final VoidCallback onUnauthorized;

  const DidaPolishSheet({
    Key? key,
    required this.content,
    required this.api,
    required this.onApply,
    required this.onUnauthorized,
  }) : super(key: key);

  @override
  State<DidaPolishSheet> createState() => _DidaPolishSheetState();
}

class _DidaPolishSheetState extends State<DidaPolishSheet> {
  bool _preset = true;
  bool _loadingStyles = true;
  bool _polishing = false;
  bool _showExamples = false;
  String? _stylesError;
  String? _error;
  List<PolishStyle> _styles = <PolishStyle>[];
  String _selectedStyleId = '';
  final TextEditingController _customPrompt = TextEditingController();
  PolishResult? _result;

  @override
  void initState() {
    super.initState();
    _loadStyles();
  }

  @override
  void dispose() {
    _customPrompt.dispose();
    super.dispose();
  }

  Future<void> _loadStyles() async {
    setState(() {
      _loadingStyles = true;
      _stylesError = null;
    });
    try {
      final styles = await widget.api.fetchPolishStyles();
      if (!mounted) return;
      setState(() {
        _styles = styles;
        if (styles.isNotEmpty) _selectedStyleId = styles.first.id;
      });
    } on DidaDiaryApiException catch (e) {
      if (e.isUnauthorized) {
        widget.onUnauthorized();
      } else if (mounted) {
        setState(() => _stylesError = e.message);
      }
    } catch (_) {
      if (mounted) setState(() => _stylesError = '加载风格列表失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _loadingStyles = false);
    }
  }

  Future<void> _polish() async {
    final content = widget.content.trim();
    if (content.isEmpty) {
      setState(() => _error = '请先写点正文再润色');
      return;
    }
    if (content.length > 5000) {
      setState(() => _error = '正文不能超过 5000 字，请精简后再试');
      return;
    }
    if (_preset && _selectedStyleId.isEmpty) {
      setState(() => _error = '请选择一个润色风格');
      return;
    }
    if (!_preset && _customPrompt.text.trim().isEmpty) {
      setState(() => _error = '请输入自定义提示词');
      return;
    }
    setState(() {
      _polishing = true;
      _error = null;
    });
    try {
      final result = await widget.api.polish(
        content: content,
        styleId: _preset ? _selectedStyleId : null,
        customSystemPrompt: _preset ? null : _customPrompt.text,
      );
      if (mounted) setState(() => _result = result);
    } on DidaDiaryApiException catch (e) {
      if (e.isUnauthorized) {
        widget.onUnauthorized();
      } else if (mounted) {
        final msg = e.message.contains('AI服务未配置')
            ? '当前服务未绑定 Cloudflare AI，请先在部署环境开启 AI 能力'
            : e.message;
        setState(() => _error = msg);
      }
    } catch (_) {
      if (mounted) setState(() => _error = '润色失败，请检查网络后重试');
    } finally {
      if (mounted) setState(() => _polishing = false);
    }
  }

  Future<void> _copy() async {
    final polished = _result?.polished;
    if (polished == null) return;
    await Clipboard.setData(ClipboardData(text: polished));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已复制到剪贴板')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return RzTapToUnfocus(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 14, 16, 18 + bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.86,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: AppTheme.primaryWash,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Icon(Icons.auto_awesome_rounded,
                          size: 17, color: AppTheme.primary),
                    ),
                    const SizedBox(width: 9),
                    Text(
                      'AI 润色',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: Icon(Icons.close_rounded,
                          size: 20, color: AppTheme.muted),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_result == null) ...[
                  if (_polishing)
                    _buildPolishing()
                  else ...[
                    _buildModeSwitch(),
                    const SizedBox(height: 14),
                    if (_preset) _buildPresets() else _buildCustom(),
                  ],
                ] else
                  _buildResult(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 润色中的呼吸骨架占位：避免等 AI 返回时界面看起来「没反应」。
  Widget _buildPolishing() {
    return _DidaPolishSkeleton(
      label: _preset
          ? 'AI 正在按「${_styleName(_selectedStyleId)}」润色…'
          : 'AI 正在按自定义提示词润色…',
    );
  }

  String _styleName(String id) {
    for (final s in _styles) {
      if (s.id == id) return s.name;
    }
    return '所选风格';
  }

  Widget _buildModeSwitch() {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          _modeButton('预设风格', _preset),
          const SizedBox(width: 3),
          _modeButton('自定义', !_preset),
        ],
      ),
    );
  }

  Widget _modeButton(String label, bool active) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() {
          _preset = label == '预设风格';
          _error = null;
        }),
        child: Container(
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? AppTheme.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: AppTheme.ink.withOpacity(0.06),
                      blurRadius: 6,
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? AppTheme.primary : AppTheme.muted,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPresets() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '选择风格',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: AppTheme.ink,
          ),
        ),
        const SizedBox(height: 8),
        if (_loadingStyles)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: AppTheme.primary),
            ),
          )
        else if (_stylesError != null) ...[
          RzInfoNote(text: _stylesError!, tone: RzNoteTone.warn),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _loadStyles,
            icon:
                Icon(Icons.refresh_rounded, size: 16, color: AppTheme.primary),
            label: Text(
              '重试',
              style: TextStyle(fontSize: 12.5, color: AppTheme.primary),
            ),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 40),
              side: BorderSide(color: AppTheme.hairlineStrong),
            ),
          ),
        ] else ...[
          ..._styles.map(
            (style) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _styleTile(style),
            ),
          ),
          const SizedBox(height: 6),
          DidaPrimaryButton(
            label: '开始润色',
            loading: _polishing,
            onPressed: _polishing ? null : _polish,
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 10),
          RzInfoNote(text: _error!, tone: RzNoteTone.warn),
        ],
      ],
    );
  }

  Widget _styleTile(PolishStyle style) {
    final selected = style.id == _selectedStyleId;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _selectedStyleId = style.id),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppTheme.primaryWash : AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppTheme.primary : AppTheme.hairline,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    style.name,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.ink,
                    ),
                  ),
                  if (style.description.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      style.description,
                      style: TextStyle(
                          fontSize: 11.5, color: AppTheme.muted, height: 1.4),
                    ),
                  ],
                ],
              ),
            ),
            if (selected)
              Icon(Icons.check_circle_rounded,
                  size: 18, color: AppTheme.primary),
          ],
        ),
      ),
    );
  }

  Widget _buildCustom() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '自定义提示词',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppTheme.ink,
              ),
            ),
            const Spacer(),
            InkWell(
              onTap: () => setState(() => _showExamples = !_showExamples),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _showExamples ? '收起示例' : '查看示例',
                    style: TextStyle(fontSize: 11.5, color: AppTheme.primary),
                  ),
                  Icon(Icons.chevron_right_rounded,
                      size: 15, color: AppTheme.primary),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        DidaTextField(
          controller: _customPrompt,
          label: '提示词',
          hint: '例如：你是一位诗人，请用诗意的语言重写内容，保留原意…',
          keyboardType: TextInputType.multiline,
          minLines: 3,
          maxLines: 6,
        ),
        if (_showExamples) ...[
          const SizedBox(height: 10),
          ...kDidaPolishExamples.map(
            (example) => Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() {
                  _customPrompt.text = example['prompt']!;
                  _showExamples = false;
                }),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceAlt,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.hairline),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        example['title']!,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.primary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        example['prompt']!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: AppTheme.muted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        DidaPrimaryButton(
          label: '开始润色',
          loading: _polishing,
          onPressed: _polishing ? null : _polish,
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          RzInfoNote(text: _error!, tone: RzNoteTone.warn),
        ],
      ],
    );
  }

  Widget _buildResult() {
    final result = _result!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '原文',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: AppTheme.ink,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxHeight: 130),
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: AppTheme.surfaceAlt,
            borderRadius: BorderRadius.circular(12),
          ),
          child: SingleChildScrollView(
            child: Text(
              result.original,
              style: TextStyle(
                  fontSize: 12.5, height: 1.6, color: AppTheme.inkSoft),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          '润色结果 · ${result.styleName.isEmpty ? 'AI' : result.styleName}',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: AppTheme.ink,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxHeight: 220),
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: AppTheme.primaryWash,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.hairline),
          ),
          child: SingleChildScrollView(
            child: Text(
              result.polished,
              style:
                  TextStyle(fontSize: 12.5, height: 1.6, color: AppTheme.ink),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '字数：${result.wordCountBefore} → ${result.wordCountAfter}',
          style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _copy,
                icon: Icon(Icons.copy_all_outlined,
                    size: 16, color: AppTheme.inkSoft),
                label: Text('复制',
                    style: TextStyle(fontSize: 13, color: AppTheme.inkSoft)),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  side: BorderSide(color: AppTheme.hairlineStrong),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DidaPrimaryButton(
                label: '应用到正文',
                onPressed: () {
                  widget.onApply(result.polished);
                  Navigator.of(context).pop();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Center(
          child: TextButton(
            onPressed: () => setState(() => _result = null),
            child: Text('重新选择风格',
                style: TextStyle(fontSize: 12, color: AppTheme.muted)),
          ),
        ),
      ],
    );
  }
}

/// 润色等待时的呼吸骨架，与「云端瞬间」评论骨架同款节奏。
class _DidaPolishSkeleton extends StatefulWidget {
  final String label;

  const _DidaPolishSkeleton({Key? key, required this.label}) : super(key: key);

  @override
  State<_DidaPolishSkeleton> createState() => _DidaPolishSkeletonState();
}

class _DidaPolishSkeletonState extends State<_DidaPolishSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, __) => Opacity(
        opacity: 0.45 + 0.55 * _controller.value,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTheme.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  widget.label,
                  style: TextStyle(fontSize: 12.5, color: AppTheme.inkSoft),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ...List<Widget>.generate(
              4,
              (i) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Container(
                  height: 12,
                  width: i == 3
                      ? MediaQuery.of(context).size.width * 0.48
                      : double.infinity,
                  decoration: BoxDecoration(
                    color: AppTheme.hairlineStrong,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
