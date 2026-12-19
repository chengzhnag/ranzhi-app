import 'dart:math';

/// 生成一个短 id：前缀 + 时间戳 + 随机数（本地唯一即可）。
String newGuideId(String prefix) {
  final ts = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
  final rand = Random().nextInt(0x7FFFFFFF).toRadixString(36);
  return '$prefix$ts$rand';
}

/// 攻略里的一节：一个地点 + 一段描述。
class GuideSection {
  String id;
  String name;
  String description;

  GuideSection({
    required this.id,
    required this.name,
    required this.description,
  });

  GuideSection copy() => GuideSection(
        id: id,
        name: name,
        description: description,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
      };

  factory GuideSection.fromJson(Map<String, dynamic> json) {
    final rawId = (json['id'] ?? '').toString().trim();
    final name = (json['name'] ?? '').toString().trim();
    return GuideSection(
      id: rawId.isEmpty ? newGuideId('s') : rawId,
      name: name.isEmpty ? '未命名地点' : name,
      description: (json['description'] ?? '').toString().trim(),
    );
  }
}

/// 一份旅游攻略：标题 + 按顺序排列的若干节。
class TravelGuide {
  String id;
  String title;
  List<GuideSection> sections;
  int createdAt;
  int updatedAt;

  TravelGuide({
    required this.id,
    required this.title,
    required this.sections,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'sections': sections.map((s) => s.toJson()).toList(),
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  factory TravelGuide.fromJson(Map<String, dynamic> json) {
    final rawId = (json['id'] ?? '').toString().trim();
    final sections = <GuideSection>[];
    final rawSections = json['sections'];
    if (rawSections is List) {
      for (final item in rawSections) {
        if (item is Map) {
          sections.add(GuideSection.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final title = (json['title'] ?? '').toString().trim();
    return TravelGuide(
      id: rawId.isEmpty ? newGuideId('g') : rawId,
      title: title.isEmpty ? '未命名攻略' : title,
      sections: sections,
      createdAt: int.tryParse('${json['createdAt'] ?? now}') ?? now,
      updatedAt: int.tryParse('${json['updatedAt'] ?? now}') ?? now,
    );
  }
}

/// 从划选出来的一段原文里推导默认的「地点名称 / 描述」：
///  - 首行作名称，其余行作描述；
///  - 只有一行且较长时，名称取前 24 个字，整段原文作描述。
/// 用户确认前都可以在编辑页里修改。
Map<String, String> deriveSectionFromSelection(String raw) {
  final text = raw.replaceAll('\r\n', '\n').trim();
  if (text.isEmpty) {
    return <String, String>{'name': '', 'description': ''};
  }
  final lines =
      text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  if (lines.isEmpty) {
    return <String, String>{'name': '', 'description': ''};
  }
  var name = lines.first;
  var desc = lines.length > 1 ? lines.sublist(1).join('\n') : '';
  if (name.length > 24) {
    if (desc.isEmpty) desc = text;
    name = name.substring(0, 24).trim();
  }
  return <String, String>{'name': name, 'description': desc};
}

/// 单节编辑结果：保存返回 [section]，删除返回 [deleted] = true。
class GuideSectionEditResult {
  final GuideSection? section;
  final bool deleted;

  const GuideSectionEditResult({
    this.section,
    this.deleted = false,
  });
}
