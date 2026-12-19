import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/file_share_models.dart';
import '../data/file_share_native.dart';
import 'file_share_transfer_page.dart';
import 'file_share_widgets.dart';

/// 文件快传首页：检查 Wi-Fi → 选择多个文件 → 一键开启局域网文件服务。
class FileShareHomePage extends StatefulWidget {
  const FileShareHomePage({Key? key}) : super(key: key);

  @override
  State<FileShareHomePage> createState() => _FileShareHomePageState();
}

class _FileShareHomePageState extends State<FileShareHomePage>
    with WidgetsBindingObserver {
  final List<ShareFileItem> _files = <ShareFileItem>[];
  bool _wifiEnabled = true;
  String _ip = '';
  bool _loadingLan = true;
  bool _picking = false;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshLan();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从系统 Wi-Fi 设置或文件选择器返回时刷新网络状态。
    if (state == AppLifecycleState.resumed) {
      _refreshLan();
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
      );
  }

  Future<void> _refreshLan() async {
    final status = await FileShareNative.lanStatus();
    if (!mounted) return;
    setState(() {
      _wifiEnabled = status.wifiEnabled;
      _ip = status.ip;
      _loadingLan = false;
    });
  }

  Future<void> _openWifiSettings() async {
    try {
      await FileShareNative.openWifiSettings();
    } on FileShareException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('无法打开系统 Wi-Fi 设置，请手动到系统设置里打开 Wi-Fi');
    }
  }

  Future<void> _pickFiles() async {
    if (_picking || _starting) return;
    setState(() => _picking = true);
    try {
      final picked = await FileShareNative.pickFiles();
      if (!mounted || picked.isEmpty) return;
      final existing = _files.map((f) => f.uri).toSet();
      var added = 0;
      for (final f in picked) {
        if (existing.contains(f.uri)) continue;
        existing.add(f.uri);
        _files.add(f);
        added++;
      }
      if (!mounted) return;
      setState(() {});
      if (added == 0) {
        _toast('选中的文件都已经在列表里了');
      } else {
        _toast('已添加 $added 个文件');
      }
    } on FileShareException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('选择文件失败，请重试');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _removeAt(int index) {
    if (index < 0 || index >= _files.length) return;
    final removed = _files.removeAt(index);
    setState(() {});
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已移除「${removed.name}」'),
          duration: const Duration(seconds: 3),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () {
              if (!mounted) return;
              setState(() {
                final at = index.clamp(0, _files.length);
                _files.insert(at, removed);
              });
            },
          ),
        ),
      );
  }

  Future<void> _startTransfer() async {
    if (_starting) return;
    if (_files.isEmpty) {
      _toast('请先选择要传递的文件');
      return;
    }
    if (!_wifiEnabled) {
      _toast('请先打开 Wi-Fi 并连接局域网');
      return;
    }
    setState(() => _starting = true);
    try {
      // 通知权限用于「正在传递」常驻通知；拒绝也不影响局域网下载。
      await FileShareNative.requestNotificationPermission();
      final session = await FileShareNative.startServer(_files);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FileShareTransferPage(session: session),
        ),
      );
      if (mounted) setState(() => _starting = false);
      _refreshLan();
    } on FileShareException catch (e) {
      if (!mounted) return;
      setState(() => _starting = false);
      _toast(e.message);
      _refreshLan();
    } catch (_) {
      if (!mounted) return;
      setState(() => _starting = false);
      _toast('开启文件服务失败，请重试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalBytes =
        _files.fold<int>(0, (sum, f) => sum + (f.sizeBytes > 0 ? f.sizeBytes : 0));
    return RzScaffold(
      eyebrow: '模块 05',
      title: '文件快传',
      caption: '选好几个文件，开启传递，附近设备用浏览器打开链接就能下载',
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 6, 16, 10),
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed:
              (_files.isEmpty || _starting || _picking) ? null : _startTransfer,
          icon: _starting
              ? const SizedBox(
                  width: 17,
                  height: 17,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                )
              : const Icon(Icons.swap_horiz_rounded, size: 19),
          label: Text(
            _starting ? '正在开启服务…' : '开始传递（${_files.length} 个文件）',
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _buildLanCard(),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: RzSectionTitle(
                  title: '待传文件',
                  subtitle: _files.isEmpty
                      ? '支持照片、视频、文档等任意类型，可一次多选'
                      : '已选 ${_files.length} 个'
                          '${totalBytes > 0 ? ' · 共 ${formatShareSize(totalBytes)}' : ''}',
                ),
              ),
              TextButton.icon(
                onPressed: (_picking || _starting) ? null : _pickFiles,
                icon: _picking
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add_rounded, size: 18),
                label: Text(_picking ? '选择中…' : '选择文件'),
              ),
            ],
          ),
          if (_files.isEmpty)
            RzSheet(
              padding: const EdgeInsets.fromLTRB(14, 18, 14, 18),
              child: Column(
                children: [
                  Icon(Icons.folder_open_rounded,
                      size: 30, color: AppTheme.faint),
                  const SizedBox(height: 8),
                  Text(
                    '还没有选择文件',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.inkSoft,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '点右上角「选择文件」，从手机里挑几个要传的文件；\n选好后点下方按钮开启传递',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppTheme.muted,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            )
          else ...[
            for (var i = 0; i < _files.length; i++) ...[
              ShareFileTile(
                key: ValueKey('share-file-${_files[i].id}'),
                item: _files[i],
                onRemove: () => _removeAt(i),
              ),
              const SizedBox(height: 8),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _starting
                    ? null
                    : () {
                        setState(_files.clear);
                      },
                child: const Text('清空全部'),
              ),
            ),
          ],
          const SizedBox(height: 8),
          const RzInfoNote(
            tone: RzNoteTone.neutral,
            text: '文件只在局域网内直传，不经过外网、不上传云端。开启传递后可以息屏或切到其他 App，'
                '服务会在通知栏常驻；关闭传递后文件服务立即停止。',
          ),
        ],
      ),
    );
  }

  Widget _buildLanCard() {
    if (_loadingLan) {
      return RzSheet(
        padding: const EdgeInsets.fromLTRB(12, 13, 12, 13),
        child: Row(
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text(
              '正在检查网络状态…',
              style: TextStyle(fontSize: 12.5, color: AppTheme.muted),
            ),
          ],
        ),
      );
    }
    if (!_wifiEnabled) {
      return RzSheet(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(
          children: [
            const RzIconBadge(
              icon: Icons.wifi_off_rounded,
              size: 38,
              color: AppTheme.warn,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '手机还没打开 Wi-Fi',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.ink,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '附近设备需要和手机连在同一个 Wi-Fi 才能访问',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppTheme.muted,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            TextButton(
              onPressed: _openWifiSettings,
              child: const Text('去开启'),
            ),
          ],
        ),
      );
    }
    if (_ip.isEmpty) {
      return RzSheet(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(
          children: [
            const RzIconBadge(
              icon: Icons.wifi_tethering_error_rounded,
              size: 38,
              color: AppTheme.warn,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '已打开 Wi-Fi，但还没连上局域网',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.ink,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '请连接家里的路由器，或让附近设备连到手机热点',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppTheme.muted,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            TextButton(
              onPressed: _refreshLan,
              child: const Text('刷新'),
            ),
          ],
        ),
      );
    }
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
      child: Row(
        children: [
          const RzIconBadge(
            icon: Icons.wifi_rounded,
            size: 38,
            color: AppTheme.success,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '已连接 Wi-Fi',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.ink,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '本机局域网地址 $_ip · 附近设备需连接同一个 Wi-Fi',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: AppTheme.muted,
                    height: 1.35,
                    fontFeatures: AppTheme.tabular,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '刷新网络状态',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            onPressed: _refreshLan,
            icon: Icon(
              Icons.refresh_rounded,
              size: 18,
              color: AppTheme.faint,
            ),
          ),
        ],
      ),
    );
  }
}
