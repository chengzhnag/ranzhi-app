import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../data/score_models.dart';
import '../data/score_native.dart';
import 'score_result_page.dart';

/// 计分页：房主视角的实时分数、变更记录、改分/改名、结束。
class ScorePlayPage extends StatefulWidget {
  final ScoreSession session;
  final ScoreRoom initialRoom;

  const ScorePlayPage({
    Key? key,
    required this.session,
    required this.initialRoom,
  }) : super(key: key);

  @override
  State<ScorePlayPage> createState() => _ScorePlayPageState();
}

class _ScorePlayPageState extends State<ScorePlayPage> {
  ScoreRoom _room;
  StreamSubscription<ScoreRoom>? _stateSub;
  StreamSubscription<Map<String, dynamic>>? _stopSub;
  int _step = 5;
  bool _ending = false;

  _ScorePlayPageState() : _room = ScoreRoom.empty();

  @override
  void initState() {
    super.initState();
    _room = widget.initialRoom;
    _stateSub = ScoreNative.stateChanges.listen((room) {
      if (mounted) setState(() => _room = room);
    });
    _stopSub = ScoreNative.stopRequests.listen((map) {
      final finalRoom = map.isNotEmpty
          ? ScoreRoom.fromJson(map)
          : _room;
      _finish(finalRoom);
    });
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _stopSub?.cancel();
    super.dispose();
  }

  Future<void> _adjust(ScorePlayer p, int sign) async {
    try {
      final room = await ScoreNative.adjustScore(p.id, sign * _step);
      if (mounted) setState(() => _room = room);
    } on ScoreException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('改分失败，请重试');
    }
  }

  Future<void> _rename(ScorePlayer p) async {
    final controller = TextEditingController(text: p.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('修改名字'),
        content: TextField(
          controller: controller,
          maxLength: 16,
          autofocus: true,
          decoration: const InputDecoration(hintText: '输入新名字'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final name = controller.text.trim();
    if (name.isEmpty) return;
    try {
      final room = await ScoreNative.renamePlayer(p.id, name);
      if (mounted) setState(() => _room = room);
    } on ScoreException catch (e) {
      _toast(e.message);
    } catch (_) {}
  }

  Future<void> _end() async {
    if (_ending) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('结束本局？'),
        content: const Text('结束后会打开结算页，可存档并导出分享图片。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('结束本局'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    setState(() => _ending = true);
    try {
      final finalRoom = await ScoreNative.stopServer();
      if (!mounted) return;
      await _finish(finalRoom);
    } on ScoreException catch (e) {
      if (mounted) {
        setState(() => _ending = false);
        _toast(e.message);
      }
    } catch (_) {
      if (mounted) setState(() => _ending = false);
    }
  }

  Future<void> _finish(ScoreRoom finalRoom) async {
    if (finalRoom.phase != 'ended') {
      // 通知栏带出的可能是进行中快照，补一个结束态。
      finalRoom = ScoreRoom(
        phase: 'ended',
        players: finalRoom.players,
        records: finalRoom.records,
        settleTemplate: finalRoom.settleTemplate,
        startedAt: finalRoom.startedAt,
        endedAt: DateTime.now().millisecondsSinceEpoch,
        playerCount: finalRoom.playerCount,
        hostIsPlayer: finalRoom.hostIsPlayer,
      );
    }
    final finished = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'score/result'),
        builder: (_) => ScoreResultPage(room: finalRoom),
      ),
    );
    if (finished == true && mounted) {
      Navigator.of(context).pop(true);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final sorted = _room.players.toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('计分中'),
        backgroundColor: AppTheme.surface,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.stop_circle_outlined),
            tooltip: '结束本局',
            onPressed: _ending ? null : _end,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          _stepBar(),
          const SizedBox(height: 14),
          _scoreList(sorted),
          const SizedBox(height: 14),
          _recordsCard(),
        ],
      ),
    );
  }

  Widget _stepBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Row(
        children: [
          Text(
            '每次增减',
            style: TextStyle(fontSize: 13, color: AppTheme.inkSoft, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 12),
          Wrap(
            spacing: 8,
            children: [1, 5, 10, 20].map((v) {
              final on = _step == v;
              return ChoiceChip(
                label: Text('$v', style: const TextStyle(fontSize: 12.5)),
                selected: on,
                onSelected: (_) => setState(() => _step = v),
                selectedColor: AppTheme.primaryWash,
                labelStyle: TextStyle(
                  color: on ? AppTheme.primary : AppTheme.inkSoft,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _scoreList(List<ScorePlayer> players) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '实时分数',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.ink),
                ),
                Text(
                  '${_room.connectedCount}/${_room.playerCount} 在线',
                  style: TextStyle(fontSize: 12, color: AppTheme.muted),
                ),
              ],
            ),
          ),
          if (players.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(child: Text('暂无玩家', style: TextStyle(color: Colors.grey))),
            )
          else
            ...players.asMap().entries.map((e) => _playerRow(e.key + 1, e.value)),
        ],
      ),
    );
  }

  Widget _playerRow(int rank, ScorePlayer p) {
    final color = p.score > 0
        ? Colors.redAccent
        : (p.score < 0 ? const Color(0xFF17845A) : AppTheme.ink);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: rank == 1 ? AppTheme.primaryWash : AppTheme.surfaceAlt,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Center(
              child: Text(
                '$rank',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: rank == 1 ? AppTheme.primary : AppTheme.muted,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              onTap: () => _rename(p),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      p.name,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: p.connected ? AppTheme.ink : AppTheme.muted,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (p.isHost) const SizedBox(width: 4),
                  if (p.isHost)
                    const Icon(Icons.edit_outlined, size: 12, color: Colors.grey),
                ],
              ),
            ),
          ),
          Text(
            '${p.score > 0 ? '+' : ''}${p.score}',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 8),
          _miniButton(Icons.remove_rounded, () => _adjust(p, -1)),
          const SizedBox(width: 6),
          _miniButton(Icons.add_rounded, () => _adjust(p, 1)),
        ],
      ),
    );
  }

  Widget _miniButton(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: AppTheme.primaryWash,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, color: AppTheme.primary, size: 18),
      ),
    );
  }

  Widget _recordsCard() {
    final list = _room.records.reversed.take(40).toList();
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '变更记录（全员可见）',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.ink),
          ),
          const SizedBox(height: 6),
          if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: Text('还没有分数变更', style: TextStyle(fontSize: 12.5, color: Colors.grey))),
            )
          else
            ...list.map(_recordRow),
        ],
      ),
    );
  }

  Widget _recordRow(ScoreRecord r) {
    final time = DateTime.fromMillisecondsSinceEpoch(r.at);
    final hhmm = '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    final plus = r.delta > 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 42,
            child: Text(hhmm, style: TextStyle(fontSize: 11, color: AppTheme.muted)),
          ),
          Expanded(
            child: Text.rich(
              TextSpan(
                style: TextStyle(fontSize: 12.5, color: AppTheme.inkSoft),
                children: [
                  TextSpan(text: r.actorName),
                  const TextSpan(text: ' 给 '),
                  TextSpan(text: r.targetName, style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(
                    text: ' ${plus ? '+' : ''}${r.delta}',
                    style: TextStyle(
                      color: plus ? Colors.redAccent : const Color(0xFF17845A),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  TextSpan(text: ' → ${r.score}'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
