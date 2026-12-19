import 'dart:io';

import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/moment_models.dart';
import '../data/moments_store.dart';
import 'moments_widgets.dart';

/// 新增 / 编辑一条记录：大图预览 + 日期 + 一句备注。
/// 新增时照片来自内置相机的临时文件，点保存才移入私有目录；
/// 直接返回会由上一层清理临时文件，不会留下垃圾，也不进图库。
class MomentsEntryEditorPage extends StatefulWidget {
  final String themeId;
  final String? entryId;
  final String? photoSourcePath;

  const MomentsEntryEditorPage({
    Key? key,
    required this.themeId,
    this.entryId,
    this.photoSourcePath,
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
  bool _busy = false;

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
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  bool get _isDirty =>
      _date != _initialDate || _noteController.text.trim() != _initialNote;

  Future<bool> _confirmDiscard() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_isEdit ? '放弃修改？' : '放弃这条记录？'),
        content: Text(_isEdit ? '刚才的修改还没有保存。' : '刚拍的照片和填写的内容都不会保存。'),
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

  Future<void> _save() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      if (_isEdit) {
        await _store.updateEntry(
          widget.entryId!,
          date: _date,
          note: _noteController.text,
        );
      } else {
        final source = widget.photoSourcePath;
        if (source == null || source.isEmpty) {
          throw StateError('缺少照片，请重新拍摄');
        }
        await _store.addEntry(
          themeId: widget.themeId,
          photoSourcePath: source,
          date: _date,
          note: _noteController.text,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop('saved');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _showError('保存失败：$e');
    }
  }

  Future<void> _delete() async {
    if (_busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这条记录？'),
        content: const Text('照片和备注会一并删除，无法恢复；之后的云端备份里也不会再包含它。'),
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
      if (!mounted) return;
      Navigator.of(context).pop('deleted');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _showError('删除失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final existing = _isEdit ? _store.entryById(widget.entryId!) : null;
    final photoPath = _isEdit
        ? (existing == null ? '' : _store.photoPathOf(existing))
        : (widget.photoSourcePath ?? '');

    return WillPopScope(
      onWillPop: () async {
        if (_busy) return false;
        if (!_isDirty) return true;
        return _confirmDiscard();
      },
      child: RzScaffold(
        eyebrow: _isEdit ? '时光记 · 记录' : '时光记 · 新记录',
        title: _isEdit ? '编辑记录' : '记录这一刻',
        caption: _isEdit ? '修改日期或备注，照片保持不变' : '写一句当时的变化，之后回看会很有意义',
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
                    height: 330,
                    width: double.infinity,
                    child: existing != null && _isEdit
                        ? MomentsPhoto(
                            entry: existing,
                            photoPath: photoPath,
                            fit: BoxFit.cover,
                            useThumb: false,
                            fallbackCacheWidth: 1200,
                          )
                        : Image.file(
                            File(photoPath),
                            fit: BoxFit.cover,
                            cacheWidth: 1200,
                            errorBuilder: (_, __, ___) => Container(
                              color: AppTheme.surfaceAlt,
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.broken_image_outlined,
                                size: 26,
                                color: AppTheme.faint,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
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
