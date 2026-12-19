import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/collage_models.dart';
import '../data/collage_native.dart';
import 'collage_canvas.dart';
import 'collage_result_page.dart';

/// 拼图工坊首页：选图 → 选版式 → 调参数 → 实时预览 → 生成。
class PhotoCollageHomePage extends StatefulWidget {
  const PhotoCollageHomePage({Key? key}) : super(key: key);

  @override
  State<PhotoCollageHomePage> createState() => _PhotoCollageHomePageState();
}

class _PhotoCollageHomePageState extends State<PhotoCollageHomePage> {
  final GlobalKey _canvasKey = GlobalKey();
  final List<CollageSourceImage> _images = <CollageSourceImage>[];
  CollageSettings _settings = const CollageSettings();
  bool _picking = false;
  bool _generating = false;

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
      );
  }

  Future<void> _pickImages({bool replace = false}) async {
    if (_picking || _generating) return;
    setState(() => _picking = true);
    try {
      final max = _settings.layout == CollageLayout.grid9
          ? 9
          : _settings.layout.slotCount(letter: _settings.letter);
      final paths = await CollageNative.pickPhotos(maxCount: max.clamp(1, 30));
      if (paths.isEmpty) {
        if (replace) _toast('已清空之前的图片');
        return;
      }
      if (!mounted) return;
      setState(() {
        if (replace) _images.clear();
        for (final path in paths) {
          final item = CollageSourceImage(
            path: path,
            name: p.basename(path),
          );
          if (!_images.contains(item)) _images.add(item);
        }
        if (_images.length > max) {
          _images.removeRange(max, _images.length);
          _toast('该版式最多放 $max 张，已截取前 $max 张');
        }
      });
    } on CollageNativeException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('选择图片失败，请重试');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _removeAt(int index) {
    if (_generating) return;
    setState(() => _images.removeAt(index));
  }

  void _updateSettings(CollageSettings next) {
    // 切换版式后若当前图片数超过新上限，自动截取，避免预览与导出不一致。
    setState(() {
      _settings = next;
      final max = next.layout.slotCount(letter: next.letter);
      if (_images.length > max) _images.removeRange(max, _images.length);
    });
  }

  Future<void> _generate() async {
    if (_generating) return;
    if (_images.isEmpty) {
      _toast('请先选择图片');
      return;
    }
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() => _generating = true);
    // 等一帧确保画布已按最新参数渲染完成。
    await WidgetsBinding.instance.endOfFrame;
    try {
      final path = await CollageExporter.exportPng(
        boundaryKey: _canvasKey,
        quality: _settings.quality,
        prefix: 'collage',
      );
      if (path == null) throw const CollageNativeException('生成拼图失败，请重试');
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => CollageResultPage(
            imagePath: path,
            settings: _settings,
            imageCount: _images.length,
          ),
        ),
      );
    } on CollageNativeException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('生成拼图失败，请重试');
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '模块 06',
      title: '拼图工坊',
      caption: '选几张图片，拼成九宫格或长图，保存到相册',
      actions: [
        if (_images.isNotEmpty)
          RzHeaderButton(
            icon: Icons.delete_sweep_outlined,
            tooltip: '清空',
            onTap: _generating ? null : () => _pickImages(replace: true),
          ),
      ],
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _buildStepHint(),
          const SizedBox(height: 14),
          _buildPickerCard(),
          const SizedBox(height: 16),
          _buildSection('选择版式', '${_settings.layout.label} · ${_layoutCountLabel()}'),
          const SizedBox(height: 10),
          _buildLayoutGrid(),
          const SizedBox(height: 16),
          _buildSection('样式微调', '间距 ${_settings.gap.toStringAsFixed(0)} · 圆角 ${_settings.radius.toStringAsFixed(0)}'),
          const SizedBox(height: 10),
          _buildSettingsCard(),
          const SizedBox(height: 16),
          _buildSection('实时预览', _images.isEmpty ? '0 张' : '已选 ${_images.length} 张'),
          const SizedBox(height: 10),
          _buildPreview(),
          const SizedBox(height: 18),
          _buildGenerateButton(),
          const SizedBox(height: 10),
          const RzInfoNote(
            tone: RzNoteTone.neutral,
            text: '图片只在你的手机本地拼接，不上传云端；形状模板在图片不足时会循环铺满。',
          ),
        ],
      ),
    );
  }

  String _layoutCountLabel() {
    final n = _settings.layout.slotCount(letter: _settings.letter);
    return '最多 $n 张';
  }

  Widget _buildStepHint() {
    return Row(
      children: [
        _step(1, '选图片', active: _images.isEmpty),
        _arrow(),
        _step(2, '选版式', active: _images.isNotEmpty),
        _arrow(),
        _step(3, '生成保存', active: _images.isNotEmpty),
      ],
    );
  }

  Widget _step(int n, String label, {required bool active}) {
    return Expanded(
      child: Row(
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: active ? AppTheme.primary : AppTheme.primaryWash,
              borderRadius: BorderRadius.circular(7),
            ),
            alignment: Alignment.center,
            child: Text(
              '$n',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: active ? Colors.white : AppTheme.primary,
              ),
            ),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: active ? AppTheme.ink : AppTheme.muted,
                fontWeight: active ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _arrow() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Icon(Icons.chevron_right_rounded, size: 14, color: AppTheme.faint),
      );

  Widget _buildSection(String title, String trailing) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: AppTheme.ink,
          ),
        ),
        const Spacer(),
        Text(
          trailing,
          style: TextStyle(
            fontSize: 10,
            color: AppTheme.muted,
            fontFeatures: AppTheme.tabular,
          ),
        ),
      ],
    );
  }

  /// 选图卡：空态可点整卡，有图时显示缩略图横列 + 追加按钮。
  Widget _buildPickerCard() {
    if (_images.isEmpty) {
      return _EmptyPicker(onTap: _picking ? null : () => _pickImages(replace: true));
    }
    return RzSheet(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 84,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _images.length + 1,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                if (index == _images.length) {
                  return GestureDetector(
                    onTap: _picking ? null : () => _pickImages(),
                    child: Container(
                      width: 84,
                      decoration: BoxDecoration(
                        color: AppTheme.primaryWash,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppTheme.primary.withOpacity(0.25),
                        ),
                      ),
                      child: Icon(
                        _picking
                            ? Icons.hourglass_top_rounded
                            : Icons.add_photo_alternate_outlined,
                        color: AppTheme.primary,
                        size: 26,
                      ),
                    ),
                  );
                }
                final item = _images[index];
                return _Thumb(
                  image: item,
                  index: index,
                  onRemove: _generating ? null : () => _removeAt(index),
                );
              },
            ),
          ),
          const SizedBox(height: 9),
          Text(
            '已选 ${_images.length} 张 · 点「+」继续添加，点角标移除',
            style: TextStyle(fontSize: 11, color: AppTheme.muted),
          ),
        ],
      ),
    );
  }

  Widget _buildLayoutGrid() {
    const layouts = CollageLayout.values;
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 0.86,
      ),
      itemCount: layouts.length,
      itemBuilder: (context, index) {
        final layout = layouts[index];
        final selected = layout == _settings.layout;
        return GestureDetector(
          key: ValueKey('layout-${layout.name}'),
          onTap: () => _updateSettings(_settings.copyWith(layout: layout)),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            decoration: BoxDecoration(
              color: selected ? AppTheme.primaryWash : AppTheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected
                    ? AppTheme.primary.withOpacity(0.45)
                    : AppTheme.hairline,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  layout.icon,
                  size: 22,
                  color: selected ? AppTheme.primary : AppTheme.inkSoft,
                ),
                const SizedBox(height: 5),
                Text(
                  layout.label,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? AppTheme.primaryDeep : AppTheme.inkSoft,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSettingsCard() {
    final shapeLayout = _settings.layout.isShape;
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
      child: Column(
        children: [
          _gapRow(),
          const SizedBox(height: 4),
          _backgroundRow(),
          const SizedBox(height: 4),
          _chipRow(
            label: '圆角',
            children: [
              _choiceChip('直角', _settings.radius == 0, () {
                _updateSettings(_settings.copyWith(radius: 0));
              }),
              const SizedBox(width: 8),
              _choiceChip('小圆角', _settings.radius == 10, () {
                _updateSettings(_settings.copyWith(radius: 10));
              }),
            ],
          ),
          const SizedBox(height: 4),
          _chipRow(
            label: '清晰度',
            children: [
              _choiceChip('标准 2×', _settings.quality == 2, () {
                _updateSettings(_settings.copyWith(quality: 2));
              }),
              const SizedBox(width: 8),
              _choiceChip('高清 3×', _settings.quality == 3, () {
                _updateSettings(_settings.copyWith(quality: 3));
              }),
            ],
          ),
          if (shapeLayout) ...[
            const SizedBox(height: 4),
            _letterRow(),
          ],
        ],
      ),
    );
  }

  Widget _gapRow() {
    const gaps = [0.0, 4.0, 8.0, 12.0, 16.0];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 6),
        Row(
          children: [
            const SizedBox(
              width: 44,
              child: Text('间距', style: TextStyle(fontSize: 12, color: Color(0xFF5B6B63))),
            ),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: AppTheme.primary,
                  inactiveTrackColor: AppTheme.hairline,
                  thumbColor: AppTheme.primary,
                  overlayColor: AppTheme.primary.withOpacity(0.12),
                ),
                child: Slider(
                  value: _settings.gap,
                  min: 0,
                  max: 16,
                  divisions: 4,
                  label: '${_settings.gap.toStringAsFixed(0)}px',
                  onChanged: (v) =>
                      _updateSettings(_settings.copyWith(gap: v)),
                ),
              ),
            ),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: gaps
              .map(
                (g) => Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Text(
                    g.toStringAsFixed(0),
                    style: TextStyle(
                      fontSize: 9,
                      color: g == _settings.gap ? AppTheme.primary : AppTheme.faint,
                    ),
                  ),
                ),
              )
              .toList(),
        ),
      ],
    );
  }

  Widget _backgroundRow() {
    return _chipRow(
      label: '背景',
      children: CollageBackground.values.map((bg) {
        final selected = bg == _settings.background;
        final color = resolveCollageBackground(bg, brand: AppTheme.primaryWash);
        return Padding(
          padding: const EdgeInsets.only(right: 8),
          child: GestureDetector(
            onTap: () => _updateSettings(_settings.copyWith(background: bg)),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: selected ? AppTheme.primaryWash : AppTheme.surfaceAlt,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: selected ? AppTheme.primary : AppTheme.hairline,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 13,
                    height: 13,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: AppTheme.hairlineStrong),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    bg.label,
                    style: TextStyle(
                      fontSize: 11,
                      color: selected ? AppTheme.primaryDeep : AppTheme.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _letterRow() {
    return _chipRow(
      label: '字母',
      children: CollageShapes.letterKeys.map((letter) {
        return Padding(
          padding: const EdgeInsets.only(right: 8),
          child: _choiceChip(
            letter,
            letter == _settings.letter.toUpperCase(),
            () => _updateSettings(_settings.copyWith(letter: letter)),
          ),
        );
      }).toList(),
    );
  }

  Widget _chipRow({required String label, required List<Widget> children}) {
    return Row(
      children: [
        SizedBox(
          width: 44,
          child: Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF5B6B63))),
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: children),
          ),
        ),
      ],
    );
  }

  Widget _choiceChip(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppTheme.primary : AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
            color: selected ? Colors.white : AppTheme.inkSoft,
          ),
        ),
      ),
    );
  }

  Widget _buildPreview() {
    if (_images.isEmpty) {
      return Container(
        height: 190,
        decoration: BoxDecoration(
          color: AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.hairline),
        ),
        child: const Center(
          child: RzEmptyState(
            icon: Icons.photo_library_outlined,
            title: '还没有图片',
            hint: '点上面的卡片，从相册选几张图片',
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final geometry = computeCollageGeometry(_settings, _images.length);
        final maxW = constraints.maxWidth;
        final scale = (maxW / geometry.width).clamp(0.0, 1.0);
        final previewH = geometry.height * scale;
        return Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: geometry.width * scale,
              height: previewH,
              child: Transform.scale(
                scale: scale,
                alignment: Alignment.topLeft,
                child: RepaintBoundary(
                  key: _canvasKey,
                  child: SizedBox(
                    width: geometry.width,
                    height: geometry.height,
                    child: CollageCanvas(
                      settings: _settings,
                      images: _images,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildGenerateButton() {
    final canGenerate = _images.isNotEmpty && !_generating;
    return SizedBox(
      height: 48,
      child: ElevatedButton.icon(
        key: const ValueKey('collage-generate-button'),
        style: ElevatedButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        onPressed: canGenerate ? _generate : null,
        icon: _generating
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.auto_awesome_rounded, size: 18),
        label: Text(
          _generating
              ? '正在生成…'
              : _images.isEmpty
                  ? '请先选择图片'
                  : '生成拼图（${_images.length} 张）',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

/// 单个缩略图：显示图片、序号，点角标移除。
class _Thumb extends StatelessWidget {
  final CollageSourceImage image;
  final int index;
  final VoidCallback? onRemove;

  const _Thumb({
    Key? key,
    required this.image,
    required this.index,
    this.onRemove,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.file(
            File(image.path),
            width: 84,
            height: 84,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(
              width: 84,
              height: 84,
              color: AppTheme.surfaceAlt,
              child: Icon(Icons.broken_image_outlined,
                  color: AppTheme.faint),
            ),
          ),
        ),
        Positioned(
          left: 4,
          bottom: 4,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              '${index + 1}',
              style: const TextStyle(fontSize: 9, color: Colors.white),
            ),
          ),
        ),
        if (onRemove != null)
          Positioned(
            right: 2,
            top: 2,
            child: GestureDetector(
              onTap: onRemove,
              child: Container(
                width: 20,
                height: 20,
                decoration: const BoxDecoration(
                  color: Color(0xCC000000),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.close_rounded,
                    size: 13, color: Colors.white),
              ),
            ),
          ),
      ],
    );
  }
}

/// 空态选图卡：整卡可点，虚线描边 + 主题色插画。
class _EmptyPicker extends StatelessWidget {
  final VoidCallback? onTap;

  const _EmptyPicker({Key? key, this.onTap}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const ValueKey('collage-pick-button'),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 22),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: AppTheme.primary.withOpacity(0.38),
            width: 1.5,
          ),
        ),
        child: Column(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppTheme.primaryWash,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                Icons.add_photo_alternate_outlined,
                size: 28,
                color: AppTheme.primary,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '选择图片',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              '支持多选，最多 9 张',
              style: TextStyle(fontSize: 11, color: AppTheme.muted),
            ),
          ],
        ),
      ),
    );
  }
}
