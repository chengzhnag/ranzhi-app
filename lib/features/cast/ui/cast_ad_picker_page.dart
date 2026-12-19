import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/cast_models.dart';
import '../data/cast_native.dart';
import '../data/cast_store.dart';
import 'cast_webdav_page.dart';

/// 选择广告：从已下载的 WebDAV 素材库勾选，或从手机本地添加视频。
class CastAdPickerPage extends StatefulWidget {
  const CastAdPickerPage({Key? key}) : super(key: key);

  @override
  State<CastAdPickerPage> createState() => _CastAdPickerPageState();
}

class _CastAdPickerPageState extends State<CastAdPickerPage> {
  final CastStore _store = CastStore.instance;
  bool _pickingLocal = false;

  @override
  void initState() {
    super.initState();
    _store.ensureLoaded();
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
    if (_pickingLocal) return;
    setState(() => _pickingLocal = true);
    try {
      final picked = await CastNative.pickVideos();
      if (!mounted) return;
      var added = 0;
      for (final v in picked) {
        final ok = await _store.addAd(
          CastAdItem(
            id: newCastId('ad'),
            title: v.name,
            source: 'local',
            uri: v.uri,
            durationMs: v.durationMs,
            sizeBytes: v.sizeBytes,
          ),
        );
        if (ok) added++;
      }
      if (!mounted) return;
      if (picked.isNotEmpty) {
        _toast(added > 0 ? '已添加 $added 条本地广告' : '选中的视频已经在广告列表里了');
      }
    } on CastNativeException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('选择视频失败，请重试');
    } finally {
      if (mounted) setState(() => _pickingLocal = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '投屏排播',
      title: '选择广告',
      caption: '从素材库或手机里挑出这次要播的广告',
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: RzHeaderButton(
            icon: Icons.cloud_download_outlined,
            tooltip: 'WebDAV 下载素材',
            onTap: _openWebDav,
          ),
        ),
      ],
      body: AnimatedBuilder(
        animation: _store,
        builder: (context, _) => _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    final library = _store.library;
    final selectedCount = _store.ads.length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        RzInfoNote(
          tone: selectedCount > 0 ? RzNoteTone.accent : RzNoteTone.neutral,
          text: '已选 $selectedCount 条广告。勾选后会立即保存，返回后可直接开始投屏。',
        ),
        const SizedBox(height: 16),
        RzSectionTitle(
          title: 'WebDAV 广告素材库',
          subtitle: library.isEmpty
              ? '把 WebDAV 上的广告视频下载到手机，再在这里勾选使用'
              : '已下载 ${library.length} 条，点一下勾选 / 取消',
        ),
        if (library.isEmpty)
          RzSheet(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
            child: Column(
              children: [
                Icon(Icons.cloud_download_outlined,
                    size: 30, color: AppTheme.faint),
                const SizedBox(height: 8),
                Text(
                  '还没有下载广告素材',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.inkSoft,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '连接已配置的 WebDAV 目录，挑几个广告视频下载到手机',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.muted,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _openWebDav,
                  icon: const Icon(Icons.cloud_download_outlined, size: 18),
                  label: const Text('去 WebDAV 下载素材'),
                ),
              ],
            ),
          )
        else
          for (final item in library) ...[
            _LibraryAdTile(
              item: item,
              selected: _store.ads.any((a) => a.libraryId == item.id),
              onChanged: (v) => _store.setLibraryAdSelected(item, v),
            ),
            const SizedBox(height: 8),
          ],
        const SizedBox(height: 16),
        const RzSectionTitle(
          title: '手机本地视频',
          subtitle: '选中的视频会直接加入广告列表',
        ),
        RzSheet(
          padding: EdgeInsets.zero,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: _pickingLocal ? null : _pickLocal,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
                child: Row(
                  children: [
                    RzIconBadge(
                      icon: Icons.add_rounded,
                      size: 38,
                      color: AppTheme.primary,
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '从手机添加广告视频',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.ink,
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '调用系统视频选择器，可多选',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppTheme.muted,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_pickingLocal)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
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
        const SizedBox(height: 14),
        const RzInfoNote(
          tone: RzNoteTone.neutral,
          text: '广告的播放顺序可以在「投屏排播」首页长按拖动调整；'
              'WebDAV 素材从手机删除后，对应的已选广告会在投屏时自动跳过。',
        ),
      ],
    );
  }
}

class _LibraryAdTile extends StatelessWidget {
  final CastLibraryItem item;
  final bool selected;
  final ValueChanged<bool> onChanged;

  const _LibraryAdTile({
    Key? key,
    required this.item,
    required this.selected,
    required this.onChanged,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return RzSheet(
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => onChanged(!selected),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 10, 8),
            child: Row(
              children: [
                Checkbox(
                  value: selected,
                  onChanged: (v) => onChanged(v ?? false),
                ),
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
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (item.durationMs > 0)
                            formatCastDuration(item.durationMs),
                          if (item.sizeBytes > 0)
                            formatCastSize(item.sizeBytes),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: AppTheme.muted,
                          fontFeatures: AppTheme.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
                RzTag('WebDAV', color: AppTheme.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
