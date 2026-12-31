import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import 'aura_widgets.dart';

/// 轻量 Markdown 预览（V2）：不引入新依赖，兼容 Flutter 3.0 / Dart 2.17。
/// 覆盖标题、引用、列表、代码块、分隔线，以及粗体 / 斜体 / 行内代码 / 链接。
/// 用来在发送前核对推送内容，避免长 Markdown 在输入框里难以阅读。
class AuraMarkdownView extends StatelessWidget {
  final String data;
  final bool compact;

  const AuraMarkdownView({
    Key? key,
    required this.data,
    this.compact = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final lines = data.replaceAll('\r\n', '\n').split('\n');
    final blocks = <Widget>[];
    var i = 0;
    var first = true;

    Widget spaced(Widget child, {double gap = 8}) {
      final widget = first
          ? child
          : Padding(padding: EdgeInsets.only(top: gap), child: child);
      first = false;
      return widget;
    }

    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();

      // 空行跳过
      if (trimmed.isEmpty) {
        i++;
        continue;
      }

      // 围栏代码块
      if (trimmed.startsWith('```')) {
        final code = <String>[];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          code.add(lines[i]);
          i++;
        }
        if (i < lines.length) i++;
        final lang = trimmed.substring(3).trim();
        blocks.add(spaced(_CodeBlock(code.join('\n'), lang: lang), gap: 10));
        continue;
      }

      // 分隔线
      if (trimmed == '---' || trimmed == '***' || trimmed == '___') {
        blocks.add(spaced(const Divider(height: 1), gap: 10));
        i++;
        continue;
      }

      // 标题
      final heading = RegExp(r'^(#{1,3})\s+(.+)$').firstMatch(trimmed);
      if (heading != null) {
        final level = heading.group(1)!.length;
        final size = level == 1 ? 16.0 : (level == 2 ? 14.5 : 13.5);
        blocks.add(
          spaced(
            Text(
              _plainText(heading.group(2)!),
              style: TextStyle(
                fontSize: compact ? size - 0.5 : size,
                fontWeight: FontWeight.w800,
                color: AppTheme.ink,
                height: 1.4,
              ),
            ),
            gap: 10,
          ),
        );
        i++;
        continue;
      }

      // 引用（连续行合并）
      if (trimmed.startsWith('>')) {
        final quote = <String>[];
        while (i < lines.length && lines[i].trim().startsWith('>')) {
          quote.add(lines[i].trim().replaceFirst(RegExp(r'^>\s?'), ''));
          i++;
        }
        blocks.add(
          spaced(
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              decoration: BoxDecoration(
                color: AppTheme.surfaceAlt,
                borderRadius: BorderRadius.circular(8),
              ),
              // 左侧竖线与圆角分两层绘制：BoxDecoration 的 borderRadius
              // 不支持非均匀 Border。
              child: Container(
                padding: const EdgeInsets.only(left: 8),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(color: AppTheme.primary, width: 2.5),
                  ),
                ),
                child: RichText(
                  text: TextSpan(
                    style: TextStyle(
                      fontSize: compact ? 12 : 12.5,
                      height: 1.55,
                      color: AppTheme.inkSoft,
                    ),
                    children: _inlineSpans(quote.join('\n')),
                  ),
                ),
              ),
            ),
          ),
        );
        continue;
      }

      // 无序 / 有序列表（连续行合并）
      final bullet = RegExp(r'^\s*([-*+]|\d+\.)\s+(.+)$');
      if (bullet.hasMatch(line)) {
        final items = <String>[];
        var ordered = false;
        while (i < lines.length) {
          final m = bullet.firstMatch(lines[i]);
          if (m == null) break;
          ordered = m.group(1)!.endsWith('.');
          items.add(m.group(2)!);
          i++;
        }
        blocks.add(
          spaced(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: items.asMap().entries.map((entry) {
                final marker = ordered ? '${entry.key + 1}.' : '•';
                return Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: ordered ? 22 : 14,
                        child: Text(
                          marker,
                          style: TextStyle(
                            fontSize: compact ? 12 : 12.5,
                            height: 1.55,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primary,
                          ),
                        ),
                      ),
                      Expanded(
                        child: RichText(
                          text: TextSpan(
                            style: TextStyle(
                              fontSize: compact ? 12 : 12.5,
                              height: 1.55,
                              color: AppTheme.inkSoft,
                            ),
                            children: _inlineSpans(entry.value),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        );
        continue;
      }

      // 普通段落：合并连续非特殊行
      final paragraph = <String>[trimmed];
      i++;
      while (i < lines.length) {
        final next = lines[i].trim();
        if (next.isEmpty ||
            next.startsWith('```') ||
            next.startsWith('>') ||
            next == '---' ||
            next == '***' ||
            next == '___' ||
            RegExp(r'^(#{1,3})\s+(.+)$').hasMatch(next) ||
            bullet.hasMatch(lines[i])) {
          break;
        }
        paragraph.add(next);
        i++;
      }
      blocks.add(
        spaced(
          RichText(
            text: TextSpan(
              style: TextStyle(
                fontSize: compact ? 12 : 12.5,
                height: 1.6,
                color: AppTheme.inkSoft,
              ),
              children: _inlineSpans(paragraph.join('\n')),
            ),
          ),
        ),
      );
    }

    if (blocks.isEmpty) {
      return Text(
        '（空白内容）',
        style: TextStyle(fontSize: 12, color: AppTheme.faint),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: blocks,
    );
  }

  static final RegExp _inlinePattern = RegExp(
    r'(\*\*[^*]+\*\*|`[^`]+`|\*[^*\n]+\*|\[[^\]]+\]\([^)]+\))',
  );

  List<InlineSpan> _inlineSpans(String text) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in _inlinePattern.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      final token = match.group(0)!;
      if (token.startsWith('**') && token.endsWith('**')) {
        spans.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        );
      } else if (token.startsWith('`') && token.endsWith('`')) {
        spans.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: compact ? 11.5 : 12,
              color: AppTheme.primary,
              backgroundColor: AppTheme.primaryWash,
            ),
          ),
        );
      } else if (token.startsWith('*') && token.endsWith('*')) {
        spans.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: const TextStyle(fontStyle: FontStyle.italic),
          ),
        );
      } else {
        final link = RegExp(r'^\[([^\]]+)\]\(([^)]+)\)$').firstMatch(token);
        if (link != null) {
          final label = link.group(1)!;
          final url = link.group(2)!;
          spans.add(
            TextSpan(
              text: label,
              style: TextStyle(
                color: AppTheme.primary,
                fontWeight: FontWeight.w600,
                decoration: TextDecoration.underline,
              ),
              recognizer: TapGestureRecognizer()
                ..onTap = () => auraOpenUrl(url),
            ),
          );
        } else {
          spans.add(TextSpan(text: token));
        }
      }
      cursor = match.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return spans;
  }

  static String _plainText(String text) {
    return text
        .replaceAllMapped(RegExp(r'\*\*([^*]+)\*\*'), (m) => m.group(1)!)
        .replaceAllMapped(RegExp(r'`([^`]+)`'), (m) => m.group(1)!)
        .replaceAllMapped(RegExp(r'\*([^*]+)\*'), (m) => m.group(1)!)
        .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m.group(1)!);
  }
}

/// Markdown 编辑 / 预览切换框：概览快速通知与任务编辑器共用，
/// 保证两处的编辑手感、预览样式与标签命名一致。
class AuraMarkdownEditor extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final bool preview;
  final ValueChanged<bool> onPreviewChanged;
  final int minLines;
  final int maxLines;

  const AuraMarkdownEditor({
    Key? key,
    required this.controller,
    required this.label,
    required this.hint,
    required this.preview,
    required this.onPreviewChanged,
    this.minLines = 2,
    this.maxLines = 6,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.muted,
                ),
              ),
            ),
            AuraChoiceChip(
              label: '编辑',
              selected: !preview,
              onSelected: (_) => onPreviewChanged(false),
            ),
            const SizedBox(width: 6),
            AuraChoiceChip(
              label: '预览',
              selected: preview,
              onSelected: (_) => onPreviewChanged(true),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (preview)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: AppTheme.surfaceAlt,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: AppTheme.hairline),
            ),
            child: AuraMarkdownView(data: controller.text),
          )
        else
          TextField(
            key: ValueKey<String>('aura_field_$label'),
            controller: controller,
            minLines: minLines,
            maxLines: maxLines,
            style: TextStyle(fontSize: 13.5, color: AppTheme.ink, height: 1.5),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(fontSize: 12.5, color: AppTheme.faint),
              filled: true,
              fillColor: AppTheme.surfaceAlt,
              counterText: '',
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(11),
                borderSide: BorderSide(color: AppTheme.hairline),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(11),
                borderSide: BorderSide(color: AppTheme.primary, width: 1.4),
              ),
            ),
          ),
      ],
    );
  }
}

class _CodeBlock extends StatelessWidget {
  final String code;
  final String lang;

  const _CodeBlock(this.code, {this.lang = ''});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (lang.isNotEmpty) ...[
            Text(
              lang,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: AppTheme.faint,
              ),
            ),
            const SizedBox(height: 4),
          ],
          Text(
            code,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 11.5,
              height: 1.5,
              color: AppTheme.inkSoft,
            ),
          ),
        ],
      ),
    );
  }
}
