import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'dart:io';

import '../../../shared/theme.dart';
import '../../photo_collage/data/collage_native.dart';
import '../data/score_models.dart';
import '../data/score_store.dart';

/// 结算页：按结算模板排名、归档、导出分享结算图片。
class ScoreResultPage extends StatefulWidget {
  final ScoreRoom room;

  const ScoreResultPage({Key? key, required this.room}) : super(key: key);

  @override
  State<ScoreResultPage> createState() => _ScoreResultPageState();
}

class _ScoreResultPageState extends State<ScoreResultPage> {
  final GlobalKey _cardKey = GlobalKey();
  bool _archived = false;
  bool _busy = false;

  Future<void> _archive() async {
    if (_archived) return;
    await ScoreStore.instance.ensureLoaded();
    await ScoreStore.instance.archive(widget.room);
    if (mounted) setState(() => _archived = true);
  }

  @override
  void initState() {
    super.initState();
    _archive(); // 进入结算页即自动归档
  }

  Future<String?> _renderPng() async {
    final ctx = _cardKey.currentContext;
    if (ctx == null) return null;
    final boundary = ctx.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return null;
    final ui.Image image = await boundary.toImage(pixelRatio: 2.0);
    final ByteData? byteData =
        await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) return null;
    final temp = await getTemporaryDirectory();
    final dir = Directory(p.join(temp.path, 'score_share'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File(
      p.join(dir.path, 'ranzhi-score-${DateTime.now().millisecondsSinceEpoch}.png'),
    );
    await file.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
    return file.path;
  }

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final path = await _renderPng();
      if (path == null) throw Exception('渲染失败');
      await CollageNative.shareFile(path: path, title: '分享计分结果');
    } on CollageNativeException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('生成分享图失败，请重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final path = await _renderPng();
      if (path == null) throw Exception('渲染失败');
      await CollageNative.saveToGallery(
        path: path,
        displayName: '然之计分结果.png',
      );
      _toast('已保存到相册');
    } on CollageNativeException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('保存失败，请重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _done() => Navigator.of(context).pop(true);

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        _done();
        return false;
      },
      child: Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('本局结算'),
        backgroundColor: AppTheme.surface,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.check_rounded),
          tooltip: '完成',
          onPressed: _done,
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: [
          RepaintBoundary(
            key: _cardKey,
            child: _ResultCard(room: widget.room),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _save,
                  icon: const Icon(Icons.save_alt_rounded, size: 18),
                  label: const Text('保存到相册'),
                  style: OutlinedButton.styleFrom(
                    primary: AppTheme.primary,
                    side: BorderSide(color: AppTheme.hairlineStrong),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _busy ? null : _share,
                  icon: const Icon(Icons.ios_share_rounded, size: 18),
                  label: const Text('分享图片'),
                  style: ElevatedButton.styleFrom(
                    primary: AppTheme.primary,
                    onPrimary: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_archived)
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.check_circle_rounded, size: 14, color: AppTheme.primary),
                  const SizedBox(width: 4),
                  Text(
                    '本局已存入对局存档',
                    style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: TextButton(
              onPressed: _done,
              child: const Text('完成，返回首页'),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

/// 可被渲染成图片的结算卡片。
class _ResultCard extends StatelessWidget {
  final ScoreRoom room;

  const _ResultCard({required this.room});

  @override
  Widget build(BuildContext context) {
    final ranked = room.settledPlayers();
    final date = room.endedAt > 0
        ? DateTime.fromMillisecondsSinceEpoch(room.endedAt)
        : DateTime.now();
    final dateText =
        '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppTheme.brandStart, AppTheme.brandEnd],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '然之 · 娱乐计分',
                style: TextStyle(
                  color: AppTheme.onDarkAccent,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                ),
              ),
              Text(dateText, style: const TextStyle(color: Colors.white70, fontSize: 11)),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            '本局结算',
            style: TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            room.settleTemplate.label,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
          const SizedBox(height: 18),
          if (ranked.isEmpty)
            const Text('本局没有玩家', style: TextStyle(color: Colors.white70))
          else
            ...ranked.asMap().entries.map((e) => _rankRow(e.key + 1, e.value)),
          const SizedBox(height: 14),
          Text(
            '共 ${room.records.length} 次分数变更',
            style: const TextStyle(color: Colors.white60, fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _rankRow(int rank, ScorePlayer p) {
    final medal = rank == 1 ? '🥇' : (rank == 2 ? '🥈' : (rank == 3 ? '🥉' : '  '));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: Text(
              medal,
              style: const TextStyle(fontSize: 18),
            ),
          ),
          Text('$rank', style: const TextStyle(color: Colors.white70, fontSize: 13)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              p.name,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            '${p.score > 0 ? '+' : ''}${p.score}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
