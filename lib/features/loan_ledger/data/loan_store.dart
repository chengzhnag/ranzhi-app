import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'loan_models.dart';

/// 从云端恢复时的合并报告。
class LoanRestoreReport {
  int addedPersons = 0;
  int addedRecords = 0;
  int updatedRecords = 0;
  int downloadedAttachments = 0;
}

/// 借还账本本地存储：一份 ledger.json + 一个 attachments/ 目录。
///
/// 所有写入都是「先写临时文件再原子改名」，避免中途崩溃破坏账本；
/// 附件按 id 前缀命名保存在 attachments/，记录删除时同步清理对应文件。
/// 类本身继承 ChangeNotifier，UI 用 AnimatedBuilder 监听即可自动刷新。
class LoanStore extends ChangeNotifier {
  LoanStore._({required Directory dir}) : _dir = dir;

  static LoanStore? _instance;

  /// 全局单例：目录在首次使用时通过 path_provider 解析。
  static LoanStore get instance {
    if (_instance == null) {
      throw StateError('请先 await LoanStore.ensureInitialized()');
    }
    return _instance!;
  }

  /// 尚未初始化时返回 null，供首页等只做展示的场景安全读取。
  static LoanStore? get instanceOrNull => _instance;

  /// 供测试注入自定义目录。
  static Future<LoanStore> forDirectory(Directory dir) async {
    final store = LoanStore._(dir: dir);
    await store.load();
    return store;
  }

  static Future<LoanStore> ensureInitialized() async {
    if (_instance != null) return _instance!;
    final base = await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'loan_ledger'));
    final store = LoanStore._(dir: dir);
    await store.load();
    _instance = store;
    return store;
  }

  final Directory _dir;
  LoanLedger _ledger = const LoanLedger();
  bool _loaded = false;
  bool _autoBackup = false;

  /// 本地数据变化后的自动备份回调（main 里接线到 LoanSyncService）。
  Future<void> Function()? onLocalMutation;

  bool get loaded => _loaded;
  bool get autoBackup => _autoBackup;
  LoanLedger get ledger => _ledger;
  List<LoanPerson> get persons => _ledger.persons;
  List<LoanRecord> get records => _ledger.records;

  File get settingsFile => File(p.join(_dir.path, 'loan_settings.json'));

  Directory get rootDir => _dir;
  Directory get attachmentsDir => Directory(p.join(_dir.path, 'attachments'));
  File get ledgerFile => File(p.join(_dir.path, 'ledger.json'));

  /// 账本目录内用于同步的清单文件名（相对 _dir）。
  static const String manifestFileName = 'ledger.json';
  static const String remoteDir = 'ranzhi/loan_ledger';
  static const String remoteFilesDir = 'ranzhi/loan_ledger/files';

  Future<void> load() async {
    await _dir.create(recursive: true);
    await attachmentsDir.create(recursive: true);
    try {
      if (await ledgerFile.exists()) {
        final raw = await ledgerFile.readAsString();
        _ledger = LoanLedger.fromJsonString(raw);
      } else {
        _ledger = const LoanLedger();
      }
    } catch (_) {
      // 清单损坏时不要崩溃，按空账本处理，下次保存会覆盖。
      _ledger = const LoanLedger();
    }
    try {
      if (await settingsFile.exists()) {
        final decoded = jsonDecode(await settingsFile.readAsString());
        if (decoded is Map) _autoBackup = decoded['autoBackup'] == true;
      }
    } catch (_) {
      _autoBackup = false;
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _persistSettings() async {
    try {
      final tmp = File('${settingsFile.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({'autoBackup': _autoBackup}),
        flush: true,
      );
      await tmp.rename(settingsFile.path);
    } catch (_) {
      // 设置保存失败不影响主流程。
    }
  }

  Future<void> setAutoBackup(bool enabled) async {
    if (enabled == _autoBackup) return;
    _autoBackup = enabled;
    await _persistSettings();
    notifyListeners();
  }

  void _fireLocalMutation() {
    final cb = onLocalMutation;
    if (cb == null) return;
    Future<void>(() async {
      try {
        await cb();
      } catch (_) {
        // 自动备份失败不影响本机保存。
      }
    });
  }

  Future<void> _persist() async {
    await _dir.create(recursive: true);
    await attachmentsDir.create(recursive: true);
    final tmp = File('${ledgerFile.path}.tmp');
    await tmp.writeAsString(_ledger.toJsonString());
    if (await ledgerFile.exists()) {
      await ledgerFile.delete();
    }
    await tmp.rename(ledgerFile.path);
    notifyListeners();
    _fireLocalMutation();
  }

  /// 用一份外部账本整体替换本地（WebDAV 下载后调用）。
  /// 附件文件由同步服务先下载到 attachments/，本方法只替换清单。
  Future<void> replaceLedger(LoanLedger next) async {
    _ledger = next;
    await _persist();
  }

  /// 从云端账本补齐本机（与时光记同款「只补齐、不删除」语义）：
  ///  - 人员：按 id 并集，本机没有的补进来；
  ///  - 记录：按 id 并集，本机没有的补进来，同 id 以 updatedAt 较新的为准；
  ///  - 附件：按云端清单下载本机缺失的文件，失败则对应附件不写入记录。
  /// 本机独有的内容一律保留，不做删除。
  Future<LoanRestoreReport> restoreFromRemote({
    required LoanLedger remote,
    required Future<List<int>?> Function(String file) fetchAttachment,
  }) async {
    final report = LoanRestoreReport();
    final persons = List<LoanPerson>.from(_ledger.persons);
    final records = List<LoanRecord>.from(_ledger.records);
    LoanPerson? personById(String id) {
      for (final p in persons) {
        if (p.id == id) return p;
      }
      return null;
    }

    // 人员：并集，较新者胜。
    for (final rp in remote.persons) {
      if (rp.id.isEmpty) continue;
      final local = personById(rp.id);
      if (local == null) {
        persons.add(rp);
        report.addedPersons++;
      } else if (rp.createdAt > local.createdAt) {
        final idx = persons.indexWhere((p) => p.id == rp.id);
        if (idx >= 0) persons[idx] = rp;
      }
    }

    Future<String?> ensureAttachment(String file) async {
      final name = p.basename(file);
      if (name.isEmpty) return null;
      final dest = File(p.join(attachmentsDir.path, name));
      if (await dest.exists()) return name;
      List<int>? bytes;
      try {
        bytes = await fetchAttachment(name);
      } catch (_) {
        bytes = null;
      }
      if (bytes == null || bytes.isEmpty) return null;
      await attachmentsDir.create(recursive: true);
      final part = File('${dest.path}.part');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(dest.path);
      report.downloadedAttachments++;
      return name;
    }

    // 记录：逐条补齐，同 id 以更新时间较新的为准。
    for (final rr in remote.records) {
      if (rr.id.isEmpty || rr.personId.isEmpty) continue;
      if (personById(rr.personId) == null) continue; // 孤儿记录丢弃
      final atts = <LoanAttachment>[];
      for (final a in rr.attachments) {
        final name = await ensureAttachment(a.file);
        if (name != null) {
          atts.add(LoanAttachment(
            id: a.id,
            name: a.name,
            file: name,
            size: a.size,
          ));
        }
      }
      final merged = rr.copyWith(attachments: atts);
      final idx = records.indexWhere((r) => r.id == rr.id);
      if (idx < 0) {
        records.add(merged);
        report.addedRecords++;
      } else {
        final local = records[idx];
        // 同一条记录：只在本机较旧时采用云端版本；本机删掉的附件文件不复活。
        if (merged.updatedAt > local.updatedAt) {
          final kept = <LoanAttachment>[];
          for (final a in merged.attachments) {
            if (await File(p.join(attachmentsDir.path, a.file)).exists()) {
              kept.add(a);
            }
          }
          records[idx] = merged.copyWith(attachments: kept);
          report.updatedRecords++;
        }
      }
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    _ledger = LoanLedger(
      persons: persons,
      records: records,
      updatedAt: now,
    );
    await _persist();
    return report;
  }

  String _newId() {
    final ts = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final rand = Random().nextInt(0x7FFFFFFF).toRadixString(36);
    return 'ln$ts$rand';
  }

  // ── 人员 CRUD ────────────────────────────────────────────────────────

  Future<LoanPerson> addPerson({
    required String name,
    String note = '',
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw const LoanInputException('请填写姓名');
    final person = LoanPerson(
      id: _newId(),
      name: trimmed,
      note: note.trim(),
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    _ledger = LoanLedger(
      persons: [..._ledger.persons, person],
      records: _ledger.records,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _persist();
    return person;
  }

  Future<void> updatePerson(
    String id, {
    required String name,
    String note = '',
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw const LoanInputException('请填写姓名');
    _ledger = LoanLedger(
      persons: _ledger.persons
          .map((p) => p.id == id
              ? LoanPerson(
                  id: p.id,
                  name: trimmed,
                  note: note.trim(),
                  createdAt: p.createdAt,
                )
              : p)
          .toList(),
      records: _ledger.records,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _persist();
  }

  /// 删除人员时连同其名下记录与附件一起清理。
  Future<void> deletePerson(String id) async {
    final removed = _ledger.records.where((r) => r.personId == id).toList();
    await _deleteAttachmentFilesOf(removed);
    _ledger = LoanLedger(
      persons: _ledger.persons.where((p) => p.id != id).toList(),
      records: _ledger.records.where((r) => r.personId != id).toList(),
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _persist();
  }

  // ── 记录 CRUD ────────────────────────────────────────────────────────

  Future<LoanRecord> addRecord({
    required String personId,
    required LoanDirection direction,
    required double amount,
    required String date,
    String note = '',
    LoanStatus status = LoanStatus.unpaid,
    List<LoanAttachment> attachments = const [],
  }) async {
    if (!_ledger.persons.any((p) => p.id == personId)) {
      throw const LoanInputException('请选择借钱的人');
    }
    if (amount <= 0) throw const LoanInputException('金额要大于 0');
    final now = DateTime.now().millisecondsSinceEpoch;
    final record = LoanRecord(
      id: _newId(),
      personId: personId,
      direction: direction,
      amount: amount,
      date: date.trim().isEmpty ? _todayDate() : date.trim(),
      note: note.trim(),
      status: status,
      attachments: attachments,
      createdAt: now,
      updatedAt: now,
    );
    _ledger = LoanLedger(
      persons: _ledger.persons,
      records: [..._ledger.records, record],
      updatedAt: now,
    );
    await _persist();
    return record;
  }

  Future<void> updateRecord(LoanRecord record) async {
    final old = _ledger.records.where((r) => r.id == record.id);
    if (old.isEmpty) return;
    // 删除编辑时移除掉的附件文件。
    final kept = record.attachments.map((a) => a.file).toSet();
    for (final a in old.first.attachments) {
      if (!kept.contains(a.file)) {
        await _deleteAttachmentFile(a.file);
      }
    }
    _ledger = LoanLedger(
      persons: _ledger.persons,
      records: _ledger.records
          .map((r) => r.id == record.id
              ? record.copyWith(
                  updatedAt: DateTime.now().millisecondsSinceEpoch)
              : r)
          .toList(),
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _persist();
  }

  Future<void> deleteRecord(String id) async {
    final removed = _ledger.records.where((r) => r.id == id).toList();
    await _deleteAttachmentFilesOf(removed);
    _ledger = LoanLedger(
      persons: _ledger.persons,
      records: _ledger.records.where((r) => r.id != id).toList(),
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _persist();
  }

  // ── 附件管理 ─────────────────────────────────────────────────────────

  /// 把外部选中的图片/文件复制进账本附件目录，返回可写进记录的附件元数据。
  Future<List<LoanAttachment>> importAttachments(List<String> paths) async {
    await attachmentsDir.create(recursive: true);
    final result = <LoanAttachment>[];
    for (final path in paths) {
      final src = File(path);
      if (!await src.exists()) continue;
      final size = await src.length();
      if (size > 20 * 1024 * 1024) {
        throw const LoanInputException('单个附件不能超过 20MB');
      }
      final id = _newId();
      final original = p.basename(path);
      final safe = original.replaceAll(RegExp(r'[^\w.\-\u4e00-\u9fff]'), '_');
      final file = '${id}_$safe';
      await src.copy(p.join(attachmentsDir.path, file));
      result.add(LoanAttachment(
        id: id,
        name: original,
        file: file,
        size: size,
      ));
    }
    return result;
  }

  /// 已落盘的附件绝对路径；不存在时返回 null。
  String? attachmentPath(LoanAttachment attachment) {
    final path = p.join(attachmentsDir.path, attachment.file);
    // 只允许访问附件目录内的文件，防止清单里的路径穿越。
    if (!path.startsWith(attachmentsDir.path)) return null;
    return path;
  }

  Future<void> _deleteAttachmentFile(String file) async {
    try {
      final f = File(p.join(attachmentsDir.path, p.basename(file)));
      if (await f.exists()) await f.delete();
    } catch (_) {
      // 删除失败不影响账本主流程。
    }
  }

  Future<void> _deleteAttachmentFilesOf(List<LoanRecord> records) async {
    for (final r in records) {
      for (final a in r.attachments) {
        await _deleteAttachmentFile(a.file);
      }
    }
  }

  /// 列出当前记录实际引用到的附件文件名（供同步上传，避免上传孤儿文件）。
  Set<String> referencedAttachmentFiles() {
    final files = <String>{};
    for (final r in _ledger.records) {
      for (final a in r.attachments) {
        if (a.file.isNotEmpty) files.add(p.basename(a.file));
      }
    }
    return files;
  }

  // ── 汇总与查询 ───────────────────────────────────────────────────────

  LoanSummary get summary {
    double lent = 0, borrowed = 0, unpaidLent = 0, unpaidBorrowed = 0;
    var unpaidCount = 0;
    for (final r in _ledger.records) {
      if (r.direction == LoanDirection.lend) {
        lent += r.amount;
        if (r.isUnpaid) unpaidLent += r.amount;
      } else {
        borrowed += r.amount;
        if (r.isUnpaid) unpaidBorrowed += r.amount;
      }
      if (r.isUnpaid) unpaidCount++;
    }
    return LoanSummary(
      totalLent: lent,
      totalBorrowed: borrowed,
      unpaidLent: unpaidLent,
      unpaidBorrowed: unpaidBorrowed,
      unpaidCount: unpaidCount,
      recordCount: _ledger.records.length,
    );
  }

  List<LoanRecord> recordsFor(String personId) {
    final list = _ledger.records.where((r) => r.personId == personId).toList();
    list.sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  PersonSummary? summaryFor(String personId) {
    final person = _ledger.persons.where((p) => p.id == personId);
    if (person.isEmpty) return null;
    return _summarize(person.first);
  }

  /// 按人汇总，默认按「未结清净额绝对值 + 最近记录日期」排序，欠得多的排前面。
  List<PersonSummary> get personSummaries {
    final list = _ledger.persons.map(_summarize).toList();
    list.sort((a, b) {
      final cmp = b.unpaidNet.abs().compareTo(a.unpaidNet.abs());
      if (cmp != 0) return cmp;
      return b.lastDate.compareTo(a.lastDate);
    });
    return list;
  }

  PersonSummary _summarize(LoanPerson person) {
    double lent = 0, borrowed = 0, unpaidLent = 0, unpaidBorrowed = 0;
    var unpaidCount = 0;
    var lastDate = '';
    var count = 0;
    for (final r in _ledger.records) {
      if (r.personId != person.id) continue;
      count++;
      if (r.date.compareTo(lastDate) > 0) lastDate = r.date;
      if (r.direction == LoanDirection.lend) {
        lent += r.amount;
        if (r.isUnpaid) unpaidLent += r.amount;
      } else {
        borrowed += r.amount;
        if (r.isUnpaid) unpaidBorrowed += r.amount;
      }
      if (r.isUnpaid) unpaidCount++;
    }
    return PersonSummary(
      person: person,
      lent: lent,
      borrowed: borrowed,
      unpaidLent: unpaidLent,
      unpaidBorrowed: unpaidBorrowed,
      unpaidCount: unpaidCount,
      recordCount: count,
      lastDate: lastDate,
    );
  }

  static String _todayDate() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
  }
}

/// 输入校验异常：UI 直接展示 message。
class LoanInputException implements Exception {
  final String message;
  const LoanInputException(this.message);

  @override
  String toString() => message;
}
