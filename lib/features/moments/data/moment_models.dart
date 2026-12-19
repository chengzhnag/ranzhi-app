import 'dart:math';

/// 拍照提醒设置（挂在主题上）。
/// mode 0 = 每 N 天一次，mode 1 = 每周固定星期几一次。
class MomentReminder {
  bool enabled;
  int mode; // 0 每 N 天 / 1 每周
  int everyDays; // 1..30
  int weekday; // 1=周一 … 7=周日
  int hour; // 0..23
  int minute; // 0..59

  MomentReminder({
    this.enabled = true,
    this.mode = 0,
    this.everyDays = 3,
    this.weekday = 1,
    this.hour = 9,
    this.minute = 0,
  });

  MomentReminder copyWith({
    bool? enabled,
    int? mode,
    int? everyDays,
    int? weekday,
    int? hour,
    int? minute,
  }) {
    return MomentReminder(
      enabled: enabled ?? this.enabled,
      mode: mode ?? this.mode,
      everyDays: everyDays ?? this.everyDays,
      weekday: weekday ?? this.weekday,
      hour: hour ?? this.hour,
      minute: minute ?? this.minute,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'mode': mode,
        'everyDays': everyDays,
        'weekday': weekday,
        'hour': hour,
        'minute': minute,
      };

  factory MomentReminder.fromJson(Map<String, dynamic> json) {
    final mode = _toInt(json['mode'], 0);
    final days = _toInt(json['everyDays'], 3).clamp(1, 30);
    final weekday = _toInt(json['weekday'], 1).clamp(1, 7);
    final hour = _toInt(json['hour'], 9).clamp(0, 23);
    final minute = _toInt(json['minute'], 0).clamp(0, 59);
    return MomentReminder(
      enabled: json['enabled'] != false,
      mode: mode == 1 ? 1 : 0,
      everyDays: days,
      weekday: weekday,
      hour: hour,
      minute: minute,
    );
  }

  String get timeText =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  String describe() {
    if (!enabled) return '已关闭';
    if (mode == 1) return '每${weekdayName(weekday)} $timeText 提醒';
    return '每 $everyDays 天 $timeText 提醒';
  }
}

/// 1=周一 … 7=周日。
String weekdayName(int weekday) {
  const names = ['', '周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  final i = weekday.clamp(1, 7);
  return names[i];
}

/// 一个记录主题（例如「阳台月季」「豆豆」）。
/// 主题本身不保存图片路径，封面动态取时间轴上日期最新的一条记录。
class MomentTheme {
  final String id;
  String name;

  /// 可选的一句描述，例如「看看它每天有没有长大」。
  String description;
  final int createdAt;
  int updatedAt;

  /// 非空表示已在回收站里（毫秒时间戳），30 天后自动清理。
  int? deletedAt;

  /// 拍照提醒；null 表示没开过提醒。
  MomentReminder? reminder;

  MomentTheme({
    required this.id,
    required this.name,
    this.description = '',
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.reminder,
  });

  bool get isTrashed => deletedAt != null;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (description.isNotEmpty) 'description': description,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        if (deletedAt != null) 'deletedAt': deletedAt,
        if (reminder != null) 'reminder': reminder!.toJson(),
      };

  factory MomentTheme.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final rawReminder = json['reminder'];
    return MomentTheme(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      description: (json['description'] ?? '').toString().trim(),
      createdAt: _toInt(json['createdAt'], now),
      updatedAt: _toInt(json['updatedAt'], now),
      deletedAt: json['deletedAt'] == null ? null : _toInt(json['deletedAt'], 0),
      reminder: rawReminder is Map
          ? MomentReminder.fromJson(Map<String, dynamic>.from(rawReminder))
          : null,
    );
  }
}

/// 一条记录：1–9 张照片 + 日期 + 一句备注。
/// 照片文件以「照片 id」命名，存在 `<主题目录>/<照片 id>.jpg`；
/// 第一条记录的首张照片 id 与记录 id 相同，兼容 v1 的旧数据。
class MomentEntry {
  final String id;
  final String themeId;
  String date; // yyyy-MM-dd
  String note;

  /// 照片 id 列表，第一张是封面。
  List<String> photos;
  final int createdAt;
  int updatedAt;

  /// 非空表示已在回收站里。
  int? deletedAt;

  MomentEntry({
    required this.id,
    required this.themeId,
    required this.date,
    required this.note,
    required this.createdAt,
    required this.updatedAt,
    List<String>? photos,
    this.deletedAt,
  }) : photos = photos ?? <String>[id];

  bool get isTrashed => deletedAt != null;

  String get coverPhotoId => photos.isNotEmpty ? photos.first : id;

  int get photoCount => photos.length;

  Map<String, dynamic> toJson() => {
        'id': id,
        'themeId': themeId,
        'date': date,
        'note': note,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        'photos': photos,
        if (deletedAt != null) 'deletedAt': deletedAt,
      };

  factory MomentEntry.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = (json['id'] ?? '').toString();
    final photos = <String>[];
    final rawPhotos = json['photos'];
    if (rawPhotos is List) {
      for (final p in rawPhotos) {
        final pid = (p ?? '').toString();
        if (pid.isNotEmpty && !photos.contains(pid)) photos.add(pid);
      }
    }
    // v1 索引没有 photos 字段：唯一的一张照片 id 就是记录 id。
    if (photos.isEmpty && id.isNotEmpty) photos.add(id);
    return MomentEntry(
      id: id,
      themeId: (json['themeId'] ?? '').toString(),
      date: _normalizeDate((json['date'] ?? '').toString()),
      note: (json['note'] ?? '').toString(),
      createdAt: _toInt(json['createdAt'], now),
      updatedAt: _toInt(json['updatedAt'], now),
      photos: photos,
      deletedAt: json['deletedAt'] == null ? null : _toInt(json['deletedAt'], 0),
    );
  }
}

/// 解析后的索引内容（本地索引文件与云端 index.json 共用同一结构）。
class MomentsIndex {
  final List<MomentTheme> themes;
  final List<MomentEntry> entries;

  const MomentsIndex({required this.themes, required this.entries});
}

int _toInt(dynamic value, int fallback) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}') ?? fallback;
}

String _two(int n) => n.toString().padLeft(2, '0');

/// 生成唯一 id：前缀 + 时间戳 36 进制 + 随机数。
String newMomentId(String prefix) {
  final ts = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
  final rand = Random().nextInt(0x7FFFFFFF).toRadixString(36);
  return '$prefix$ts$rand';
}

/// DateTime → yyyy-MM-dd。
String ymdOf(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';

/// 把各种脏日期（空串、非法值）兜底成合法 yyyy-MM-dd。
String _normalizeDate(String raw) {
  final parsed = tryParseYmd(raw);
  return ymdOf(parsed ?? DateTime.now());
}

DateTime? tryParseYmd(String raw) {
  final parts = raw.trim().split('-');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) return null;
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  final t = DateTime(y, m, d);
  if (t.month != m || t.day != d) return null;
  return t;
}

DateTime parseYmd(String raw) => tryParseYmd(raw) ?? DateTime.now();

/// 2026-12-19 → 2026.12.19（列表里更清爽）。
String dotDate(String raw) => raw.replaceAll('-', '.');

/// 2026-12-19 → 2026年12月19日。
String chineseDate(String raw) {
  final p = parseYmd(raw);
  return '${p.year}年${p.month}月${p.day}日';
}

/// 2026-12-19 → 12.19（首页卡片用）。
String shortDotDate(String raw) {
  final p = parseYmd(raw);
  return '${_two(p.month)}.${_two(p.day)}';
}

/// 2026-12-19 → 12-19。
String shortDashDate(String raw) {
  final p = parseYmd(raw);
  return '${_two(p.month)}-${_two(p.day)}';
}

/// 两个日期相差的天数（绝对值）。
int daysBetweenYmd(String a, String b) {
  final da = DateTime(parseYmd(a).year, parseYmd(a).month, parseYmd(a).day);
  final db = DateTime(parseYmd(b).year, parseYmd(b).month, parseYmd(b).day);
  return db.difference(da).inDays.abs();
}

/// 解析本地或云端的索引 JSON。
/// 容忍缺字段与脏数据：丢掉没有 id 的项；条目必须有对应主题。
MomentsIndex parseMomentsIndex(Map<String, dynamic> json) {
  final themes = <MomentTheme>[];
  final themeIds = <String>{};
  final rawThemes = json['themes'];
  if (rawThemes is List) {
    for (final item in rawThemes) {
      if (item is Map) {
        final t = MomentTheme.fromJson(Map<String, dynamic>.from(item));
        if (t.id.isEmpty || !themeIds.add(t.id)) continue;
        if (t.name.trim().isEmpty) t.name = '未命名主题';
        themes.add(t);
      }
    }
  }
  final entries = <MomentEntry>[];
  final entryIds = <String>{};
  final rawEntries = json['entries'];
  if (rawEntries is List) {
    for (final item in rawEntries) {
      if (item is Map) {
        final e = MomentEntry.fromJson(Map<String, dynamic>.from(item));
        if (e.id.isEmpty || e.themeId.isEmpty) continue;
        if (!themeIds.contains(e.themeId)) continue;
        if (!entryIds.add(e.id)) continue;
        entries.add(e);
      }
    }
  }
  return MomentsIndex(themes: themes, entries: entries);
}
