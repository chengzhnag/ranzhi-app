import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/moment_models.dart';
import '../data/moments_native.dart';
import '../data/moments_store.dart';
import 'moments_compare_page.dart';
import 'moments_entry_editor_page.dart';
import 'moments_export_page.dart';
import 'moments_theme_editor_page.dart';
import 'moments_viewer_page.dart';
import 'moments_widgets.dart';

/// 主题时间轴：按日期倒序展示这个主题的所有记录。
/// 底部固定「拍照记录」；右上角可进入双图对比、重命名、导出、删除。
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
            photoSourcePath: path,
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
          '确定删除「${theme.name}」吗？\n其中的 $count 条记录和照片会一并从本机删除，无法恢复；已经备份到云端的文件不会自动删除。',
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
      await _store.deleteTheme(theme.id);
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

        return RzScaffold(
          eyebrow: selecting ? '已选 ${selected.length}/2' : '时光记 · ${entries.length} 条记录',
          title: selecting ? '选择两条对比' : theme.name,
          caption: selecting
              ? '按日期先后选两条记录，左右并排看变化'
              : (entries.isEmpty
                  ? '拍下第一张照片，时间轴从今天开始'
                  : '按日期倒序排列 · 点照片看大图'),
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
              : ListView.separated(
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
  }) {
    final note = entry.note.trim();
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
                        MomentsPhoto(
                          entry: entry,
                          photoPath: _store.photoPathOf(entry),
                          fit: BoxFit.cover,
                          fallbackCacheWidth: 900,
                        ),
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

  const _SelectBadge({Key? key, required this.selected}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        color: selected ? AppTheme.primary : Colors.black.withOpacity(0.28),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 1.6),
      ),
      alignment: Alignment.center,
      child: selected
          ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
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
        _item('rename', Icons.edit_outlined, '重命名主题', AppTheme.ink),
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
