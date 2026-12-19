import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/moment_models.dart';
import '../data/moments_native.dart';
import '../data/moments_store.dart';
import 'moments_collage_page.dart';
import 'moments_compare_page.dart';
import 'moments_entry_editor_page.dart';
import 'moments_export_page.dart';
import 'moments_reminder_page.dart';
import 'moments_theme_editor_page.dart';
import 'moments_viewer_page.dart';
import 'moments_widgets.dart';

/// 主题时间轴：按日期倒序展示这个主题的所有记录。
/// 支持 1 / 2 / 3 列动态切换（默认 2 列，页头按钮循环切换并记住选择）；
/// 底部固定「拍照记录」；右上角可进入对比选择、更多菜单（重命名、拍照提醒、
/// 导入旧照片、成长拼图、导出、删除）。
class MomentsThemePage extends StatefulWidget {
  final String themeId;

  /// 新建主题后直接拉起相机拍第一张。
  final bool openCameraOnStart;

  const MomentsThemePage({
    Key? key,
    required this.themeId,
    this.openCameraOnStart = false,
  }) : super(key: key);

  @override
  State<MomentsThemePage> createState() => _MomentsThemePageState();
}

class _MomentsThemePageState extends State<MomentsThemePage> {
  final MomentsStore _store = MomentsStore.instance;
  bool _ready = false;
  bool _busy = false;
  bool _selecting = false;
  final Set<String> _selected = <String>{};
  bool _autoStarted = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await _store.ensureLoaded();
    if (!mounted) return;
    setState(() => _ready = true);
    if (widget.openCameraOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        // 等页面转场结束再拉起相机，避免两段动画叠在一起。
        await Future<void>.delayed(const Duration(milliseconds: 340));
        if (!mounted || _autoStarted) return;
        _autoStarted = true;
        _capture();
      });
    }
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
      );
  }

  Future<void> _capture() async {
    if (_busy) return;
    setState(() => _busy = true);
    String? tempPath;
    try {
      tempPath = await _store.newTempPhotoPath();
      final path = await MomentsNative.openCamera(tempPath);
      if (!mounted) {
        await MomentsNative.deleteQuietly(path ?? tempPath);
        return;
      }
      setState(() => _busy = false);
      if (path == null) {
        // 用户在相机页点了关闭：清理空文件，不产生记录。
        await MomentsNative.deleteQuietly(tempPath);
        return;
      }
      tempPath = path;
      final result = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => MomentsEntryEditorPage(
            themeId: widget.themeId,
            initialPhotoPaths: <String>[path],
          ),
        ),
      );
      if (result != 'saved') {
        await MomentsNative.deleteQuietly(path);
      }
    } on MomentsNativeException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (tempPath != null) await MomentsNative.deleteQuietly(tempPath);
      _showError(e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (tempPath != null) await MomentsNative.deleteQuietly(tempPath);
      final s = e.toString();
      _showError('无法打开相机：${s.startsWith('Exception: ') ? s.substring(11) : s}');
    }
  }

  Future<void> _importPhotos() async {
    if (_busy) return;
    setState(() => _busy = true);
    List<String> paths = <String>[];
    try {
      paths = await MomentsNative.pickPhotos(maxCount: MomentsStore.maxPhotosPerEntry);
      if (!mounted) {
        for (final p in paths) {
          await MomentsNative.deleteQuietly(p);
        }
        return;
      }
      setState(() => _busy = false);
      if (paths.isEmpty) return;
      final result = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => MomentsEntryEditorPage(
            themeId: widget.themeId,
            initialPhotoPaths: paths,
          ),
        ),
      );
      if (result != 'saved') {
        for (final p in paths) {
          await MomentsNative.deleteQuietly(p);
        }
      }
    } on MomentsNativeException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      for (final p in paths) {
        await MomentsNative.deleteQuietly(p);
      }
      _showError(e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      for (final p in paths) {
        await MomentsNative.deleteQuietly(p);
      }
      _showError('选择照片失败：$e');
    }
  }

  Future<void> _cycleColumns() async {
    final next = _store.gridColumns >= 3 ? 1 : _store.gridColumns + 1;
    await _store.setGridColumns(next);
    if (!mounted) return;
    _showError('已切换为每行 $next 列');
  }

  void _enterSelect() {
    setState(() {
      _selecting = true;
      _selected.clear();
    });
  }

  void _exitSelect() {
    if (!_selecting && _selected.isEmpty) return;
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  void _toggleSelect(MomentEntry entry) {
    if (_selected.contains(entry.id)) {
      setState(() => _selected.remove(entry.id));
    } else if (_selected.length >= 2) {
      _showError('最多选两条，先点一下已选的可以取消');
    } else {
      setState(() => _selected.add(entry.id));
    }
  }

  Future<void> _openViewer(MomentEntry entry) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MomentsViewerPage(
          themeId: widget.themeId,
          initialEntryId: entry.id,
        ),
      ),
    );
  }

  Future<void> _openCompare(
    MomentTheme theme,
    List<MomentEntry> entries,
    Set<String> selected,
  ) async {
    final picked = entries.where((e) => selected.contains(e.id)).toList()
      ..sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        if (byDate != 0) return byDate;
        return a.createdAt.compareTo(b.createdAt);
      });
    if (picked.length != 2) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MomentsComparePage(
          themeName: theme.name,
          earlier: picked[0],
          later: picked[1],
        ),
      ),
    );
    if (mounted) _exitSelect();
  }

  Future<void> _confirmDeleteTheme(MomentTheme theme, int count) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除主题？'),
        content: Text(
          '「${theme.name}」和其中的 $count 条记录会移入回收站，30 天内可以在回收站恢复；已经备份到云端的文件不会自动删除。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(primary: AppTheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('移入回收站'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _store.deleteTheme(theme.id);
      await MomentsNative.cancelReminder(theme.id);
      if (!mounted) return;
      Navigator.of(context).pop('deleted');
    } catch (e) {
      _showError('删除失败：$e');
    }
  }

  Future<void> _onMenu(String action) async {
    final theme = _store.themeById(widget.themeId);
    if (theme == null) return;
    switch (action) {
      case 'rename':
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => MomentThemeEditorPage(theme: theme),
          ),
        );
        break;
      case 'reminder':
        final result = await Navigator.of(context).push<String>(
          MaterialPageRoute(
            builder: (_) => MomentReminderPage(themeId: theme.id),
          ),
        );
        if (result == 'no_permission' && mounted) {
          _showError('提醒已保存，但没有通知权限，到点不会弹出；可在系统设置里允许然之发送通知');
        }
        break;
      case 'import':
        await _importPhotos();
        break;
      case 'collage':
        if (_store.entriesOf(theme.id).length < 2) {
          _showError('至少两条记录才能生成成长拼图');
          return;
        }
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => MomentsCollagePage(themeId: theme.id),
          ),
        );
        break;
      case 'export':
        if (_store.entriesOf(theme.id).isEmpty) {
          _showError('这个主题还没有可导出的照片');
          return;
        }
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => MomentsExportPage(initialThemeId: theme.id),
          ),
        );
        break;
      case 'delete':
        await _confirmDeleteTheme(theme, _store.entriesOf(theme.id).length);
        break;
    }
  }

  IconData _gridIcon(int cols) {
    if (cols <= 1) return Icons.view_agenda_outlined;
    if (cols == 2) return Icons.grid_view_rounded;
    return Icons.apps_rounded;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _store,
      builder: (context, _) {
        if (!_ready) {
          return const RzScaffold(
            eyebrow: '时光记',
            title: '主题',
            body: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final theme = _store.themeById(widget.themeId);
        if (theme == null) {
          return const RzScaffold(
            eyebrow: '时光记',
            title: '主题',
            body: RzEmptyState(
              icon: Icons.auto_awesome_mosaic_outlined,
              title: '主题已不存在',
              hint: '它可能已被删除，返回首页看看其他主题吧。',
            ),
          );
        }
        final entries = _store.entriesOf(theme.id);
        // 记录变少（删到不足两条）时自动退出对比选择，避免状态残留。
        if (_selecting && entries.length < 2) {
          _selecting = false;
          _selected.clear();
        }
        final selecting = _selecting && entries.length >= 2;
        final validIds = entries.map((e) => e.id).toSet();
        final selected = _selected.where(validIds.contains).toSet();
        final earliestDate = entries.isNotEmpty ? entries.last.date : null;
        final columns = _store.gridColumns;
        final desc = theme.description.trim();

        return RzScaffold(
          eyebrow: selecting ? '已选 ${selected.length}/2' : '时光记 · ${entries.length} 条记录',
          title: selecting ? '选择两条对比' : theme.name,
          caption: selecting
              ? '按日期先后选两条记录，左右并排看变化'
              : (desc.isNotEmpty
                  ? desc
                  : (entries.isEmpty
                      ? '拍下第一张照片，时间轴从今天开始'
                      : '按日期倒序排列 · 每行 $columns 列 · 点照片看大图')),
          actions: selecting
              ? [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: RzHeaderButton(
                      icon: Icons.close_rounded,
                      tooltip: '退出对比',
                      onTap: _exitSelect,
                    ),
                  ),
                ]
              : [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: RzHeaderButton(
                      icon: _gridIcon(columns),
                      tooltip: '每行 $columns 列，点按切换',
                      onTap: _cycleColumns,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: RzHeaderButton(
                      icon: Icons.compare_rounded,
                      tooltip: entries.length >= 2 ? '选择两条对比' : '至少两条记录才能对比',
                      color: entries.length >= 2 ? null : AppTheme.faint,
                      onTap: entries.length >= 2 ? _enterSelect : null,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _MoreButton(enabled: !_busy, onSelected: _onMenu),
                  ),
                ],
          bottomNavigationBar: _buildBottomBar(entries, selecting, selected),
          body: entries.isEmpty
              ? const Center(
                  child: RzEmptyState(
                    icon: Icons.photo_camera_outlined,
                    title: '还没有照片',
                    hint: '点下方「拍照记录」，拍下这个主题的第一张。\n照片只保存在然之内部，不会进入手机图库。',
                  ),
                )
              : columns <= 1
                  ? ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                      itemCount: entries.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        final day = earliestDate == null
                            ? 1
                            : daysBetweenYmd(earliestDate, entry.date) + 1;
                        return _buildEntryCard(
                          entry: entry,
                          day: day,
                          selecting: selecting,
                          selected: selected.contains(entry.id),
                          compact: false,
                        );
                      },
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: columns == 2 ? 0.62 : 0.58,
                      ),
                      itemCount: entries.length,
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        final day = earliestDate == null
                            ? 1
                            : daysBetweenYmd(earliestDate, entry.date) + 1;
                        return _buildEntryCard(
                          entry: entry,
                          day: day,
                          selecting: selecting,
                          selected: selected.contains(entry.id),
                          compact: true,
                        );
                      },
                    ),
        );
      },
    );
  }

  Widget _buildEntryCard({
    required MomentEntry entry,
    required int day,
    required bool selecting,
    required bool selected,
    required bool compact,
  }) {
    final note = entry.note.trim();
    final multi = entry.photoCount > 1;
    final photo = MomentsPhoto(
      photoId: entry.coverPhotoId,
      photoPath: _store.photoPathOf(entry),
      fit: BoxFit.cover,
      fallbackCacheWidth: compact ? 560 : 900,
    );

    if (compact) {
      return RzSheet(
        padding: EdgeInsets.zero,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => selecting ? _toggleSelect(entry) : _openViewer(entry),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          photo,
                          if (selecting)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 140),
                                  color: selected
                                      ? AppTheme.primary.withOpacity(0.14)
                                      : Colors.black.withOpacity(0.06),
                                ),
                              ),
                            ),
                          if (selecting)
                            Positioned(
                              top: 5,
                              right: 5,
                              child: IgnorePointer(
                                child: _SelectBadge(selected: selected, size: 22),
                              ),
                            ),
                          if (multi)
                            Positioned(
                              right: 5,
                              bottom: 5,
                              child: IgnorePointer(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(0.5),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.collections_outlined,
                                        size: 9,
                                        color: Colors.white,
                                      ),
                                      const SizedBox(width: 2),
                                      Text(
                                        '${entry.photoCount}',
                                        style: const TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                          height: 1.2,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          if (!selecting)
                            Positioned(
                              left: 5,
                              bottom: 5,
                              child: IgnorePointer(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(0.5),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '第$day天',
                                    style: const TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(3, 6, 3, 2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          dotDate(entry.date),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: compact && entry.photoCount > 0 ? 11.5 : 11.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.1,
                            height: 1.25,
                            color: AppTheme.ink,
                            fontFeatures: AppTheme.tabular,
                          ),
                        ),
                        if (note.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              note,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                height: 1.35,
                                color: AppTheme.inkSoft,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return RzSheet(
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => selecting ? _toggleSelect(entry) : _openViewer(entry),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: AspectRatio(
                    aspectRatio: 3 / 4,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        photo,
                        if (selecting)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 140),
                                color: selected
                                    ? AppTheme.primary.withOpacity(0.14)
                                    : Colors.black.withOpacity(0.06),
                              ),
                            ),
                          ),
                        if (selecting)
                          Positioned(
                            top: 8,
                            right: 8,
                            child: IgnorePointer(child: _SelectBadge(selected: selected)),
                          ),
                        if (multi)
                          Positioned(
                            left: 8,
                            bottom: 8,
                            child: IgnorePointer(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withOpacity(0.5),
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.collections_outlined,
                                      size: 11,
                                      color: Colors.white,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      '${entry.photoCount} 张',
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white,
                                        height: 1.2,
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
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(5, 10, 5, 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              dotDate(entry.date),
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.1,
                                height: 1.25,
                                color: AppTheme.ink,
                                fontFeatures: AppTheme.tabular,
                              ),
                            ),
                            if (note.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text(
                                  note,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.5,
                                    color: AppTheme.inkSoft,
                                  ),
                                ),
                              )
                            else if (!selecting)
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text(
                                  '未写备注',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: AppTheme.faint,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: RzTag('第 $day 天', color: AppTheme.primary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar(
    List<MomentEntry> entries,
    bool selecting,
    Set<String> selected,
  ) {
    if (!_ready) return const SizedBox.shrink();
    if (selecting) {
      return SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 6, 16, 10),
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: selected.length == 2
              ? () {
                  final theme = _store.themeById(widget.themeId);
                  if (theme != null) _openCompare(theme, entries, selected);
                }
              : null,
          icon: const Icon(Icons.compare_rounded, size: 19),
          label: Text(
            selected.length == 2
                ? '对比这两条记录'
                : '再选 ${2 - selected.length} 条（已选 ${selected.length}/2）',
          ),
        ),
      );
    }
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        onPressed: _busy ? null : _capture,
        icon: _busy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              )
            : const Icon(Icons.photo_camera_outlined, size: 19),
        label: Text(_busy ? '正在打开相机…' : '拍照记录'),
      ),
    );
  }
}

/// 选择模式下的右上角勾选圆点。
class _SelectBadge extends StatelessWidget {
  final bool selected;
  final double size;

  const _SelectBadge({Key? key, required this.selected, this.size = 26}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: selected ? AppTheme.primary : Colors.black.withOpacity(0.28),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 1.6),
      ),
      alignment: Alignment.center,
      child: selected
          ? Icon(Icons.check_rounded, size: size * 0.6, color: Colors.white)
          : null,
    );
  }
}

/// 页头「更多」按钮：与 RzHeaderButton 同款视觉，点开弹出菜单。
class _MoreButton extends StatelessWidget {
  final bool enabled;
  final ValueChanged<String> onSelected;

  const _MoreButton({Key? key, required this.enabled, required this.onSelected}) : super(key: key);

  PopupMenuItem<String> _item(String value, IconData icon, String label, Color color) {
    return PopupMenuItem<String>(
      value: value,
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 9),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fg = enabled ? AppTheme.ink : AppTheme.faint;
    return PopupMenuButton<String>(
      tooltip: '更多',
      enabled: enabled,
      padding: EdgeInsets.zero,
      offset: const Offset(0, 42),
      color: AppTheme.surface,
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppTheme.hairline),
      ),
      onSelected: onSelected,
      itemBuilder: (ctx) => [
        _item('rename', Icons.edit_outlined, '编辑主题', AppTheme.ink),
        _item('reminder', Icons.notifications_none_rounded, '拍照提醒', AppTheme.ink),
        _item('import', Icons.photo_library_outlined, '导入旧照片', AppTheme.ink),
        _item('collage', Icons.auto_awesome_rounded, '成长拼图', AppTheme.ink),
        _item('export', Icons.file_upload_outlined, '导出该主题', AppTheme.ink),
        const PopupMenuDivider(height: 6),
        _item('delete', Icons.delete_outline_rounded, '删除主题', AppTheme.error),
      ],
      child: Container(
        width: 38,
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.hairline),
        ),
        child: Icon(Icons.more_horiz_rounded, size: 19, color: fg),
      ),
    );
  }
}
