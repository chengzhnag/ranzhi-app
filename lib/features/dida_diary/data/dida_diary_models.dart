import 'dart:convert';

/// 滴答日记（dida-diary）客户端数据模型。
///
/// 字段与开源项目后端 D1 表 / API 返回保持一致：
///  - DiaryEntry：id / title / content / isMarkdown / tags / categories / date / createdAt / isLocked
///  - 服务端把 tags、categories 存成 JSON 字符串，这里统一解析成 List<String>。
class DiaryEntry {
  final String id;
  final String title;
  final String content;
  final bool isMarkdown;
  final List<String> tags;
  final List<String> categories;
  final String date; // yyyy-MM-dd
  final int createdAt; // 毫秒时间戳
  final bool isLocked;

  const DiaryEntry({
    required this.id,
    required this.title,
    required this.content,
    this.isMarkdown = false,
    this.tags = const <String>[],
    this.categories = const <String>[],
    required this.date,
    required this.createdAt,
    this.isLocked = true,
  });

  /// 与网页版 EditorPage 一致的默认标题：标题留空时按所选日期命名为「yyyy-MM-dd日记」。
  static String defaultTitle(String date) {
    final d = date.trim();
    return d.isEmpty ? '无题' : '$d日记';
  }

  /// 列表与编辑回显统一使用的标题：空标题回退为默认标题，避免出现空白行。
  String get displayTitle {
    final t = title.trim();
    return t.isNotEmpty ? t : defaultTitle(date);
  }

  /// 列表里展示的正文摘要：去掉 Markdown 符号与多余空白，压成一行。
  String get summary {
    final clean = content
        .replaceAll(RegExp(r'[#*`>_\-\[\]()]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return clean.isEmpty ? '（无正文）' : clean;
  }

  /// 卡片正文预览：与网页版一致只清理 Markdown 标记，保留原始换行，
  /// 让多行日记在列表里也能看出段落节奏。
  String get previewText {
    final clean = content
        .replaceAll('\r\n', '\n')
        .replaceAll(RegExp(r'[#*`>_\-\[\]()]'), ' ')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    return clean.isEmpty ? '（无正文）' : clean;
  }

  /// 记录时间（yyyy-MM-dd HH:mm），用于卡片与预览抽屉底部元信息。
  String get createdLabel {
    // 真实毫秒时间戳为 13 位；测试或被清零的历史数据不展示 1970 时间。
    if (createdAt < 100000000000) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(createdAt);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} '
        '${two(dt.hour)}:${two(dt.minute)}';
  }

  factory DiaryEntry.fromJson(Map<String, dynamic> json) {
    return DiaryEntry(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      content: (json['content'] ?? '').toString(),
      isMarkdown: _asBool(json['isMarkdown']),
      tags: _asStringList(json['tags']),
      categories: _asStringList(json['categories']),
      date: (json['date'] ?? '').toString(),
      createdAt: _asInt(json['createdAt']),
      isLocked: json['isLocked'] == null ? true : _asBool(json['isLocked']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'content': content,
        'isMarkdown': isMarkdown,
        'tags': tags,
        'categories': categories,
        'date': date,
        'createdAt': createdAt,
        'isLocked': isLocked,
      };
}

/// AI 润色可选风格（来自 GET /api/polish-styles）。
class PolishStyle {
  final String id;
  final String name;
  final String description;

  const PolishStyle({
    required this.id,
    required this.name,
    this.description = '',
  });

  factory PolishStyle.fromJson(Map<String, dynamic> json) => PolishStyle(
        id: (json['id'] ?? '').toString(),
        name: (json['name'] ?? '').toString(),
        description: (json['description'] ?? '').toString(),
      );
}

/// AI 润色结果（POST /api/polish 返回）。
class PolishResult {
  final String original;
  final String polished;
  final String? styleId;
  final String styleName;
  final int wordCountBefore;
  final int wordCountAfter;

  const PolishResult({
    required this.original,
    required this.polished,
    this.styleId,
    this.styleName = '',
    this.wordCountBefore = 0,
    this.wordCountAfter = 0,
  });

  factory PolishResult.fromJson(Map<String, dynamic> json) => PolishResult(
        original: (json['original'] ?? '').toString(),
        polished: (json['polished'] ?? '').toString(),
        styleId: json['styleId']?.toString(),
        styleName: (json['styleName'] ?? '').toString(),
        wordCountBefore: _asInt(json['wordCountBefore']),
        wordCountAfter: _asInt(json['wordCountAfter']),
      );
}

/// 分页日记列表。
class DiaryPage {
  final List<DiaryEntry> items;
  final int total;
  final int page;
  final int limit;
  final bool hasMore;

  const DiaryPage({
    required this.items,
    required this.total,
    required this.page,
    required this.limit,
    required this.hasMore,
  });

  factory DiaryPage.fromJson(Map<String, dynamic> json) {
    final raw = json['items'];
    return DiaryPage(
      items: raw is List
          ? raw
              .whereType<Map>()
              .map((e) => DiaryEntry.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const <DiaryEntry>[],
      total: _asInt(json['total']),
      page: _asInt(json['page']),
      limit: _asInt(json['limit']),
      hasMore: _asBool(json['hasMore']),
    );
  }
}

// ── 解析小工具 ─────────────────────────────────────────────────────
bool _asBool(dynamic value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) return value == '1' || value.toLowerCase() == 'true';
  return false;
}

int _asInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}

List<String> _asStringList(dynamic value) {
  final raw = value is String ? _tryDecode(value) : value;
  if (raw is! List) return const <String>[];
  return raw
      .map((e) => e.toString().trim())
      .where((e) => e.isNotEmpty)
      .toList();
}

dynamic _tryDecode(String text) {
  if (text.isEmpty) return null;
  try {
    return jsonDecode(text);
  } catch (_) {
    return null;
  }
}
