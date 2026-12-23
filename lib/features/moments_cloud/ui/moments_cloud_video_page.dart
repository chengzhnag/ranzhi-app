import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../data/moments_cloud_download.dart';
import 'moments_cloud_fullscreen.dart';

/// App 内视频播放页：不再跳系统浏览器，全屏播放、点击显隐控制条、支持下载到相册。
///
/// 服务端文件接口是公开的（无需登录），这里直接用完整 URL 初始化控制器。
/// 页面退出时释放控制器，避免占用解码资源。
class MomentsVideoPage extends StatefulWidget {
  final String url;

  const MomentsVideoPage({Key? key, required this.url}) : super(key: key);

  @override
  State<MomentsVideoPage> createState() => _MomentsVideoPageState();
}

class _MomentsVideoPageState extends State<MomentsVideoPage> {
  VideoPlayerController? _controller;
  bool _initializing = true;
  bool _failed = false;
  bool _showControls = true;
  bool _downloading = false;

  @override
  void initState() {
    super.initState();
    // 进入全屏播放，隐藏系统状态栏，观感更沉浸。
    MomentsFullscreen.enter();
    _init();
  }

  Future<void> _init() async {
    final controller = VideoPlayerController.network(widget.url);
    _controller = controller;
    try {
      await controller.initialize();
      if (!mounted) return;
      setState(() => _initializing = false);
      await controller.play();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _failed = true;
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    // 离开播放器后延迟恢复系统栏，避免关闭瞬间画面闪跳。
    MomentsFullscreen.leave();
    super.dispose();
  }

  Future<void> _download() async {
    if (_downloading) return;
    setState(() => _downloading = true);
    try {
      await MomentsCloudDownload.saveToGallery(widget.url, isVideo: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已保存到相册')),
        );
      }
    } on MomentsCloudDownloadException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  void _togglePlay() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    setState(() {
      if (controller.value.isPlaying) {
        controller.pause();
      } else {
        controller.play();
      }
    });
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Widget _roundButton({required Widget child, VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        width: 44,
        height: 44,
        decoration: const BoxDecoration(
          color: Colors.black45,
          shape: BoxShape.circle,
        ),
        child: Center(child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // 视频画面：点击切换控制条显隐。
          Positioned.fill(
            child: GestureDetector(
              onTap: () => setState(() => _showControls = !_showControls),
              child: Center(
                child: _initializing
                    ? const CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white)
                    : _failed
                        ? const Icon(Icons.play_circle_outline,
                            size: 56, color: Colors.white38)
                        : controller != null &&
                                controller.value.isInitialized
                            ? AspectRatio(
                                aspectRatio: controller.value.aspectRatio,
                                child: VideoPlayer(controller),
                              )
                            : const SizedBox.shrink(),
              ),
            ),
          ),
          // 顶部关闭 / 下载按钮：状态栏已隐藏，直接贴顶部，不预留安全区。
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Row(
              children: [
                _roundButton(
                  child: const Icon(Icons.close_rounded,
                      color: Colors.white, size: 24),
                  onTap: () => Navigator.of(context).pop(),
                ),
                const Spacer(),
                _roundButton(
                  child: _downloading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.download_rounded,
                          color: Colors.white, size: 22),
                  onTap: _downloading ? null : _download,
                ),
              ],
            ),
          ),
          // 底部控制条：播放/暂停 + 进度 + 时间。
          if (!_initializing && !_failed && controller != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: AnimatedOpacity(
                opacity: _showControls ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: IgnorePointer(
                  ignoring: !_showControls,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [Colors.black87, Colors.transparent],
                      ),
                    ),
                    padding: EdgeInsets.only(
                      left: 12,
                      right: 12,
                      bottom: MediaQuery.of(context).padding.bottom + 12,
                      top: 28,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            IconButton(
                              icon: Icon(
                                controller.value.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 28,
                              ),
                              onPressed: _togglePlay,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _fmt(controller.value.position),
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 11),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: VideoProgressIndicator(
                                controller,
                                allowScrubbing: true,
                                colors: const VideoProgressColors(
                                  playedColor: Colors.white,
                                  bufferedColor: Colors.white38,
                                  backgroundColor: Colors.white24,
                                ),
                                padding: const EdgeInsets.symmetric(vertical: 8),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _fmt(controller.value.duration),
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 11),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
