import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../file_share/ui/qr_code_view.dart';
import '../data/score_models.dart';
import '../data/score_native.dart';
import 'score_play_page.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 房主等待室：二维码 + 局域网地址 + 实时玩家列表 + 开始计分。
class ScoreWaitingPage extends StatefulWidget {
  final ScoreSession session;

  const ScoreWaitingPage({Key? key, required this.session}) : super(key: key);

  @override
  State<ScoreWaitingPage> createState() => _ScoreWaitingPageState();
}

class _ScoreWaitingPageState extends State<ScoreWaitingPage> {
  ScoreRoom _room;
  StreamSubscription<ScoreRoom>? _stateSub;
  StreamSubscription<Map<String, dynamic>>? _stopSub;
  Timer? _pollTimer;
  bool _starting = false;
  String? _error;

  _ScoreWaitingPageState() : _room = ScoreRoom.empty();

  /// 是否全员到齐（房主席位默认已认领，因此用 claimedCount 判断）。
  bool get _allJoined =>
      _room.playerCount > 0 && _room.claimedCount >= _room.playerCount;
  int get _missingCount =>
      (_room.playerCount - _room.claimedCount).clamp(0, 99);

  /// 房主在 App 本机操作，不走 WebSocket，connected 恒为 false。
  /// 展示时把房主视为「在场」，其余玩家按实际连接状态判断。
  bool _present(ScorePlayer p) => p.isHost || p.connected;
  int get _presentCount => _room.players.where(_present).length;

  @override
  void initState() {
    super.initState();
    _room = widget.session.room;
    _stateSub = ScoreNative.stateChanges.listen((room) {
      if (mounted) setState(() => _room = room);
    });
    _stopSub = ScoreNative.stopRequests.listen((_) {
      // 通知栏结束：回到首页。
      if (mounted) Navigator.of(context).pop(true);
    });
    _refresh();
    // 兜底轮询：即使原生状态推送（MethodChannel）因线程/时机问题丢失，
    // 也靠 getStatus 主动拉取保证玩家加入能及时显示，避免卡在"还差 N 人"。
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
  }

  Future<void> _refresh() async {
    try {
      final session = await ScoreNative.getStatus();
      if (session != null && mounted) setState(() => _room = session.room);
    } catch (_) {}
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _stopSub?.cancel();
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _startGame() async {
    if (_starting) return;
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      final room = await ScoreNative.startGame();
      if (!mounted) return;
      final finished = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          settings: const RouteSettings(name: 'score/play'),
          builder: (_) => ScorePlayPage(
            session: widget.session,
            initialRoom: room,
          ),
        ),
      );
      if (finished == true && mounted) {
        Navigator.of(context).pop(true);
      } else {
        await _refresh();
      }
    } on ScoreException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '开始失败，请重试');
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  /// 结束并关闭服务。确认后返回 true（调用方据此决定是否退出）。
  Future<bool> _endSession() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: const Text('结束计分？'),
        content: const Text('关闭服务后，已加入的玩家将无法继续。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('结束', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
    if (confirm != true) return false;
    try {
      await ScoreNative.stopServer();
    } catch (_) {}
    if (mounted) Navigator.of(context).pop(true);
    return true;
  }

  /// 系统返回键拦截：计分服务仍在后台运行，直接退出会让房主失去控制页，
  /// 因此与右上角关闭按钮一致，先弹确认框再决定是否结束并关闭服务。
  /// _endSession 内部已自行 pop，这里始终返回 false 避免重复出栈。
  Future<bool> _onWillPop() async {
    await _endSession();
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: _onWillPop,
      child: Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('等待玩家加入'),
        backgroundColor: AppTheme.surface,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: '结束并退出',
            onPressed: () => _endSession(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
        children: [
          _qrCard(),
          const SizedBox(height: 14),
          _playersCard(),
          const SizedBox(height: 18),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _error!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 13),
              ),
            ),
          _readyCard(),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: (_starting || !_allJoined) ? null : _startGame,
              icon: Icon(_allJoined ? Icons.play_arrow_rounded : Icons.hourglass_empty_rounded),
              label: Text(_allJoined ? '开始计分' : '等待玩家到齐（还差 $_missingCount 人）'),
              style: ElevatedButton.styleFrom(
                primary: AppTheme.primary,
                onPrimary: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _allJoined
                ? '所有人都到齐了，点「开始计分」后大家分数归零。'
                : '需要所有玩家扫码加入后才能开始，开始后所有人分数归零。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: AppTheme.muted, height: 1.5),
          ),
        ],
      ),
      ),
    );
  }

  /// 到齐进度卡：一眼看清还差几人，到齐后转为就绪状态。
  Widget _readyCard() {
    final total = _room.playerCount;
    final joined = _room.claimedCount;
    final progress = total > 0 ? (joined / total).clamp(0.0, 1.0) : 0.0;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 15),
      decoration: BoxDecoration(
        color: _allJoined ? AppTheme.primaryWash : AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _allJoined ? AppTheme.primary.withOpacity(0.35) : AppTheme.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _allJoined ? Icons.check_circle_rounded : Icons.groups_rounded,
                size: 18,
                color: _allJoined ? AppTheme.primary : AppTheme.inkSoft,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _allJoined ? '全员到齐，可以开始' : '等待玩家加入',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: _allJoined ? AppTheme.primary : AppTheme.ink,
                  ),
                ),
              ),
              Text(
                '$joined/$total',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: _allJoined ? AppTheme.primary : AppTheme.muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 7,
              backgroundColor: AppTheme.hairline,
              valueColor: AlwaysStoppedAnimation<Color>(
                _allJoined ? AppTheme.primary : AppTheme.primary.withOpacity(0.65),
              ),
            ),
          ),
          const SizedBox(height: 9),
          Text(
            _allJoined
                ? '所有玩家都已进入，房主点下方按钮即可开始。'
                : '还差 $_missingCount 人未加入，可把二维码或网址发给朋友。',
            style: TextStyle(fontSize: 11.5, color: AppTheme.muted, height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _qrCard() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Column(
        children: [
          Text(
            '让别人扫码加入',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppTheme.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '需连同一个 Wi-Fi',
            style: TextStyle(fontSize: 12, color: AppTheme.muted),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.hairline),
            ),
            child: QrCodeView(data: widget.session.url, size: 190),
          ),
          const SizedBox(height: 14),
          SelectableText(
            widget.session.url.split('?').first,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              color: AppTheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '也可把上面网址发给同一 Wi-Fi 的朋友，用浏览器打开\n开局后此链接不能再加人，请在计分页右上角打开「新增玩家」',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: AppTheme.muted, height: 1.6),
          ),
        ],
      ),
    );
  }

  Widget _playersCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '已加入玩家',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.ink,
                ),
              ),
              Text(
                '$_presentCount/${_room.playerCount} 在线',
                style: TextStyle(fontSize: 12, color: AppTheme.muted),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_room.players.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text('等待玩家加入…', style: TextStyle(fontSize: 13, color: Colors.grey)),
              ),
            )
          else
            ..._room.players.map((p) => _playerRow(p)),
        ],
      ),
    );
  }

  Widget _playerRow(ScorePlayer p) {
    final trimmed = p.name.trim();
    final first = trimmed.isEmpty ? '?' : trimmed.substring(0, 1);
    final palette = AppTheme.chartPalette;
    final present = _present(p);
    final bg = present
        ? palette[(p.id.hashCode.abs()) % palette.length]
        : AppTheme.hairlineStrong;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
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
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              p.name,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: present ? AppTheme.ink : AppTheme.muted,
              ),
            ),
          ),
          if (p.isHost)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppTheme.primaryWash,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '房主',
                style: TextStyle(fontSize: 10.5, color: AppTheme.primary, fontWeight: FontWeight.w700),
              ),
            ),
          const SizedBox(width: 6),
          Text(
            present ? '已加入' : '未加入',
            style: TextStyle(fontSize: 11, color: present ? AppTheme.primary : AppTheme.faint),
          ),
        ],
      ),
    );
  }
}
