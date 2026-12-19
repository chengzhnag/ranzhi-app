import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/moment_models.dart';
import '../data/moments_store.dart';
import 'moments_export_page.dart';
import 'moments_sync_page.dart';
import 'moments_theme_editor_page.dart';
import 'moments_theme_page.dart';
import 'moments_trash_page.dart';
import 'moments_widgets.dart';

/// 时光记首页：记录主题卡片网格 + 新建入口 + 同步入口。
/// 视觉延续全 App 语言：浅底光晕、白卡片细边框、小字号。
class MomentsHomePage extends StatefulWidget {
  const MomentsHomePage({Key? key}) : super(key: key);

  @override
  State<MomentsHomePage> createState() => _MomentsHomePageState();
}

class _MomentsHomePageState extends State<MomentsHomePage> {
  final MomentsStore _store = MomentsStore.instance;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _store.ensureLoaded();
    if (!mounted) return;
    setState(() => _ready = true);
  }

  Future<void> _createTheme() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const MomentThemeEditorPage()),
    );
  }

  Future<void> _openTheme(MomentTheme theme) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MomentsThemePage(themeId: theme.id),
      ),
    );
  }

  Future<void> _openSync() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const MomentsSyncPage()),
    );
  }

  Future<void> _openExport() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const MomentsExportPage()),
    );
  }

  Future<void> _openTrash() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const MomentsTrashPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '模块 02',
      title: '时光记',
      caption: '拍下每一次变化，照片只留在本机',
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: RzHeaderButton(
            icon: Icons.cloud_outlined,
            tooltip: 'WebDAV 备份',
            onTap: _openSync,
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: RzHeaderButton(
            icon: Icons.file_download_outlined,
            tooltip: '导出相册',
            onTap: _openExport,
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: RzHeaderButton(
            icon: Icons.add_rounded,
            tooltip: '新建主题',
            onTap: _createTheme,
          ),
        ),
      ],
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
    final themes = _store.themes;
    if (themes.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          const SizedBox(height: 26),
          const RzReveal(
            delayMs: 0,
            child: RzEmptyState(
              icon: Icons.photo_camera_back_outlined,
              title: '还没有记录主题',
              hint: '为一盆花、一只宠物，或任何想观察的变化建个主题，\n拍下第一张照片，时间轴就从今天开始。',
            ),
          ),
          const SizedBox(height: 8),
          RzReveal(
            delayMs: 60,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 30),
              child: ElevatedButton.icon(
                onPressed: _createTheme,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('新建第一个主题'),
              ),
            ),
          ),
          const SizedBox(height: 22),
          const RzReveal(
            delayMs: 110,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: RzInfoNote(
                tone: RzNoteTone.accent,
                text: '照片只保存在然之的私有目录，不会出现在手机图库或微信选图里；之后可打包导出，或备份到你的 WebDAV。',
              ),
            ),
          ),
          AnimatedBuilder(
            animation: _store,
            builder: (context, _) {
              if (!_store.hasTrash) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Center(
                  child: TextButton.icon(
                    onPressed: _openTrash,
                    icon: const Icon(Icons.delete_outline_rounded, size: 17),
                    label: Text('回收站（${_store.trashCount}）'),
                  ),
                ),
              );
            },
          ),
        ],
      );
    }

    var totalPhotos = 0;
    for (final t in themes) {
      for (final e in _store.entriesOf(t.id)) {
        totalPhotos += e.photoCount;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RzReveal(
          delayMs: 0,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 10, 8),
            child: Row(
              children: [
                Text(
                  '${themes.length} 个主题',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.inkSoft,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Container(
                    width: 3,
                    height: 3,
                    decoration: BoxDecoration(
                      color: AppTheme.faint,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Text(
                  '共 $totalPhotos 张照片',
                  style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                ),
                const Spacer(),
                if (_store.hasTrash)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: _openTrash,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      child: Row(
                        children: [
                          Icon(Icons.delete_outline_rounded, size: 14, color: AppTheme.muted),
                          const SizedBox(width: 3),
                          Text(
                            '回收站 ${_store.trashCount}',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppTheme.muted,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: RzReveal(
            delayMs: 50,
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 28),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.66,
              ),
              itemCount: themes.length + 1,
              itemBuilder: (context, index) {
                if (index == themes.length) return _buildAddTile();
                return _buildThemeCard(themes[index]);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildThemeCard(MomentTheme theme) {
    final entries = _store.entriesOf(theme.id);
    var photoCount = 0;
    for (final e in entries) {
      photoCount += e.photoCount;
    }
    final count = photoCount;
    final recordCount = entries.length;
    final cover = _store.coverOf(theme.id);
    final latest = entries.isNotEmpty ? entries.first.date : null;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A101828),
            offset: Offset(0, 1),
            blurRadius: 2,
          ),
          BoxShadow(
            color: Color(0x08101828),
            offset: Offset(0, 3),
            blurRadius: 10,
          ),
        ],
      ),
      child: Material(
        color: AppTheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: AppTheme.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openTheme(theme),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (cover != null)
                      MomentsPhoto(
                        photoId: cover.coverPhotoId,
                        photoPath: _store.photoPathOf(cover),
                        fit: BoxFit.cover,
                        fallbackCacheWidth: 700,
                      )
                    else
                      Container(
                        color: AppTheme.primaryWash,
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.photo_camera_back_outlined,
                          size: 28,
                          color: AppTheme.primary.withOpacity(0.55),
                        ),
                      ),
                    if (cover != null) ...[
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 54,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withOpacity(0.42),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 9,
                        bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.42),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '$count 张',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(11, 9, 11, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      theme.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                        height: 1.3,
                        letterSpacing: -0.1,
                      ),
                    ),
                    if (theme.description.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        theme.description.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: AppTheme.inkSoft,
                          height: 1.35,
                        ),
                      ),
                    ],
                    const SizedBox(height: 3),
                    Text(
                      count == 0 || latest == null
                          ? '等待第一张照片'
                          : '$recordCount 条记录 · 最近 ${shortDotDate(latest)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AppTheme.muted,
                        height: 1.35,
                        fontFeatures: AppTheme.tabular,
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

  Widget _buildAddTile() {
    return Material(
      color: AppTheme.surfaceAlt.withOpacity(0.55),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppTheme.hairlineStrong),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _createTheme,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            RzIconBadge(
              icon: Icons.add_rounded,
              size: 38,
              color: AppTheme.primary,
            ),
            const SizedBox(height: 10),
            Text(
              '新建主题',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '记录一个新变化',
              style: TextStyle(fontSize: 10.5, color: AppTheme.muted),
            ),
          ],
        ),
      ),
    );
  }
}
