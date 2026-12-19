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
    if (state == AppLifecycleState.resumed && !_loadingLan) {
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

  /// 清空全部：给一次撤销机会，避免误触后要重新一个个挑。
  void _clearAll() {
    if (_files.isEmpty) return;
    final removed = List<ShareFileItem>.from(_files);
    setState(_files.clear);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已清空 ${removed.length} 个文件'),
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () {
              if (!mounted) return;
              setState(() {
                _files
                  ..clear()
                  ..addAll(removed);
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
    if (_ip.isEmpty) {
      _toast('还没连上局域网，请先连接 Wi-Fi');
      return;
    }
    // 刚选完文件就点开始传递时，上一页的「已添加」提示不要带进传递页。
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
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
    final hasFiles = _files.isNotEmpty;
    final totalBytes =
        _files.fold<int>(0, (sum, f) => sum + (f.sizeBytes > 0 ? f.sizeBytes : 0));
    return RzScaffold(
      eyebrow: '模块 05',
      title: '文件快传',
      caption: '选好文件，一键开启；附近设备扫码或输入网址就能下载',
      bottomNavigationBar: _buildBottomBar(hasFiles),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _buildLanCard(),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: RzSectionTitle(
                  title: '待传文件',
                  subtitle: hasFiles
                      ? '已选 ${_files.length} 个'
                          '${totalBytes > 0 ? ' · 共 ${formatShareSize(totalBytes)}' : ''}'
                      : '一次可多选，照片、视频、文档都能传',
                ),
              ),
              _PickButton(
                key: const ValueKey('share-pick-button'),
                busy: _picking,
                onTap: (_picking || _starting) ? null : _pickFiles,
              ),
            ],
          ),
          if (!hasFiles)
            ShareDashedBox(
              key: const ValueKey('share-empty-box'),
              onTap: (_picking || _starting) ? null : _pickFiles,
              padding: const EdgeInsets.fromLTRB(14, 20, 14, 16),
              child: Column(
                children: [
                  const ShareEmptyArt(),
                  const SizedBox(height: 12),
                  Text(
                    '还没有待传的文件',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.ink,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '从手机里挑几个文件，选好后开启传递，\n附近设备就能下载',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppTheme.muted,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const ShareStepStrip(),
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
                key: const ValueKey('share-clear-button'),
                onPressed: _starting ? null : _clearAll,
                child: const Text('清空全部'),
              ),
            ),
          ],
          const SizedBox(height: 6),
          const RzInfoNote(
            tone: RzNoteTone.neutral,
            text: '文件只在本机和同一 Wi-Fi 下的设备之间直传，不经外网、不上传云端。',
          ),
        ],
      ),
    );
  }

  /// 底部主按钮：没选文件时就是「选择文件」，选了文件才是「开始传递」。
  Widget _buildBottomBar(bool hasFiles) {
    final busy = _picking || _starting;
    final label = _starting
        ? '正在开启服务…'
        : _picking
            ? '正在选择文件…'
            : hasFiles
                ? '开始传递（${_files.length} 个文件）'
                : '选择文件';
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          boxShadow: busy
              ? null
              : [
                  BoxShadow(
                    color: AppTheme.primary.withOpacity(0.26),
                    offset: const Offset(0, 6),
                    blurRadius: 16,
                  ),
                ],
        ),
        child: ElevatedButton.icon(
          key: const ValueKey('share-main-button'),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ).copyWith(
            // 加载中按钮保持主题色 + 白字白圈，不随禁用态一起变灰。
            backgroundColor: MaterialStateProperty.resolveWith(
              (states) => states.contains(MaterialState.disabled)
                  ? AppTheme.primary.withOpacity(0.60)
                  : AppTheme.primary,
            ),
            foregroundColor: MaterialStateProperty.all<Color>(Colors.white),
          ),
          onPressed: busy ? null : (hasFiles ? _startTransfer : _pickFiles),
          icon: busy
              ? const SizedBox(
                  width: 17,
                  height: 17,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                )
              : Icon(
                  hasFiles ? Icons.wifi_tethering_rounded : Icons.add_rounded,
                  size: 19,
                ),
          label: Text(label),
        ),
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
      return _WarnCard(
        icon: Icons.wifi_off_rounded,
        title: '手机还没打开 Wi-Fi',
        hint: '打开并连上 Wi-Fi，附近设备才能访问',
        actionLabel: '去开启',
        onAction: _openWifiSettings,
      );
    }
    if (_ip.isEmpty) {
      return _WarnCard(
        icon: Icons.wifi_tethering_error_rounded,
        title: '已打开 Wi-Fi，但还没连上局域网',
        hint: '请连接家里的路由器，或让附近设备连到手机热点',
        actionLabel: '刷新',
        onAction: _refreshLan,
      );
    }
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      child: Row(
        children: [
          const RzIconBadge(
            icon: Icons.wifi_rounded,
            size: 38,
            color: AppTheme.success,
            background: AppTheme.successWash,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '局域网已就绪',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceAlt,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          _ip,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.mono,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.inkSoft,
                            height: 1.25,
                            fontFeatures: AppTheme.tabular,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '附近设备连接同一个 Wi-Fi 即可访问',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: AppTheme.muted,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '刷新网络状态',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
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

/// 主题淡底的小胶囊按钮：用于「待传文件」右侧的「选择文件」。
class _PickButton extends StatelessWidget {
  final bool busy;
  final VoidCallback? onTap;

  const _PickButton({Key? key, required this.busy, this.onTap})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fg = enabled ? AppTheme.primary : AppTheme.faint;
    return Material(
      color: enabled
          ? AppTheme.primaryWash
          : AppTheme.primaryWash.withOpacity(0.55),
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(9, 8, 11, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                const SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(Icons.add_rounded, size: 17, color: fg),
              const SizedBox(width: 3),
              Text(
                busy ? '选择中…' : '选择文件',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: fg,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 需要用户处理的网络提示卡（琥珀底 + 右侧小按钮）。
class _WarnCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String hint;
  final String actionLabel;
  final VoidCallback onAction;

  const _WarnCard({
    Key? key,
    required this.icon,
    required this.title,
    required this.hint,
    required this.actionLabel,
    required this.onAction,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: AppTheme.warnWash,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.warn.withOpacity(0.28)),
      ),
      child: Row(
        children: [
          RzIconBadge(
            icon: icon,
            size: 38,
            color: AppTheme.warn,
            background: AppTheme.surface,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.ink,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  hint,
                  style: TextStyle(
                    fontSize: 11,
                    color: AppTheme.inkSoft,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Material(
            color: AppTheme.warn,
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onAction,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 34, minWidth: 52),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 8,
                  ),
                  child: Center(
                    child: Text(
                      actionLabel,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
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
