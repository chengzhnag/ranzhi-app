import 'package:flutter/material.dart';

/// 礼尚账本（harmony-ledger-workers）数据模型。
///
/// 后端时间戳统一为毫秒（Date.now()），这里读入后按毫秒转 DateTime；
/// 金额统一为 double，展示时用 [formatHarmonyAmount] 规整为 ¥ 金额。
enum HarmonyType { give, receive }

extension HarmonyTypeX on HarmonyType {
  String get apiValue => this == HarmonyType.give ? 'give' : 'receive';

  String get label => this == HarmonyType.give ? '送出' : '收到';

  String get description =>
      this == HarmonyType.give ? '我给别人' : '别人给我';

  static HarmonyType fromApi(String? value) =>
      value == 'receive' ? HarmonyType.receive : HarmonyType.give;
}

/// 10 种人情事项，与后端 eventType 字符串一一对应。
class HarmonyEvent {
  final String key;
  final String label;
  final IconData icon;

  const HarmonyEvent(this.key, this.label, this.icon);
}

const List<HarmonyEvent> harmonyEvents = <HarmonyEvent>[
  HarmonyEvent('wedding', '结婚', Icons.celebration_outlined),
  HarmonyEvent('birthday', '生日', Icons.cake_outlined),
  HarmonyEvent('graduation', '升学', Icons.school_outlined),
  HarmonyEvent('baby', '宝宝', Icons.child_care_outlined),
  HarmonyEvent('first_birthday', '周岁', Icons.cake_rounded),
  HarmonyEvent('festival', '节日', Icons.card_giftcard_rounded),
  HarmonyEvent('moving', '乔迁', Icons.home_outlined),
  HarmonyEvent('visit', '探望', Icons.local_hospital_outlined),
  HarmonyEvent('funeral', '白事', Icons.spa_outlined),
  HarmonyEvent('other', '其它', Icons.more_horiz_rounded),
];

String harmonyEventLabel(String? key) {
  for (final e in harmonyEvents) {
    if (e.key == key) return e.label;
  }
  return key == null || key.isEmpty ? '其它' : key;
}

IconData harmonyEventIcon(String? key) {
  for (final e in harmonyEvents) {
    if (e.key == key) return e.icon;
  }
  return Icons.more_horiz_rounded;
}

/// 登录 / 注册返回的用户会话信息。后端同时返回 7 天 JWT token。
class HarmonySession {
  final String id;
  final String name;
  final String email;
  final String activeFamilyId;
  final List<String> familyIds;
  final String token;
  final String familyName;

  const HarmonySession({
    required this.id,
    required this.name,
    required this.email,
    required this.activeFamilyId,
    required this.familyIds,
    this.token = '',
    this.familyName = '',
  });

  factory HarmonySession.fromJson(Map<String, dynamic> json) {
    final ids = json['familyIds'];
    return HarmonySession(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      activeFamilyId: (json['activeFamilyId'] ?? '').toString(),
      familyIds: ids is List
          ? ids.map((e) => e.toString()).toList()
          : <String>[],
      token: (json['token'] ?? '').toString(),
      familyName: (json['familyName'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'email': email,
        'activeFamilyId': activeFamilyId,
        'familyIds': familyIds,
        'familyName': familyName,
      };
}

/// 家庭级收支概览（GET /api/stats/summary）。
class HarmonySummary {
  final double totalGiven;
  final double totalReceived;
  final double netBalance;

  const HarmonySummary({
    this.totalGiven = 0,
    this.totalReceived = 0,
    this.netBalance = 0,
  });

  factory HarmonySummary.fromJson(Map<String, dynamic> json) {
    return HarmonySummary(
      totalGiven: _num(json['totalGiven']),
      totalReceived: _num(json['totalReceived']),
      netBalance: _num(json['netBalance']),
    );
  }
}

/// 月度趋势单项。
class HarmonyMonthlyTrend {
  final String month;
  final double give;
  final double receive;

  const HarmonyMonthlyTrend({
    required this.month,
    this.give = 0,
    this.receive = 0,
  });

  factory HarmonyMonthlyTrend.fromJson(Map<String, dynamic> json) {
    return HarmonyMonthlyTrend(
      month: (json['month'] ?? '').toString(),
      give: _num(json['give']),
      receive: _num(json['receive']),
    );
  }
}

/// 事项分布单项。
class HarmonyCategoryItem {
  final String name;
  final double value;

  const HarmonyCategoryItem({required this.name, this.value = 0});

  factory HarmonyCategoryItem.fromJson(Map<String, dynamic> json) {
    return HarmonyCategoryItem(
      name: (json['name'] ?? '').toString(),
      value: _num(json['value']),
    );
  }

  String get label => harmonyEventLabel(name);
}

/// 详细统计（GET /api/stats/detailed）。
class HarmonyDetailedStats {
  final List<HarmonyMonthlyTrend> monthlyTrends;
  final List<HarmonyCategoryItem> categoryDistribution;
  final String topEventType;
  final double maxAmount;
  final double netBalance;

  const HarmonyDetailedStats({
    this.monthlyTrends = const [],
    this.categoryDistribution = const [],
    this.topEventType = '',
    this.maxAmount = 0,
    this.netBalance = 0,
  });

  factory HarmonyDetailedStats.fromJson(Map<String, dynamic> json) {
    final trends = json['monthlyTrends'];
    final cats = json['categoryDistribution'];
    return HarmonyDetailedStats(
      monthlyTrends: trends is List
          ? trends
              .whereType<Map>()
              .map((e) =>
                  HarmonyMonthlyTrend.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
      categoryDistribution: cats is List
          ? cats
              .whereType<Map>()
              .map((e) =>
                  HarmonyCategoryItem.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
      topEventType: (json['topEventType'] ?? '').toString(),
      maxAmount: _num(json['maxAmount']),
      netBalance: _num(json['netBalance']),
    );
  }
}

/// 一条礼金往来记录。
class HarmonyRecord {
  final String id;
  final String familyId;
  final String? ledgerId;
  final String? contactId;
  final HarmonyType type;
  final double amount;
  final String personName;
  final String eventType;
  final String description;
  final int timestamp;
  final HarmonyLedger? ledger;

  const HarmonyRecord({
    required this.id,
    required this.familyId,
    this.ledgerId,
    this.contactId,
    required this.type,
    required this.amount,
    required this.personName,
    required this.eventType,
    this.description = '',
    required this.timestamp,
    this.ledger,
  });

  factory HarmonyRecord.fromJson(Map<String, dynamic> json) {
    final ledgerJson = json['ledger'];
    return HarmonyRecord(
      id: (json['id'] ?? '').toString(),
      familyId: (json['familyId'] ?? '').toString(),
      ledgerId: json['ledgerId']?.toString(),
      contactId: json['contactId']?.toString(),
      type: HarmonyTypeX.fromApi(json['type']?.toString()),
      amount: _num(json['amount']),
      personName: (json['personName'] ?? '').toString(),
      eventType: (json['eventType'] ?? 'other').toString(),
      description: (json['description'] ?? '').toString(),
      timestamp: _int(json['timestamp']),
      ledger: ledgerJson is Map<String, dynamic>
          ? HarmonyLedger.fromJson(ledgerJson)
          : ledgerJson is Map
              ? HarmonyLedger.fromJson(Map<String, dynamic>.from(ledgerJson))
              : null,
    );
  }

  Map<String, dynamic> toCreateBody(String familyId) {
    final body = <String, dynamic>{
      'familyId': familyId,
      'type': type.apiValue,
      'amount': amount,
      'personName': personName,
      'eventType': eventType,
      'description': description,
      'timestamp': timestamp,
    };
    if (ledgerId != null && ledgerId!.isNotEmpty) body['ledgerId'] = ledgerId;
    if (contactId != null && contactId!.isNotEmpty) {
      body['contactId'] = contactId;
    }
    return body;
  }

  Map<String, dynamic> toPatchBody() => <String, dynamic>{
        'type': type.apiValue,
        'amount': amount,
        'personName': personName,
        'eventType': eventType,
        'description': description,
        'timestamp': timestamp,
      };

  DateTime get dateTime =>
      DateTime.fromMillisecondsSinceEpoch(timestamp > 0 ? timestamp : 0);

  String get dateText => formatHarmonyDate(dateTime);

  String get monthKey =>
      '${dateTime.year.toString().padLeft(4, '0')}-${dateTime.month.toString().padLeft(2, '0')}';
}

/// 分页记录响应。
class HarmonyRecordPage {
  final List<HarmonyRecord> records;
  final int total;
  final int page;
  final int limit;
  final int totalPages;

  const HarmonyRecordPage({
    this.records = const [],
    this.total = 0,
    this.page = 1,
    this.limit = 30,
    this.totalPages = 1,
  });

  factory HarmonyRecordPage.fromJson(Map<String, dynamic> json) {
    final items = json['records'];
    return HarmonyRecordPage(
      records: items is List
          ? items
              .whereType<Map>()
              .map((e) => HarmonyRecord.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
      total: _int(json['total']),
      page: _int(json['page']) == 0 ? 1 : _int(json['page']),
      limit: _int(json['limit']) == 0 ? 30 : _int(json['limit']),
      totalPages: _int(json['totalPages']) == 0 ? 1 : _int(json['totalPages']),
    );
  }
}

/// 礼簿（一次宴席 / 一场活动的礼金集合）。
class HarmonyLedger {
  final String id;
  final String familyId;
  final String title;
  final int date;
  final String description;
  final double totalGiven;
  final double totalReceived;

  const HarmonyLedger({
    required this.id,
    required this.familyId,
    required this.title,
    required this.date,
    this.description = '',
    this.totalGiven = 0,
    this.totalReceived = 0,
  });

  factory HarmonyLedger.fromJson(Map<String, dynamic> json) {
    return HarmonyLedger(
      id: (json['id'] ?? '').toString(),
      familyId: (json['familyId'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      date: _int(json['date']),
      description: (json['description'] ?? '').toString(),
      totalGiven: _num(json['totalGiven']),
      totalReceived: _num(json['totalReceived']),
    );
  }

  Map<String, dynamic> toCreateBody(String familyId) => <String, dynamic>{
        'familyId': familyId,
        'title': title,
        'date': date,
        'description': description,
      };

  Map<String, dynamic> toPatchBody() => <String, dynamic>{
        'title': title,
        'description': description,
      };

  DateTime get dateTime =>
      DateTime.fromMillisecondsSinceEpoch(date > 0 ? date : 0);

  String get dateText => formatHarmonyDate(dateTime);
}

/// 联系人。
class HarmonyContact {
  final String id;
  final String familyId;
  final String name;
  final String remarks;
  final int updatedAt;

  const HarmonyContact({
    required this.id,
    required this.familyId,
    required this.name,
    this.remarks = '',
    this.updatedAt = 0,
  });

  factory HarmonyContact.fromJson(Map<String, dynamic> json) {
    return HarmonyContact(
      id: (json['id'] ?? '').toString(),
      familyId: (json['familyId'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      remarks: (json['remarks'] ?? '').toString(),
      updatedAt: _int(json['updatedAt']),
    );
  }
}

/// 家庭列表项（GET /api/user/families）。
class HarmonyFamilySummary {
  final String id;
  final String name;

  const HarmonyFamilySummary({required this.id, required this.name});

  factory HarmonyFamilySummary.fromJson(Map<String, dynamic> json) {
    return HarmonyFamilySummary(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
    );
  }
}

/// 家庭详细信息（GET /api/family/info），含邀请码。
class HarmonyFamilyInfo {
  final String id;
  final String name;
  final String inviteCode;

  const HarmonyFamilyInfo({
    required this.id,
    required this.name,
    required this.inviteCode,
  });

  factory HarmonyFamilyInfo.fromJson(Map<String, dynamic> json) {
    return HarmonyFamilyInfo(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      inviteCode: (json['inviteCode'] ?? json['invite_code'] ?? '').toString(),
    );
  }
}

/// 礼簿提醒（GET /api/stats/reminders）。
class HarmonyReminder {
  final String id;
  final String title;
  final int date;

  const HarmonyReminder({
    required this.id,
    required this.title,
    required this.date,
  });

  factory HarmonyReminder.fromJson(Map<String, dynamic> json) {
    return HarmonyReminder(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      date: _int(json['date']),
    );
  }
}

double _num(dynamic v) {
  if (v is num) return v.toDouble();
  return double.tryParse(v?.toString() ?? '') ?? 0;
}

int _int(dynamic v) {
  if (v is num) return v.toInt();
  return int.tryParse(v?.toString() ?? '') ?? 0;
}

/// 金额展示：整数不带小数，非整数保留两位，统一带 ¥。
String formatHarmonyAmount(double amount) {
  final abs = amount.abs();
  final text = abs == abs.roundToDouble()
      ? abs.toInt().toString()
      : abs.toStringAsFixed(2);
  return '¥$text';
}

/// 带符号的结余金额（正数 +¥，负数 -¥，零 ¥0）。
String formatHarmonySigned(double amount) {
  if (amount.abs() < 0.005) return '¥0';
  return '${amount > 0 ? '+' : '-'}${formatHarmonyAmount(amount)}';
}

/// 单笔往来的方向金额：收到 +¥、送出 -¥，扫一眼就知道钱往哪边走。
String formatHarmonyFlow(double amount, HarmonyType type) =>
    '${type == HarmonyType.receive ? '+' : '-'}${formatHarmonyAmount(amount)}';

String formatHarmonyDate(DateTime date) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)}';
}

String formatHarmonyDateTime(DateTime date) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}';
}

/// 把任意一组记录按最近 [months] 个月聚合成收送趋势（升序，补齐无数据月份）。
/// 统计页与联系人详情页共用，保证柱状图口径一致。
List<HarmonyMonthlyTrend> harmonyMonthlyTrends(
  List<HarmonyRecord> records, {
  int months = 6,
  DateTime? now,
}) {
  final base = now ?? DateTime.now();
  final keys = <String>[];
  for (var i = months - 1; i >= 0; i--) {
    final d = DateTime(base.year, base.month - i, 1);
    keys.add('${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}');
  }
  final give = <String, double>{for (final k in keys) k: 0};
  final receive = <String, double>{for (final k in keys) k: 0};
  for (final r in records) {
    if (!give.containsKey(r.monthKey)) continue;
    if (r.type == HarmonyType.give) {
      give[r.monthKey] = (give[r.monthKey] ?? 0) + r.amount;
    } else {
      receive[r.monthKey] = (receive[r.monthKey] ?? 0) + r.amount;
    }
  }
  return keys
      .map((k) => HarmonyMonthlyTrend(
            month: k,
            give: give[k] ?? 0,
            receive: receive[k] ?? 0,
          ))
      .toList();
}

/// 把任意一组记录按事项汇总金额（降序），用于事项分布环形图。
List<HarmonyCategoryItem> harmonyCategoryDistribution(
  List<HarmonyRecord> records,
) {
  final totals = <String, double>{};
  for (final r in records) {
    final key = r.eventType.isEmpty ? 'other' : r.eventType;
    totals[key] = (totals[key] ?? 0) + r.amount;
  }
  final items = totals.entries
      .map((e) => HarmonyCategoryItem(name: e.key, value: e.value))
      .toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return items;
}

/// 月份短标签：2026-12 → 12月；跨年时首月带年份（26/1）。
String harmonyMonthShortLabel(String month, {String? previousMonth}) {
  final parts = month.split('-');
  if (parts.length != 2) return month;
  final year = parts[0];
  final m = int.tryParse(parts[1]) ?? 0;
  if (previousMonth != null && previousMonth.split('-').first != year) {
    return "${year.substring(2)}/$m";
  }
  return '$m月';
}
