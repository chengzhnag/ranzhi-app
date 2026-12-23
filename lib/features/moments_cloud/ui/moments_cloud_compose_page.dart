import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/moments_cloud_api.dart';
import '../data/moments_cloud_models.dart';
import '../data/moments_cloud_store.dart';
import 'moments_cloud_widgets.dart';

/// 发布瞬间（仅管理员）：文字 + 最多 9 个图片/视频，先上传文件再提交记录。
class MomentsCloudComposePage extends StatefulWidget {
  final int creatorId;
  final String creatorName;

  const MomentsCloudComposePage({
    Key? key,
    required this.creatorId,
    required this.creatorName,
  }) : super(key: key);

  @override
  State<MomentsCloudComposePage> createState() => _MomentsCloudComposePageState();
}

class _MomentsCloudComposePageState extends State<MomentsCloudComposePage> {
  final TextEditingController _text = TextEditingController();
  final List<String> _paths = <String>[];
  bool _busy = false;
  String _progress = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    // 输入时实时刷新字数统计（否则数字会一直停在 0）。
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final remain = 9 - _paths.length;
    if (remain <= 0) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.media,
        allowMultiple: true,
        withData: false,
      );
      if (result == null) return;
      final added = <String>[];
      for (final file in result.files) {
        final path = file.path;
        if (path == null || _paths.contains(path) || added.contains(path)) {
          continue;
        }
        if (File(path).lengthSync() > 20 * 1024 * 1024) {
          if (mounted) {
            setState(() => _error = '单个文件不能超过 20MB，已跳过部分文件');
          }
          continue;
        }
        added.add(path);
        if (added.length >= remain) break;
      }
      if (mounted) setState(() => _paths.addAll(added));
    } catch (e) {
      if (mounted) setState(() => _error = '选择文件失败：$e');
    }
  }

  Future<void> _publish() async {
    final text = _text.text.trim();
    if (text.isEmpty && _paths.isEmpty) {
      setState(() => _error = '写点什么或选一张图片吧');
      return;
    }
    final api = MomentsCloudStore.instance.api;
    if (api == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _progress = '正在上传文件…';
    });
    try {
      final medias = <MomentMedia>[];
      for (var i = 0; i < _paths.length; i++) {
        if (mounted) {
          setState(() => _progress = '正在上传 ${i + 1}/${_paths.length}…');
        }
        final uploaded = await api.uploadFile(_paths[i]);
        medias.add(uploaded.toMedia());
      }
      if (mounted) setState(() => _progress = '正在发布…');
      await api.createRecord(
        creatorId: widget.creatorId,
        contentText: text,
        medias: medias,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on MomentsCloudApiException catch (e) {
      if (e.isUnauthorized) {
        MomentsCloudStore.instance.invalidateToken();
      }
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = '';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      title: '新建瞬间',
      eyebrow: 'MOMENTS',
      caption: widget.creatorName,
      actions: [
        TextButton(
          onPressed: _busy ? null : _publish,
          child: Text(
            '发布',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: _busy ? AppTheme.faint : AppTheme.primary,
            ),
          ),
        ),
      ],
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MomentsTextField(
                  controller: _text,
                  label: '内容',
                  hint: '分享你的瞬间…（最多 500 字，可换行）',
                  // 多行输入 + 回车换行；起始给足 8 行高度，输入区随内容继续增高。
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline,
                  minLines: 8,
                  maxLines: null,
                  maxLength: 500,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '${_text.text.length}/500',
                    style: TextStyle(fontSize: 10.5, color: AppTheme.faint),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '图片 / 视频（最多 9 个，单个不超过 20MB）',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.inkSoft,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < _paths.length; i++)
                      _fileThumb(_paths[i], i),
                    if (_paths.length < 9)
                      GestureDetector(
                        onTap: _pick,
                        child: Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceAlt,
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(color: AppTheme.hairlineStrong),
                          ),
                          child: Icon(
                            Icons.add_photo_alternate_outlined,
                            size: 25,
                            color: AppTheme.muted,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (_progress.isNotEmpty)
            RzInfoNote(text: _progress, tone: RzNoteTone.accent),
          if (_error != null)
            RzInfoNote(text: _error!, tone: RzNoteTone.warn),
          const SizedBox(height: 14),
          if (_busy)
            Center(
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: AppTheme.primary),
            )
          else
            MomentsPrimaryButton(label: '发布', onPressed: _publish),
        ],
      ),
    );
  }

  Widget _fileThumb(String path, int index) {
    final isVideo = _isVideo(path);
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: SizedBox(
            width: 72,
            height: 72,
            child: isVideo
                ? Container(
                    color: AppTheme.surfaceSunken,
                    child: const Icon(Icons.play_circle_outline_rounded, size: 28),
                  )
                : Image.file(
                    File(path),
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      color: AppTheme.surfaceAlt,
                      child: Icon(Icons.image_outlined, color: AppTheme.faint),
                    ),
                  ),
          ),
        ),
        Positioned(
          top: 2,
          right: 2,
          child: GestureDetector(
            onTap: () => setState(() => _paths.removeAt(index)),
            child: Container(
              width: 20,
              height: 20,
              decoration: const BoxDecoration(
                color: Colors.black54,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.close_rounded,
                size: 13,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ],
    );
  }

  static bool _isVideo(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.mp4') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.m4v') ||
        lower.endsWith('.webm');
  }
}
