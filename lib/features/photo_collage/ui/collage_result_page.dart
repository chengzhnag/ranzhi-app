import 'dart:io';

import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/collage_models.dart';
import '../data/collage_native.dart';

/// 拼图生成结果页：查看大图、保存到相册、系统分享。
class CollageResultPage extends StatefulWidget {
  final String imagePath;
  final CollageSettings settings;
  final int imageCount;

  const CollageResultPage({
    Key? key,
    required this.imagePath,
    required this.settings,
    required this.imageCount,
  }) : super(key: key);

  @override
  State<CollageResultPage> createState() => _CollageResultPageState();
}

class _CollageResultPageState extends State<CollageResultPage> {
  bool _saving = false;

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
      );
  }

  String get _displayName {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '然之拼图-${widget.settings.layout.label}-'
        '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}.png';
  }

  Future<void> _saveToGallery() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await CollageNative.saveToGallery(
        path: widget.imagePath,
        displayName: _displayName,
      );
      if (!mounted) return;
      _toast('已保存到相册 · Pictures/然之拼图');
    } on CollageNativeException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('保存失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _share() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final ok = await CollageNative.shareFile(
        path: widget.imagePath,
        title: '分享拼图（${widget.settings.layout.label}）',
      );
      if (!mounted) return;
      if (!ok) _toast('已取消分享');
    } on CollageNativeException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('分享失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '拼图工坊',
      title: '生成完成',
      caption: '${widget.settings.layout.label} · 共 ${widget.imageCount} 张图片',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _buildSuccessBanner(),
          const SizedBox(height: 12),
          _buildPreview(),
          const SizedBox(height: 12),
          _buildMetaStrip(),
          const SizedBox(height: 14),
          RzInfoNote(
            tone: RzNoteTone.success,
            text: '拼图已生成（${widget.settings.quality.toStringAsFixed(0)}× 清晰度）。'
                '保存到相册后可随时查看，或直接分享给好友。',
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              key: const ValueKey('collage-save-button'),
              style: ElevatedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _saving ? null : _saveToGallery,
              icon: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_alt_rounded, size: 18),
              label: const Text(
                '保存到相册',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 48,
            child: OutlinedButton.icon(
              key: const ValueKey('collage-share-button'),
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _saving ? null : _share,
              icon: const Icon(Icons.ios_share_rounded, size: 18),
              label: const Text(
                '系统分享',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: TextButton.icon(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.tune_rounded, size: 16),
              label: const Text('返回继续编辑'),
            ),
          ),
        ],
      ),
    );
  }

  /// 完成横幅：品牌渐变底 + 成功勾，强化「已完成」的仪式感与视觉中心。
  Widget _buildSuccessBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          colors: [AppTheme.brandStart, AppTheme.brandEnd],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: const BoxDecoration(
              color: Color(0x33FFFFFF),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.check_rounded,
                size: 20, color: Colors.white),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text(
                  '拼图已生成',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  '效果满意就保存到相册吧',
                  style: TextStyle(fontSize: 11, color: Color(0xD9FFFFFF)),
                ),
              ],
            ),
          ),
          const Icon(Icons.auto_awesome_rounded,
              size: 18, color: Color(0xB3FFFFFF)),
        ],
      ),
    );
  }

  /// 成品参数条：一眼看清版式 / 张数 / 清晰度 / 背景。
  Widget _buildMetaStrip() {
    final items = <String>[
      widget.settings.layout.label,
      '${widget.imageCount} 张',
      '${widget.settings.quality.toStringAsFixed(0)}× 清晰度',
      widget.settings.background.label,
    ];
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              Container(width: 1, height: 14, color: AppTheme.hairline),
            Expanded(
              child: Text(
                items[i],
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.inkSoft,
                  fontFeatures: AppTheme.tabular,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPreview() {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: AppTheme.ink.withOpacity(0.08),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
          color: AppTheme.surfaceAlt,
          child: InteractiveViewer(
            minScale: 0.5,
            maxScale: 4,
            child: Image.file(
              File(widget.imagePath),
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => Padding(
                padding: const EdgeInsets.all(40),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.broken_image_outlined,
                        size: 36, color: AppTheme.faint),
                    const SizedBox(height: 8),
                    Text('预览失败', style: TextStyle(color: AppTheme.muted)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
