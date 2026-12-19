import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'moment_models.dart';
import 'moments_native.dart';
import 'moments_store.dart';
import 'zip_writer.dart';

class ExportOutcome {
  /// false 表示用户在系统保存界面点了取消。
  final bool saved;
  final int themeCount;
  final int entryCount;
  final String fileName;

  const ExportOutcome({
    required this.saved,
    required this.themeCount,
    required this.entryCount,
    required this.fileName,
  });
}

/// 导出 ZIP：原图照片 + 离线可打开的时间轴网页 index.html。
/// ZIP 先写到应用缓存目录，再交给系统文件保存界面（SAF），
/// 由用户自己选保存位置；全程不写手机图库、不需要存储权限。
class MomentsExporter {
  MomentsExporter._();

  /// [onProgress] 报告打包进度：done/total（index.html + 每张照片 + 收尾）。
  static Future<ExportOutcome> export({
    required bool allThemes,
    String? onlyThemeId,
    void Function(int done, int total)? onProgress,
  }) async {
    final store = MomentsStore.instance;
    await store.ensureLoaded();

    final selectedThemes = <MomentTheme>[];
    final themeEntries = <String, List<MomentEntry>>{};
    final all = store.themes;
    for (final t in all) {
      if (!allThemes && t.id != onlyThemeId) continue;
      final entries = store
          .entriesOf(t.id)
          .where((e) => store.existingPhotoIds(e).isNotEmpty)
          .toList()
        ..sort((a, b) {
          final byDate = a.date.compareTo(b.date);
          if (byDate != 0) return byDate;
          return a.createdAt.compareTo(b.createdAt);
        });
      if (entries.isEmpty) continue;
      selectedThemes.add(t);
      themeEntries[t.id] = entries;
    }

    var totalEntries = 0;
    for (final list in themeEntries.values) {
      totalEntries += list.length;
    }

    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final dateStamp = '${now.year}${two(now.month)}${two(now.day)}';

    String fileBase = 'ranzhi-moments';
    if (!allThemes) {
      final name = onlyThemeId == null ? '' : (store.themeById(onlyThemeId)?.name ?? '');
      final safe = _safeName(name);
      if (safe.isNotEmpty) fileBase = 'ranzhi-moments-$safe';
    } else {
      fileBase = 'ranzhi-moments-全部';
    }
    final fileName = '$fileBase-$dateStamp.zip';

    final tmp = await getTemporaryDirectory();
    final zipPath = p.join(
      tmp.path,
      'moments_export_${now.microsecondsSinceEpoch}.zip',
    );
    final jobs = <MapEntry<String, String>>[];
    for (final t in selectedThemes) {
      for (final e in themeEntries[t.id]!) {
        for (final pid in store.existingPhotoIds(e)) {
          jobs.add(MapEntry<String, String>(t.id, pid));
        }
      }
    }
    final totalSteps = jobs.length + 2; // index.html + 每张照片 + 收尾
    var step = 0;
    onProgress?.call(step, totalSteps);

    final zip = await ZipWriter.create(zipPath);
    try {
      final html = _buildHtml(
        store: store,
        themes: selectedThemes,
        themeEntries: themeEntries,
        exportedAt: now,
        totalEntries: totalEntries,
      );
      await zip.addBytes('index.html', utf8.encode(html));
      step++;
      onProgress?.call(step, totalSteps);

      for (final job in jobs) {
        final file = File(store.photoPathOfId(job.key, job.value));
        if (await file.exists()) {
          // 包内路径只用 ASCII，避免老解压软件中文名乱码；展示名在网页里。
          await zip.addFile('photos/${job.key}/${job.value}.jpg', file);
        }
        step++;
        onProgress?.call(step, totalSteps);
      }
      await zip.finish();
      step++;
      onProgress?.call(step, totalSteps);

      final uri = await MomentsNative.saveZip(tempPath: zipPath, fileName: fileName);
      return ExportOutcome(
        saved: uri != null,
        themeCount: selectedThemes.length,
        entryCount: totalEntries,
        fileName: fileName,
      );
    } finally {
      try {
        final f = File(zipPath);
        if (await f.exists()) await f.delete();
      } catch (_) {
        // 临时压缩包清理失败不影响导出结果。
      }
    }
  }

  /// 主题名做文件名时去掉非法字符并限长。
  static String _safeName(String raw) {
    var s = raw.trim().replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_');
    s = s.replaceAll(RegExp(r'_+'), '_');
    s = s.replaceAll(RegExp(r'^_+|_+$'), '');
    if (s.length > 24) s = s.substring(0, 24);
    return s;
  }

  static String _buildHtml({
    required MomentsStore store,
    required List<MomentTheme> themes,
    required Map<String, List<MomentEntry>> themeEntries,
    required DateTime exportedAt,
    required int totalEntries,
  }) {
    const esc = HtmlEscape();
    final exportDate =
        '${exportedAt.year}年${exportedAt.month}月${exportedAt.day}日';

    final sections = StringBuffer();
    if (themes.isEmpty) {
      sections.write('<section><p class="empty">这份导出里还没有带照片的记录。</p></section>');
    }
    for (final t in themes) {
      final entries = themeEntries[t.id] ?? const <MomentEntry>[];
      if (entries.isEmpty) continue;
      final first = entries.first.date;
      final last = entries.last.date;
      final span = first == last ? dotDate(first) : '${dotDate(first)} — ${dotDate(last)}';
      sections.write('<section>');
      sections.write('<div class="sec-head"><h2>${esc.convert(t.name)}</h2>');
      sections.write('<span class="count">${entries.length} 张 · ${esc.convert(span)}</span></div>');
      if (t.description.trim().isNotEmpty) {
        sections.write('<p class="desc">${esc.convert(t.description.trim())}</p>');
      }
      sections.write('<div class="timeline">');
      for (final e in entries) {
        final pids = store.existingPhotoIds(e);
        final note = e.note.trim();
        final multi = pids.length > 1;
        sections.write('<figure class="entry">');
        if (multi) {
          sections.write('<div class="imgs multi">');
          for (final pid in pids) {
            sections.write(
              '<img loading="lazy" src="photos/${t.id}/$pid.jpg" alt="${esc.convert(dotDate(e.date))}">',
            );
          }
          sections.write('</div>');
        } else if (pids.isNotEmpty) {
          sections.write(
            '<img loading="lazy" src="photos/${t.id}/${pids.first}.jpg" alt="${esc.convert(dotDate(e.date))}">',
          );
        }
        sections.write('<figcaption class="info">');
        sections.write('<div class="date"><span class="dot"></span>${esc.convert(dotDate(e.date))}</div>');
        if (note.isNotEmpty) {
          sections.write('<div class="note">${esc.convert(note)}</div>');
        }
        sections.write('</figcaption></figure>');
      }
      sections.write('</div></section>');
    }

    return '''<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>时光记 · 变化相册</title>
<style>
:root{--ink:#1b2522;--soft:#40504b;--muted:#74827c;--line:#e3e9e5;--paper:#f4f2ec;--card:#ffffff;--brand:#0f766e;}
*{box-sizing:border-box}
html{-webkit-text-size-adjust:100%}
body{margin:0;background:var(--paper);color:var(--ink);font-family:-apple-system,BlinkMacSystemFont,"PingFang SC","Noto Sans SC","Microsoft YaHei",sans-serif;line-height:1.6;-webkit-font-smoothing:antialiased}
.wrap{max-width:920px;margin:0 auto;padding:52px 20px 72px}
header{margin-bottom:42px}
.eyebrow{font-size:11px;letter-spacing:.2em;color:var(--brand);font-weight:700}
h1{font-size:32px;letter-spacing:-.02em;margin:10px 0 8px;line-height:1.22;font-weight:700}
.meta{font-size:13px;color:var(--muted);margin:0}
section{margin:0 0 50px}
.sec-head{display:flex;align-items:baseline;justify-content:space-between;gap:12px;border-bottom:1px solid var(--line);padding-bottom:10px;margin-bottom:20px}
h2{font-size:20px;margin:0;letter-spacing:-.01em;font-weight:700}
.count{font-size:12px;color:var(--muted);white-space:nowrap}
.desc{margin:-12px 0 18px;font-size:13px;line-height:1.6;color:var(--muted)}
.timeline{display:flex;flex-direction:column;gap:20px}
.entry{margin:0;background:var(--card);border:1px solid var(--line);border-radius:16px;overflow:hidden;box-shadow:0 1px 2px rgba(16,24,40,.04)}
.entry img{display:block;width:100%;height:auto;background:#e8eeeb}
.imgs.multi{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:3px;background:#e8eeeb}
.imgs.multi img{aspect-ratio:1/1;object-fit:cover}
.entry .info{padding:13px 15px 15px}
.date{display:flex;align-items:center;gap:8px;font-size:12px;font-weight:700;color:var(--brand);letter-spacing:.04em;font-variant-numeric:tabular-nums}
.date .dot{width:6px;height:6px;border-radius:50%;background:var(--brand);flex:none}
.note{font-size:14px;color:var(--soft);margin-top:6px;white-space:pre-wrap;word-break:break-word}
.empty{font-size:13px;color:var(--muted)}
footer{margin-top:36px;font-size:11px;color:var(--muted);text-align:center;letter-spacing:.02em}
@media(min-width:640px){.timeline{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:22px}}
@media print{body{background:#fff}.entry{break-inside:avoid;box-shadow:none}}
</style>
</head>
<body>
<div class="wrap">
<header>
  <div class="eyebrow">RANZHI · MOMENTS</div>
  <h1>时光记 · 变化相册</h1>
  <p class="meta">导出于 $exportDate · 共 ${themes.length} 个主题 / $totalEntries 条记录</p>
</header>
$sections
<footer>由「然之」App 导出 · 照片保存在本压缩包内，可离线浏览</footer>
</div>
</body>
</html>
''';
  }

  /// 供导出页展示：某范围下可导出的主题数与照片数。
  static Future<Map<String, int>> statsFor({required bool allThemes, String? onlyThemeId}) async {
    final store = MomentsStore.instance;
    await store.ensureLoaded();
    var themeCount = 0;
    var entryCount = 0;
    for (final t in store.themes) {
      if (!allThemes && t.id != onlyThemeId) continue;
      final n = store
          .entriesOf(t.id)
          .where((e) => store.existingPhotoIds(e).isNotEmpty)
          .length;
      if (n == 0) continue;
      themeCount++;
      entryCount += n;
    }
    return {'themes': themeCount, 'entries': entryCount};
  }
}
