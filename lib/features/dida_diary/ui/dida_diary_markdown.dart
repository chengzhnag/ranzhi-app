import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import 'dida_diary_widgets.dart';

/// 轻量 Markdown 渲染视图（V2）。
///
/// 只覆盖日记常用的语法，不引入第三方包，也不改动 pubspec 依赖：
/// 标题（# ~ ######）、加粗、斜体、行内代码、代码块、引用、有序/无序列表、
/// 分割线与可点击链接。所有颜色与字号都走 AppTheme 令牌，跟随四套主题。
class DidaMarkdownView extends StatelessWidget {
  final String markdown;

  const DidaMarkdownView({Key? key, required this.markdown}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final blocks = _parseBlocks(markdown);
    if (blocks.isEmpty) {
      return Text(
        '（无正文）',
        style: TextStyle(fontSize: 13, color: AppTheme.faint),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: blocks.map((b) => _buildBlock(context, b)).toList(),
    );
  }

  Widget _buildBlock(BuildContext context, _Block block) {
    switch (block.type) {
      case _BlockType.heading:
        final size = 13.0 + (6 - block.level.clamp(1, 6)) * 1.6;
        return Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 6),
          child: Text(
            block.text,
            style: TextStyle(
              fontSize: size,
              fontWeight: FontWeight.w700,
              height: 1.35,
              color: AppTheme.ink,
            ),
          ),
        );
      case _BlockType.code:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.surfaceAlt,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.hairline),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Text(
                block.text,
                style: TextStyle(
                  fontFamily: AppTheme.mono,
                  fontSize: 12,
                  height: 1.55,
                  color: AppTheme.ink,
                ),
              ),
            ),
          ),
        );
      case _BlockType.quote:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
            decoration: BoxDecoration(
              color: AppTheme.primaryWash,
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(8),
                bottomRight: Radius.circular(8),
              ),
            ),
            child: _inline(context, block.text),
          ),
        );
      case _BlockType.divider:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Container(height: 1, color: AppTheme.hairlineStrong),
        );
      case _BlockType.bullet:
        return Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 2, left: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    color: AppTheme.primary,
                    borderRadius: BorderRadius.circular(2.5),
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(child: _inline(context, block.text)),
            ],
          ),
        );
      case _BlockType.numbered:
        return Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 2, left: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 20,
                child: Text(
                  '${block.level}.',
                  style: TextStyle(
                    fontFamily: AppTheme.mono,
                    fontSize: 12,
                    color: AppTheme.primary,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(child: _inline(context, block.text)),
            ],
          ),
        );
      case _BlockType.paragraph:
      default:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: _inline(context, block.text),
        );
    }
  }

  /// 行内语法：加粗、斜体、行内代码、链接，统一用 Text.rich 渲染。
  Widget _inline(BuildContext context, String text) {
    final spans = _parseInline(context, text);
    return RichText(
      text: TextSpan(
        style: TextStyle(
          fontSize: 13,
          height: 1.65,
          color: AppTheme.inkSoft,
        ),
        children: spans,
      ),
    );
  }

  List<InlineSpan> _parseInline(BuildContext context, String text) {
    // 顺序很重要：先匹配 **加粗** 与 [链接](url)，再匹配 `代码` 与 *斜体*。
    final pattern = RegExp(
        r'(\*\*(.+?)\*\*)|(`([^`]+?)`)|(\[([^\]]+?)\]\((https?://[^\s)]+)\))|(\*([^*]+?)\*)');
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in pattern.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      if (match.group(2) != null) {
        spans.add(TextSpan(
          text: match.group(2),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ));
      } else if (match.group(4) != null) {
        spans.add(TextSpan(
          text: match.group(4),
          style: TextStyle(
            fontFamily: AppTheme.mono,
            fontSize: 12,
            color: AppTheme.primary,
          ),
        ));
      } else if (match.group(6) != null && match.group(7) != null) {
        spans.add(TextSpan(
          text: match.group(6),
          style: TextStyle(
            color: AppTheme.primary,
            decoration: TextDecoration.underline,
          ),
          recognizer: TapGestureRecognizer()
            ..onTap = () => didaOpenExternalUrl(match.group(7)!),
        ));
      } else if (match.group(9) != null) {
        spans.add(TextSpan(
          text: match.group(9),
          style: const TextStyle(fontStyle: FontStyle.italic),
        ));
      }
      cursor = match.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return spans;
  }

  /// 按行切分块级元素。
  static List<_Block> _parseBlocks(String markdown) {
    final lines = markdown.replaceAll('\r\n', '\n').split('\n');
    final blocks = <_Block>[];
    var i = 0;
    final paragraph = <String>[];

    void flushParagraph() {
      if (paragraph.isEmpty) return;
      blocks.add(_Block(_BlockType.paragraph, paragraph.join('\n'), 0));
      paragraph.clear();
    }

    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();

      // 代码块：以 ``` 开始，直到下一个 ``` 或文末。
      if (trimmed.startsWith('```')) {
        flushParagraph();
        final code = <String>[];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          code.add(lines[i]);
          i++;
        }
        if (i < lines.length) i++;
        blocks.add(_Block(_BlockType.code, code.join('\n'), 0));
        continue;
      }

      if (trimmed.isEmpty) {
        flushParagraph();
        i++;
        continue;
      }

      // 分割线。
      if (RegExp(r'^([-*_])\1{2,}$').hasMatch(trimmed)) {
        flushParagraph();
        blocks.add(const _Block(_BlockType.divider, '', 0));
        i++;
        continue;
      }

      // 标题。
      final heading = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(trimmed);
      if (heading != null) {
        flushParagraph();
        blocks.add(_Block(
          _BlockType.heading,
          heading.group(2)!.trim(),
          heading.group(1)!.length,
        ));
        i++;
        continue;
      }

      // 引用。
      if (trimmed.startsWith('>')) {
        flushParagraph();
        final quote = <String>[];
        while (i < lines.length && lines[i].trim().startsWith('>')) {
          quote.add(lines[i].trim().replaceFirst(RegExp(r'^>\s?'), ''));
          i++;
        }
        blocks.add(_Block(_BlockType.quote, quote.join('\n'), 0));
        continue;
      }

      // 无序列表。
      if (RegExp(r'^[-*+]\s+').hasMatch(trimmed)) {
        flushParagraph();
        while (i < lines.length &&
            RegExp(r'^[-*+]\s+').hasMatch(lines[i].trim())) {
          blocks.add(_Block(
            _BlockType.bullet,
            lines[i].trim().replaceFirst(RegExp(r'^[-*+]\s+'), ''),
            0,
          ));
          i++;
        }
        continue;
      }

      // 有序列表。
      final numbered = RegExp(r'^(\d+)\.\s+(.+)$').firstMatch(trimmed);
      if (numbered != null) {
        flushParagraph();
        var n = int.tryParse(numbered.group(1)!) ?? 1;
        while (i < lines.length) {
          final m = RegExp(r'^(\d+)\.\s+(.+)$').firstMatch(lines[i].trim());
          if (m == null) break;
          blocks.add(_Block(_BlockType.numbered, m.group(2)!.trim(), n));
          n++;
          i++;
        }
        continue;
      }

      paragraph.add(line);
      i++;
    }
    flushParagraph();
    return blocks;
  }
}

enum _BlockType {
  heading,
  code,
  quote,
  divider,
  bullet,
  numbered,
  paragraph,
}

class _Block {
  final _BlockType type;
  final String text;
  final int level;

  const _Block(this.type, this.text, this.level);
}
