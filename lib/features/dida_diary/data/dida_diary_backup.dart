import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../moments/data/moments_native.dart';
import 'dida_diary_api.dart';
import 'dida_diary_models.dart';

/// 滴答日记 JSON 备份（V2）：导出全部日记到文件并调起系统分享，
/// 以及从本地 .json 备份文件恢复日记。
///
/// 与网页版格式完全一致：文件内容是一个 DiaryEntry 数组，
/// 因此网页导出的备份可以在手机上导入，反之亦然。
class DidaDiaryBackup {
  /// 导出并调起系统分享面板，返回导出的日记篇数。
  /// 没有日记时返回 0，页面据此提示「暂无日记可备份」。
  static Future<int> export(DidaDiaryApi api) async {
    final entries = await api.exportDiaries();
    if (entries.isEmpty) return 0;
    final jsonText = const JsonEncoder.withIndent('  ').convert(
      entries.map((e) => e.toJson()).toList(),
    );
    final dir = await getTemporaryDirectory();
    final now = DateTime.now();
    final stamp = '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    final file = File('${dir.path}/dida-backup-$stamp.json');
    await file.writeAsString(jsonText, flush: true);
    try {
      await MomentsNative.shareFile(
        path: file.path,
        mimeType: 'application/json',
        title: '备份滴答日记',
      );
    } on MomentsNativeException catch (e) {
      throw DidaDiaryBackupException(e.message);
    }
    return entries.length;
  }

  /// 选择 .json 备份文件并导入，返回恢复的篇数；用户取消返回 null。
  static Future<int?> import(DidaDiaryApi api) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: false,
    );
    if (picked == null || picked.files.isEmpty) return null;
    final path = picked.files.single.path;
    if (path == null || path.isEmpty) {
      throw const DidaDiaryBackupException('无法读取选中的备份文件');
    }
    String raw;
    try {
      raw = await File(path).readAsString();
    } catch (_) {
      throw const DidaDiaryBackupException('备份文件读取失败，请重试');
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      throw const DidaDiaryBackupException('无法解析该备份文件，请确认是 JSON 格式');
    }
    if (decoded is! List) {
      throw const DidaDiaryBackupException('备份文件格式不对，应为日记列表');
    }
    final entries = decoded
        .whereType<Map>()
        .map((e) => DiaryEntry.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    if (entries.isEmpty) {
      throw const DidaDiaryBackupException('备份文件里没有日记');
    }
    return api.importDiaries(entries);
  }
}

/// 备份流程的可读异常。
class DidaDiaryBackupException implements Exception {
  final String message;

  const DidaDiaryBackupException(this.message);

  @override
  String toString() => message;
}
