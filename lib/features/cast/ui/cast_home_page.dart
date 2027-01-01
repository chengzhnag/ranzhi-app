import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/cast_models.dart';
import '../data/cast_native.dart';
import '../data/cast_store.dart';
import 'cast_ad_picker_page.dart';
import 'cast_device_page.dart';
import 'cast_player_page.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 投屏排播首页：设备选择 + 待播视频 + 广告列表 + 播放规则 + 开始投屏。
class CastHomePage extends StatefulWidget {
  const CastHomePage({Key? key}) : super(key: key);

  @override
  State<CastHomePage> createState() => _CastHomePageState();
}

class _CastHomePageState extends State<CastHomePage> {
  final CastStore _store = CastStore.instance;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _store.ensureLoaded();
    if (mounted) setState(() => _ready = true);
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
      );
  }

  Future<void> _pickVideos() async {
    try {
      final picked = await CastNative.pickVideos();
      if (!mounted || picked.isEmpty) return;
      final added = await _store.addVideos(picked);
      if (!mounted) return;
      if (added == 0) {
        _toast('选中的视频都已经在列表里了');
      } else {
        _toast('已添加 $added 个视频');
      }
    } on CastNativeException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('选择视频失败，请重试');
    }
  }

  Future<void> _removeVideoAt(int index) async {
    final removed = await _store.removeVideoAt(index);
    if (removed == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已移除「${removed.value.name}」'),
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () {
              _store.insertVideoAt(removed.key, removed.value);
            },
          ),
        ),
      );
  }

  Future<void> _removeAdAt(int index) async {
    final removed = await _store.removeAdAt(index);
    if (removed == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已移除广告「${removed.value.title}」'),
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () {
              _store.insertAdAt(removed.key, removed.value);
            },
          ),
        ),
      );
  }

  Future<void> _openDevices() async {
    final device = await Navigator.of(context).push<CastDevice>(
      MaterialPageRoute(builder: (_) => const CastDevicePage()),
    );
    if (device != null && mounted) {
      await _store.setLastDevice(device);
    }
  }

  Future<void> _openAdPicker() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const CastAdPickerPage()),
    );
    if (mounted) setState(() {});
  }

  Future<void> _editInterval() async {
    const presets = <int>[1, 2, 3, 5, 10, 15, 30];
    final ctrl = TextEditingController(text: _store.intervalMinutes.toString());
    final picked = await showDialog<int>(
      context: context,
      builder: (ctx) {
        return RzDialog(
          title: const Text('插播间隔'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '每隔多久插播 1 条广告：',
                  style: TextStyle(fontSize: 12, color: AppTheme.muted),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final m in presets)
                      _PresetChip(
                        label: '每 $m 分钟',
                        selected: _store.intervalMinutes == m,
                        onTap: () => Navigator.pop(ctx, m),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: ctrl,
                        keyboardType: TextInputType.number,
                        maxLength: 3,
                        decoration: const InputDecoration(
                          labelText: '自定义（分钟）',
                          hintText: '1–120',
                          counterText: '',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () {
                        final v = int.tryParse(ctrl.text.trim());
                        if (v != null && v >= 1 && v <= 120) {
                          Navigator.pop(ctx, v);
                        } else {
                          ScaffoldMessenger.of(ctx)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              const SnackBar(
                                content: Text('请输入 1–120 之间的分钟数'),
                                duration: Duration(seconds: 2),
                              ),
                            );
                        }
                      },
                      child: const Text('确定'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
          ],
        );
      },
    );
    ctrl.dispose();
    if (picked != null) {
      await _store.setIntervalMinutes(picked);
    }
  }

  Future<void> _startCast() async {
    final device = _store.lastDevice;
    if (device == null || !isCastableControlUrl(device.controlUrl)) {
      _toast('这台电视的投屏地址无效，请重新搜索设备');
      await _openDevices();
      return;
    }
    if (_store.videos.isEmpty) {
      _toast('请先选择要播放的视频');
      return;
    }
    final reselect = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => CastPlayerPage(device: device)),
    );
    if (!mounted) return;
    if (reselect == true) {
      // 投屏失败页点了「重新选择电视」：重新走设备搜索，选中后留在首页由用户再次发起。
      await _openDevices();
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '模块 04',
      title: '投屏排播',
      caption: '多个视频轮着在电视上播，按间隔自动插广告',
      body: !_ready
          ? const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : AnimatedBuilder(
              animation: _store,
              builder: (context, _) => _buildBody(),
            ),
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
          onPressed: _ready ? _startCast : null,
          icon: const Icon(Icons.cast_connected_rounded, size: 18),
          label: const Text('开始投屏播放'),
        ),
      ),
    );
  }

  Widget _buildBody() {
    final store = _store;
    final device = store.lastDevice;
    final videos = store.videos;
    final ads = store.ads;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        // ── 电视设备 ──
        RzSheet(
          padding: EdgeInsets.zero,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: _openDevices,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
                child: Row(
                  children: [
                    RzIconBadge(
                      icon: device != null
                          ? Icons.tv_rounded
                          : Icons.tv_off_outlined,
                      size: 40,
                      color: device != null ? AppTheme.success : AppTheme.muted,
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            device != null ? device.name : '还没有选择电视',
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
                            device != null
                                ? '已选择投屏设备 · 点击可更换'
                                : '点击搜索同一 Wi-Fi 下的电视',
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
                    const SizedBox(width: 6),
                    Text(
                      device != null ? '更换' : '选择电视',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.primary,
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: AppTheme.faint,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),

        // ── 待播视频 ──
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: RzSectionTitle(
                title: '待播视频',
                subtitle: videos.isEmpty
                    ? '按顺序轮播，播完自动接到下一个'
                    : '共 ${videos.length} 个 · 总时长 ${formatCastDuration(store.totalVideoMs)} · 长按拖动可排序',
              ),
            ),
            TextButton.icon(
              onPressed: _pickVideos,
              icon: const Icon(Icons.video_library_outlined, size: 16),
              label: const Text('选择视频'),
            ),
          ],
        ),
        if (videos.isEmpty)
          RzSheet(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
            child: Column(
              children: [
                Icon(Icons.video_collection_outlined,
                    size: 30, color: AppTheme.faint),
                const SizedBox(height: 8),
                Text(
                  '还没有待播视频',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.inkSoft,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '点右上角「选择视频」，从手机里挑几个要投到电视上播的视频',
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
        else
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            buildDefaultDragHandles: false,
            itemCount: videos.length,
            onReorder: store.reorderVideos,
            proxyDecorator: (child, index, animation) => Material(
              color: Colors.transparent,
              elevation: 3,
              borderRadius: BorderRadius.circular(14),
              child: child,
            ),
            itemBuilder: (context, index) {
              final v = videos[index];
              return Padding(
                key: ValueKey('video-${v.id}'),
                padding: const EdgeInsets.only(bottom: 8),
                child: _OrderableRow(
                  index: index,
                  leading: RzIconBadge(
                    icon: Icons.movie_outlined,
                    size: 36,
                    color: AppTheme.primary,
                  ),
                  title: v.name,
                  subtitle: [
                    if (v.durationMs > 0) formatCastDuration(v.durationMs),
                    if (v.sizeBytes > 0) formatCastSize(v.sizeBytes),
                  ].join(' · '),
                  onRemove: () => _removeVideoAt(index),
                ),
              );
            },
          ),
        const SizedBox(height: 12),

        // ── 广告列表 ──
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: RzSectionTitle(
                title: '广告列表',
                subtitle: ads.isEmpty
                    ? '从广告库里挑几条，插播时按顺序 / 随机播放'
                    : '已选 ${ads.length} 条 · 长按拖动可排序',
              ),
            ),
            TextButton.icon(
              onPressed: _openAdPicker,
              icon: const Icon(Icons.playlist_add_rounded, size: 17),
              label: const Text('选择广告'),
            ),
          ],
        ),
        if (ads.isEmpty)
          RzSheet(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
            child: Column(
              children: [
                Icon(Icons.campaign_outlined, size: 30, color: AppTheme.faint),
                const SizedBox(height: 8),
                Text(
                  '还没有选广告',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.inkSoft,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '点「选择广告」从内部广告库里勾选；广告库支持从手机本地添加，也可以从 WebDAV 下载',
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
        else
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            buildDefaultDragHandles: false,
            itemCount: ads.length,
            onReorder: store.reorderAds,
            proxyDecorator: (child, index, animation) => Material(
              color: Colors.transparent,
              elevation: 3,
              borderRadius: BorderRadius.circular(14),
              child: child,
            ),
            itemBuilder: (context, index) {
              final a = ads[index];
              final missing =
                  a.isWebDav && store.libraryById(a.libraryId) == null;
              return Padding(
                key: ValueKey('ad-${a.id}'),
                padding: const EdgeInsets.only(bottom: 8),
                child: _OrderableRow(
                  index: index,
                  leading: const RzIconBadge(
                    icon: Icons.campaign_outlined,
                    size: 36,
                    color: AppTheme.warn,
                  ),
                  title: a.title,
                  subtitle: [
                    if (a.durationMs > 0) formatCastDuration(a.durationMs),
                    if (a.sizeBytes > 0) formatCastSize(a.sizeBytes),
                  ].join(' · '),
                  tag: missing
                      ? const RzTag('素材已删除', color: AppTheme.error)
                      : RzTag(
                          a.isWebDav ? 'WebDAV' : '本地',
                          color: a.isWebDav ? AppTheme.primary : AppTheme.muted,
                        ),
                  onRemove: () => _removeAdAt(index),
                ),
              );
            },
          ),
        const SizedBox(height: 12),

        // ── 播放规则 ──
        const RzSectionTitle(
          title: '播放规则',
          subtitle: '到点自动插一条广告，广告播完回到刚才的视频进度继续',
        ),
        RzSheet(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _RuleTapRow(
                icon: Icons.timer_outlined,
                title: '插播间隔',
                value: '每 ${store.intervalMinutes} 分钟',
                onTap: _editInterval,
              ),
              _ruleDivider(),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Row(
                  children: [
                    RzIconBadge(
                      icon: Icons.shuffle_rounded,
                      size: 34,
                      color: AppTheme.primary,
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '广告选择',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.ink,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Row(
                            children: [
                              _SegPill(
                                label: '顺序循环',
                                selected: !store.shuffleAds,
                                onTap: () => store.setShuffleAds(false),
                              ),
                              const SizedBox(width: 6),
                              _SegPill(
                                label: '随机',
                                selected: store.shuffleAds,
                                onTap: () => store.setShuffleAds(true),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              _ruleDivider(),
              _RuleSwitchRow(
                icon: Icons.repeat_rounded,
                title: '视频播完后接着播',
                subtitle: '开启后播完最后一个从头循环，关闭则播完停止',
                value: store.loopVideos,
                onChanged: (v) => store.setLoopVideos(v),
              ),
              _ruleDivider(),
              _RuleSwitchRow(
                icon: Icons.campaign_outlined,
                title: '插播广告',
                subtitle: '关闭后只连播视频，不插播广告',
                value: store.adsEnabled,
                onChanged: (v) => store.setAdsEnabled(v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const RzInfoNote(
          tone: RzNoteTone.neutral,
          text: '手机和电视需要连在同一个 Wi-Fi；投屏时由手机内置的本地服务提供视频流。'
              '开始投屏后按电源键熄屏，电视也会继续播放并按时插播广告。',
        ),
      ],
    );
  }

  Widget _ruleDivider() {
    return Container(
      height: 1,
      margin: const EdgeInsets.symmetric(horizontal: 12),
      color: AppTheme.hairline,
    );
  }
}

class _OrderableRow extends StatelessWidget {
  final int index;
  final Widget leading;
  final String title;
  final String subtitle;
  final Widget? tag;
  final VoidCallback? onRemove;

  const _OrderableRow({
    Key? key,
    required this.index,
    required this.leading,
    required this.title,
    required this.subtitle,
    this.tag,
    this.onRemove,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    // 整行都支持「长按后拖动」排序：手指按在文字 / 图标上长按即可拖动，
    // 不用精确按住左侧的小手柄；普通上下滑动仍然是滚动页面。
    return ReorderableDelayedDragStartListener(
      index: index,
      child: RzSheet(
        padding: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 9, 2, 9),
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(
                  Icons.drag_indicator_rounded,
                  size: 19,
                  color: AppTheme.faint,
                ),
              ),
              const SizedBox(width: 2),
              leading,
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.ink,
                              height: 1.3,
                            ),
                          ),
                        ),
                        if (tag != null) ...[
                          const SizedBox(width: 6),
                          tag!,
                        ],
                      ],
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: AppTheme.muted,
                          fontFeatures: AppTheme.tabular,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: '移除',
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints(minWidth: 34, minHeight: 34),
                onPressed: onRemove,
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: AppTheme.faint,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RuleTapRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final VoidCallback? onTap;

  const _RuleTapRow({
    Key? key,
    required this.icon,
    required this.title,
    required this.value,
    this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
        child: Row(
          children: [
            RzIconBadge(icon: icon, size: 34, color: AppTheme.primary),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.ink,
                  height: 1.35,
                ),
              ),
            ),
            Text(
              value,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.primary,
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: AppTheme.faint,
            ),
          ],
        ),
      ),
    );
  }
}

class _RuleSwitchRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _RuleSwitchRow({
    Key? key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      child: Row(
        children: [
          RzIconBadge(icon: icon, size: 34, color: AppTheme.primary),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.ink,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.muted,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _PresetChip({
    Key? key,
    required this.label,
    required this.selected,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppTheme.primary : AppTheme.surfaceAlt,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : AppTheme.inkSoft,
            ),
          ),
        ),
      ),
    );
  }
}

class _SegPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SegPill({
    Key? key,
    required this.label,
    required this.selected,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? AppTheme.primaryWash : AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? AppTheme.primary.withOpacity(0.45)
                : AppTheme.hairline,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: selected ? AppTheme.primary : AppTheme.muted,
          ),
        ),
      ),
    );
  }
}
