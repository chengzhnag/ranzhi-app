import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../../file_share/ui/qr_code_view.dart';
import '../data/score_models.dart';
import '../data/score_native.dart';
import 'score_result_page.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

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
  ScrollController? _rulerController;
  int _amount = 5;
  static const List<int> _presets = [1, 5, 10, 20, 50];
  static const double _rulerItemExtent = 48;
  String? _targetId;
  bool _ending = false;

  _ScorePlayPageState() : _room = ScoreRoom.empty();

  @override
  void initState() {
    super.initState();
    _room = widget.initialRoom;
    _rulerController = ScrollController(
      initialScrollOffset: (_amount - 1) * _rulerItemExtent,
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

  /// 房主不参与对局时是管理员：可给所有玩家加分或减分；
  /// 房主参与时自己也是玩家：自己的分不能改，只能把分给其他玩家。
  bool get _isManager => !_room.hostIsPlayer;

  ScorePlayer? get _hostPlayer {
    for (final p in _room.players) {
      if (p.isHost) return p;
    }
    return null;
  }

  List<ScorePlayer> get _targets => _isManager
      ? _room.players
      : _room.players.where((p) => !p.isHost).toList();

  String? _activeTargetId(List<ScorePlayer> targets) {
    if (targets.isEmpty) return null;
    for (final p in targets) {
      if (p.id == _targetId) return p.id;
    }
    return targets.first.id;
  }

  /// sign = 1 加分 / 给分；sign = -1 仅管理员模式可用的减分。
  Future<void> _apply([int sign = 1]) async {
    final targets = _targets;
    final id = _activeTargetId(targets);
    if (id == null) {
      _toast(_isManager ? '还没有玩家加入' : '等待其他玩家加入后即可给分');
      return;
    }
    final delta = sign < 0 ? -_amount : _amount;
    try {
      final room = await ScoreNative.adjustScore(id, delta);
      if (mounted) setState(() => _room = room);
    } on ScoreException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast(_isManager ? '调整失败，请重试' : '给分失败，请重试');
    }
  }

  void _setAmount(int v, {bool scroll = true}) {
    final next = v.clamp(1, 999);
    if (scroll &&
        next <= 99 &&
        _rulerController != null &&
        _rulerController!.hasClients) {
      final current = (_rulerController!.offset / _rulerItemExtent).round() + 1;
      if (current == next) {
        setState(() => _amount = next);
        return;
      }
      // 滚动过程中由 _onRulerScroll 逐格更新 _amount，终点自然停在目标值。
      _rulerController!.animateTo(
        (next - 1) * _rulerItemExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
      return;
    }
    setState(() => _amount = next);
  }

  /// 滚轮滚动时按中心位置取整，连续更新当前分值（不跳页，手感更顺）。
  bool _onRulerScroll(ScrollNotification n) {
    if (n is ScrollUpdateNotification || n is ScrollEndNotification) {
      final idx = (n.metrics.pixels / _rulerItemExtent).round().clamp(0, 98);
      final v = idx + 1;
      if (v != _amount) setState(() => _amount = v);
    }
    return false;
  }

  Future<void> _editAmount() async {
    final controller = TextEditingController(text: '$_amount');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: const Text('自定义分值'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          maxLength: 3,
          decoration:
              const InputDecoration(hintText: '1 - 999', counterText: ''),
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
      builder: (ctx) => RzDialog(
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

  /// 打开「新增玩家」底部抽屉：向原生取带本局口令 k 的最新加入链接。
  void _openAddPlayer() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AddPlayerSheet(
        onCopied: () => _toast('加入链接已复制'),
      ),
    );
  }

  Future<void> _end() async {
    if (_ending) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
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
    final host = _hostPlayer;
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
              icon: const Icon(Icons.person_add_alt_1_rounded),
              tooltip: '新增玩家',
              onPressed: _openAddPlayer,
            ),
            IconButton(
              icon: const Icon(Icons.stop_circle_outlined),
              tooltip: '结束本局',
              onPressed: _ending ? null : _end,
            ),
          ],
        ),
        body: RzTapToUnfocus(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              if (_room.hostIsPlayer && host != null) ...[
                _myScoreCard(host),
                const SizedBox(height: 14),
              ],
              _giveCard(),
              const SizedBox(height: 14),
              _scoreList(sorted),
              const SizedBox(height: 14),
              _recordsCard(),
            ],
          ),
        ),
      ),
    );
  }

  /// 房主参与对局时的「我的分数」卡：能看到自己的分数，并可修改自己的名字。
  Widget _myScoreCard(ScorePlayer me) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppTheme.brandStart, AppTheme.brandEnd],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '我的分数',
            style: TextStyle(
              fontSize: 11.5,
              color: Colors.white.withOpacity(0.65),
              letterSpacing: 1.2,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${me.score}',
            style: const TextStyle(
              fontSize: 52,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              height: 1.1,
              letterSpacing: -1.5,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 8),
          GestureDetector(
            onTap: () => _rename(me),
            behavior: HitTestBehavior.opaque,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  me.name,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withOpacity(0.92),
                  ),
                ),
                const SizedBox(width: 5),
                Icon(
                  Icons.edit_outlined,
                  size: 13,
                  color: Colors.white.withOpacity(0.8),
                ),
              ],
            ),
          ),
        ],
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
                _isManager ? '选择玩家' : '目标',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.ink),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (targets.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                _isManager ? '还没有玩家加入' : '等待其他玩家加入后即可给分',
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
                  _isManager ? '调整分值 · 可点击修改' : '本次分值 · 可点击修改',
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
                        child: Icon(Icons.edit_outlined,
                            size: 14, color: AppTheme.primary),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          // 横向滚轮：连续滚动 + 逐项吸附，中心即选中。
          SizedBox(
            height: 54,
            child: Stack(
              alignment: Alignment.center,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final side = (constraints.maxWidth - _rulerItemExtent) / 2;
                    return NotificationListener<ScrollNotification>(
                      onNotification: _onRulerScroll,
                      child: ListView.builder(
                        controller: _rulerController,
                        scrollDirection: Axis.horizontal,
                        physics: const _RulerScrollPhysics(
                          itemExtent: _rulerItemExtent,
                          parent: BouncingScrollPhysics(),
                        ),
                        itemExtent: _rulerItemExtent,
                        padding: EdgeInsets.symmetric(
                            horizontal: side < 0 ? 0 : side),
                        itemCount: 99,
                        itemBuilder: (_, i) {
                          final v = i + 1;
                          final on = v == _amount;
                          return Center(
                            child: Text(
                              '$v',
                              style: TextStyle(
                                fontSize: on ? 22 : 14,
                                fontWeight:
                                    on ? FontWeight.w800 : FontWeight.w500,
                                color: on ? AppTheme.ink : AppTheme.faint,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                          );
                        },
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
                    padding: EdgeInsets.only(
                        right: i == _presets.length - 1 ? 0 : 8),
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
          if (_isManager)
            Row(
              children: [
                Expanded(
                  child: _actionButton(
                    '减分 -$_amount',
                    false,
                    () => _apply(-1),
                    color: AppTheme.success,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _actionButton('加分 +$_amount', true, () => _apply(1)),
                ),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                    child:
                        _actionButton('给分 +$_amount', true, () => _apply(1))),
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
            border:
                Border.all(color: on ? AppTheme.primary : AppTheme.hairline),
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

  Widget _actionButton(String label, bool primary, VoidCallback onTap,
      {Color? color}) {
    return Material(
      color: primary ? AppTheme.primary : AppTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: primary ? BorderSide.none : BorderSide(color: AppTheme.hairline),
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
              color: primary ? Colors.white : (color ?? AppTheme.ink),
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
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.ink),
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
              child: Center(
                  child: Text('暂无玩家', style: TextStyle(color: Colors.grey))),
            )
          else
            ...players
                .asMap()
                .entries
                .map((e) => _playerRow(e.key + 1, e.value, activeId)),
        ],
      ),
    );
  }

  Widget _playerRow(int rank, ScorePlayer p, String? activeId) {
    final color = p.score > 0
        ? AppTheme.error
        : (p.score < 0 ? AppTheme.success : AppTheme.ink);
    final selectable = _isManager || !p.isHost;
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
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1),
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
                        color: p.connected
                            ? AppTheme.success
                            : AppTheme.hairlineStrong,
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
            _isManager ? '调整记录（全员可见）' : '给分记录（全员可见）',
            style: TextStyle(
                fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.ink),
          ),
          const SizedBox(height: 6),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(
                  _isManager ? '还没有调整记录' : '还没有给分记录',
                  style: const TextStyle(fontSize: 12.5, color: Colors.grey),
                ),
              ),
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
    // 房主不参与时的管理操作记为「调整」，可以是正负分；玩家之间仍是「给」。
    final verb = r.actorId == 'host' ? ' 调整 ' : ' 给 ';
    final deltaText = '${r.delta > 0 ? '+' : ''}${r.delta}';
    final deltaColor = r.delta > 0
        ? AppTheme.error
        : (r.delta < 0 ? AppTheme.success : AppTheme.muted);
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
                  TextSpan(text: verb),
                  TextSpan(
                      text: r.targetName,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(
                    text: ' $deltaText',
                    style: TextStyle(
                      color: deltaColor,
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

/// 新增玩家底部抽屉：二维码 + 带口令 k 的加入链接 + 复制按钮。
/// 已开局后只能通过这个链接加入，开局前发出去的历史链接会失效。
class _AddPlayerSheet extends StatefulWidget {
  final VoidCallback onCopied;

  const _AddPlayerSheet({required this.onCopied});

  @override
  State<_AddPlayerSheet> createState() => _AddPlayerSheetState();
}

class _AddPlayerSheetState extends State<_AddPlayerSheet> {
  String? _joinUrl;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _joinUrl = null;
      _failed = false;
    });
    final url = await ScoreNative.getJoinUrl();
    if (!mounted) return;
    setState(() {
      _joinUrl = url;
      _failed = url == null;
    });
  }

  Future<void> _copy() async {
    final url = _joinUrl;
    if (url == null) return;
    await Clipboard.setData(ClipboardData(text: url));
    widget.onCopied();
  }

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.of(context).size.height * 0.88;
    return Container(
      constraints: BoxConstraints(maxHeight: maxH),
      decoration: BoxDecoration(
        color: AppTheme.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppTheme.hairlineStrong,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(Icons.person_add_alt_1_rounded,
                      size: 20, color: AppTheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '新增玩家',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.ink),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '本局已开始，新玩家只能通过下面的二维码或链接加入；开局前发出去的历史链接已失效。',
                style:
                    TextStyle(fontSize: 12, color: AppTheme.muted, height: 1.5),
              ),
              const SizedBox(height: 16),
              Center(
                child: _joinUrl != null
                    ? Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppTheme.hairline),
                        ),
                        child: QrCodeView(data: _joinUrl!, size: 190),
                      )
                    : _failed
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '获取加入链接失败',
                                style: TextStyle(
                                    fontSize: 13, color: AppTheme.muted),
                              ),
                              const SizedBox(height: 8),
                              TextButton(
                                onPressed: _load,
                                child: const Text('重试'),
                              ),
                            ],
                          )
                        : const Padding(
                            padding: EdgeInsets.symmetric(vertical: 40),
                            child: CircularProgressIndicator(),
                          ),
              ),
              if (_joinUrl != null) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.hairline),
                  ),
                  child: SelectableText(
                    _joinUrl!,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppTheme.inkSoft,
                      height: 1.45,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _copy,
                    icon: const Icon(Icons.copy_rounded, size: 17),
                    label: const Text('复制链接'),
                    style: ElevatedButton.styleFrom(
                      primary: AppTheme.primary,
                      onPrimary: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      textStyle: const TextStyle(
                          fontSize: 14.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Center(
                child: Text(
                  '需与房主连接同一个 Wi-Fi',
                  style: TextStyle(fontSize: 11, color: AppTheme.faint),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 横向滚轮吸附：自由惯性滚动，松手后平滑吸附到最近一格（48px），
/// 比 PageView 一页一页翻动更顺滑。
class _RulerScrollPhysics extends ScrollPhysics {
  final double itemExtent;

  const _RulerScrollPhysics({required this.itemExtent, ScrollPhysics? parent})
      : super(parent: parent);

  @override
  _RulerScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return _RulerScrollPhysics(
        itemExtent: itemExtent, parent: buildParent(ancestor));
  }

  @override
  Simulation? createBallisticSimulation(
      ScrollMetrics position, double velocity) {
    // 已到边界且继续往外拉：交给父级物理（回弹/边界）。
    if ((velocity <= 0.0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0.0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final tolerance = this.tolerance;
    final test = super.createBallisticSimulation(position, velocity);
    final naturalEnd = test?.x(double.infinity) ?? position.pixels;
    // 自然惯性会停在边界：交给父级处理边界回弹。
    if (test != null &&
        (naturalEnd <= position.minScrollExtent ||
            naturalEnd >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final span = position.maxScrollExtent - position.minScrollExtent;
    final maxIndex = (span / itemExtent).round();
    final index = ((naturalEnd - position.minScrollExtent) / itemExtent)
        .round()
        .clamp(0, maxIndex);
    final target = position.minScrollExtent + index * itemExtent;
    if (velocity.abs() < tolerance.velocity &&
        (target - position.pixels).abs() < tolerance.distance) {
      return null;
    }
    return SpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }
}
