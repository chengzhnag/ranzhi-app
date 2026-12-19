import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../../moments/data/moments_native.dart';
import '../data/guide_models.dart';
import '../data/guide_store.dart';

/// 攻略导出图片：把当前攻略排成一张竖版长图，可分享或另存为 PNG。
class GuideImagePreviewPage extends StatefulWidget {
  final String guideId;

  const GuideImagePreviewPage({Key? key, required this.guideId})
      : super(key: key);

  @override
  State<GuideImagePreviewPage> createState() => _GuideImagePreviewPageState();
}

class _GuideImagePreviewPageState extends State<GuideImagePreviewPage> {
  final TravelGuideStore _store = TravelGuideStore.instance;
  final GlobalKey _posterKey = GlobalKey();
  bool _rendering = false;

  @override
  void initState() {
    super.initState();
    _store.ensureLoaded();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
      );
  }

  Future<String?> _capturePng() async {
    final boundary =
        _posterKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    await WidgetsBinding.instance.endOfFrame;
    final size = boundary.size;
    if (size.width <= 0 || size.height <= 0) return null;
    // 导出一张清晰但不过分占用内存的长图：宽度约 1080px，超长时降低倍率。
    var ratio = 1080 / size.width;
    if (ratio > 3.0) ratio = 3.0;
    if (ratio < 1.0) ratio = 1.0;
    const maxHeight = 12000.0;
    if (size.height * ratio > maxHeight) {
      ratio = maxHeight / size.height;
    }
    if (ratio < 0.5) ratio = 0.5;
    final image = await boundary.toImage(pixelRatio: ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) return null;
    final tmp = await getTemporaryDirectory();
    final dir = Directory(p.join(tmp.path, 'travel_guides_share'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File(
      p.join(
        dir.path,
        'ranzhi-guide-${DateTime.now().millisecondsSinceEpoch}.png',
      ),
    );
    await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
    // 只保留最新一张导出图，避免缓存目录越积越多。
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
      if (path == null) throw const MomentsNativeException('生成图片失败，请重试');
      final guide = _store.guideById(widget.guideId);
      await MomentsNative.shareFile(
        path: path,
        mimeType: 'image/png',
        title: '分享「${guide?.title ?? '攻略'}」',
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
      if (path == null) throw const MomentsNativeException('生成图片失败，请重试');
      final guide = _store.guideById(widget.guideId);
      final now = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      final stamp = '${now.year}${two(now.month)}${two(now.day)}';
      final raw = guide?.title ?? '攻略';
      final safe = raw.trim().replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_');
      final name = 'ranzhi-攻略-${safe.isEmpty ? '攻略' : safe}-$stamp.png';
      final uri = await MomentsNative.saveFile(
        tempPath: path,
        fileName: name,
        mimeType: 'image/png',
      );
      await MomentsNative.deleteQuietly(path);
      if (!mounted) return;
      if (uri != null) _toast('图片已保存');
    } catch (e) {
      _toast(e is MomentsNativeException ? e.message : '保存失败：$e');
    } finally {
      if (mounted) setState(() => _rendering = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _store,
      builder: (context, _) {
        final guide = _store.guideById(widget.guideId);
        final canAct =
            guide != null && guide.sections.isNotEmpty && !_rendering;
        return RzScaffold(
          eyebrow: '旅游攻略DIY · 图片导出',
          title: '攻略图片预览',
          caption: '确认效果后可以分享给朋友，或另存为图片（不会自动写入图库）',
          bottomNavigationBar: SafeArea(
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
                    onPressed: canAct ? _saveAs : null,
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
                    onPressed: canAct ? _share : null,
                    icon: _rendering
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(Colors.white),
                            ),
                          )
                        : const Icon(Icons.ios_share_rounded, size: 18),
                    label: Text(_rendering ? '生成中…' : '分享图片'),
                  ),
                ),
              ],
            ),
          ),
          body: guide == null
              ? const Center(
                  child: RzEmptyState(
                    icon: Icons.image_outlined,
                    title: '这份攻略已不存在',
                    hint: '返回后重新选择一份攻略再导出图片。',
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: RepaintBoundary(
                            key: _posterKey,
                            child: _GuidePoster(guide: guide),
                          ),
                        ),
                      ),
                      if (_rendering) ...[
                        const SizedBox(height: 12),
                        Center(
                          child: Text(
                            '正在生成图片…',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.muted,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
        );
      },
    );
  }
}

/// 导出的长图版式：固定米白底 + 深墨文字，不随 App 主题变化。
class _GuidePoster extends StatelessWidget {
  final TravelGuide guide;

  const _GuidePoster({Key? key, required this.guide}) : super(key: key);

  String _fmtDate(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}.${two(d.month)}.${two(d.day)}';
  }

  @override
  Widget build(BuildContext context) {
    final sections = guide.sections;
    return Container(
      color: const Color(0xFFF7F5EF),
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
      child: Column(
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
                  Icons.map_outlined,
                  size: 11,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'RANZHI · 旅游攻略DIY',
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
            guide.title,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: Color(0xFF1B2522),
              height: 1.25,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            '整理于 ${_fmtDate(guide.updatedAt)} · 共 ${sections.length} 节',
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
          for (var i = 0; i < sections.length; i++) ...[
            _posterSection(i, sections[i]),
            if (i != sections.length - 1) ...[
              const SizedBox(height: 10),
              Container(height: 1, color: const Color(0xFFEAE7DF)),
              const SizedBox(height: 12),
            ],
          ],
          const SizedBox(height: 16),
          Center(
            child: Text(
              '由然之 App「旅游攻略DIY」生成',
              style: TextStyle(
                fontSize: 8.5,
                color: const Color(0xFF74827C).withOpacity(0.85),
                letterSpacing: 0.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _posterSection(int index, GuideSection section) {
    final num = (index + 1).toString().padLeft(2, '0');
    final desc = section.description.trim();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppTheme.primary.withOpacity(0.12),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text(
            num,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: AppTheme.primary,
              fontFeatures: AppTheme.tabular,
            ),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  section.name,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1B2522),
                    height: 1.35,
                  ),
                ),
              ),
              if (desc.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  desc,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: Color(0xFF40504B),
                    height: 1.6,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
