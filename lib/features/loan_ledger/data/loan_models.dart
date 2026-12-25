import 'dart:convert';

/// 借还账本的数据模型。
///
/// 设计要点：
///  - 金额用「元」为单位的 double 存储，展示时统一格式化为 ¥x,xxx.xx；
///  - 方向只有「借出（别人欠我）」和「借入（我欠别人）」两种；
///  - 附件（图片/文件）以相对文件名保存在账本附件目录，清单 JSON 只存文件名，
///    这样同一台设备的目录换到另一台设备也能直接对上，便于 WebDAV 同步。

enum LoanDirection {
  /// 借出：钱借给别人，对方欠我。
  lend,

  /// 借入：向别人借钱，我欠对方。
  borrow,
}

enum LoanStatus {
  /// 未还。
  unpaid,

  /// 已还。
  paid,
}

extension LoanDirectionX on LoanDirection {
  String get label => this == LoanDirection.lend ? '借出' : '借入';
  String get short => this == LoanDirection.lend ? '借出' : '借入';
}

extension LoanStatusX on LoanStatus {
  String get label => this == LoanStatus.unpaid ? '未还' : '已还';
}

/// 根据文件名粗略判断是不是图片（仅用于展示缩略图与预览入口）。
bool loanIsImageName(String name) {
  final lower = name.toLowerCase();
  const exts = <String>[
    '.jpg',
    '.jpeg',
    '.png',
    '.gif',
    '.webp',
    '.bmp',
    '.heic'
  ];
  for (final ext in exts) {
    if (lower.endsWith(ext)) return true;
  }
  return false;
}

/// 金额格式化：¥1,200 / ¥1,200.50，去掉无意义的小数尾零。
String formatLoanAmount(double amount) {
  final abs = amount.abs();
  final hasCents = (abs * 100).round() % 100 != 0;
  final text = hasCents
      ? abs.toStringAsFixed(2)
      : (abs == abs.roundToDouble()
          ? abs.round().toString()
          : abs.toStringAsFixed(2));
  final parts = text.split('.');
  final intPart = parts[0].replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]},',
  );
  return '¥$intPart${parts.length > 1 ? '.${parts[1]}' : ''}';
}

/// 一条借款记录关联的附件（图片或文件）。
class LoanAttachment {
  final String id;
  final String name; // 原始文件名，用于展示
  final String file; // 附件目录内的相对文件名，用于本地与远端同步
  final int size;

  const LoanAttachment({
    required this.id,
    required this.name,
    required this.file,
    this.size = 0,
  });

  bool get isImage => loanIsImageName(name);

  String get sizeLabel {
    if (size <= 0) return '';
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(0)} KB';
    return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'file': file,
        'size': size,
      };

  factory LoanAttachment.fromJson(Map<String, dynamic> json) => LoanAttachment(
        id: (json['id'] ?? '').toString(),
        name: (json['name'] ?? '').toString(),
        file: (json['file'] ?? '').toString(),
        size: (json['size'] is num)
            ? (json['size'] as num).toInt()
            : int.tryParse('${json['size']}') ?? 0,
      );
}

/// 一个「借钱的人」：同一人名下可以有多笔借出/借入记录。
class LoanPerson {
  final String id;
  final String name;
  final String note;
  final int createdAt;

  const LoanPerson({
    required this.id,
    required this.name,
    this.note = '',
    this.createdAt = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'note': note,
        'createdAt': createdAt,
      };

  factory LoanPerson.fromJson(Map<String, dynamic> json) => LoanPerson(
        id: (json['id'] ?? '').toString(),
        name: (json['name'] ?? '').toString(),
        note: (json['note'] ?? '').toString(),
        createdAt: (json['createdAt'] is num)
            ? (json['createdAt'] as num).toInt()
            : int.tryParse('${json['createdAt']}') ?? 0,
      );
}

/// 一笔借款记录。
class LoanRecord {
  final String id;
  final String personId;
  final LoanDirection direction;
  final double amount;
  final String date; // yyyy-MM-dd
  final String note;
  final LoanStatus status;
  final List<LoanAttachment> attachments;
  final int createdAt;
  final int updatedAt;

  const LoanRecord({
    required this.id,
    required this.personId,
    required this.direction,
    required this.amount,
    required this.date,
    this.note = '',
    this.status = LoanStatus.unpaid,
    this.attachments = const [],
    this.createdAt = 0,
    this.updatedAt = 0,
  });

  bool get isUnpaid => status == LoanStatus.unpaid;

  LoanRecord copyWith({
    String? personId,
    LoanDirection? direction,
    double? amount,
    String? date,
    String? note,
    LoanStatus? status,
    List<LoanAttachment>? attachments,
    int? updatedAt,
  }) =>
      LoanRecord(
        id: id,
        personId: personId ?? this.personId,
        direction: direction ?? this.direction,
        amount: amount ?? this.amount,
        date: date ?? this.date,
        note: note ?? this.note,
        status: status ?? this.status,
        attachments: attachments ?? this.attachments,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'personId': personId,
        'direction': direction.name,
        'amount': amount,
        'date': date,
        'note': note,
        'status': status.name,
        'attachments': attachments.map((a) => a.toJson()).toList(),
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  factory LoanRecord.fromJson(Map<String, dynamic> json) {
    final rawDir = (json['direction'] ?? '').toString();
    final rawStatus = (json['status'] ?? '').toString();
    final rawAmount = json['amount'];
    return LoanRecord(
      id: (json['id'] ?? '').toString(),
      personId: (json['personId'] ?? '').toString(),
      direction: rawDir == 'borrow' ? LoanDirection.borrow : LoanDirection.lend,
      amount: (rawAmount is num)
          ? rawAmount.toDouble()
          : double.tryParse('$rawAmount') ?? 0,
      date: (json['date'] ?? '').toString(),
      note: (json['note'] ?? '').toString(),
      status: rawStatus == 'paid' ? LoanStatus.paid : LoanStatus.unpaid,
      attachments: (json['attachments'] is List)
          ? (json['attachments'] as List)
              .whereType<Map>()
              .map((e) => LoanAttachment.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
      createdAt: (json['createdAt'] is num)
          ? (json['createdAt'] as num).toInt()
          : int.tryParse('${json['createdAt']}') ?? 0,
      updatedAt: (json['updatedAt'] is num)
          ? (json['updatedAt'] as num).toInt()
          : int.tryParse('${json['updatedAt']}') ?? 0,
    );
  }
}

/// 整个账本的快照（写入本地 ledger.json，也是 WebDAV 同步的清单）。
class LoanLedger {
  final List<LoanPerson> persons;
  final List<LoanRecord> records;
  final int updatedAt;

  const LoanLedger({
    this.persons = const [],
    this.records = const [],
    this.updatedAt = 0,
  });

  bool get isEmpty => persons.isEmpty && records.isEmpty;

  Map<String, dynamic> toJson() => {
        'version': 1,
        'updatedAt': updatedAt,
        'persons': persons.map((p) => p.toJson()).toList(),
        'records': records.map((r) => r.toJson()).toList(),
      };

  String toJsonString() => jsonEncode(toJson());

  factory LoanLedger.fromJson(Map<String, dynamic> json) => LoanLedger(
        persons: (json['persons'] is List)
            ? (json['persons'] as List)
                .whereType<Map>()
                .map((e) => LoanPerson.fromJson(Map<String, dynamic>.from(e)))
                .toList()
            : const [],
        records: (json['records'] is List)
            ? (json['records'] as List)
                .whereType<Map>()
                .map((e) => LoanRecord.fromJson(Map<String, dynamic>.from(e)))
                .toList()
            : const [],
        updatedAt: (json['updatedAt'] is num)
            ? (json['updatedAt'] as num).toInt()
            : int.tryParse('${json['updatedAt']}') ?? 0,
      );

  factory LoanLedger.fromJsonString(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('账本文件格式不对');
    }
    return LoanLedger.fromJson(Map<String, dynamic>.from(decoded));
  }
}

/// 全账本汇总（总览页顶部三张卡）。
class LoanSummary {
  final double totalLent;
  final double totalBorrowed;
  final double unpaidLent;
  final double unpaidBorrowed;
  final int unpaidCount;
  final int recordCount;

  const LoanSummary({
    this.totalLent = 0,
    this.totalBorrowed = 0,
    this.unpaidLent = 0,
    this.unpaidBorrowed = 0,
    this.unpaidCount = 0,
    this.recordCount = 0,
  });

  /// 净额 = 借出 − 借入，正数表示别人欠我更多。
  double get net => totalLent - totalBorrowed;
  double get unpaidNet => unpaidLent - unpaidBorrowed;

  /// 是否有未结清的净额（用于首屏主卡判断方向）。
  bool get hasUnpaidDebt => unpaidNet.abs() > 0.001;

  /// 首屏主卡的一句话方向提示。
  String get unpaidHeadline =>
      !hasUnpaidDebt ? '已全部结清' : (unpaidNet > 0 ? '别人还欠我' : '我还欠别人');
}

/// 某个人的汇总（按人列表与人员明细页顶部）。
class PersonSummary {
  final LoanPerson person;
  final double lent;
  final double borrowed;
  final double unpaidLent;
  final double unpaidBorrowed;
  final int unpaidCount;
  final int recordCount;
  final String lastDate;

  const PersonSummary({
    required this.person,
    this.lent = 0,
    this.borrowed = 0,
    this.unpaidLent = 0,
    this.unpaidBorrowed = 0,
    this.unpaidCount = 0,
    this.recordCount = 0,
    this.lastDate = '',
  });

  /// 未结清净额：借出未还 − 借入未还，正数表示对方还欠我。
  double get unpaidNet => unpaidLent - unpaidBorrowed;
}
