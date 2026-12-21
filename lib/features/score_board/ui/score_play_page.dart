import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../data/score_models.dart';
import '../data/score_native.dart';
import 'score_result_page.dart';

/// 计分页：实时分数、给其他玩家给分、给分记录、改名、结束。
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
  PageController? _rulerController;
  int _amount = 5;
  static const List<int> _presets = [1, 5, 10, 20, 50];
  String? _targetId;
  bool _ending = false;

  _ScorePlayPageState() : _room = ScoreRoom.empty();

  @override
  void initState() {
    super.initState();
    _room = widget.initialRoom;
    _rulerController = PageController(
      initialPage: _amount - 1,
      viewportFraction: 0.16,
    );
    _stateSub = ScoreNative.stateChanges.listen((room) {
      if (mounted) setState(() => _room = room);
    });
    _stopSub = ScoreNative.stopRequests.listen((map) {
      final finalRoom = map.isNotEmpty ? ScoreRoom.fromJson(map) : _room;
      _finish(finalRoom);
    });
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _stopSub?.cancel();
    _rulerController?.dispose();
    super.dispose();
  }

  /// 自己的分不能改，只能把分给其他玩家：房主参与时席位列是 isHost，
  /// 把房主席位排除在可给分对象之外；房主不参与时所有玩家都可给分。
  List<ScorePlayer> get _targets =>
      _room.players.where((p) => !p.isHost).toList();

  String? _activeTargetId(List<ScorePlayer> targets) {
    if (targets.isEmpty) return null;
    for (final p in targets) {
      if (p.id == _targetId) return p.id;
    }
    return targets.first.id;
  }

  Future<void> _apply() async {
    final targets = _targets;
    final id = _activeTargetId(targets);
    if (id == null) {
      _toast('等待其他玩家加入后即可给分');
      return;
    }
    try {
      final room = await ScoreNative.adjustScore(id, _amount);
      if (mounted) setState(() => _room = room);
    } on ScoreException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('给分失败，请重试');
    }
  }

  void _setAmount(int v, {bool scroll = true}) {
    final next = v.clamp(1, 999);
    setState(() => _amount = next);
    if (scroll && _rulerController != null && _rulerController!.hasClients) {
      if (next <= 99) {
        _rulerController!.animateToPage(
          next - 1,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    }
  }

  Future<void> _editAmount() async {
    final controller = TextEditingController(text: '$_amount');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('自定义分值'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          maxLength: 3,
          decoration: const InputDecoration(hintText: '1 - 999', counterText: ''),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final v = int.tryParse(controller.text.trim());
    if (v == null || v < 1) return;
    _setAmount(v);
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
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'score/result'),
        builder: (_) => ScoreResultPage(room: finalRoom),
      ),
    );
    // 对局已结束、服务已关：结算页无论以何种方式返回，都直接退出计分页，
    // 否则会停在一个已经结束的计分页上（按钮失效、无法继续），一路退回开启新对局页。
    if (mounted) Navigator.of(context).pop(true);
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// 计分进行中，系统返回键不能让房主直接离开控制页（服务仍在后台运行）。
  /// 与右上角「结束本局」一致：先弹确认框，确认后走正常结算流程。
  Future<bool> _onWillPop() async {
    await _end();
    return false; // _end 内部已自行 push/pop，避免重复出栈。
  }

  @override
  Widget build(BuildContext context) {
    final sorted = _room.players.toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    return WillPopScope(
      onWillPop: _onWillPop,
      child: Scaffold(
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
            _giveCard(),
            const SizedBox(height: 14),
            _scoreList(sorted),
            const SizedBox(height: 14),
            _recordsCard(),
          ],
        ),
      ),
    );
  }

  /// 给分面板：选人 → 滚轮/预设/输入分值 → 给分，App 与网页交互一致。
  Widget _giveCard() {
    final targets = _targets;
    final activeId = _activeTargetId(targets);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '目标',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.ink),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (targets.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                '等待其他玩家加入后即可给分',
                style: TextStyle(fontSize: 12.5, color: AppTheme.muted),
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: targets
                    .map((p) => _targetChip(p, p.id == activeId))
                    .toList(),
              ),
            ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '本次分值 · 可点击修改',
                  style: TextStyle(fontSize: 11.5, color: AppTheme.faint),
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: _editAmount,
                behavior: HitTestBehavior.opaque,
                child: Container(
                  padding: const EdgeInsets.only(left: 6, right: 4, bottom: 2),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: AppTheme.hairline, width: 1),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$_amount',
                        style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.primary,
                          height: 1.1,
                          letterSpacing: -1,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Icon(Icons.edit_outlined, size: 14, color: AppTheme.primary),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          // 横向滚轮：左右滑动选分值，中心即选中。
          SizedBox(
            height: 54,
            child: Stack(
              alignment: Alignment.center,
              children: [
                PageView.builder(
                  controller: _rulerController,
                  itemCount: 99,
                  onPageChanged: (i) => setState(() => _amount = i + 1),
                  itemBuilder: (_, i) {
                    final v = i + 1;
                    final on = v == _amount;
                    return Center(
                      child: Text(
                        '$v',
                        style: TextStyle(
                          fontSize: on ? 22 : 14,
                          fontWeight: on ? FontWeight.w800 : FontWeight.w500,
                          color: on ? AppTheme.ink : AppTheme.faint,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    );
                  },
                ),
                IgnorePointer(
                  child: Container(
                    width: 1,
                    height: 30,
                    color: AppTheme.primary.withOpacity(0.5),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          // 预设分值：5 个等宽按钮铺满整行，与网页端一致。
          Row(
            children: [
              for (int i = 0; i < _presets.length; i++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: i == _presets.length - 1 ? 0 : 8),
                    child: GestureDetector(
                      onTap: () => _setAmount(_presets[i]),
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: _amount == _presets[i]
                              ? AppTheme.primaryWash
                              : AppTheme.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _amount == _presets[i]
                                ? AppTheme.primary
                                : AppTheme.hairline,
                          ),
                        ),
                        child: Text(
                          '${_presets[i]}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: _amount == _presets[i]
                                ? AppTheme.primary
                                : AppTheme.inkSoft,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: _actionButton('给分 +$_amount', true, _apply)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _targetChip(ScorePlayer p, bool on) {
    final palette = AppTheme.chartPalette;
    final c = palette[(p.id.hashCode.abs()) % palette.length];
    final first = p.name.trim().isEmpty ? '?' : p.name.trim().substring(0, 1);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: () => setState(() => _targetId = p.id),
        child: Container(
          padding: const EdgeInsets.fromLTRB(5, 5, 12, 5),
          decoration: BoxDecoration(
            color: on ? AppTheme.primaryWash : AppTheme.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: on ? AppTheme.primary : AppTheme.hairline),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                child: Text(
                  first,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 7),
              Text(
                p.name,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: on ? AppTheme.primary : AppTheme.ink,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${p.score}',
                style: TextStyle(
                  fontSize: 11,
                  color: on ? AppTheme.primary : AppTheme.muted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _actionButton(String label, bool primary, VoidCallback onTap) {
    return Material(
      color: primary ? AppTheme.primary : AppTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: primary
            ? BorderSide.none
            : BorderSide(color: AppTheme.hairline),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: primary ? Colors.white : AppTheme.ink,
            ),
          ),
        ),
      ),
    );
  }

  Widget _scoreList(List<ScorePlayer> players) {
    final targets = _targets;
    final activeId = _activeTargetId(targets);
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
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
                  '实时排名',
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
            ...players.asMap().entries.map((e) => _playerRow(e.key + 1, e.value, activeId)),
        ],
      ),
    );
  }

  Widget _playerRow(int rank, ScorePlayer p, String? activeId) {
    final color = p.score > 0
        ? AppTheme.error
        : (p.score < 0 ? AppTheme.success : AppTheme.ink);
    final selectable = !p.isHost;
    final selected = selectable && p.id == activeId;
    return InkWell(
      onTap: selectable ? () => setState(() => _targetId = p.id) : null,
      child: Container(
        color: selected ? AppTheme.primaryWash.withOpacity(0.55) : null,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(
          children: [
            SizedBox(
              width: 16,
              child: Text(
                '$rank',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: rank <= 3 ? AppTheme.primary : AppTheme.faint,
                ),
              ),
            ),
            const SizedBox(width: 8),
            _avatar(p, rank),
            const SizedBox(width: 10),
            Expanded(
              child: GestureDetector(
                onTap: () => _rename(p),
                behavior: HitTestBehavior.opaque,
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
                    if (p.isHost) ...[
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryWash,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          '房主',
                          style: TextStyle(
                            fontSize: 9.5,
                            color: AppTheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 5),
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: p.connected ? AppTheme.success : AppTheme.hairlineStrong,
                        shape: BoxShape.circle,
                      ),
                    ),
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
          ],
        ),
      ),
    );
  }

  /// 名字首字彩色圆头像，前三名用金银铜渐变，其余用主题色板轮换。
  Widget _avatar(ScorePlayer p, int rank) {
    final palette = AppTheme.chartPalette;
    final bg = rank == 1
        ? const Color(0xFFC9962B)
        : rank == 2
            ? const Color(0xFF8C9BA8)
            : rank == 3
                ? const Color(0xFFB0753E)
                : palette[(p.id.hashCode.abs()) % palette.length];
    final trimmed = p.name.trim();
    final first = trimmed.isEmpty ? '?' : trimmed.substring(0, 1);
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      alignment: Alignment.center,
      child: Text(
        first,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _recordsCard() {
    final list = _room.records.reversed.take(40).toList();
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '给分记录（全员可见）',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.ink),
          ),
          const SizedBox(height: 6),
          if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: Text('还没有给分记录', style: TextStyle(fontSize: 12.5, color: Colors.grey))),
            )
          else
            ...list.map(_recordRow),
        ],
      ),
    );
  }

  Widget _recordRow(ScoreRecord r) {
    final time = DateTime.fromMillisecondsSinceEpoch(r.at);
    final hhmm = '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}:'
        '${time.second.toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            child: Text(
              hhmm,
              style: TextStyle(
                fontSize: 11,
                color: AppTheme.muted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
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
                    text: ' +${r.delta > 0 ? r.delta : 0}',
                    style: const TextStyle(
                      color: AppTheme.error,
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
