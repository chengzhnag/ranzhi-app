import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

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
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
          children: [
            RepaintBoundary(
              key: _cardKey,
              child: _ResultCard(room: widget.room),
            ),
            const SizedBox(height: 16),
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
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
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
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_archived)
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryWash,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_circle_rounded, size: 13, color: AppTheme.primary),
                      const SizedBox(width: 5),
                      Text(
                        '本局已存入对局存档',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: TextButton.icon(
                onPressed: _done,
                icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                label: const Text('完成，返回首页'),
                style: TextButton.styleFrom(
                  primary: AppTheme.primary,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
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

  static const Color _gold = Color(0xFFFFD166);
  static const Color _silver = Color(0xFFE4EAF1);
  static const Color _bronze = Color(0xFFEAB58B);

  static const Color _goldInk = Color(0xFF5B3D00);
  static const Color _silverInk = Color(0xFF3E4A57);
  static const Color _bronzeInk = Color(0xFF5A3217);

  Color _rankBg(int rank) {
    if (rank == 1) return _gold;
    if (rank == 2) return _silver;
    if (rank == 3) return _bronze;
    return Colors.white.withOpacity(0.14);
  }

  Color _rankInk(int rank) {
    if (rank == 1) return _goldInk;
    if (rank == 2) return _silverInk;
    if (rank == 3) return _bronzeInk;
    return Colors.white;
  }

  String _dateText(DateTime d) =>
      '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';

  String _durationText() {
    if (room.startedAt <= 0 || room.endedAt <= 0) return '';
    final ms = room.endedAt - room.startedAt;
    if (ms <= 0) return '';
    if (ms < 60000) return '1 分钟内';
    final mins = (ms / 60000).round();
    if (mins < 60) return '$mins 分钟';
    final h = mins ~/ 60;
    final m = mins % 60;
    return m == 0 ? '$h 小时' : '$h 小时 $m 分';
  }

  /// 同分并列：按分数排序的模板里，同分玩家共享前一名次（1、1、3）。
  List<int> _ranks(List<ScorePlayer> list, bool byScore) {
    final out = <int>[];
    var lastScore = 0;
    var lastRank = 0;
    for (var i = 0; i < list.length; i++) {
      if (byScore && i > 0 && list[i].score == lastScore) {
        out.add(lastRank);
      } else {
        out.add(i + 1);
        lastRank = i + 1;
      }
      lastScore = list[i].score;
    }
    return out;
  }

  String _signed(int n) => n > 0 ? '+$n' : '$n';

  String _initial(String name) {
    final t = name.trim();
    if (t.isEmpty) return '?';
    return String.fromCharCode(t.runes.first);
  }

  @override
  Widget build(BuildContext context) {
    final tpl = room.settleTemplate;
    final ranked = room.settledPlayers();
    final byScore = tpl != SettleTemplate.all;
    final ranks = _ranks(ranked, byScore);
    final date = room.endedAt > 0
        ? DateTime.fromMillisecondsSinceEpoch(room.endedAt)
        : DateTime.now();
    final duration = _durationText();
    final emptyText = tpl == SettleTemplate.winner ? '本局没有正分玩家' : '本局没有玩家';
    final subtitle = tpl == SettleTemplate.winner
        ? '只展示本局正分玩家'
        : (tpl == SettleTemplate.all ? '按入座顺序展示全部玩家' : '按分数从高到低排列');
    final championLabel = tpl == SettleTemplate.winner ? '本局赢家' : '本局冠军';

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppTheme.brandStart, AppTheme.brandEnd],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              right: -46,
              top: -54,
              child: Container(
                width: 170,
                height: 170,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withOpacity(0.07),
                ),
              ),
            ),
            Positioned(
              left: -60,
              bottom: -86,
              child: Container(
                width: 190,
                height: 190,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withOpacity(0.05),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _header(date),
                  const SizedBox(height: 16),
                  _titleRow(tpl),
                  const SizedBox(height: 5),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.66),
                      fontSize: 11,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (ranked.isEmpty)
                    _emptyState(emptyText)
                  else if (byScore) ...[
                    _champion(ranks[0], ranked[0], championLabel),
                    if (ranked.length > 1) ...[
                      const SizedBox(height: 10),
                      ...List.generate(ranked.length - 1, (i) {
                        final idx = i + 1;
                        return _row(
                          ranks[idx],
                          ranked[idx],
                          isLast: idx == ranked.length - 1,
                        );
                      }),
                    ],
                  ] else
                    ...List.generate(
                      ranked.length,
                      (i) => _row(ranks[i], ranked[i], isLast: i == ranked.length - 1),
                    ),
                  _footer(duration),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(DateTime date) {
    return Row(
      children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.18),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white.withOpacity(0.22)),
          ),
          child: const Text(
            '然',
            style: TextStyle(
              color: Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '娱乐计分',
          style: TextStyle(
            color: Colors.white.withOpacity(0.92),
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
        const Spacer(),
        Text(
          _dateText(date),
          style: TextStyle(
            color: Colors.white.withOpacity(0.62),
            fontSize: 11,
            letterSpacing: 0.3,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _titleRow(SettleTemplate tpl) {
    return Row(
      children: [
        const Text(
          '本局结算',
          style: TextStyle(
            color: Colors.white,
            fontSize: 25,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            height: 1.1,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.16),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            tpl.label,
            style: TextStyle(
              color: Colors.white.withOpacity(0.95),
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
            ),
          ),
        ),
      ],
    );
  }

  Widget _champion(int rank, ScorePlayer p, String label) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.14),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.2)),
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.2),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withOpacity(0.38), width: 1.5),
            ),
            child: Text(
              _initial(p.name),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.emoji_events_rounded, size: 14, color: _gold),
                    const SizedBox(width: 4),
                    Text(
                      label,
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.82),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          height: 1.2,
                        ),
                      ),
                    ),
                    if (p.isHost) ...[
                      const SizedBox(width: 6),
                      _tag('房主'),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _signed(p.score),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.w800,
              height: 1,
              letterSpacing: -0.8,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(int rank, ScorePlayer p, {required bool isLast}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(
        border: isLast
            ? null
            : Border(bottom: BorderSide(color: Colors.white.withOpacity(0.10))),
      ),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _rankBg(rank),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '$rank',
              style: TextStyle(
                color: _rankInk(rank),
                fontSize: 11,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.16),
              shape: BoxShape.circle,
            ),
            child: Text(
              _initial(p.name),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (p.isHost) ...[
                  const SizedBox(width: 5),
                  _tag('房主'),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _signed(p.score),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w800,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tag(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.16),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: Colors.white.withOpacity(0.88),
          fontSize: 9,
          fontWeight: FontWeight.w700,
          height: 1.2,
        ),
      ),
    );
  }

  Widget _emptyState(String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 22),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: TextStyle(color: Colors.white.withOpacity(0.75), fontSize: 12.5),
      ),
    );
  }

  Widget _footer(String duration) {
    final stats = <List<String>>[
      ['${room.players.length}', '参与人数'],
      ['${room.records.length}', '分数变更'],
      if (duration.isNotEmpty) [duration, '对局用时'],
    ];
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Colors.white.withOpacity(0.16))),
      ),
      child: Column(
        children: [
          Row(
            children: stats
                .map(
                  (s) => Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s[0],
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s[1],
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.58),
                            fontSize: 9.5,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 12),
          Text(
            '然之 · 娱乐计分',
            style: TextStyle(
              color: Colors.white.withOpacity(0.42),
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}
