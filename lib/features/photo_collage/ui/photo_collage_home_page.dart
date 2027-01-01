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

  void _reorderImages(int oldIndex, int newIndex) {
    if (_generating) return;
    setState(() => reorderCollageImages(_images, oldIndex, newIndex));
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
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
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
                const RzInfoNote(
                  tone: RzNoteTone.neutral,
                  text: '图片只在你的手机本地拼接，不上传云端；形状模板在图片不足时会循环铺满。',
                ),
              ],
            ),
          ),
          // 生成主按钮固定底部，调样式和预览时随时可生成，无需滚到底。
          Container(
            decoration: BoxDecoration(
              color: AppTheme.surface,
              border: Border(top: BorderSide(color: AppTheme.hairline)),
            ),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: _buildGenerateButton(),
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
    // 三态进度：无图时第 1 步进行中；有图后第 1 步打勾、第 2 步进行中。
    // 让「我现在该做什么」一眼可见，而不是两步同时高亮。
    final hasImages = _images.isNotEmpty;
    return Row(
      children: [
        _step(1, '选图片', hasImages ? 2 : 1),
        _arrow(hasImages),
        _step(2, '选版式', hasImages ? 1 : 0),
        _arrow(false),
        _step(3, '生成保存', 0),
      ],
    );
  }

  /// state：0=待办，1=进行中，2=已完成。
  Widget _step(int n, String label, int state) {
    final done = state == 2;
    final active = state == 1;
    final lit = done || active;
    return Expanded(
      child: Row(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: lit ? AppTheme.primary : AppTheme.primaryWash,
              borderRadius: BorderRadius.circular(7),
            ),
            alignment: Alignment.center,
            child: done
                ? const Icon(Icons.check_rounded,
                    size: 14, color: Colors.white)
                : Text(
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
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: lit ? AppTheme.ink : AppTheme.muted,
                fontWeight: active
                    ? FontWeight.w700
                    : (done ? FontWeight.w600 : FontWeight.normal),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _arrow(bool done) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Icon(
          Icons.chevron_right_rounded,
          size: 14,
          color: done ? AppTheme.primary : AppTheme.faint,
        ),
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

  /// 选图卡：空态可点整卡；有图时首行图片独占并左右滚动，次行小图标继续添加。
  Widget _buildPickerCard() {
    if (_images.isEmpty) {
      return _EmptyPicker(
        onTap: _picking ? null : () => _pickImages(replace: true),
        max: _settings.layout.slotCount(letter: _settings.letter),
      );
    }
    return RzSheet(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 第一行：图片缩略图独占整行、左右滚动，可长按拖动排序。
          SizedBox(
            height: 84,
            child: ReorderableListView.builder(
              scrollDirection: Axis.horizontal,
              shrinkWrap: true,
              buildDefaultDragHandles: false,
              padding: EdgeInsets.zero,
              itemCount: _images.length,
              onReorder: _reorderImages,
              proxyDecorator: (child, index, animation) => Material(
                color: Colors.transparent,
                elevation: 4,
                borderRadius: BorderRadius.circular(10),
                child: child,
              ),
              itemBuilder: (context, index) {
                final item = _images[index];
                // 用图片路径做 key：拖动换序后 key 稳定，避免复用错乱。
                return Padding(
                  key: ValueKey('thumb-${item.path}'),
                  padding: const EdgeInsets.only(right: 8),
                  child: ReorderableDelayedDragStartListener(
                    index: index,
                    child: _Thumb(
                      image: item,
                      index: index,
                      onRemove:
                          _generating ? null : () => _removeAt(index),
                    ),
                  ),
                );
              },
            ),
          ),
          // 第二行：添加入口降级为小图标 chip，与图片列表分行、弱化为次要操作。
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const ValueKey('collage-add-button'),
                onTap: _picking ? null : () => _pickImages(),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryWash,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppTheme.primary.withOpacity(0.28),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _picking
                            ? Icons.hourglass_top_rounded
                            : Icons.add_photo_alternate_outlined,
                        size: 15,
                        color: AppTheme.primary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _picking ? '添加中…' : '继续添加',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.primaryDeep,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '已选 ${_images.length} 张 · 长按图片可拖动排序，点角标移除',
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
      // 关键：显式清零 padding，否则 ScrollView 在 padding=null 时会吞掉
      // MediaQuery.padding（真机状态栏高度），让标题下方凭空多出一截，
      // 与「样式微调/实时预览」用普通卡片的 section 视觉不一致。
      padding: EdgeInsets.zero,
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
        return Material(
          key: ValueKey('layout-${layout.name}'),
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _updateSettings(_settings.copyWith(layout: layout)),
            borderRadius: BorderRadius.circular(12),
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
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Column(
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
                  if (selected)
                    Positioned(
                      right: 5,
                      top: 5,
                      child: Icon(
                        Icons.check_circle_rounded,
                        size: 12,
                        color: AppTheme.primary,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSettingsCard() {
    // 字母选择只在「字母」版式下显示；心形版式固定爱心掩码，无需选字母。
    final showLetterPicker = _settings.layout == CollageLayout.letter;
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
          if (showLetterPicker) ...[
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
            SizedBox(
              width: 44,
              child: Text('间距',
                  style: TextStyle(fontSize: 12, color: AppTheme.inkSoft)),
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
        // 刻度数字与 Slider 的 5 个 divisons 对齐：左右各补偿 thumb 半径。
        Padding(
          padding: const EdgeInsets.only(left: 56, right: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: gaps.map((g) {
              final on = g == _settings.gap;
              return SizedBox(
                width: 16,
                child: Text(
                  g.toStringAsFixed(0),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: on ? FontWeight.w700 : FontWeight.normal,
                    color: on ? AppTheme.primary : AppTheme.faint,
                  ),
                ),
              );
            }).toList(),
          ),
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
          child: Text(label,
              style: TextStyle(fontSize: 12, color: AppTheme.inkSoft)),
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
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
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
        // 去掉相框内边距后可用宽度；按成品宽高比等比缩放，并限制最大高度，
        // 让纵向/横向长图也能完整预览而不把页面撑得过长。
        const framePad = 8.0;
        const maxH = 360.0;
        final availW = (constraints.maxWidth - framePad * 2).clamp(1.0, double.infinity);
        final aspect = geometry.width / geometry.height;
        var targetW = availW;
        var targetH = targetW / aspect;
        if (targetH > maxH) {
          targetH = maxH;
          targetW = targetH * aspect;
        }
        return Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.all(framePad),
              decoration: BoxDecoration(
                color: AppTheme.surfaceAlt,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.hairline),
              ),
              child: SizedBox(
                width: targetW,
                height: targetH,
                // Stack 分两层：底层是导出边界（只有画布），上层是序号角标。
                // 角标必须是 _canvasKey 之外的兄弟层，否则会进入生成的 PNG。
                child: Stack(
                  children: [
                    // 关键：FittedBox 让画布以 1080 的自然尺寸参与布局，
                    // 再整体缩放到目标框内。不能用 Transform.scale —— 它只是绘制期
                    // 变换，会让外层 tight 约束把 1080 画布压到显示宽度，导致按 1080
                    // 坐标排布的 cell 错位（只剩左上角第一张的一小块）。
                    FittedBox(
                      fit: BoxFit.contain,
                      clipBehavior: Clip.antiAlias,
                      child: RepaintBoundary(
                        key: _canvasKey,
                        child: SizedBox(
                          key: const ValueKey('collage-canvas-logical'),
                          width: geometry.width,
                          height: geometry.height,
                          child: CollageCanvas(
                            settings: _settings,
                            images: _images,
                          ),
                        ),
                      ),
                    ),
                    // 序号角标：仅预览可见，映射到对应缩略图；长按拖缩略图换序后随之更新。
                    if (_images.length > 1)
                      ..._buildSlotBadges(geometry, targetW / geometry.width),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// 预览格子上的序号角标：显示每格当前是第几张图，与缩略图序号一一对应。
  ///
  /// 这些角标位于导出 RepaintBoundary 之外的兄弟叠层，因此不会被 toImage
  /// 截进生成的 PNG。坐标按 FittedBox 的实际缩放比例换算，与格子精确对齐。
  List<Widget> _buildSlotBadges(CollageGeometry geometry, double scale) {
    final badgeSize = (22.0 * scale).clamp(14.0, 26.0);
    final fontSize = (11.0 * scale).clamp(8.0, 12.0);
    return [
      for (final cell in geometry.cells)
        Positioned(
          key: ValueKey('slot-badge-${cell.slot}'),
          left: cell.left * scale + 2,
          top: cell.top * scale + 2,
          child: IgnorePointer(
            child: Container(
              width: badgeSize,
              height: badgeSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xB3000000),
                borderRadius: BorderRadius.circular(badgeSize / 2),
              ),
              child: Text(
                '${(cell.slot % _images.length) + 1}',
                style: TextStyle(
                  fontSize: fontSize,
                  height: 1.0,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
    ];
  }

  Widget _buildGenerateButton() {
    final canGenerate = _images.isNotEmpty && !_generating;
    return SizedBox(
      height: 50,
      child: Material(
        key: const ValueKey('collage-generate-button'),
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: canGenerate ? _generate : null,
          borderRadius: BorderRadius.circular(14),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: canGenerate
                  ? LinearGradient(
                      colors: [AppTheme.brandStart, AppTheme.brandEnd],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : null,
              color: canGenerate ? null : AppTheme.surfaceSunken,
              boxShadow: canGenerate
                  ? [
                      BoxShadow(
                        color: AppTheme.primary.withOpacity(0.24),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _generating
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor:
                              AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      )
                    : Icon(Icons.auto_awesome_rounded,
                        size: 18,
                        color: canGenerate ? Colors.white : AppTheme.faint),
                const SizedBox(width: 9),
                Text(
                  _generating
                      ? '正在生成…'
                      : _images.isEmpty
                          ? '请先选择图片'
                          : '生成拼图（${_images.length} 张）',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: canGenerate ? Colors.white : AppTheme.faint,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 图片换序：把 [oldIndex] 的项移动到 [newIndex] 位置。
///
/// Dart 2.17 无 List.move，这里手动 remove/insert；兼容 ReorderableListView
/// 对 newIndex 的约定（向后拖动时 newIndex 会 +1，需先减回去，否则落点偏一格）。
void reorderCollageImages<T>(List<T> list, int oldIndex, int newIndex) {
  if (oldIndex == newIndex) return;
  if (oldIndex < 0 || oldIndex >= list.length) return;
  var to = newIndex;
  if (to > oldIndex) to -= 1;
  if (to < 0 || to >= list.length) return;
  final item = list.removeAt(oldIndex);
  list.insert(to, item);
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
          // 32px 点击热区，视觉圆点仍是 20px：既好点又不遮挡图片。
          Positioned(
            right: 0,
            top: 0,
            child: SizedBox(
              width: 32,
              height: 32,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onRemove,
                child: Center(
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
            ),
          ),
      ],
    );
  }
}

/// 空态选图卡：整卡可点，主题色描边 + 插画 + 当前版式上限提示。
class _EmptyPicker extends StatelessWidget {
  final VoidCallback? onTap;
  final int max;

  const _EmptyPicker({Key? key, this.onTap, required this.max}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const ValueKey('collage-pick-button'),
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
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
                '支持多选 · 当前版式最多 $max 张',
                style: TextStyle(fontSize: 11, color: AppTheme.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
