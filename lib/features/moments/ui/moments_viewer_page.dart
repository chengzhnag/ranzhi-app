import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import '../data/moment_models.dart';
import '../data/moments_store.dart';
import 'moments_entry_editor_page.dart';

/// 全屏看图：左右滑动切换记录，顶部返回/编辑/删除，底部显示日期与备注。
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
  List<MomentEntry> _entries = <MomentEntry>[];
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _entries = _store.entriesOf(widget.themeId);
    final found = _entries.indexWhere((e) => e.id == widget.initialEntryId);
    _index = found >= 0 ? found : 0;
    _controller = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  MomentEntry? get _current =>
      _entries.isEmpty || _index < 0 || _index >= _entries.length
          ? null
          : _entries[_index];

  Future<void> _edit() async {
    final entry = _current;
    if (entry == null) return;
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
      _removeCurrent(entry.id);
    } else if (result == 'saved') {
      final updated = _store.entryById(entry.id);
      if (updated != null) {
        setState(() {
          final i = _entries.indexWhere((e) => e.id == entry.id);
          if (i >= 0) _entries[i] = updated;
        });
      }
    }
  }

  Future<void> _openZoom(String photoPath) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => _PhotoZoomPage(photoPath: photoPath)),
    );
  }

  Future<void> _delete() async {
    final entry = _current;
    if (entry == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这条记录？'),
        content: const Text('照片和备注会一并删除，无法恢复。'),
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
      _removeCurrent(entry.id);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('删除失败：$e')));
    }
  }

  void _removeCurrent(String id) {
    final remaining = _entries.where((e) => e.id != id).toList();
    if (remaining.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    final nextIndex = _index.clamp(0, remaining.length - 1).toInt();
    setState(() {
      _entries = remaining;
      _index = nextIndex;
    });
    if (_controller.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_controller.hasClients) return;
        _controller.jumpToPage(nextIndex);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = _current;
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;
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
        body: entry == null
            ? const SizedBox.expand()
            : Stack(
                fit: StackFit.expand,
                children: [
                  PageView.builder(
                    controller: _controller,
                    itemCount: _entries.length,
                    onPageChanged: (i) => setState(() => _index = i),
                    itemBuilder: (context, i) {
                      final e = _entries[i];
                      final path = _store.photoPathOf(e);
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
                            '${_index + 1} / ${_entries.length}',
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
