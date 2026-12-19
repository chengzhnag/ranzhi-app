import 'package:flutter/material.dart';

/// 拼图工坊支持的版式。
///
/// 九宫格 / 四宫格 / 横向 / 纵向 / 左右对拼 / 上下对拼为规则网格；
/// 心形 / 字母为「形状模板」：用一个布尔掩码决定哪些格子放图片，
/// 图片数量不足时按顺序循环铺满，保证成品形状完整。
enum CollageLayout {
  grid9,
  grid4,
  horizontal,
  vertical,
  diptychH,
  diptychV,
  heart,
  letter,
}

extension CollageLayoutX on CollageLayout {
  String get label {
    switch (this) {
      case CollageLayout.grid9:
        return '九宫格';
      case CollageLayout.grid4:
        return '四宫格';
      case CollageLayout.horizontal:
        return '横向拼接';
      case CollageLayout.vertical:
        return '纵向拼接';
      case CollageLayout.diptychH:
        return '左右对拼';
      case CollageLayout.diptychV:
        return '上下对拼';
      case CollageLayout.heart:
        return '心形';
      case CollageLayout.letter:
        return '字母';
    }
  }

  String get hint {
    switch (this) {
      case CollageLayout.grid9:
        return '3×3 方图，适合发朋友圈';
      case CollageLayout.grid4:
        return '2×2 方图，四张拼一张';
      case CollageLayout.horizontal:
        return '排成一行，宽幅长图';
      case CollageLayout.vertical:
        return '排成一列，竖版长图';
      case CollageLayout.diptychH:
        return '左右两张对拼';
      case CollageLayout.diptychV:
        return '上下两张对拼';
      case CollageLayout.heart:
        return '图片铺成爱心形状';
      case CollageLayout.letter:
        return '图片铺成字母形状';
    }
  }

  IconData get icon {
    switch (this) {
      case CollageLayout.grid9:
        return Icons.grid_3x3_rounded;
      case CollageLayout.grid4:
        return Icons.grid_view_rounded;
      case CollageLayout.horizontal:
        return Icons.view_agenda_outlined;
      case CollageLayout.vertical:
        return Icons.view_stream_outlined;
      case CollageLayout.diptychH:
        return Icons.view_column_outlined;
      case CollageLayout.diptychV:
        return Icons.view_agenda_rounded;
      case CollageLayout.heart:
        return Icons.favorite_border_rounded;
      case CollageLayout.letter:
        return Icons.text_fields_rounded;
    }
  }

  bool get isShape =>
      this == CollageLayout.heart || this == CollageLayout.letter;

  /// 该版式需要的图片槽位数；形状模板取决于掩码。
  int slotCount({String letter = 'L'}) {
    switch (this) {
      case CollageLayout.grid9:
        return 9;
      case CollageLayout.grid4:
        return 4;
      case CollageLayout.diptychH:
      case CollageLayout.diptychV:
        return 2;
      case CollageLayout.horizontal:
      case CollageLayout.vertical:
        return 9;
      case CollageLayout.heart:
        return CollageShapes.heart.filledCells.length;
      case CollageLayout.letter:
        return CollageShapes.forLetter(letter).filledCells.length;
    }
  }
}

/// 形状掩码里的一个格子坐标（Dart 2.17 无 record 类型，用普通类代替）。
class CollagePos {
  final int col;
  final int row;

  const CollagePos(this.col, this.row);
}

/// 一个形状掩码：逐行字符串，'1' 表示放图片，'0' 表示留背景。
class CollageShape {
  final String name;
  final List<String> rows;

  const CollageShape(this.name, this.rows);

  int get columns => rows.first.length;
  int get rowCount => rows.length;

  /// 需要放图片的行列坐标。
  List<CollagePos> get filledCells {
    final out = <CollagePos>[];
    for (var r = 0; r < rows.length; r++) {
      for (var c = 0; c < rows[r].length; c++) {
        if (rows[r][c] == '1') out.add(CollagePos(c, r));
      }
    }
    return out;
  }
}

/// 内置形状模板（心形 + 一组字母），全部为 5 列以内的点阵。
class CollageShapes {
  static const heart = CollageShape('爱心', [
    '11011',
    '11111',
    '01110',
    '00100',
  ]);

  static const letters = <String, CollageShape>{
    'L': CollageShape('L', ['10000', '10000', '10000', '10000', '11111']),
    'O': CollageShape('O', ['01110', '10001', '10001', '10001', '01110']),
    'V': CollageShape('V', ['10001', '10001', '10001', '01010', '00100']),
    'E': CollageShape('E', ['11111', '10000', '11110', '10000', '11111']),
    'I': CollageShape('I', ['11111', '00100', '00100', '00100', '11111']),
    'U': CollageShape('U', ['10001', '10001', '10001', '10001', '01110']),
  };

  static CollageShape forLetter(String letter) =>
      letters[letter.toUpperCase()] ?? letters['L']!;

  static List<String> get letterKeys => letters.keys.toList();
}

/// 一张待拼接的原图（通常是系统照片选择器复制到缓存的临时文件）。
class CollageSourceImage {
  final String path;
  final String name;
  final int sizeBytes;

  const CollageSourceImage({
    required this.path,
    this.name = '',
    this.sizeBytes = 0,
  });

  @override
  bool operator ==(Object other) =>
      other is CollageSourceImage && other.path == path;

  @override
  int get hashCode => path.hashCode;
}

/// 背景配色选项（存索引而不是 Color，便于序列化与测试）。
enum CollageBackground { white, dark, brand }

extension CollageBackgroundX on CollageBackground {
  String get label {
    switch (this) {
      case CollageBackground.white:
        return '白色';
      case CollageBackground.dark:
        return '深色';
      case CollageBackground.brand:
        return '主题';
    }
  }
}

/// 拼图参数设置。
class CollageSettings {
  final CollageLayout layout;
  final double gap;
  final CollageBackground background;
  final double radius;
  final double quality;
  final String letter;

  const CollageSettings({
    this.layout = CollageLayout.grid9,
    this.gap = 8,
    this.background = CollageBackground.white,
    this.radius = 10,
    this.quality = 2,
    this.letter = 'L',
  });

  CollageSettings copyWith({
    CollageLayout? layout,
    double? gap,
    CollageBackground? background,
    double? radius,
    double? quality,
    String? letter,
  }) {
    return CollageSettings(
      layout: layout ?? this.layout,
      gap: gap ?? this.gap,
      background: background ?? this.background,
      radius: radius ?? this.radius,
      quality: quality ?? this.quality,
      letter: letter ?? this.letter,
    );
  }

  CollageShape get shape => layout == CollageLayout.heart
      ? CollageShapes.heart
      : CollageShapes.forLetter(letter);

  Map<String, dynamic> toJson() => {
        'layout': layout.name,
        'gap': gap,
        'background': background.name,
        'radius': radius,
        'quality': quality,
        'letter': letter,
      };

  factory CollageSettings.fromJson(Map<String, dynamic> json) {
    return CollageSettings(
      layout: CollageLayout.values.firstWhere(
        (e) => e.name == json['layout'],
        orElse: () => CollageLayout.grid9,
      ),
      gap: (json['gap'] is num) ? (json['gap'] as num).toDouble() : 8,
      background: CollageBackground.values.firstWhere(
        (e) => e.name == json['background'],
        orElse: () => CollageBackground.white,
      ),
      radius: (json['radius'] is num) ? (json['radius'] as num).toDouble() : 10,
      quality: (json['quality'] is num) ? (json['quality'] as num).toDouble() : 2,
      letter: (json['letter'] ?? 'L').toString(),
    );
  }
}

/// 一个图片槽位在逻辑画布中的位置和尺寸（正方形）。
class CollageCell {
  final int slot;
  final double left;
  final double top;
  final double size;

  const CollageCell({
    required this.slot,
    required this.left,
    required this.top,
    required this.size,
  });

  @override
  String toString() => 'Cell($slot @ $left,$top ${size}x$size)';
}

class CollageGeometry {
  final double width;
  final double height;
  final List<CollageCell> cells;

  const CollageGeometry({
    required this.width,
    required this.height,
    required this.cells,
  });
}

/// 逻辑画布基准边长（导出时再乘以 quality 得到像素尺寸）。
const double kCollageBase = 1080;

/// 横向 / 纵向长图的单格边长：保证短边有足够分辨率，又不会让长图过长。
const double kCollageStripCell = 640;

/// 根据版式与图片数量计算逻辑画布尺寸和每个槽位坐标。
///
/// 返回纯数据，不依赖 BuildContext / 图片解码，便于单元测试。
CollageGeometry computeCollageGeometry(
  CollageSettings settings,
  int imageCount,
) {
  final gap = settings.gap;
  final double unit;
  final int cols;
  final int rows;
  final List<CollagePos> positions;

  switch (settings.layout) {
    case CollageLayout.grid9:
      cols = 3;
      rows = 3;
      unit = (kCollageBase - gap * (cols - 1)) / cols;
      positions = [
        for (var r = 0; r < rows; r++)
          for (var c = 0; c < cols; c++) CollagePos(c, r),
      ];
      break;
    case CollageLayout.grid4:
      cols = 2;
      rows = 2;
      unit = (kCollageBase - gap * (cols - 1)) / cols;
      positions = [
        for (var r = 0; r < rows; r++)
          for (var c = 0; c < cols; c++) CollagePos(c, r),
      ];
      break;
    case CollageLayout.diptychH:
      cols = 2;
      rows = 1;
      unit = (kCollageBase - gap) / 2;
      positions = const [CollagePos(0, 0), CollagePos(1, 0)];
      break;
    case CollageLayout.diptychV:
      cols = 1;
      rows = 2;
      unit = (kCollageBase - gap) / 2;
      positions = const [CollagePos(0, 0), CollagePos(0, 1)];
      break;
    case CollageLayout.horizontal:
      cols = imageCount.clamp(1, 9);
      rows = 1;
      // 横/纵长图用固定单格边长，避免把 1080 平均分给 N 张后短边过窄。
      unit = kCollageStripCell;
      positions = [for (var c = 0; c < cols; c++) CollagePos(c, 0)];
      break;
    case CollageLayout.vertical:
      rows = imageCount.clamp(1, 9);
      cols = 1;
      unit = kCollageStripCell;
      positions = [for (var r = 0; r < rows; r++) CollagePos(0, r)];
      break;
    case CollageLayout.heart:
    case CollageLayout.letter:
      final shape = settings.shape;
      cols = shape.columns;
      rows = shape.rowCount;
      unit = (kCollageBase - gap * (cols - 1)) / cols;
      positions = shape.filledCells;
      break;
  }

  final width = cols * unit + gap * (cols - 1);
  final height = rows * unit + gap * (rows - 1);
  final cells = <CollageCell>[];
  for (var i = 0; i < positions.length; i++) {
    final cell = positions[i];
    cells.add(
      CollageCell(
        slot: i,
        left: cell.col * (unit + gap),
        top: cell.row * (unit + gap),
        size: unit,
      ),
    );
  }
  return CollageGeometry(width: width, height: height, cells: cells);
}

/// 背景索引 → 实际颜色（在 UI 层解析，模型层只存索引）。
Color resolveCollageBackground(
  CollageBackground background, {
  required Color brand,
}) {
  switch (background) {
    case CollageBackground.white:
      return const Color(0xFFFFFFFF);
    case CollageBackground.dark:
      return const Color(0xFF141821);
    case CollageBackground.brand:
      return brand;
  }
}

/// 把文件大小格式化成易读文本。
String formatCollageSize(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
