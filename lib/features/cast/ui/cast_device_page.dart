import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/cast_models.dart';
import '../data/cast_native.dart';

/// 选择投屏设备：在局域网里搜索 DLNA 电视 / 盒子，点击返回选中的设备。
class CastDevicePage extends StatefulWidget {
  const CastDevicePage({Key? key}) : super(key: key);

  @override
  State<CastDevicePage> createState() => _CastDevicePageState();
}

class _CastDevicePageState extends State<CastDevicePage>
    with WidgetsBindingObserver {
  final List<CastDevice> _devices = <CastDevice>[];
  bool _searching = false;
  bool _wifiOff = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _search();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 用户去系统设置打开 Wi-Fi 后返回 App，自动重新检查并搜索。
    if (state == AppLifecycleState.resumed && _wifiOff && !_searching) {
      _search();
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

  Future<void> _openWifiSettings() async {
    try {
      await CastNative.openWifiSettings();
    } on CastNativeException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('无法打开系统 Wi-Fi 设置，请手动到系统设置里打开 Wi-Fi');
    }
  }

  Future<void> _search() async {
    if (_searching) return;
    setState(() {
      _searching = true;
      _error = null;
      _wifiOff = false;
    });
    // 先判断手机本身的 Wi-Fi 开关：关闭时不做无意义的局域网搜索，直接引导打开。
    final wifiOn = await CastNative.isWifiEnabled();
    if (!mounted) return;
    if (!wifiOn) {
      setState(() {
        _devices.clear();
        _searching = false;
        _wifiOff = true;
      });
      return;
    }
    try {
      final list = await CastNative.discoverDevices();
      if (!mounted) return;
      setState(() {
        _devices
          ..clear()
          ..addAll(list);
        _searching = false;
      });
    } on CastNativeException catch (e) {
      if (!mounted) return;
      setState(() {
        _devices.clear();
        _searching = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _devices.clear();
        _searching = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '投屏排播',
      title: '选择投屏设备',
      caption: '请先打开手机 Wi-Fi，并让手机和电视连接同一个 Wi-Fi；电视已开启「多屏互动 / 无线投屏」',
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: RzHeaderButton(
            icon: Icons.refresh_rounded,
            tooltip: '重新搜索',
            onTap: _searching ? null : _search,
          ),
        ),
      ],
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_wifiOff) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          const SizedBox(height: 12),
          const RzEmptyState(
            icon: Icons.wifi_off_rounded,
            title: '手机还没打开 Wi-Fi',
            hint: '投屏需要手机和电视连在同一个 Wi-Fi。\n请先打开手机的 Wi-Fi 开关，再重新搜索。',
          ),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: _openWifiSettings,
            icon: const Icon(Icons.wifi_rounded, size: 18),
            label: const Text('去开启 Wi-Fi'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: _search,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('我已开启，重新搜索'),
          ),
          const SizedBox(height: 16),
          const RzInfoNote(
            tone: RzNoteTone.warn,
            text: '检测到手机 Wi-Fi 处于关闭状态，暂时无法搜索局域网里的电视。'
                '打开 Wi-Fi 并连上家里的路由器后再搜索。',
          ),
        ],
      );
    }
    if (_searching) {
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
              '正在搜索局域网里的电视…',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '大约需要几秒钟，请确认电视已开机',
              style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
            ),
          ],
        ),
      );
    }
    if (_devices.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          const SizedBox(height: 12),
          const RzEmptyState(
            icon: Icons.tv_off_outlined,
            title: '没有发现电视',
            hint: '确认手机和电视连在同一个 Wi-Fi，\n电视已开启投屏 / 多屏互动，然后再搜一次。',
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: _search,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('重新搜索'),
          ),
          const SizedBox(height: 16),
          if (_error != null) ...[
            RzInfoNote(tone: RzNoteTone.warn, text: _error!),
            const SizedBox(height: 10),
          ],
          const RzInfoNote(
            tone: RzNoteTone.neutral,
            text: '常见原因：电视没有开启「多屏互动 / 无线投屏 / DLNA」；手机连的是其他 Wi-Fi 或热点；'
                '路由器开启了 AP 隔离或访客网络隔离；电视不支持 DLNA 投屏。',
          ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 4, 2, 8),
          child: Text(
            '发现 ${_devices.length} 台设备 · 点击选择',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppTheme.inkSoft,
            ),
          ),
        ),
        for (final d in _devices) ...[
          RzSheet(
            padding: EdgeInsets.zero,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => Navigator.of(context).pop(d),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
                  child: Row(
                    children: [
                      RzIconBadge(
                        icon: Icons.tv_rounded,
                        size: 40,
                        color: AppTheme.primary,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              d.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.ink,
                                height: 1.3,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              d.model.isNotEmpty ? d.model : 'DLNA 电视',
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
                      RzTag('DLNA', color: AppTheme.primary),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 19,
                        color: AppTheme.faint,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 9),
        ],
        const SizedBox(height: 10),
        const RzInfoNote(
          tone: RzNoteTone.neutral,
          text: '电视端不需要安装任何 App，只要支持 DLNA / 多屏互动即可。',
        ),
      ],
    );
  }
}
