import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/file_share_models.dart';
import '../data/file_share_native.dart';
import 'file_share_widgets.dart';
import 'qr_code_view.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 传递中页：品牌渐变主卡集中展示二维码与访问地址（扫码 / 复制），
/// 下方是轻量提示与文件清单；前台服务会在息屏 / 切后台时继续提供下载。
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

  /// 复制访问地址，成功返回 true（由地址条自己切成「已复制」反馈）。
  Future<bool> _copyUrl() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.session.url));
      return true;
    } catch (_) {
      _toast('复制失败，请手动输入地址');
      return false;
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
      builder: (ctx) => RzDialog(
        title: const Text('停止传递并返回？'),
        content: const Text('停止后文件服务立即关闭，附近设备将无法继续访问和下载。'),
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
            : '让附近设备连上同一个 Wi-Fi，扫码或输入地址即可下载',
        bottomNavigationBar: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: _stopped
              ? ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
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
                    minimumSize: const Size.fromHeight(50),
                    primary: AppTheme.error,
                    side: BorderSide(
                      color: AppTheme.error.withOpacity(0.42),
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
          icon: Icons.link_off_rounded,
          title: '传递已停止',
          hint: '文件服务已关闭，附近设备不能再访问。\n已选的文件还在，返回后可以随时重新开启。',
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
        // ── 访问入口主卡：二维码 + 地址一键复制 ──
        _buildEntryCard(),
        const SizedBox(height: 10),

        // ── 息屏 / 后台继续（轻量一行提示）──
        Container(
          padding: const EdgeInsets.fromLTRB(11, 9, 12, 9),
          decoration: BoxDecoration(
            color: AppTheme.primaryWash,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(
                Icons.notifications_active_outlined,
                size: 15,
                color: AppTheme.primary,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '息屏或切到其他 App 也能继续下载，通知栏可随时停止',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.45,
                    color: AppTheme.inkSoft,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        RzSectionTitle(
          title: '可下载文件',
          subtitle: '共 ${files.length} 个'
              '${totalBytes > 0 ? ' · 共 ${formatShareSize(totalBytes)}' : ''}'
              ' · 对方打开页面点文件名就能下载',
        ),
        for (final f in files) ...[
          ShareFileTile(
            item: f,
            trailing: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Icon(
                Icons.download_rounded,
                size: 16,
                color: AppTheme.faint,
              ),
            ),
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

  /// 品牌渐变主卡：上方是运行状态，中间二维码，下方是带复制按钮的地址条。
  Widget _buildEntryCard() {
    final s = widget.session;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppTheme.brandStart, AppTheme.brandEnd],
        ),
        boxShadow: [
          BoxShadow(
            color: AppTheme.brandEnd.withOpacity(0.26),
            offset: const Offset(0, 10),
            blurRadius: 22,
          ),
        ],
      ),
      child: Stack(
        children: [
          const Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _EntryPatternPainter()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
            child: Column(
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '让附近设备扫一扫',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          height: 1.3,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.18),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.20),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: Color(0xFF7DF0C8),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          const Text(
                            '服务运行中',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.18),
                        offset: const Offset(0, 4),
                        blurRadius: 14,
                      ),
                    ],
                  ),
                  child: QrCodeView(data: s.url, size: 156),
                ),
                const SizedBox(height: 10),
                Text(
                  '同一 Wi-Fi 下扫码，或在浏览器输入下方地址',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: Colors.white.withOpacity(0.80),
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 10),
                _CopyAddressPill(url: s.url, onCopy: _copyUrl),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 地址条：点击整条复制，成功后右侧按钮短暂变为「已复制」。
class _CopyAddressPill extends StatefulWidget {
  final String url;
  final Future<bool> Function() onCopy;

  const _CopyAddressPill({
    Key? key,
    required this.url,
    required this.onCopy,
  }) : super(key: key);

  @override
  State<_CopyAddressPill> createState() => _CopyAddressPillState();
}

class _CopyAddressPillState extends State<_CopyAddressPill> {
  bool _copied = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _handle() async {
    final ok = await widget.onCopy();
    if (!mounted || !ok) return;
    _timer?.cancel();
    setState(() => _copied = true);
    _timer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withOpacity(_copied ? 0.22 : 0.13),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('share-copy-button'),
        onTap: _handle,
        child: Container(
          height: 44,
          padding: const EdgeInsets.only(left: 11, right: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withOpacity(0.22)),
          ),
          child: Row(
            children: [
              Icon(
                _copied ? Icons.check_rounded : Icons.link_rounded,
                size: 16,
                color: Colors.white,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  widget.url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: AppTheme.mono,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    height: 1.2,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(_copied ? 0.22 : 0.96),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _copied
                          ? Icons.check_circle_rounded
                          : Icons.copy_rounded,
                      size: 13,
                      color:
                          _copied ? Colors.white : AppTheme.primaryDeep,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      _copied ? '已复制' : '复制',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color:
                            _copied ? Colors.white : AppTheme.primaryDeep,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 主卡右上角的同心圆底纹，呼应首页封面的品牌纹理。
class _EntryPatternPainter extends CustomPainter {
  const _EntryPatternPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.94, -size.height * 0.04);
    final stroke = Paint()..style = PaintingStyle.stroke;
    const radii = [60.0, 96.0, 132.0, 168.0];
    for (var i = 0; i < radii.length; i++) {
      stroke
        ..strokeWidth = i == 1 ? 1.5 : 1.0
        ..color = Colors.white.withOpacity(i == 1 ? 0.14 : 0.08);
      canvas.drawCircle(center, radii[i], stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _EntryPatternPainter oldDelegate) => false;
}
