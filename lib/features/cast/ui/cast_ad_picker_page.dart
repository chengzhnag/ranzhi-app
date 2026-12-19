import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/cast_models.dart';
import '../data/cast_store.dart';
import 'cast_library_page.dart';

/// 选择广告：只从「投屏排播」内部广告库里勾选这次要播的广告。
/// 添加本地广告 / 从 WebDAV 下载都在广告库页面完成。
class CastAdPickerPage extends StatefulWidget {
  const CastAdPickerPage({Key? key}) : super(key: key);

  @override
  State<CastAdPickerPage> createState() => _CastAdPickerPageState();
}

class _CastAdPickerPageState extends State<CastAdPickerPage> {
  final CastStore _store = CastStore.instance;

  @override
  void initState() {
    super.initState();
    _store.ensureLoaded();
  }

  Future<void> _openLibrary() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const CastLibraryPage()),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '投屏排播',
      title: '选择广告',
      caption: '从内部广告库里勾选这次要播的广告',
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: RzHeaderButton(
            icon: Icons.video_library_outlined,
            tooltip: '广告库',
            onTap: _openLibrary,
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
          text: selectedCount > 0
              ? '已选 $selectedCount 条广告。勾选结果会立即保存，返回后可直接开始投屏。'
              : '还没有选广告。从下面的广告库里勾选这次要播的条目。',
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: RzSectionTitle(
                title: '内部广告库',
                subtitle: library.isEmpty
                    ? '广告库还是空的，先添加广告再勾选'
                    : '共 ${library.length} 条 · 点一下勾选 / 取消',
              ),
            ),
            TextButton.icon(
              onPressed: _openLibrary,
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('广告库管理'),
            ),
          ],
        ),
        if (library.isEmpty)
          RzSheet(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
            child: Column(
              children: [
                Icon(Icons.campaign_outlined,
                    size: 30, color: AppTheme.faint),
                const SizedBox(height: 8),
                Text(
                  '还没有广告',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.inkSoft,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '先到广告库从手机添加视频，或从 WebDAV 下载广告素材，\n再回来勾选要播的广告',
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
                  onPressed: _openLibrary,
                  icon: const Icon(Icons.video_library_outlined, size: 18),
                  label: const Text('去广告库添加广告'),
                ),
              ],
            ),
          )
        else
          for (final item in library) ...[
            _LibraryAdTile(
              item: item,
              selected: _store.isLibrarySelected(item.id),
              onChanged: (v) => _store.setLibraryAdSelected(item, v),
            ),
            const SizedBox(height: 8),
          ],
        const SizedBox(height: 14),
        const RzInfoNote(
          tone: RzNoteTone.neutral,
          text: '勾选的广告按首页「广告列表」里的顺序播放，可以在首页长按拖动调整顺序；'
              '在广告库里移除一条广告后，它也会从已选列表里取消。',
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
                RzTag(
                  item.isWebDav ? 'WebDAV' : '本地',
                  color: item.isWebDav ? AppTheme.primary : AppTheme.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
