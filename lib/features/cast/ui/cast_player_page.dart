import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/cast_models.dart';
import '../data/cast_native.dart';
import '../data/cast_store.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 投屏播放页：按规则把待播视频推给电视，每隔设定时间切到广告，
/// 广告播完回到原视频刚才的位置继续；支持暂停 / 跳过广告 / 下一视频 / 息屏播放。
class CastPlayerPage extends StatefulWidget {
  final CastDevice device;

  const CastPlayerPage({Key? key, required this.device}) : super(key: key);

  @override
  State<CastPlayerPage> createState() => _CastPlayerPageState();
}

class _CastPlayerPageState extends State<CastPlayerPage> {
  final CastStore _store = CastStore.instance;

  String get _controlUrl => widget.device.controlUrl;

  StreamSubscription<void>? _stopSub;
  Timer? _ticker;
  bool _polling = false;
  bool _starting = true;
  bool _stopping = false;
  bool _disposed = false;
  String? _fatalError;

  // 当前播放状态
  bool _isAd = false;
  int _videoIndex = 0;
  int _adCursor = 0; // 顺序播放时下一条广告的下标
  int _adNumber = 0; // 当前广告在列表里的序号（1 开始，展示用）
  String _currentTitle = '';
  int _durationMs = 0; // 当前内容时长
  int _adDurationMs = 0; // 当前广告时长（电视不上报时兜底）
  int _positionMs = 0;
  int _segmentStartMs = 0; // 当前片段起播的本地时刻
  int _segmentStartPosMs = 0; // 起播时对应的内容进度（续播用）
  int _pausedAtMs = 0;
  bool _paused = false;
  bool _busy = false; // 正在切换视频/广告
  bool _finished = false;
  bool _tvReportsPosition = false; // 电视是否上报过有效进度（决定信任电视还是本地计时）
  bool _dimmed = false;
  String? _note; // 本次投屏中的提示（如不支持续播）

  // 电视音量（RenderingControl）
  int _tvVolume = 0; // 0-100
  bool _tvMuted = false;
  bool _volumeSupported = false; // 发现阶段是否解析到音量服务
  String? _volumeError; // 音量不可用时的降级提示

  // 音量请求串行：连点时按顺序把"每一次"调节都送到电视，既不丢也不乱序；
  // UI 立即乐观反馈，按钮不再因请求中而变灰禁用。
  Future<void> _volumeQueue = Future.value();

  // 进度拖动：拖动中显示临时进度，松手才真正 seek
  double? _scrubValue; // 非 null 表示正在拖动（0-1）

  // 进度锚点：电视上报是位置真相源，本地时钟只做"两次上报之间"的有界平滑。
  // 上报一变（或切源/seek）就重置锚点，本地时钟因此永远不会累积成固定偏差。
  int _tvPosAnchorMs = -1; // 上次上报的位置锚点
  int _tvPosAnchorAtMs = 0; // 锚点设定的本地时刻
  int _tvAnchorSegmentMs = -1; // 锚点对应的片段基准（切源/seek 后自动重置）

  // 插播调度
  int _nextAdDueMs = 0; // 下次插播广告的时刻；0 表示还没开始计时
  int? _resumeVideoIndex;
  int _resumePositionMs = 0;

  @override
  void initState() {
    super.initState();
    _stopSub = CastNative.stopRequests.listen((_) {
      _stopCast(askConfirm: false);
    });
    _boot();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopSub?.cancel();
    _ticker?.cancel();
    super.dispose();
  }

  int _now() => DateTime.now().millisecondsSinceEpoch;

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
      );
  }

  String _friendly(Object e) {
    if (e is CastNativeException) return e.message;
    return '投屏过程中出现异常，请重试';
  }

  Future<void> _boot() async {
    try {
      await _store.ensureLoaded();
      // 先请求通知权限再启动前台服务：Android 13+ 若未授权，「正在投屏」常驻通知
      // （含通知栏「停止投屏」按钮）不会显示，导致息屏后无法从通知栏停止。
      await CastNative.requestNotificationPermission();
      await CastNative.startCastService(widget.device.name);
      _nextAdDueMs = _now() + _store.intervalMinutes * 60 * 1000;
      if (_disposed) return;
      await _playVideoAt(0);
      if (_disposed) return;
      setState(() => _starting = false);
      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
      // 音量是独立服务：不再依赖发现阶段是否解析到 RenderingControl 地址。
      // 很多国产电视（如探乐派）的 UPnP 描述不规范、不声明该服务，但底层
      // 端点其实存在。这里无条件尝试读取一次，让原生层有机会按 AVTransport
      // 地址兜底推导 RC 端点；确实读不到才降级显示提示，而不是完全隐藏入口。
      await _refreshVolume();
    } catch (e) {
      if (_disposed) return;
      await _teardown();
      if (!mounted) return;
      setState(() {
        _starting = false;
        _fatalError = _friendly(e);
      });
    }
  }

  Future<void> _retry() async {
    setState(() {
      _fatalError = null;
      _starting = true;
      _note = null;
    });
    await _boot();
  }

  /// 停止本地服务与前台服务（不改界面）。
  Future<void> _teardown() async {
    _ticker?.cancel();
    _ticker = null;
    try {
      await CastNative.upnpStop(_controlUrl);
    } catch (_) {}
    await CastNative.stopCastService();
    if (_dimmed) {
      _dimmed = false;
      await CastNative.setDimScreen(false);
    }
  }

  int _fallbackDurationMs() {
    if (_isAd) return _adDurationMs;
    final videos = _store.videos;
    if (_videoIndex >= 0 && _videoIndex < videos.length) {
      return videos[_videoIndex].durationMs;
    }
    return 0;
  }

  /// 起播握手：发出 Play 后，电视常需数秒加载缓冲，期间位置仍是 0。
  /// 这里轮询直到电视真正上报进度或进入 PLAYING，才把此刻作为本地计时基准，
  /// 避免 App 从"发命令那一刻"就开始计时、导致进度快于电视画面。
  /// 最多等 6 秒；超时则兜底（这台电视可能不上报进度，后续用本地计时）。
  Future<void> _waitForPlaybackStart() async {
    const maxWaitMs = 6000;
    const stepMs = 300;
    final deadline = _now() + maxWaitMs;
    while (!_disposed && _now() < deadline) {
      await Future<void>.delayed(const Duration(milliseconds: stepMs));
      if (_disposed) return;
      try {
        final p = await CastNative.upnpPosition(_controlUrl);
        if (p.positionMs > 0) _tvReportsPosition = true;
        if (p.positionMs > 0 || p.state == 'PLAYING') return;
      } catch (_) {
        // 电视还没就绪，继续等。
      }
    }
  }

  Future<void> _playVideoAt(int index, {int seekMs = 0}) async {
    final videos = _store.videos;
    if (videos.isEmpty) return;
    final i = ((index % videos.length) + videos.length) % videos.length;
    final v = videos[i];
    _busy = true;
    try {
      final url = await CastNative.publishMedia(v.uri);
      await CastNative.upnpSetUri(
        controlUrl: _controlUrl,
        url: url,
        title: v.name,
        mimeType: castMimeForName(v.name),
      );
      await CastNative.upnpPlay(_controlUrl);
      var resumeAt = seekMs;
      if (seekMs > 0) {
        // 给电视一点时间切源，再跳到广告前的位置。
        await Future<void>.delayed(const Duration(milliseconds: 900));
        try {
          await CastNative.upnpSeek(_controlUrl, seekMs);
        } on CastNativeException {
          resumeAt = 0;
          _note = '这台电视不支持跳回原进度，视频已从头继续播放';
        } catch (_) {
          resumeAt = 0;
          _note = '这台电视不支持跳回原进度，视频已从头继续播放';
        }
      }
      // 等电视真正起播（加载完成）后再开始本地计时基准，避免进度抢跑。
      _tvReportsPosition = false;
      await _waitForPlaybackStart();
      if (_disposed) return;
      setState(() {
        _isAd = false;
        _videoIndex = i;
        _currentTitle = v.name;
        _durationMs = v.durationMs;
        _positionMs = resumeAt;
        _segmentStartMs = _now();
        _segmentStartPosMs = resumeAt;
        _paused = false;
      });
    } finally {
      _busy = false;
    }
  }

  Future<void> _playNextVideo() async {
    final videos = _store.videos;
    if (videos.isEmpty) {
      await _finishAll();
      return;
    }
    var next = _videoIndex + 1;
    if (next >= videos.length) {
      if (_store.loopVideos) {
        next = 0;
      } else {
        await _finishAll();
        return;
      }
    }
    await _playVideoAt(next);
  }

  Future<void> _startAdBreak() async {
    final ads = _store.playableAds();
    if (ads.isEmpty) return;
    final resumeIndex = _videoIndex;
    final resumePos = _positionMs;
    final CastAdItem ad;
    if (_store.shuffleAds) {
      ad = ads[Random().nextInt(ads.length)];
      _adNumber = ads.indexWhere((a) => a.id == ad.id) + 1;
    } else {
      final idx = _adCursor % ads.length;
      _adCursor = (idx + 1) % ads.length;
      ad = ads[idx];
      _adNumber = idx + 1;
    }
    _busy = true;
    try {
      final url = await CastNative.publishMedia(ad.uri);
      await CastNative.upnpSetUri(
        controlUrl: _controlUrl,
        url: url,
        title: ad.title,
        mimeType: castMimeForName(ad.title.isEmpty ? ad.uri : ad.title),
      );
      await CastNative.upnpPlay(_controlUrl);
      // 广告同样要等电视加载完成后再起算，避免广告进度抢跑。
      _tvReportsPosition = false;
      await _waitForPlaybackStart();
      if (_disposed) return;
      setState(() {
        _isAd = true;
        _resumeVideoIndex = resumeIndex;
        _resumePositionMs = resumePos;
        _currentTitle = ad.title;
        _durationMs = ad.durationMs;
        _adDurationMs = ad.durationMs;
        _positionMs = 0;
        _segmentStartMs = _now();
        _segmentStartPosMs = 0;
        _paused = false;
      });
    } catch (_) {
      // 广告切不过去：直接续播原视频，重置计时，不打断观看。
      _note = '广告切换失败，已跳过这次广告';
      _resumeVideoIndex = null;
      _nextAdDueMs = _now() + _store.intervalMinutes * 60 * 1000;
      try {
        await _playVideoAt(resumeIndex, seekMs: resumePos);
      } catch (_) {}
    } finally {
      _busy = false;
    }
  }

  Future<void> _finishAd() async {
    final idx = _resumeVideoIndex;
    final pos = _resumePositionMs;
    _resumeVideoIndex = null;
    _nextAdDueMs = _now() + _store.intervalMinutes * 60 * 1000;
    if (idx != null && idx >= 0 && idx < _store.videos.length) {
      await _playVideoAt(idx, seekMs: pos);
    } else {
      await _playNextVideo();
    }
  }

  Future<void> _finishAll() async {
    _ticker?.cancel();
    _ticker = null;
    try {
      await CastNative.upnpStop(_controlUrl);
    } catch (_) {}
    await CastNative.stopCastService();
    if (_dimmed) {
      _dimmed = false;
      await CastNative.setDimScreen(false);
    }
    if (!mounted) return;
    setState(() {
      _finished = true;
      _paused = false;
    });
  }

  Future<void> _restartFromBeginning() async {
    setState(() {
      _finished = false;
      _starting = true;
      _note = null;
    });
    await _boot();
  }

  Future<void> _onTick() async {
    if (_busy || _paused || _finished || _polling || _disposed || !mounted) {
      return;
    }
    _polling = true;
    try {
      var dur = _durationMs;
      var tvState = '';
      var tvPositionMs = -1; // -1 表示电视完全没响应，需本地计时兜底
      try {
        final p = await CastNative.upnpPosition(_controlUrl);
        tvState = p.state;
        if (p.positionMs > 0) _tvReportsPosition = true;
        // 电视上报过进度才信任它的值（加载期报 0 就停在 0，不抢跑）；
        // 从未上报过（老电视）则用本地计时兜底，避免进度条一直停在 0。
        tvPositionMs = _tvReportsPosition
            ? (p.positionMs >= 0 ? p.positionMs : 0)
            : -1;
        if (p.durationMs > 0) dur = p.durationMs;
      } catch (_) {
        // 电视暂时没响应：若它此前上报过进度就沿用最后位置，否则本地兜底。
      }
      if (_disposed || !mounted || _busy || _paused || _finished) return;
      final now = _now();
      final fallback = _fallbackDurationMs();
      if (dur <= 0) dur = fallback;
      final elapsed = _segmentStartPosMs + (now - _segmentStartMs);
      final justStarted = now - _segmentStartMs < 1800;

      // 电视上报值一变（或切源/seek 让片段基准变化）就重置锚点：
      // 本地时钟只负责填"两次上报之间"的空隙，上限 1 秒，绝不累积。
      if (tvPositionMs >= 0 &&
          (tvPositionMs != _tvPosAnchorMs ||
              _segmentStartMs != _tvAnchorSegmentMs)) {
        _tvPosAnchorMs = tvPositionMs;
        _tvPosAnchorAtMs = now;
        _tvAnchorSegmentMs = _segmentStartMs;
      }
      final smoothLeadMs = (!justStarted &&
              tvPositionMs >= 0 &&
              _tvPosAnchorAtMs > 0)
          ? (now - _tvPosAnchorAtMs).clamp(0, 1000)
          : 0;

      final resolved = resolveCastProgress(
        tvPositionMs: tvPositionMs,
        tvState: tvState,
        durationMs: dur,
        localElapsedMs: elapsed,
        justStarted: justStarted,
        smoothLeadMs: smoothLeadMs,
      );

      setState(() {
        _positionMs = resolved.positionMs;
        _durationMs = dur;
      });

      if (resolved.ended) {
        if (_isAd) {
          await _finishAd();
        } else {
          await _playNextVideo();
        }
        return;
      }

      // 到达间隔：切广告（视频快结束时先不切，等下一个视频开头再插）。
      if (!_isAd &&
          !justStarted &&
          _store.adsEnabled &&
          _nextAdDueMs > 0 &&
          now >= _nextAdDueMs &&
          (dur <= 0 || dur - resolved.positionMs > 2500) &&
          _store.playableAds().isNotEmpty) {
        await _startAdBreak();
      }
    } catch (_) {
      // 单次轮询异常不打断播放，下一秒继续。
    } finally {
      _polling = false;
    }
  }

  /// 读取电视音量；失败则隐藏入口并给出降级提示，不影响投屏。
  Future<void> _refreshVolume() async {
    try {
      final v = await CastNative.upnpGetVolume(_controlUrl);
      if (_disposed || !mounted) return;
      setState(() {
        _tvVolume = v.volume;
        _tvMuted = v.muted;
        // 读取成功即证明电视支持音量服务（即使发现阶段没解析到 RC 地址），显示控制卡片。
        _volumeSupported = true;
        _volumeError = null;
      });
    } on CastNativeException catch (e) {
      if (_disposed || !mounted) return;
      setState(() {
        _volumeSupported = false;
        _volumeError = e.message;
      });
    } catch (_) {
      if (_disposed || !mounted) return;
      setState(() {
        _volumeSupported = false;
        _volumeError = '这台电视不支持音量调节，请用电视遥控器';
      });
    }
  }

  /// 音量加减（±step）；静音状态下按加减先解除静音。
  ///
  /// 每次点击立即乐观更新 UI（target 基于当前 _tvVolume 累加，连点不丢），
  /// 真正的 SOAP 调用排队串行执行，避免并发乱序。按钮不再因请求中而变灰，
  /// 用户可连续点「增大/减小」快速调到目标音量。
  void _adjustVolume(int step) {
    if (!_volumeSupported || _finished) return;
    final target = (_tvVolume + step).clamp(0, 100);
    final wasMuted = _tvMuted;
    setState(() {
      _tvVolume = target;
      if (wasMuted && step > 0) _tvMuted = false;
    });
    _volumeQueue = _volumeQueue.catchError((_) {}).then((_) async {
      try {
        if (wasMuted) {
          await CastNative.upnpSetMute(_controlUrl, false);
        }
        await CastNative.upnpSetVolume(_controlUrl, target);
      } on CastNativeException catch (e) {
        _toast(e.message);
        await _refreshVolume();
      } catch (_) {
        _toast('调节音量失败，请重试');
      }
    });
  }

  /// 切换静音（连点同样排队串行，UI 立即乐观反馈）。
  void _toggleMute() {
    if (!_volumeSupported || _finished) return;
    final next = !_tvMuted;
    setState(() => _tvMuted = next);
    _volumeQueue = _volumeQueue.catchError((_) {}).then((_) async {
      try {
        await CastNative.upnpSetMute(_controlUrl, next);
      } on CastNativeException catch (e) {
        _toast(e.message);
        if (mounted) setState(() => _tvMuted = !next);
      } catch (_) {
        _toast('设置静音失败，请重试');
        if (mounted) setState(() => _tvMuted = !next);
      }
    });
  }

  /// 进度拖动：松手时把电视 seek 到目标进度，并重置本地计时基准，
  /// 保持进度与电视对齐（与 v1.13.9 的对齐逻辑一致）。
  Future<void> _commitScrub(double value) async {
    if (_busy || _finished || _durationMs <= 0) {
      setState(() => _scrubValue = null);
      return;
    }
    final targetMs = (value * _durationMs).round().clamp(0, _durationMs);
    setState(() => _scrubValue = null);
    _busy = true;
    try {
      await CastNative.upnpSeek(_controlUrl, targetMs);
      if (_disposed || !mounted) return;
      setState(() {
        _positionMs = targetMs;
        _segmentStartPosMs = targetMs;
        _segmentStartMs = _now();
      });
    } on CastNativeException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('跳转进度失败，请重试');
    } finally {
      _busy = false;
    }
  }

  Future<void> _togglePause() async {
    if (_busy || _finished || _starting) return;
    final wantPause = !_paused;
    try {
      if (wantPause) {
        await CastNative.upnpPause(_controlUrl);
        if (!mounted) return;
        setState(() {
          _paused = true;
          _pausedAtMs = _now();
        });
      } else {
        await CastNative.upnpPlay(_controlUrl);
        if (!mounted) return;
        final now = _now();
        final pausedFor = now - _pausedAtMs;
        _segmentStartMs += pausedFor;
        if (_nextAdDueMs > 0) _nextAdDueMs += pausedFor;
        setState(() => _paused = false);
      }
    } on CastNativeException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('操作失败，请重试');
    }
  }

  Future<void> _skipAd() async {
    if (_busy || !_isAd || _finished) return;
    _busy = true;
    try {
      await _finishAd();
    } finally {
      _busy = false;
    }
  }

  Future<void> _nextVideo() async {
    if (_busy || _finished) return;
    if (_isAd) _resumeVideoIndex = null;
    try {
      await _playNextVideo();
    } catch (e) {
      _toast(_friendly(e));
    }
  }

  Future<void> _prevVideo() async {
    if (_busy || _finished) return;
    if (_isAd) _resumeVideoIndex = null;
    final videos = _store.videos;
    if (videos.isEmpty) return;
    final target = _videoIndex > 0 ? _videoIndex - 1 : 0;
    try {
      await _playVideoAt(target);
    } catch (e) {
      _toast(_friendly(e));
    }
  }

  Future<void> _toggleDim(bool on) async {
    setState(() => _dimmed = on);
    await CastNative.setDimScreen(on);
  }

  Future<bool?> _confirmStop() {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: const Text('停止投屏？'),
        content: const Text('电视会停止播放，本次投屏结束。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('继续播放'),
          ),
          TextButton(
            style: TextButton.styleFrom(primary: AppTheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('停止投屏'),
          ),
        ],
      ),
    );
  }

  Future<void> _stopCast({bool askConfirm = true}) async {
    if (_stopping) return;
    if (askConfirm && !_finished) {
      final ok = await _confirmStop();
      if (ok != true) return;
    }
    _stopping = true;
    await _teardown();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  String _fmtCountdown(int ms) {
    final sec = (ms / 1000).ceil();
    final m = sec ~/ 60;
    final s = sec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String _countdownText() {
    if (_finished) return '视频已全部播放完成';
    if (!_store.adsEnabled) return '插播广告已关闭，只连播视频';
    if (_store.playableAds().isEmpty) return '没有可播广告，暂时只连播视频';
    if (_isAd) return '广告播完会自动回到刚才的视频进度';
    if (_nextAdDueMs <= 0) return '等待开始计时';
    final left = _nextAdDueMs - _now();
    if (left <= 0) return '马上插播下一条广告';
    return '距下次广告 ${_fmtCountdown(left)}';
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        if (_finished || _stopping) return true;
        final ok = await _confirmStop();
        if (ok != true) return false;
        _stopping = true;
        await _teardown();
        return true;
      },
      child: Stack(
        children: [
          _buildScaffold(),
          if (_dimmed) Positioned.fill(child: _buildDimOverlay()),
        ],
      ),
    );
  }

  Widget _buildScaffold() {
    return RzScaffold(
      eyebrow: '投屏排播 · 正在投屏',
      title: _finished ? '播放完毕' : widget.device.name,
      caption: _finished
          ? '待播视频已全部播放完成'
          : '已连接「${widget.device.name}」· 手机与电视请保持同一 Wi-Fi',
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: RzHeaderButton(
            icon: Icons.stop_circle_outlined,
            tooltip: '停止投屏',
            color: AppTheme.error,
            onTap: _stopping ? null : () => _stopCast(),
          ),
        ),
      ],
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_starting) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
            const SizedBox(height: 14),
            Text(
              '正在连接电视并开始播放…',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
              ),
            ),
          ],
        ),
      );
    }
    if (_fatalError != null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
        children: [
          const RzEmptyState(
            icon: Icons.tv_off_outlined,
            title: '投屏启动失败',
            hint: '请确认电视已开机、与手机在同一个 Wi-Fi，然后重试。',
          ),
          const SizedBox(height: 6),
          RzInfoNote(tone: RzNoteTone.warn, text: _fatalError!),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: _retry,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('重试连接'),
          ),
          const SizedBox(height: 10),
          // 电视 IP 变化或设备失效时，允许直接重新搜索，而不是只能用旧地址重试。
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(Icons.tv_rounded, size: 18),
            label: const Text('重新选择电视'),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('返回'),
          ),
        ],
      );
    }
    if (_finished) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
        children: [
          const RzEmptyState(
            icon: Icons.check_circle_outline_rounded,
            title: '待播视频已全部播放完毕',
            hint: '可以在首页把「视频播完后接着播」打开，\n播放列表就会循环播放。',
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: _restartFromBeginning,
            icon: const Icon(Icons.replay_rounded, size: 18),
            label: const Text('重新开始播放'),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: () => _stopCast(askConfirm: false),
            child: const Text('返回投屏排播'),
          ),
        ],
      );
    }
    final videos = _store.videos;
    final total = videos.isEmpty ? 0 : videos.length;
    final progress = _durationMs > 0
        ? (_positionMs / _durationMs).clamp(0.0, 1.0).toDouble()
        : 0.0;
    // 拖动时显示临时进度，松手后回到电视真实进度。
    final shownProgress = _scrubValue ?? progress;
    final shownPositionMs = _scrubValue != null && _durationMs > 0
        ? (_scrubValue! * _durationMs).round()
        : _positionMs;
    final themeColor = _isAd ? AppTheme.warn : AppTheme.primary;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        // ── 正在播放卡片 ──
        RzSheet(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  RzTag(
                    _isAd ? '广告 $_adNumber' : '视频 ${_videoIndex + 1}/$total',
                    color: themeColor,
                  ),
                  const SizedBox(width: 6),
                  if (_paused) RzTag('已暂停', color: AppTheme.muted),
                  const Spacer(),
                  Icon(Icons.cast_connected_rounded,
                      size: 15, color: AppTheme.faint),
                  const SizedBox(width: 4),
                  Text(
                    '电视播放中',
                    style: TextStyle(fontSize: 11, color: AppTheme.muted),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                _currentTitle.isEmpty ? '等待播放' : _currentTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.ink,
                  height: 1.35,
                  letterSpacing: -0.1,
                ),
              ),
              const SizedBox(height: 12),
              // 可拖动进度条：拖动中显示临时位置，松手才让电视 seek。
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: themeColor,
                  inactiveTrackColor: AppTheme.hairline,
                  thumbColor: themeColor,
                  overlayColor: themeColor.withOpacity(0.16),
                  trackHeight: 4,
                  thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 8, pressedElevation: 4),
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 18),
                ),
                child: Slider(
                  value: shownProgress,
                  min: 0,
                  max: 1,
                  divisions: _durationMs > 0 ? 100 : null,
                  onChanged: (_busy || _durationMs <= 0 || _finished)
                      ? null
                      : (v) => setState(() => _scrubValue = v),
                  onChangeEnd: (_busy || _durationMs <= 0 || _finished)
                      ? null
                      : _commitScrub,
                ),
              ),
              Row(
                children: [
                  Text(
                    formatCastDuration(shownPositionMs),
                    style: TextStyle(
                      fontSize: 11,
                      color: AppTheme.muted,
                      fontFeatures: AppTheme.tabular,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    formatCastDuration(_durationMs),
                    style: TextStyle(
                      fontSize: 11,
                      color: AppTheme.muted,
                      fontFeatures: AppTheme.tabular,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                decoration: BoxDecoration(
                  color: _isAd ? AppTheme.warnWash : AppTheme.primaryWash,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      _isAd ? Icons.campaign_outlined : Icons.timer_outlined,
                      size: 15,
                      color: themeColor,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _countdownText(),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _isAd ? AppTheme.warn : AppTheme.primaryDeep,
                          fontFeatures: AppTheme.tabular,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_isAd) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(42),
                    primary: AppTheme.warn,
                    side: BorderSide(color: AppTheme.warn.withOpacity(0.4)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _busy ? null : _skipAd,
                  icon: const Icon(Icons.skip_next_rounded, size: 18),
                  label: const Text('跳过广告，回到视频'),
                ),
              ],
              if (_note != null) ...[
                const SizedBox(height: 10),
                RzInfoNote(tone: RzNoteTone.warn, text: _note!),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // ── 控制区 ──
        RzSheet(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
          child: Row(
            children: [
              _ctrlButton(
                icon: Icons.skip_previous_rounded,
                label: '上一视频',
                onTap: _busy ? null : _prevVideo,
              ),
              _ctrlButton(
                icon: _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                label: _paused ? '继续播放' : '暂停',
                primary: true,
                onTap: _busy ? null : _togglePause,
              ),
              _ctrlButton(
                icon: Icons.skip_next_rounded,
                label: '下一视频',
                onTap: _busy ? null : _nextVideo,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // ── 电视音量（RenderingControl）──
        if (_volumeSupported)
          RzSheet(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.volume_up_rounded,
                        size: 16, color: AppTheme.primary),
                    const SizedBox(width: 6),
                    Text(
                      '电视音量',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      _tvMuted ? '已静音' : '$_tvVolume',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.muted,
                        fontFeatures: AppTheme.tabular,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _volumeButton(
                      icon: _tvMuted
                          ? Icons.volume_off_rounded
                          : Icons.volume_mute_rounded,
                      label: _tvMuted ? '取消静音' : '静音',
                      onTap: _finished ? null : _toggleMute,
                    ),
                    const SizedBox(width: 10),
                    _volumeButton(
                      icon: Icons.remove_rounded,
                      label: '减小',
                      onTap: _finished ? null : () => _adjustVolume(-5),
                    ),
                    const SizedBox(width: 10),
                    _volumeButton(
                      icon: Icons.add_rounded,
                      label: '增大',
                      primary: true,
                      onTap: _finished ? null : () => _adjustVolume(5),
                    ),
                  ],
                ),
              ],
            ),
          )
        else if (_volumeError != null)
          RzInfoNote(tone: RzNoteTone.neutral, text: _volumeError!),

        const SizedBox(height: 14),

        // ── 息屏播放 ──
        RzSheet(
          padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
          child: Row(
            children: [
              RzIconBadge(
                icon: Icons.dark_mode_outlined,
                size: 36,
                color: AppTheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '息屏播放',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.ink,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '直接按电源键熄屏，或点右侧按钮黑屏；电视会继续播放并按时插广告',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppTheme.muted,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              TextButton(
                onPressed: () => _toggleDim(true),
                child: const Text('立即息屏'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const RzInfoNote(
          tone: RzNoteTone.neutral,
          text: '投屏期间请保持手机与电视连接同一个 Wi-Fi；息屏后通知栏会显示「正在投屏」，'
              '也可以从通知栏一键停止投屏。',
        ),
      ],
    );
  }

  Widget _ctrlButton({
    required IconData icon,
    required String label,
    VoidCallback? onTap,
    bool primary = false,
  }) {
    final enabled = onTap != null;
    final fg =
        primary ? Colors.white : (enabled ? AppTheme.ink : AppTheme.faint);
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Material(
          color: primary
              ? (enabled ? AppTheme.primary : AppTheme.primary.withOpacity(0.4))
              : AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 22, color: fg),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: primary
                          ? fg
                          : (enabled ? AppTheme.inkSoft : AppTheme.faint),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 音量按钮：最小 44px 触控高度，主按钮用主题色填充。
  Widget _volumeButton({
    required IconData icon,
    required String label,
    VoidCallback? onTap,
    bool primary = false,
  }) {
    final enabled = onTap != null;
    final fg = primary
        ? Colors.white
        : (enabled ? AppTheme.ink : AppTheme.faint);
    return Expanded(
      child: SizedBox(
        height: 46,
        child: Material(
          color: primary
              ? (enabled ? AppTheme.primary : AppTheme.primary.withOpacity(0.4))
              : AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18, color: fg),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDimOverlay() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _toggleDim(false),
      child: Container(
        color: Colors.black,
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Icon(Icons.dark_mode_rounded, size: 34, color: Colors.white24),
            SizedBox(height: 12),
            Text(
              '息屏播放中',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 6),
            Text(
              '电视会继续播放并按规则插播广告\n轻触屏幕恢复显示',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white38,
                fontSize: 12,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
