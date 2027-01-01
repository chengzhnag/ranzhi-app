import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/cast_models.dart';
import '../data/cast_native.dart';
import '../data/cast_store.dart';
import 'cast_webdav_page.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 广告库：维护投屏排播模块内部的广告数据。
///  - 从手机本地挑选视频入库（保存系统选择器给的 content:// 地址）；
///  - 从 WebDAV 目录下载广告视频入库；
///  - 「选择广告」只从这份内部数据里勾选。
class CastLibraryPage extends StatefulWidget {
  const CastLibraryPage({Key? key}) : super(key: key);

  @override
  State<CastLibraryPage> createState() => _CastLibraryPageState();
}

class _CastLibraryPageState extends State<CastLibraryPage> {
  final CastStore _store = CastStore.instance;
  bool _picking = false;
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

  Future<void> _openWebDav() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const CastWebDavPage()),
    );
    if (mounted) setState(() {});
  }

  Future<void> _pickLocal() async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      final picked = await CastNative.pickVideos();
      if (!mounted || picked.isEmpty) return;
      final added = await _store.addLocalLibraryItems(picked);
      if (!mounted) return;
      _toast(added > 0 ? '已添加 $added 条到广告库' : '选中的视频已经在广告库里了');
    } on CastNativeException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('选择视频失败，请重试');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _remove(CastLibraryItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: const Text('从广告库移除？'),
        content: Text(
          item.isWebDav
              ? '会从广告库移除「${item.title}」并删除手机里下载的副本，同时取消它在广告列表里的勾选。'
              : '会从广告库移除「${item.title}」，同时取消它在广告列表里的勾选。手机里的原视频不会被删除。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(primary: AppTheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _store.removeLibraryItem(item.id);
    _toast('已从广告库移除「${item.title}」');
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '投屏排播 · 广告库',
      title: '广告库',
      caption: '维护内部广告数据：从手机本地添加，或从 WebDAV 下载',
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
    );
  }

  Widget _buildBody() {
    final library = _store.library;
    final localCount = library.where((e) => e.isLocal).length;
    final webdavCount = library.length - localCount;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        const RzInfoNote(
          tone: RzNoteTone.neutral,
          text: '这里维护投屏排播内部的广告数据。添加到广告库后，再在「选择广告」里勾选这次要播的条目。',
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                onPressed: _picking ? null : _pickLocal,
                icon: _picking
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.video_library_outlined, size: 18),
                label: const Text('从手机添加'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                onPressed: _openWebDav,
                icon: const Icon(Icons.cloud_download_outlined, size: 18),
                label: const Text('WebDAV 下载'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        RzSectionTitle(
          title: '内部广告数据',
          subtitle: library.isEmpty
              ? '还没有广告，点上面按钮从手机或 WebDAV 添加'
              : '共 ${library.length} 条 · 本地 $localCount · WebDAV $webdavCount',
        ),
        if (library.isEmpty)
          RzSheet(
            padding: const EdgeInsets.fromLTRB(14, 18, 14, 18),
            child: Column(
              children: [
                Icon(Icons.campaign_outlined, size: 30, color: AppTheme.faint),
                const SizedBox(height: 8),
                Text(
                  '广告库还是空的',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.inkSoft,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '点上方「从手机添加」挑几个本地视频，\n或者从 WebDAV 目录下载广告视频',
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
          for (final item in library) ...[
            _LibraryItemTile(item: item, onRemove: () => _remove(item)),
            const SizedBox(height: 8),
          ],
        const SizedBox(height: 12),
        const RzInfoNote(
          tone: RzNoteTone.neutral,
          text: '移除 WebDAV 广告会同时删除手机里下载的副本；移除本地广告只影响广告库，不会删除手机里的原视频。'
              '移除后，广告列表里对应的勾选会一起取消。',
        ),
      ],
    );
  }
}

class _LibraryItemTile extends StatelessWidget {
  final CastLibraryItem item;
  final VoidCallback onRemove;

  const _LibraryItemTile({
    Key? key,
    required this.item,
    required this.onRemove,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final meta = [
      if (item.durationMs > 0) formatCastDuration(item.durationMs),
      if (item.sizeBytes > 0) formatCastSize(item.sizeBytes),
    ].join(' · ');
    return RzSheet(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 9, 4, 9),
        child: Row(
          children: [
            RzIconBadge(
              icon: item.isWebDav
                  ? Icons.cloud_done_outlined
                  : Icons.smart_display_outlined,
              size: 36,
              color: item.isWebDav ? AppTheme.primary : AppTheme.muted,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.ink,
                      height: 1.3,
                    ),
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      meta,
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
            const SizedBox(width: 6),
            RzTag(
              item.isWebDav ? 'WebDAV' : '本地',
              color: item.isWebDav ? AppTheme.primary : AppTheme.muted,
            ),
            IconButton(
              tooltip: '从广告库移除',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              onPressed: onRemove,
              icon: Icon(
                Icons.delete_outline_rounded,
                size: 19,
                color: AppTheme.faint,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
