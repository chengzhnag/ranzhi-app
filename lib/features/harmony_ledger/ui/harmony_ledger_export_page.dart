import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../../photo_collage/data/collage_native.dart';
import '../data/harmony_models.dart';
import 'harmony_widgets.dart';

/// 礼簿长图导出页（V2）：先预览礼簿汇总与明细长图，再保存到相册或系统分享。
/// 图片由 RepaintBoundary 直接渲染，沿用拼图工坊 / 行迹攻略的原生保存分享通道。
class HarmonyLedgerExportPage extends StatefulWidget {
  final HarmonyLedger ledger;
  final List<HarmonyRecord> records;

  const HarmonyLedgerExportPage({
    Key? key,
    required this.ledger,
    required this.records,
  }) : super(key: key);

  @override
  State<HarmonyLedgerExportPage> createState() =>
      _HarmonyLedgerExportPageState();
}

/// 礼尚账本导出长图公共能力：礼簿长图与时间轴长图共用同一渲染与原生通道。
/// 图片落在 cache/harmony_ledger_export/，已在 file_paths.xml 对 FileProvider 授权，
/// 系统分享才能正常拿到 content:// 临时读取权限。
Future<String?> renderHarmonyExportPng(GlobalKey key) async {
  final ctx = key.currentContext;
  if (ctx == null) return null;
  final boundary = ctx.findRenderObject();
  if (boundary is! RenderRepaintBoundary) return null;
  await WidgetsBinding.instance.endOfFrame;
  final size = boundary.size;
  if (size.width <= 0 || size.height <= 0) return null;
  var ratio = 1080 / size.width;
  if (ratio > 2.0) ratio = 2.0;
  if (ratio < 1.0) ratio = 1.0;
  const maxHeight = 12000.0;
  if (size.height * ratio > maxHeight) ratio = maxHeight / size.height;
  if (ratio < 0.5) ratio = 0.5;
  final image = await boundary.toImage(pixelRatio: ratio);
  final ByteData? data =
      await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  if (data == null) return null;
  final temp = await getTemporaryDirectory();
  final dir = Directory(p.join(temp.path, 'harmony_ledger_export'));
  if (!await dir.exists()) await dir.create(recursive: true);
  final file = File(
    p.join(
      dir.path,
      'ranzhi-ledger-${DateTime.now().millisecondsSinceEpoch}.png',
    ),
  );
  await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
  // 只保留最新一张导出图，避免临时目录堆积。
  try {
    await for (final ent in dir.list()) {
      if (ent is File && ent.path != file.path) {
        try {
          await ent.delete();
        } catch (_) {
          // 单文件清理失败不影响本次导出。
        }
      }
    }
  } catch (_) {
    // 目录枚举失败忽略。
  }
  return file.path;
}

Future<void> saveHarmonyExportPng({
  required String path,
  required String displayName,
}) =>
    CollageNative.saveToGallery(path: path, displayName: displayName);

Future<void> shareHarmonyExportPng({
  required String path,
  required String title,
}) =>
    CollageNative.shareFile(path: path, title: title);

class _HarmonyLedgerExportPageState extends State<HarmonyLedgerExportPage> {
  final GlobalKey _cardKey = GlobalKey();
  bool _busy = false;

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final path = await renderHarmonyExportPng(_cardKey);
      if (path == null) throw const CollageNativeException('生成图片失败');
      final safeTitle = widget.ledger.title.replaceAll(
        RegExp(r'[\\/:*?"<>|]'),
        '_',
      );
      await saveHarmonyExportPng(
        path: path,
        displayName: '礼簿-$safeTitle.png',
      );
      _toast('已保存到相册');
    } on CollageNativeException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('生成礼簿长图失败，请重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final path = await renderHarmonyExportPng(_cardKey);
      if (path == null) throw const CollageNativeException('生成图片失败');
      await shareHarmonyExportPng(
        path: path,
        title: '分享礼簿「${widget.ledger.title}」',
      );
    } on CollageNativeException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('分享礼簿失败，请重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.ledger;
    return RzScaffold(
      title: '导出礼簿长图',
      eyebrow: 'EXPORT LEDGER',
      caption: '可保存相册或发给你家人核对',
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              children: [
                RepaintBoundary(
                  key: _cardKey,
                  child: _ExportCard(ledger: l, records: widget.records),
                ),
              ],
            ),
          ),
          harmonyExportActionBar(
            busy: _busy,
            onSave: _save,
            onShare: _share,
          ),
        ],
      ),
    );
  }
}

/// 导出长图页的常驻底部操作栏：记录再多也不用滚到最底部才能保存 / 分享。
Widget harmonyExportActionBar({
  required bool busy,
  required VoidCallback onSave,
  required VoidCallback onShare,
}) {
  return DecoratedBox(
    decoration: BoxDecoration(
      color: AppTheme.surface,
      border: Border(top: BorderSide(color: AppTheme.hairline)),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        children: [
          Expanded(
            child: HarmonyPrimaryButton(
              label: '保存到相册',
              icon: Icons.save_alt_rounded,
              height: 42,
              loading: busy,
              onPressed: busy ? null : onSave,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: HarmonySecondaryButton(
              label: '系统分享这张长图',
              icon: Icons.share_outlined,
              height: 42,
              fullWidth: true,
              loading: busy,
              onPressed: busy ? null : onShare,
            ),
          ),
        ],
      ),
    ),
  );
}

class _ExportCard extends StatelessWidget {
  final HarmonyLedger ledger;
  final List<HarmonyRecord> records;

  const _ExportCard({Key? key, required this.ledger, required this.records})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    final net = ledger.totalReceived - ledger.totalGiven;
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.hairline),
      ),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.card_giftcard_rounded,
                  size: 16, color: HarmonyTone.give),
              const SizedBox(width: 6),
              Text(
                '礼尚 · 礼簿',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: HarmonyTone.give,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            ledger.title,
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w700,
              color: AppTheme.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${ledger.dateText}${ledger.description.isNotEmpty ? ' · ${ledger.description}' : ''}',
            style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            decoration: BoxDecoration(
              color: AppTheme.surfaceAlt,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _stat(
                    '收到',
                    formatHarmonyAmount(ledger.totalReceived),
                    HarmonyTone.receive,
                  ),
                ),
                Expanded(
                  child: _stat(
                    '送出',
                    formatHarmonyAmount(ledger.totalGiven),
                    HarmonyTone.give,
                  ),
                ),
                Expanded(
                  child: _stat('结余', formatHarmonySigned(net), AppTheme.ink),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Container(
                width: 3,
                height: 13,
                margin: const EdgeInsets.only(right: 7),
                decoration: BoxDecoration(
                  color: AppTheme.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Text(
                '往来明细',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.inkSoft,
                ),
              ),
              const Spacer(),
              Text(
                '共 ${records.length} 笔',
                style: TextStyle(fontSize: 11, color: AppTheme.muted),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (records.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text(
                '这本礼簿还没有记录',
                style: TextStyle(fontSize: 12, color: AppTheme.faint),
              ),
            )
          else
            ...records.asMap().entries.map(
                  (entry) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _ExportRow(
                      index: entry.key + 1,
                      record: entry.value,
                    ),
                  ),
                ),
          const SizedBox(height: 10),
          Container(height: 1, color: AppTheme.hairline),
          const SizedBox(height: 10),
          Text(
            '由「然之 · 礼尚账本」生成',
            style: TextStyle(fontSize: 10, color: AppTheme.faint),
          ),
        ],
      ),
    );
  }

  Widget _stat(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 10.5, color: AppTheme.muted)),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: TextStyle(
              fontFamily: AppTheme.mono,
              fontFeatures: AppTheme.tabular,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

class _ExportRow extends StatelessWidget {
  final int index;
  final HarmonyRecord record;

  const _ExportRow({Key? key, required this.index, required this.record})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isGive = record.type == HarmonyType.give;
    final color = isGive ? HarmonyTone.give : HarmonyTone.receive;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 20,
            child: Text(
              '$index',
              style: TextStyle(
                fontFamily: AppTheme.mono,
                fontSize: 10.5,
                color: AppTheme.faint,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  record.personName.isEmpty ? '未填写姓名' : record.personName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${harmonyEventLabel(record.eventType)} · ${record.dateText}',
                  style: TextStyle(fontSize: 10.5, color: AppTheme.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            formatHarmonyFlow(record.amount, record.type),
            style: TextStyle(
              fontFamily: AppTheme.mono,
              fontFeatures: AppTheme.tabular,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
