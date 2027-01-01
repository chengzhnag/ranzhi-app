import 'dart:io';

import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/moment_models.dart';
import '../data/moments_native.dart';
import '../data/moments_store.dart';
import '../data/moments_sync.dart';
import 'moments_widgets.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 编辑中的一张照片：已有照片只有 photoId，新加的照片只有临时文件 path。
class _DraftPhoto {
  final String? photoId;
  final String? path;

  /// 是否为本次编辑新加入的临时文件（放弃编辑时需要清理）。
  final bool owned;

  /// 待保存的顺时针旋转次数（0–3，每次 90°）。
  /// 旋转先只改预览，点保存才真正写回文件，放弃编辑时原图不受影响。
  int turns = 0;

  _DraftPhoto({this.photoId, this.path, this.owned = false});
}

/// 从草稿里移除、可在提示条里撤销的一张照片。
class _RemovedPhoto {
  final _DraftPhoto item;
  final int index;

  const _RemovedPhoto(this.item, this.index);
}

/// 新增 / 编辑一条记录：照片预览与多图管理 + 日期 + 一句备注。
/// 新增时照片来自内置相机或系统选图的临时文件，点保存才移入私有目录；
/// 直接返回会清理本次新加的临时文件，不会留下垃圾，也不进图库。
class MomentsEntryEditorPage extends StatefulWidget {
  final String themeId;
  final String? entryId;

  /// 新增记录时的初始照片（内置相机 1 张，或系统选图多张）。
  final List<String>? initialPhotoPaths;

  const MomentsEntryEditorPage({
    Key? key,
    required this.themeId,
    this.entryId,
    this.initialPhotoPaths,
  }) : super(key: key);

  @override
  State<MomentsEntryEditorPage> createState() => _MomentsEntryEditorPageState();
}

class _MomentsEntryEditorPageState extends State<MomentsEntryEditorPage> {
  final MomentsStore _store = MomentsStore.instance;
  late final TextEditingController _noteController;
  late String _date;
  late String _initialDate;
  late String _initialNote;
  late final List<_DraftPhoto> _initialDraft;
  late final List<_DraftPhoto> _draft;
  int _preview = 0;
  bool _busy = false;
  bool _saved = false;

  /// 本次编辑里从草稿移除的照片（临时文件延后到保存/退出时清理，用于支持撤销）。
  final List<_RemovedPhoto> _removed = <_RemovedPhoto>[];

  /// 旋转后递增，强制照片重新加载（同名文件内容变了，图片缓存需要绕开）。
  int _imageRev = 0;

  bool get _isEdit => widget.entryId != null;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final existing = _isEdit ? _store.entryById(widget.entryId!) : null;
    _date = existing?.date ?? ymdOf(now);
    _initialDate = _date;
    _initialNote = existing?.note ?? '';
    _noteController = TextEditingController(text: _initialNote);

    if (existing != null) {
      _initialDraft = existing.photos
          .map((pid) => _DraftPhoto(photoId: pid))
          .toList();
    } else {
      // 初始照片来自相机/选图的临时文件：放弃编辑时由本页负责清理。
      _initialDraft = (widget.initialPhotoPaths ?? const <String>[])
          .where((s) => s.trim().isNotEmpty)
          .map((path) => _DraftPhoto(path: path, owned: true))
          .toList();
    }
    _draft = List<_DraftPhoto>.from(_initialDraft);
  }

  @override
  void dispose() {
    _noteController.dispose();
    if (!_saved) {
      _cleanupOwned();
    } else {
      _cleanupRemovedOwned();
    }
    super.dispose();
  }

  bool get _isDirty {
    if (_date != _initialDate) return true;
    if (_noteController.text.trim() != _initialNote) return true;
    if (_draft.length != _initialDraft.length) return true;
    for (var i = 0; i < _draft.length; i++) {
      final a = _draft[i];
      final b = _initialDraft[i];
      if (a.photoId != b.photoId || a.path != b.path || a.turns != b.turns) {
        return true;
      }
    }
    return false;
  }

  List<String> get _draftOwnedPaths => _draft
      .where((p) => p.owned && p.path != null)
      .map((p) => p.path!)
      .toList();

  List<String> get _removedOwnedPaths => _removed
      .where((r) => r.item.owned && r.item.path != null)
      .map((r) => r.item.path!)
      .toList();

  /// 放弃编辑 / 删除记录时清理所有临时文件（草稿里的 + 已移除的）。
  Future<void> _cleanupOwned() async {
    for (final p in <String>{..._draftOwnedPaths, ..._removedOwnedPaths}) {
      await MomentsNative.deleteQuietly(p);
    }
    _removed.clear();
  }

  /// 已移除照片的临时文件不再需要（保存/退出时调用）。
  Future<void> _cleanupRemovedOwned() async {
    for (final p in _removedOwnedPaths) {
      await MomentsNative.deleteQuietly(p);
    }
    _removed.clear();
  }

  Future<bool> _confirmDiscard() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: Text(_isEdit ? '放弃修改？' : '放弃这条记录？'),
        content: Text(_isEdit ? '刚才的修改（包括旋转、调整顺序等）还没有保存。' : '刚才拍的照片和填写的内容都不会保存。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('继续编辑'),
          ),
          TextButton(
            style: TextButton.styleFrom(primary: AppTheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('放弃'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 3)));
  }

  Future<void> _pickDate() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final now = DateTime.now();
    final last = DateTime(now.year, now.month, now.day);
    var initial = parseYmd(_date);
    if (initial.isAfter(last)) initial = last;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1990, 1, 1),
      lastDate: last,
      helpText: '选择拍摄日期',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked != null && mounted) {
      setState(() => _date = ymdOf(picked));
    }
  }

  void _addPaths(List<String> paths, {required bool owned}) {
    if (paths.isEmpty) return;
    final room = MomentsStore.maxPhotosPerEntry - _draft.length;
    if (room <= 0) {
      _showError('一条记录最多 ${MomentsStore.maxPhotosPerEntry} 张照片');
      return;
    }
    final take = paths.take(room).toList();
    for (final extra in paths.skip(room)) {
      MomentsNative.deleteQuietly(extra);
    }
    if (paths.length > room) {
      _showError('最多再添加 $room 张，多余的已忽略');
    }
    setState(() {
      for (final p in take) {
        _draft.add(_DraftPhoto(path: p, owned: owned));
      }
    });
  }

  Future<void> _captureMore() async {
    if (_busy) return;
    if (_draft.length >= MomentsStore.maxPhotosPerEntry) {
      _showError('一条记录最多 ${MomentsStore.maxPhotosPerEntry} 张照片');
      return;
    }
    setState(() => _busy = true);
    String? temp;
    try {
      temp = await _store.newTempPhotoPath();
      final path = await MomentsNative.openCamera(temp);
      if (!mounted) {
        await MomentsNative.deleteQuietly(path ?? temp);
        return;
      }
      setState(() => _busy = false);
      if (path == null) {
        await MomentsNative.deleteQuietly(temp);
        return;
      }
      _addPaths([path], owned: true);
      if (mounted) setState(() => _preview = _draft.length - 1);
    } on MomentsNativeException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (temp != null) await MomentsNative.deleteQuietly(temp);
      _showError(e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (temp != null) await MomentsNative.deleteQuietly(temp);
      final s = e.toString();
      _showError('无法打开相机：${s.startsWith('Exception: ') ? s.substring(11) : s}');
    }
  }

  Future<void> _pickMore() async {
    if (_busy) return;
    final room = MomentsStore.maxPhotosPerEntry - _draft.length;
    if (room <= 0) {
      _showError('一条记录最多 ${MomentsStore.maxPhotosPerEntry} 张照片');
      return;
    }
    setState(() => _busy = true);
    try {
      final paths = await MomentsNative.pickPhotos(maxCount: room);
      if (!mounted) {
        for (final p in paths) {
          await MomentsNative.deleteQuietly(p);
        }
        return;
      }
      setState(() => _busy = false);
      if (paths.isEmpty) return;
      _addPaths(paths, owned: true);
      if (mounted) setState(() => _preview = _draft.length - 1);
    } on MomentsNativeException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _showError(e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _showError('选择照片失败：$e');
    }
  }

  Future<void> _showAddSheet() async {
    if (_busy) return;
    if (_draft.length >= MomentsStore.maxPhotosPerEntry) {
      _showError('一条记录最多 ${MomentsStore.maxPhotosPerEntry} 张照片');
      return;
    }
    await showModalBottomSheet<void>(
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
              _AddOption(
                icon: Icons.photo_camera_outlined,
                title: '拍一张',
                subtitle: '用内置相机再拍一张，仍然只存私有目录',
                onTap: () {
                  Navigator.pop(ctx);
                  _captureMore();
                },
              ),
              const SizedBox(height: 8),
              _AddOption(
                icon: Icons.photo_library_outlined,
                title: '从系统选择照片',
                subtitle: '补录旧照片，不需要相册权限',
                onTap: () {
                  Navigator.pop(ctx);
                  _pickMore();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _removeAt(int index) {
    if (_busy) return;
    final item = _draft[index];
    if (_draft.length <= 1) {
      _showError('至少保留一张照片，想清空请直接删除这条记录');
      return;
    }
    setState(() {
      _draft.removeAt(index);
      // 临时文件先保留，等保存/退出时统一清理，期间可撤销放回。
      _removed.add(_RemovedPhoto(item, index));
      if (_preview >= _draft.length) _preview = _draft.length - 1;
      if (_preview < 0) _preview = 0;
    });
    _showUndoRemove(item);
  }

  void _showUndoRemove(_DraftPhoto item) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('已移除这张照片'),
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () {
              if (!mounted || _busy) return;
              final idx = _removed.indexWhere((r) => identical(r.item, item));
              if (idx < 0) return;
              final r = _removed.removeAt(idx);
              if (_draft.length >= MomentsStore.maxPhotosPerEntry) {
                _removed.insert(idx, r);
                _showError('一条记录最多 ${MomentsStore.maxPhotosPerEntry} 张照片');
                return;
              }
              setState(() {
                final at = r.index.clamp(0, _draft.length).toInt();
                _draft.insert(at, r.item);
                _preview = at;
              });
            },
          ),
        ),
      );
  }

  /// 拖动缩略图调整顺序：第一张就是这条记录的封面。
  void _onReorder(int oldIndex, int newIndex) {
    if (_busy) return;
    if (oldIndex < 0 || oldIndex >= _draft.length) return;
    var target = newIndex;
    if (target > oldIndex) target -= 1;
    target = target.clamp(0, _draft.length - 1).toInt();
    if (target == oldIndex) return;
    setState(() {
      final previewItem = _draft[_preview.clamp(0, _draft.length - 1).toInt()];
      final moved = _draft.removeAt(oldIndex);
      _draft.insert(target, moved);
      _preview = _draft.indexOf(previewItem);
      if (_preview < 0) _preview = 0;
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_draft.isEmpty) {
      _showError('至少要有一张照片');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      await _applyPendingRotations();
      if (_isEdit) {
        final existing = _store.entryById(widget.entryId!);
        final initialIds = existing?.photos ?? const <String>[];
        final keptIds = _draft.where((p) => p.photoId != null).map((p) => p.photoId!).toSet();
        final removeIds = initialIds.where((pid) => !keptIds.contains(pid)).toList();
        final addPaths = _draft
            .where((p) => p.photoId == null && p.path != null)
            .map((p) => p.path!)
            .toList();
        final order = _draft
            .where((p) => p.photoId != null)
            .map((p) => p.photoId!)
            .toList();
        await _store.updateEntry(
          widget.entryId!,
          date: _date,
          note: _noteController.text,
          addPhotoSourcePaths: addPaths,
          removePhotoIds: removeIds,
          photoOrder: order,
        );
      } else {
        final paths = _draft
            .where((p) => p.path != null)
            .map((p) => p.path!)
            .toList();
        if (paths.isEmpty) {
          throw StateError('缺少照片，请重新拍摄或选择');
        }
        await _store.addEntry(
          themeId: widget.themeId,
          photoSourcePaths: paths,
          date: _date,
          note: _noteController.text,
        );
      }
      _saved = true;
      await _cleanupRemovedOwned();
      if (!mounted) return;
      Navigator.of(context).pop('saved');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _imageRev++;
      });
      final s = e.toString();
      _showError('保存失败：${s.startsWith('StateError: ') ? s.substring(12) : s}');
    }
  }

  Future<void> _delete() async {
    if (_busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: const Text('删除这条记录？'),
        content: const Text('记录会移入回收站，30 天内可以在时光记首页的「回收站」恢复。'),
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
    setState(() => _busy = true);
    try {
      await _store.deleteEntry(widget.entryId!);
      _saved = true; // 新加的临时照片不再需要保留
      await _cleanupOwned();
      if (!mounted) return;
      Navigator.of(context).pop('deleted');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _showError('删除失败：$e');
    }
  }

  /// 只改预览方向，不立刻写文件：点保存时才真正旋转，放弃编辑则原图不变。
  void _rotatePreview() {
    if (_busy || _draft.isEmpty) return;
    final idx = _preview.clamp(0, _draft.length - 1).toInt();
    setState(() {
      final item = _draft[idx];
      item.turns = (item.turns + 1) % 4;
      _imageRev++;
    });
  }

  /// 保存前把草稿里待旋转的照片真正写回文件（新建记录写的是临时文件）。
  Future<void> _applyPendingRotations() async {
    for (final item in _draft) {
      final turns = item.turns % 4;
      if (turns == 0) continue;
      final isExisting = item.photoId != null;
      final photoPath = isExisting
          ? _store.photoPathOfId(widget.themeId, item.photoId!)
          : (item.path ?? '');
      if (photoPath.isEmpty) continue;
      await MomentsNative.rotatePhoto(photoPath, degrees: turns * 90);
      // 已写回，清零避免重试保存时重复旋转。
      item.turns = 0;
      if (isExisting) {
        final f = File(photoPath);
        await FileImage(f).evict();
        await ResizeImage(FileImage(f), width: 1200).evict();
        await ResizeImage(FileImage(f), width: 200).evict();
        await MomentsThumbs.invalidate(item.photoId!);
        // 已有记录的照片内容变了：让云端下次备份重新上传这张。
        await MomentsSyncService.forgetUploadedPhoto(item.photoId!);
      }
    }
  }

  /// 把当前预览的照片移到第一张（第一张就是记录封面）。
  void _setCover(int index) {
    if (_busy) return;
    if (index <= 0 || index >= _draft.length) return;
    setState(() {
      final item = _draft.removeAt(index);
      _draft.insert(0, item);
      _preview = 0;
    });
  }

  Widget _previewPhoto(_DraftPhoto item) {
    final placeholder = Container(
      color: AppTheme.surfaceAlt,
      alignment: Alignment.center,
      child: Icon(Icons.broken_image_outlined, size: 26, color: AppTheme.faint),
    );
    if (item.photoId != null) {
      return MomentsPhoto(
        key: ValueKey('preview-${item.photoId}-$_imageRev'),
        photoId: item.photoId!,
        photoPath: _store.photoPathOfId(widget.themeId, item.photoId!),
        fit: BoxFit.cover,
        useThumb: false,
        fallbackCacheWidth: 1200,
      );
    }
    final path = item.path ?? '';
    if (path.isEmpty) return placeholder;
    return Image.file(
      File(path),
      key: ValueKey('preview-file-$path-$_imageRev'),
      fit: BoxFit.cover,
      cacheWidth: 1200,
      errorBuilder: (_, __, ___) => placeholder,
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = _draft.length;
    final previewIdx = count == 0 ? 0 : _preview.clamp(0, count - 1).toInt();
    final previewItem = count == 0 ? null : _draft[previewIdx];

    return WillPopScope(
      onWillPop: () async {
        if (_busy) return false;
        if (!_isDirty) {
          await _cleanupOwned();
          return true;
        }
        final ok = await _confirmDiscard();
        if (ok) await _cleanupOwned();
        return ok;
      },
      child: RzScaffold(
        eyebrow: _isEdit ? '时光记 · 记录' : '时光记 · 新记录',
        title: _isEdit ? '编辑记录' : '记录这一刻',
        caption: _isEdit
            ? '可修改日期、备注或增减照片（最多 ${MomentsStore.maxPhotosPerEntry} 张）'
            : '写一句当时的变化，之后回看会很有意义',
        actions: [
          if (_isEdit)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: RzHeaderButton(
                icon: Icons.delete_outline_rounded,
                tooltip: '删除记录',
                color: _busy ? AppTheme.faint : AppTheme.error,
                onTap: _busy ? null : _delete,
              ),
            ),
        ],
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            RzReveal(
              delayMs: 0,
              child: RzSheet(
                padding: const EdgeInsets.all(6),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    height: 300,
                    width: double.infinity,
                    child: previewItem == null
                        ? Container(
                            color: AppTheme.surfaceAlt,
                            alignment: Alignment.center,
                            child: Icon(Icons.broken_image_outlined,
                                size: 26, color: AppTheme.faint),
                          )
                        : Stack(
                            fit: StackFit.expand,
                            children: [
                              RotatedBox(
                                quarterTurns: previewItem.turns % 4,
                                child: _previewPhoto(previewItem),
                              ),
                              if (count > 1 && previewIdx != 0)
                                Positioned(
                                  left: 8,
                                  bottom: 8,
                                  child: _PhotoOverlayButton(
                                    icon: Icons.push_pin_outlined,
                                    label: '设为封面',
                                    onTap: _busy
                                        ? null
                                        : () => _setCover(previewIdx),
                                  ),
                                ),
                              Positioned(
                                right: 8,
                                bottom: 8,
                                child: _PhotoOverlayButton(
                                  icon: Icons.rotate_right_rounded,
                                  label: '旋转',
                                  onTap: _busy ? null : _rotatePreview,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 86,
              // 缩略图与「加照片」放在同一个横向列表里，随列表一起滚动；
              // 长按缩略图可拖动调整顺序，「加照片」固定在最末且不可拖动。
              child: ReorderableListView.builder(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.zero,
                itemCount: _draft.length + 1,
                buildDefaultDragHandles: false,
                onReorder: _onReorder,
                proxyDecorator: (child, index, animation) => Material(
                  color: Colors.transparent,
                  elevation: 4,
                  borderRadius: BorderRadius.circular(10),
                  child: child,
                ),
                itemBuilder: (context, index) {
                  if (index >= _draft.length) {
                    // 横向列表会给子项撑满高度（86），用 Center 让方块保持 74×74。
                    return Center(
                      key: const ValueKey('draft-add'),
                      child: _AddPhotoTile(
                        enabled: !_busy,
                        count: count,
                        onTap: _showAddSheet,
                      ),
                    );
                  }
                  final item = _draft[index];
                  final selected = index == previewIdx;
                  return Center(
                    key: ValueKey(
                      'draft-${item.photoId ?? item.path ?? index}',
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ReorderableDelayedDragStartListener(
                        index: index,
                        child: _DraftThumb(
                          item: item,
                          store: _store,
                          themeId: widget.themeId,
                          index: index,
                          rev: _imageRev,
                          selected: selected,
                          isCover: index == 0,
                          onTap: _busy
                              ? null
                              : () => setState(() => _preview = index),
                          onRemove:
                              _busy ? null : () => _removeAt(index),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                count > 1
                    ? '长按缩略图拖动可调整顺序，第一张作为封面'
                    : '最多可放 ${MomentsStore.maxPhotosPerEntry} 张照片，第一张作为封面',
                style: TextStyle(fontSize: 10.5, color: AppTheme.muted, height: 1.4),
              ),
            ),
            const SizedBox(height: 16),
            const RzReveal(
              delayMs: 40,
              child: RzSectionTitle(
                title: '日期与备注',
                subtitle: '日期决定时间轴顺序，备注写一句变化即可（选填）',
              ),
            ),
            RzReveal(
              delayMs: 70,
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _busy ? null : _pickDate,
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: '拍摄日期',
                      prefixIcon: const Icon(Icons.event_outlined, size: 18),
                      suffixIcon: Icon(
                        Icons.expand_more_rounded,
                        size: 20,
                        color: AppTheme.muted,
                      ),
                    ),
                    child: Text(
                      chineseDate(_date),
                      style: TextStyle(fontSize: 13.5, color: AppTheme.ink),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            RzReveal(
              delayMs: 100,
              child: TextField(
                controller: _noteController,
                maxLines: 3,
                maxLength: 80,
                enabled: !_busy,
                decoration: const InputDecoration(
                  labelText: '备注（选填）',
                  hintText: '例如：第一片新叶、第一次自己站起来…',
                  alignLabelWithHint: true,
                  counterText: '',
                ),
              ),
            ),
            const SizedBox(height: 20),
            RzReveal(
              delayMs: 130,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _busy ? null : _save,
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      )
                    : const Icon(Icons.check_rounded, size: 18),
                label: Text(
                  _busy ? '保存中…' : (_isEdit ? '保存修改' : '保存到时光记'),
                ),
              ),
            ),
            if (!_isEdit) ...[
              const SizedBox(height: 10),
              Center(
                child: Text(
                  '照片会保存到然之私有目录，不会写入手机图库',
                  style: TextStyle(fontSize: 11, color: AppTheme.faint),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DraftThumb extends StatelessWidget {
  final _DraftPhoto item;
  final MomentsStore store;
  final String themeId;
  final int index;
  final int rev;
  final bool selected;
  final bool isCover;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  const _DraftThumb({
    Key? key,
    required this.item,
    required this.store,
    required this.themeId,
    required this.index,
    required this.rev,
    required this.selected,
    required this.isCover,
    required this.onTap,
    required this.onRemove,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    Widget image;
    if (item.photoId != null) {
      image = MomentsPhoto(
        key: ValueKey('thumb-${item.photoId}-$rev'),
        photoId: item.photoId!,
        photoPath: store.photoPathOfId(themeId, item.photoId!),
        fit: BoxFit.cover,
      );
    } else {
      final path = item.path ?? '';
      image = path.isEmpty
          ? Container(color: AppTheme.surfaceAlt)
          : Image.file(
              File(path),
              key: ValueKey('thumb-file-$path-$rev'),
              fit: BoxFit.cover,
              cacheWidth: 200,
              errorBuilder: (_, __, ___) => Container(color: AppTheme.surfaceAlt),
            );
    }
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 74,
        height: 74,
        child: Stack(
          clipBehavior: Clip.none,
          fit: StackFit.expand,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: selected ? AppTheme.primary : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: RotatedBox(
                  quarterTurns: item.turns % 4,
                  child: image,
                ),
              ),
            ),
            if (isCover)
              Positioned(
                left: 4,
                bottom: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.55),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: const Text(
                    '封面',
                    style: TextStyle(fontSize: 9, color: Colors.white, height: 1.3),
                  ),
                ),
              ),
            Positioned(
              // 放在缩略图右上角内侧，避免被列表边界裁剪导致只显示一半。
              right: 4,
              top: 4,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onRemove,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.62),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.4),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(Icons.close_rounded, size: 13, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 预览图上的半透明小按钮（旋转 / 设为封面）。
class _PhotoOverlayButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _PhotoOverlayButton({
    Key? key,
    required this.icon,
    required this.label,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Material(
      color: Colors.black.withOpacity(enabled ? 0.55 : 0.35),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: Colors.white.withOpacity(enabled ? 0.95 : 0.6)),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Colors.white.withOpacity(enabled ? 0.95 : 0.6),
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddPhotoTile extends StatelessWidget {
  final bool enabled;
  final int count;
  final VoidCallback onTap;

  const _AddPhotoTile({
    Key? key,
    required this.enabled,
    required this.count,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final full = count >= MomentsStore.maxPhotosPerEntry;
    final color = (enabled && !full) ? AppTheme.primary : AppTheme.faint;
    return Material(
      color: AppTheme.surfaceAlt.withOpacity(0.7),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: AppTheme.hairlineStrong),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: (enabled && !full) ? onTap : null,
        child: SizedBox(
          width: 74,
          height: 74,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(full ? Icons.check_rounded : Icons.add_rounded, size: 22, color: color),
              const SizedBox(height: 3),
              Text(
                full ? '已满 $count' : '加照片',
                style: TextStyle(fontSize: 9.5, color: color, height: 1.2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddOption extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _AddOption({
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
              RzIconBadge(icon: icon, size: 36, color: AppTheme.primary),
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
                      style: TextStyle(fontSize: 11, color: AppTheme.muted, height: 1.4),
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
