import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/file_share_models.dart';
import '../data/file_share_native.dart';
import 'file_share_widgets.dart';
import 'qr_code_view.dart';

/// 传递中页：展示访问地址与二维码、服务状态、文件清单；
/// 前台服务会在息屏 / 切后台时继续提供下载，可在通知栏或这里停止。
class FileShareTransferPage extends StatefulWidget {
  final FileShareSession session;

  const FileShareTransferPage({Key? key, required this.session})
      : super(key: key);

  @override
  State<FileShareTransferPage> createState() => _FileShareTransferPageState();
}

class _FileShareTransferPageState extends State<FileShareTransferPage> {
  StreamSubscription<void>? _stopSub;
  bool _stopped = false;
  bool _stopping = false;

  @override
  void initState() {
    super.initState();
    _stopped = widget.session.url.isEmpty;
    // 用户在通知栏点「停止传递」时，原生已关闭服务，这里同步成已停止状态。
    _stopSub = FileShareNative.stopRequests.listen((_) {
      if (!mounted) return;
      setState(() => _stopped = true);
    });
  }

  @override
  void dispose() {
    _stopSub?.cancel();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
      );
  }

  Future<void> _copyUrl() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.session.url));
      _toast('访问地址已复制');
    } catch (_) {
      _toast('复制失败，请手动输入地址');
    }
  }

  Future<void> _stopAndPop() async {
    if (_stopping) return;
    setState(() => _stopping = true);
    await FileShareNative.stopServer();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<bool> _confirmStop() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('停止传递并返回？'),
        content: const Text('返回后文件服务会关闭，附近设备将无法继续访问和下载。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('继续传递'),
          ),
          TextButton(
            style: TextButton.styleFrom(primary: AppTheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('停止并返回'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _handleBack() async {
    if (_stopped) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final ok = await _confirmStop();
    if (ok) await _stopAndPop();
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        if (_stopped) return true;
        final ok = await _confirmStop();
        if (!ok) return false;
        await FileShareNative.stopServer();
        return true;
      },
      child: RzScaffold(
        eyebrow: '文件快传',
        title: _stopped ? '传递已停止' : '正在传递',
        caption: _stopped
            ? '文件服务已关闭，附近设备无法再访问'
            : '让附近设备连接同一个 Wi-Fi，用浏览器打开下面的地址或扫码下载',
        bottomNavigationBar: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: _stopped
              ? ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('返回文件快传'),
                )
              : OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    primary: AppTheme.error,
                    side: BorderSide(
                      color: AppTheme.error.withOpacity(0.45),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _stopping ? null : _handleBack,
                  icon: const Icon(Icons.stop_circle_outlined, size: 19),
                  label: Text(_stopping ? '正在停止…' : '停止传递'),
                ),
        ),
        body: _stopped ? _buildStopped() : _buildRunning(),
      ),
    );
  }

  Widget _buildStopped() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: const [
        SizedBox(height: 12),
        RzEmptyState(
          icon: Icons.stop_circle_outlined,
          title: '传递已停止',
          hint: '文件服务已关闭，附近设备无法再访问。\n点下方按钮返回后，可以重新开启传递。',
        ),
      ],
    );
  }

  Widget _buildRunning() {
    final s = widget.session;
    final files = s.files;
    final totalBytes =
        files.fold<int>(0, (sum, f) => sum + (f.sizeBytes > 0 ? f.sizeBytes : 0));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        // ── 访问地址 ──
        RzSheet(
          padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.link_rounded, size: 15, color: AppTheme.primary),
                  const SizedBox(width: 5),
                  Text(
                    '附近设备访问地址',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.inkSoft,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppTheme.successWash,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 5,
                          height: 5,
                          decoration: const BoxDecoration(
                            color: AppTheme.success,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Text(
                          '服务运行中',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.success,
                            height: 1.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SelectableText(
                s.url,
                style: TextStyle(
                  fontFamily: AppTheme.mono,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.primary,
                  height: 1.25,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '在电脑 / 平板 / 另一台手机的浏览器地址栏输入上面的地址',
                style: TextStyle(
                  fontSize: 11,
                  color: AppTheme.muted,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(42),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _copyUrl,
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('复制地址'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── 二维码 ──
        RzSheet(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
          child: Column(
            children: [
              Text(
                '或用另一台设备扫一扫',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.inkSoft,
                ),
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: QrCodeView(data: s.url, size: 172),
              ),
              const SizedBox(height: 9),
              Text(
                '用相机 / 微信扫一扫，或浏览器扫码直接打开文件页',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  color: AppTheme.muted,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── 后台继续 ──
        RzSheet(
          padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
          child: Row(
            children: [
              RzIconBadge(
                icon: Icons.notifications_active_outlined,
                size: 36,
                color: AppTheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '息屏 / 切后台继续传递',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '已开启前台服务，息屏或切到其他 App 后仍可继续下载；可在通知栏或这里停止。',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppTheme.muted,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        RzSectionTitle(
          title: '可下载文件',
          subtitle: '共 ${files.length} 个'
              '${totalBytes > 0 ? ' · 共 ${formatShareSize(totalBytes)}' : ''}'
              ' · 浏览器里点文件名即可下载',
        ),
        for (final f in files) ...[
          ShareFileTile(
            item: f,
            trailing: const RzTag('可下载', color: AppTheme.success),
          ),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 8),
        const RzInfoNote(
          tone: RzNoteTone.neutral,
          text: '只把文件分享给同一 Wi-Fi 下你信任的设备；在公共 Wi-Fi 上请勿传输敏感文件。'
              '停止传递后服务立即关闭，再访问会提示传递已结束。',
        ),
      ],
    );
  }
}
