import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import '../data/moment_models.dart';
import '../data/moments_store.dart';
import 'moments_entry_editor_page.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 看图时的一页：某条记录的某一张照片（一条记录可以有多张）。
class _ViewerItem {
  final MomentEntry entry;
  final String photoId;

  const _ViewerItem(this.entry, this.photoId);
}

/// 全屏看图：左右滑动依次查看主题下所有记录的所有照片，
/// 顶部返回/编辑/删除，底部显示日期、备注（多图时显示第几张）。
/// 深色沉浸式界面（状态栏与导航栏图标切为浅色）。
class MomentsViewerPage extends StatefulWidget {
  final String themeId;
  final String initialEntryId;

  const MomentsViewerPage({
    Key? key,
    required this.themeId,
    required this.initialEntryId,
  }) : super(key: key);

  @override
  State<MomentsViewerPage> createState() => _MomentsViewerPageState();
}

class _MomentsViewerPageState extends State<MomentsViewerPage> {
  final MomentsStore _store = MomentsStore.instance;
  late final PageController _controller;
  List<_ViewerItem> _items = <_ViewerItem>[];
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _items = _flatten();
    final found = _items.indexWhere((it) => it.entry.id == widget.initialEntryId);
    _index = found >= 0 ? found : 0;
    _controller = PageController(initialPage: _index);
  }

  List<_ViewerItem> _flatten() {
    final list = <_ViewerItem>[];
    for (final e in _store.entriesOf(widget.themeId)) {
      for (final pid in e.photos) {
        list.add(_ViewerItem(e, pid));
      }
    }
    return list;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  _ViewerItem? get _current =>
      _items.isEmpty || _index < 0 || _index >= _items.length ? null : _items[_index];

  void _jump(int page) {
    if (_controller.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_controller.hasClients) return;
        _controller.jumpToPage(page);
      });
    }
  }

  void _refresh({String? preferPhotoId}) {
    final fresh = _flatten();
    if (fresh.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    var next = _index;
    if (preferPhotoId != null) {
      final i = fresh.indexWhere((it) => it.photoId == preferPhotoId);
      if (i >= 0) next = i;
    }
    next = next.clamp(0, fresh.length - 1).toInt();
    setState(() {
      _items = fresh;
      _index = next;
    });
    _jump(next);
  }

  Future<void> _edit() async {
    final item = _current;
    if (item == null) return;
    final entry = item.entry;
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => MomentsEntryEditorPage(
          themeId: entry.themeId,
          entryId: entry.id,
        ),
      ),
    );
    if (!mounted) return;
    if (result == 'deleted') {
      _refresh();
    } else if (result == 'saved') {
      _refresh(preferPhotoId: item.photoId);
    }
  }

  Future<void> _openZoom(String photoPath) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => _PhotoZoomPage(photoPath: photoPath)),
    );
  }

  Future<void> _delete() async {
    final item = _current;
    if (item == null) return;
    final entry = item.entry;
    if (entry.photoCount <= 1) {
      await _deleteWholeEntry(entry);
      return;
    }
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: AppTheme.hairlineStrong,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              _DeleteOption(
                icon: Icons.hide_image_outlined,
                title: '删除这一张照片',
                subtitle: '这条记录其余 ${entry.photoCount - 1} 张和备注会保留',
                onTap: () => Navigator.pop(ctx, 'photo'),
              ),
              const SizedBox(height: 8),
              _DeleteOption(
                icon: Icons.delete_outline_rounded,
                title: '删除整条记录',
                subtitle: '这一条的 ${entry.photoCount} 张照片和备注一起移入回收站',
                onTap: () => Navigator.pop(ctx, 'entry'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'photo') {
      await _deleteSinglePhoto(item);
    } else if (action == 'entry') {
      await _deleteWholeEntry(entry);
    }
  }

  Future<void> _deleteSinglePhoto(_ViewerItem item) async {
    final entry = item.entry;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: const Text('删除这张照片？'),
        content: Text(
          '只删除当前这张，这条记录其余 ${entry.photoCount - 1} 张照片和备注会保留。删除后无法恢复。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(primary: AppTheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _store.removePhotoFromEntry(entry.id, item.photoId);
      if (!mounted) return;
      _refresh();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('已删除这张照片')));
    } catch (e) {
      if (!mounted) return;
      final s = e.toString();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '删除失败：${s.startsWith('StateError: ') ? s.substring(12) : s}',
            ),
          ),
        );
    }
  }

  Future<void> _deleteWholeEntry(MomentEntry entry) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: const Text('删除这条记录？'),
        content: Text(
          entry.photoCount > 1
              ? '这条记录的 ${entry.photoCount} 张照片和备注会一起移入回收站，30 天内可在时光记首页的「回收站」恢复。'
              : '照片和备注会移入回收站，30 天内可在时光记首页的「回收站」恢复。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(primary: AppTheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _store.deleteEntry(entry.id);
      if (!mounted) return;
      _refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('删除失败：$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = _current;
    final entry = item?.entry;
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;
    final topInset = MediaQuery.of(context).padding.top;
    final photoIndexInEntry = (item == null)
        ? 0
        : item.entry.photos.indexOf(item.photoId);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
        systemStatusBarContrastEnforced: false,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Scaffold(
        backgroundColor: const Color(0xFF0C1110),
        body: entry == null
            ? const SizedBox.expand()
            : Stack(
                fit: StackFit.expand,
                children: [
                  PageView.builder(
                    controller: _controller,
                    itemCount: _items.length,
                    onPageChanged: (i) => setState(() => _index = i),
                    itemBuilder: (context, i) {
                      final it = _items[i];
                      final path = _store.photoPathOfId(it.entry.themeId, it.photoId);
                      // 页面滑动交给 PageView；双击进入单独的缩放查看页，
                      // 避免 InteractiveViewer 抢走横向手势导致左右滑不动。
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onDoubleTap: () => _openZoom(path),
                        child: Center(
                          child: Image.file(
                            File(path),
                            fit: BoxFit.contain,
                            width: double.infinity,
                            height: double.infinity,
                            errorBuilder: (_, __, ___) => Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.broken_image_outlined,
                                  size: 32,
                                  color: Colors.white.withOpacity(0.5),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '照片文件不存在',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.white.withOpacity(0.6),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  // 底部渐变，保证浅色照片上的文字也看得清。
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 220,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withOpacity(0.78),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // 顶部操作栏。
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(12, topInset + 8, 12, 0),
                      child: Row(
                        children: [
                          _GlassButton(
                            icon: Icons.arrow_back_rounded,
                            tooltip: '返回',
                            onTap: () => Navigator.of(context).maybePop(),
                          ),
                          const Spacer(),
                          Text(
                            '${_index + 1} / ${_items.length}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withOpacity(0.86),
                              fontFeatures: AppTheme.tabular,
                            ),
                          ),
                          const Spacer(),
                          _GlassButton(
                            icon: Icons.edit_outlined,
                            tooltip: '编辑',
                            onTap: _edit,
                          ),
                          const SizedBox(width: 8),
                          _GlassButton(
                            icon: Icons.delete_outline_rounded,
                            tooltip: '删除',
                            onTap: _delete,
                          ),
                        ],
                      ),
                    ),
                  ),
                  // 底部日期与备注。
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      ignoring: false,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(20, 0, 20, bottomInset + 22),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Text(
                                  dotDate(entry.date),
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.2,
                                    color: Colors.white,
                                    height: 1.25,
                                    fontFeatures: AppTheme.tabular,
                                  ),
                                ),
                                if (entry.photos.length > 1) ...[
                                  const SizedBox(width: 9),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withOpacity(0.16),
                                      borderRadius: BorderRadius.circular(7),
                                    ),
                                    child: Text(
                                      '第 ${photoIndexInEntry + 1} / ${entry.photos.length} 张',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white.withOpacity(0.88),
                                        height: 1.2,
                                        fontFeatures: AppTheme.tabular,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            if (entry.note.trim().isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  entry.note.trim(),
                                  maxLines: 4,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 1.55,
                                    color: Colors.white.withOpacity(0.82),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _GlassButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _GlassButton({
    Key? key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withOpacity(0.42),
        shape: CircleBorder(
          side: BorderSide(color: Colors.white.withOpacity(0.16)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(icon, size: 20, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

/// 单张照片的缩放查看页（双击看图进入）：双指缩放 / 拖动查看细节。
class _PhotoZoomPage extends StatelessWidget {
  final String photoPath;

  const _PhotoZoomPage({Key? key, required this.photoPath}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
        systemStatusBarContrastEnforced: false,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Scaffold(
        backgroundColor: const Color(0xFF0C1110),
        body: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 5,
                child: Center(
                  child: Image.file(
                    File(photoPath),
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => Icon(
                      Icons.broken_image_outlined,
                      size: 32,
                      color: Colors.white.withOpacity(0.5),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 12,
              top: topInset + 8,
              child: _GlassButton(
                icon: Icons.arrow_back_rounded,
                tooltip: '返回',
                onTap: () => Navigator.of(context).maybePop(),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: topInset + 18,
              child: IgnorePointer(
                child: Center(
                  child: Text(
                    '双指缩放 · 拖动查看细节',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withOpacity(0.55),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


class _DeleteOption extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _DeleteOption({
    Key? key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.surfaceAlt.withOpacity(0.6),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppTheme.error.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 18, color: AppTheme.error),
              ),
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
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppTheme.muted,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 20, color: AppTheme.faint),
            ],
          ),
        ),
      ),
    );
  }
}
