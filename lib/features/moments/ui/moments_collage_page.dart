import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/moment_models.dart';
import '../data/moments_native.dart';
import '../data/moments_store.dart';
import 'moments_widgets.dart';

/// 成长拼图：选 2–9 条记录，生成一张竖版拼图长图，
/// 可分享到系统分享面板或另存为 PNG（不自动写入手机图库）。
class MomentsCollagePage extends StatefulWidget {
  final String themeId;

  const MomentsCollagePage({Key? key, required this.themeId}) : super(key: key);

  @override
  State<MomentsCollagePage> createState() => _MomentsCollagePageState();
}

class _MomentsCollagePageState extends State<MomentsCollagePage> {
  static const int _maxPick = 9;

  final MomentsStore _store = MomentsStore.instance;
  final GlobalKey _collageKey = GlobalKey();
  final Set<String> _selected = <String>{};
  bool _preview = false;
  bool _rendering = false;
  late String _themeName;
  late List<MomentEntry> _candidates;

  @override
  void initState() {
    super.initState();
    final theme = _store.themeById(widget.themeId);
    _themeName = theme?.name ?? '主题';
    _candidates = _store
        .entriesOf(widget.themeId)
        .where((e) => _store.photoExists(e))
        .toList();
  }

  List<MomentEntry> get _picked {
    final list = _candidates.where((e) => _selected.contains(e.id)).toList()
      ..sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        if (byDate != 0) return byDate;
        return a.createdAt.compareTo(b.createdAt);
      });
    return list;
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 3)));
  }

  void _toggle(String id) {
    if (_rendering) return;
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
      } else if (_selected.length >= _maxPick) {
        _toast('最多选 $_maxPick 条记录');
      } else {
        _selected.add(id);
      }
    });
  }

  Future<void> _generatePreview() async {
    if (_picked.length < 2) {
      _toast('至少选两条记录');
      return;
    }
    setState(() {
      _preview = true;
      _rendering = true;
    });
    // 等拼图预览完成布局，再把照片预解码好，保证截图时不缺图。
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    for (final e in _picked) {
      if (!mounted) return;
      try {
        final path = _store.photoPathOf(e);
        if (path.isEmpty) continue;
        await precacheImage(
          ResizeImage(FileImage(File(path)), width: 640),
          context,
        );
      } catch (_) {
        // 单张照片加载失败时拼图里会显示占位，不影响其余部分。
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) setState(() => _rendering = false);
  }

  Future<String?> _capturePng() async {
    final boundary =
        _collageKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    await WidgetsBinding.instance.endOfFrame;
    final image = await boundary.toImage(pixelRatio: 3.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) return null;
    final tmp = await getTemporaryDirectory();
    final dir = Directory(p.join(tmp.path, 'moments_share'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File(
      p.join(dir.path, 'ranzhi-collage-${DateTime.now().millisecondsSinceEpoch}.png'),
    );
    await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
    // 只保留最新一张拼图临时文件，避免缓存目录越积越多。
    try {
      await for (final ent in dir.list()) {
        if (ent is File && ent.path != file.path) {
          try {
            await ent.delete();
          } catch (_) {
            // 单文件清理失败不影响本次分享/保存。
          }
        }
      }
    } catch (_) {
      // 目录枚举失败忽略。
    }
    return file.path;
  }

  Future<void> _share() async {
    if (_rendering) return;
    setState(() => _rendering = true);
    try {
      final path = await _capturePng();
      if (path == null) throw const MomentsNativeException('生成拼图失败，请重试');
      await MomentsNative.shareFile(
        path: path,
        mimeType: 'image/png',
        title: '分享「$_themeName」成长拼图',
      );
    } catch (e) {
      _toast(e is MomentsNativeException ? e.message : '分享失败：$e');
    } finally {
      if (mounted) setState(() => _rendering = false);
    }
  }

  Future<void> _saveAs() async {
    if (_rendering) return;
    setState(() => _rendering = true);
    try {
      final path = await _capturePng();
      if (path == null) throw const MomentsNativeException('生成拼图失败，请重试');
      final now = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      final stamp = '${now.year}${two(now.month)}${two(now.day)}';
      final safe = _themeName.trim().replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_');
      final name = 'ranzhi-拼图-${safe.isEmpty ? '主题' : safe}-$stamp.png';
      final uri = await MomentsNative.saveFile(
        tempPath: path,
        fileName: name,
        mimeType: 'image/png',
      );
      // 系统另存已经在原生侧同步拷贝完成，临时文件可以立刻清理。
      await MomentsNative.deleteQuietly(path);
      if (!mounted) return;
      if (uri != null) _toast('拼图已保存');
    } catch (e) {
      _toast(e is MomentsNativeException ? e.message : '保存失败：$e');
    } finally {
      if (mounted) setState(() => _rendering = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canGenerate = _selected.length >= 2 && !_rendering;
    return RzScaffold(
      eyebrow: '时光记 · 成长拼图',
      title: _preview ? '拼图预览' : '选择照片',
      caption: _preview
          ? '确认效果后可以分享给朋友，或另存为图片（不会自动写入图库）'
          : '从「$_themeName」里选 2–$_maxPick 条记录，按时间先后拼成一张长图',
      actions: _preview
          ? <Widget>[
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: RzHeaderButton(
                  icon: Icons.tune_rounded,
                  tooltip: '重新选择',
                  onTap: _rendering
                      ? null
                      : () => setState(() => _preview = false),
                ),
              ),
            ]
          : const <Widget>[],
      bottomNavigationBar: _buildBottomBar(canGenerate),
      body: _preview
          ? SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  RepaintBoundary(
                    key: _collageKey,
                    child: _buildCollage(),
                  ),
                  if (_rendering) ...[
                    const SizedBox(height: 12),
                    Center(
                      child: Text(
                        '正在生成拼图…',
                        style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                      ),
                    ),
                  ],
                ],
              ),
            )
          : _buildPicker(),
    );
  }

  Widget _buildPicker() {
    if (_candidates.length < 2) {
      return const Center(
        child: RzEmptyState(
          icon: Icons.auto_awesome_rounded,
          title: '至少需要两条带照片的记录',
          hint: '再拍几张不同日期的照片，就可以生成成长拼图了。',
        ),
      );
    }
    final earliest = _candidates.isNotEmpty ? _candidates.last.date : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 8),
          child: Text(
            '已选 ${_selected.length}/$_maxPick · 按日期先后排列',
            style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.62,
            ),
            itemCount: _candidates.length,
            itemBuilder: (context, index) {
              final entry = _candidates[index];
              final selected = _selected.contains(entry.id);
              final day = earliest == null
                  ? 1
                  : daysBetweenYmd(earliest, entry.date) + 1;
              return GestureDetector(
                onTap: () => _toggle(entry.id),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      MomentsPhoto(
                        photoId: entry.coverPhotoId,
                        photoPath: _store.photoPathOf(entry),
                        fit: BoxFit.cover,
                        fallbackCacheWidth: 500,
                      ),
                      if (selected)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: Container(
                              color: AppTheme.primary.withOpacity(0.16),
                            ),
                          ),
                        ),
                      Positioned(
                        left: 5,
                        bottom: 5,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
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
                      Positioned(
                        top: 5,
                        right: 5,
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: selected ? AppTheme.primary : Colors.black.withOpacity(0.3),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 1.5),
                          ),
                          alignment: Alignment.center,
                          child: selected
                              ? const Icon(Icons.check_rounded, size: 13, color: Colors.white)
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCollage() {
    final picked = _picked;
    final first = picked.first.date;
    final last = picked.last.date;
    final span = first == last ? dotDate(first) : '${dotDate(first)} — ${dotDate(last)}';
    return Container(
      color: const Color(0xFFF7F5EF),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const gap = 10.0;
          final tileWidth = (constraints.maxWidth - gap) / 2;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: AppTheme.primary,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: const Icon(
                      Icons.photo_camera_back_outlined,
                      size: 11,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'RANZHI · 时光记',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 2.0,
                      color: AppTheme.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                _themeName,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  color: Color(0xFF1B2522),
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                '$span · 共 ${picked.length} 条记录',
                style: const TextStyle(
                  fontSize: 10.5,
                  color: Color(0xFF74827C),
                  height: 1.4,
                  fontFeatures: AppTheme.tabular,
                ),
              ),
              const SizedBox(height: 12),
              Container(height: 1, color: const Color(0xFFE3E9E5)),
              const SizedBox(height: 14),
              Wrap(
                spacing: gap,
                runSpacing: 12,
                children: [
                  for (final e in picked)
                    SizedBox(
                      width: tileWidth,
                      child: _collageTile(e),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Center(
                child: Text(
                  '照片保存在然之 App 内，由用户主动生成的拼图分享',
                  style: TextStyle(
                    fontSize: 8.5,
                    color: const Color(0xFF74827C).withOpacity(0.85),
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _collageTile(MomentEntry e) {
    final path = _store.photoPathOf(e);
    // 天数按所选记录里最早的日期算「第 N 天」，与主题页保持一致。
    final earliest = _picked.isNotEmpty ? _picked.first.date : e.date;
    final day = daysBetweenYmd(earliest, e.date) + 1;
    final note = e.note.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: AspectRatio(
            aspectRatio: 1,
            child: Image.file(
              File(path),
              fit: BoxFit.cover,
              cacheWidth: 640,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => Container(
                color: const Color(0xFFE8EEEB),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.broken_image_outlined,
                  size: 22,
                  color: Color(0xFF74827C),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Expanded(
              child: Text(
                dotDate(e.date),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1B2522),
                  height: 1.25,
                  fontFeatures: AppTheme.tabular,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Text(
              '第 $day 天',
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.primary,
                height: 1.25,
              ),
            ),
          ],
        ),
        if (note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              note,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 9.5,
                color: Color(0xFF40504B),
                height: 1.45,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildBottomBar(bool canGenerate) {
    if (_preview) {
      return SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 6, 16, 10),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _rendering ? null : _saveAs,
                icon: const Icon(Icons.file_download_outlined, size: 18),
                label: const Text('另存为图片'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _rendering ? null : _share,
                icon: _rendering
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      )
                    : const Icon(Icons.ios_share_rounded, size: 18),
                label: Text(_rendering ? '生成中…' : '分享拼图'),
              ),
            ),
          ],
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
        onPressed: canGenerate ? _generatePreview : null,
        icon: const Icon(Icons.auto_awesome_rounded, size: 18),
        label: Text(
          _selected.length < 2
              ? '至少选 2 条（已选 ${_selected.length}）'
              : '生成拼图预览（已选 ${_selected.length}）',
        ),
      ),
    );
  }
}
