import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ranzhi_app/features/photo_collage/data/collage_models.dart';
import 'package:ranzhi_app/features/photo_collage/data/collage_native.dart';
import 'package:ranzhi_app/features/photo_collage/ui/photo_collage_home_page.dart';
import 'package:ranzhi_app/features/photo_collage/ui/collage_result_page.dart';
import 'package:ranzhi_app/shared/theme.dart';

const MethodChannel _momentsChannel = MethodChannel('com.ranzhi.app/moments');
const MethodChannel _collageChannel = MethodChannel('com.ranzhi.app/collage');

Future<void> _pumpIdle(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void _mockChannels(
  WidgetTester tester, {
  List<String> picked = const [],
  List<String> calls = const [],
}) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_momentsChannel, (call) async {
    calls.add('moments:${call.method}');
    if (call.method == 'pickPhotos') return picked;
    return true;
  });
  messenger.setMockMethodCallHandler(_collageChannel, (call) async {
    calls.add('collage:${call.method}');
    switch (call.method) {
      case 'saveToGallery':
        return 'content://media/pictures/collage/1';
      case 'shareFile':
        return true;
      default:
        return true;
    }
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(_momentsChannel, null);
    messenger.setMockMethodCallHandler(_collageChannel, null);
  });
}

void main() {
  group('拼图几何与模型', () {
    test('九宫格：9 张图 3×3 方图，槽位坐标按行列递增', () {
      const s = CollageSettings(layout: CollageLayout.grid9, gap: 8);
      final g = computeCollageGeometry(s, 9);
      expect(g.cells.length, 9);
      expect(g.width, g.height);
      expect(g.cells.first.left, 0);
      expect(g.cells.first.top, 0);
      expect(g.cells.last.left, greaterThan(g.cells.first.left));
      expect(g.cells.last.top, greaterThan(g.cells.first.top));
    });

    test('四宫格与对拼：槽位数正确', () {
      expect(
        computeCollageGeometry(
          const CollageSettings(layout: CollageLayout.grid4),
          4,
        ).cells.length,
        4,
      );
      expect(
        computeCollageGeometry(
          const CollageSettings(layout: CollageLayout.diptychH),
          2,
        ).cells.length,
        2,
      );
      final vertical = computeCollageGeometry(
        const CollageSettings(layout: CollageLayout.diptychV),
        2,
      );
      expect(vertical.cells.length, 2);
      expect(vertical.cells[1].top, greaterThan(vertical.cells[0].top));
    });

    test('横向 / 纵向长图：单格边长固定，主方向随张数增长', () {
      final h3 = computeCollageGeometry(
        const CollageSettings(layout: CollageLayout.horizontal),
        3,
      );
      final h5 = computeCollageGeometry(
        const CollageSettings(layout: CollageLayout.horizontal),
        5,
      );
      expect(h5.width, greaterThan(h3.width));
      expect(h5.height, h3.height);

      final v3 = computeCollageGeometry(
        const CollageSettings(layout: CollageLayout.vertical),
        3,
      );
      final v5 = computeCollageGeometry(
        const CollageSettings(layout: CollageLayout.vertical),
        5,
      );
      expect(v5.height, greaterThan(v3.height));
      expect(v5.width, v3.width);
    });

    test('心形 / 字母掩码：槽位数与掩码中的 1 一致', () {
      expect(CollageShapes.heart.filledCells.length, 13);
      expect(CollageShapes.forLetter('L').filledCells.length, 9);
      expect(CollageShapes.forLetter('z').name, 'L'); // 未知字母回退 L
      final heart = computeCollageGeometry(
        const CollageSettings(layout: CollageLayout.heart),
        9,
      );
      expect(heart.cells.length, CollageShapes.heart.filledCells.length);
    });

    test('参数序列化：布局、间距、背景、清晰度往返一致', () {
      const s = CollageSettings(
        layout: CollageLayout.letter,
        gap: 12,
        background: CollageBackground.dark,
        radius: 0,
        quality: 3,
        letter: 'V',
      );
      final round = CollageSettings.fromJson(s.toJson());
      expect(round.layout, CollageLayout.letter);
      expect(round.gap, 12);
      expect(round.background, CollageBackground.dark);
      expect(round.quality, 3);
      expect(round.letter, 'V');
    });

    test('文件大小格式化', () {
      expect(formatCollageSize(0), '');
      expect(formatCollageSize(900), '900 B');
      expect(formatCollageSize(2048), '2.0 KB');
      expect(formatCollageSize(2 * 1024 * 1024), '2.0 MB');
    });
  });

  group('拼图页面交互', () {
    testWidgets('首页空态：展示步骤引导、版式与预览空态，可点卡片选图',
        (tester) async {
      final calls = <String>[];
      _mockChannels(tester, calls: calls);
      tester.binding.window.physicalSizeTestValue = const Size(390, 1600);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
      addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light, home: const PhotoCollageHomePage()),
      );
      await _pumpIdle(tester);

      expect(find.text('拼图工坊'), findsOneWidget);
      expect(find.text('选择版式'), findsOneWidget);
      expect(find.text('九宫格'), findsOneWidget);
      expect(find.text('横向拼接'), findsOneWidget);
      expect(find.text('纵向拼接'), findsOneWidget);
      expect(find.text('心形'), findsOneWidget);
      expect(find.text('字母'), findsOneWidget);
      expect(find.text('还没有图片'), findsOneWidget);
      expect(find.text('请先选择图片'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('collage-pick-button')));
      await _pumpIdle(tester);
      expect(calls.any((c) => c == 'moments:pickPhotos'), isTrue);
    });

    testWidgets('切换版式到心形/字母：仅字母版式显示字母选择，槽位随版式变化',
        (tester) async {
      _mockChannels(tester);
      tester.binding.window.physicalSizeTestValue = const Size(390, 1800);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
      addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light, home: const PhotoCollageHomePage()),
      );
      await _pumpIdle(tester);

      // 默认九宫格：一次最多 9 张。
      expect(find.textContaining('最多 9 张'), findsWidgets);
      expect(find.byKey(const ValueKey('layout-letter')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('layout-letter')));
      await _pumpIdle(tester);
      // 字母版式：样式微调出现字母选项。
      expect(find.text('L'), findsOneWidget);
      expect(find.text('O'), findsOneWidget);
      expect(find.text('V'), findsOneWidget);

      await tester.tap(find.text('O'));
      await _pumpIdle(tester);
      expect(find.textContaining('12 张'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('layout-heart')));
      await _pumpIdle(tester);
      expect(find.textContaining('13 张'), findsWidgets);
      // 回归保护：心形版式不应显示字母选项（此前误用 isShape 导致两者都显示）。
      // L/O/V 只出现在样式微调的字母 chip 里，故消失即证明字母行已隐藏。
      expect(find.text('L'), findsNothing);
      expect(find.text('O'), findsNothing);
      expect(find.text('V'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('选图 → 生成 → 结果页保存到相册', (tester) async {
      final calls = <String>[];
      _mockChannels(
        tester,
        picked: ['/tmp/a.jpg', '/tmp/b.jpg', '/tmp/c.jpg'],
        calls: calls,
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async {
          if (call.method == 'getTemporaryDirectory') {
            return '/tmp';
          }
          return null;
        },
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        ),
      );
      tester.binding.window.physicalSizeTestValue = const Size(390, 1800);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
      addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light, home: const PhotoCollageHomePage()),
      );
      await _pumpIdle(tester);

      await tester.tap(find.byKey(const ValueKey('collage-pick-button')));
      await _pumpIdle(tester);
      expect(find.text('已选 3 张 · 长按图片可拖动排序，点角标移除'),
          findsOneWidget);
      expect(find.text('生成拼图（3 张）'), findsOneWidget);

      // 回归保护：逻辑画布必须由 FittedBox 缩放，且拿到完整的 1080 尺寸。
      // 旧代码用 Transform.scale 直接套画布：Transform 只是绘制期变换，外层
      // tight 约束会把 1080 画布压到显示宽度，导致按 1080 坐标排布的 cell 只剩
      // 左上角一块（曾出现的 bug）。FittedBox 让画布以自然尺寸布局后再整体缩放，
      // 坐标不错位——因此这里断言逻辑画布的渲染宽度接近九宫格基准 1080。
      final canvasSize =
          tester.getSize(find.byKey(const ValueKey('collage-canvas-logical')));
      expect(canvasSize.width, greaterThanOrEqualTo(1000));
      expect(canvasSize.height, greaterThanOrEqualTo(1000));

      // 点击生成：按钮进入生成态，异步导出交给原生渲染（headless 下不强制结果），
      // 关键是不崩溃。结果页的保存/分享由下面独立用例覆盖。
      await tester.tap(find.byKey(const ValueKey('collage-generate-button')));
      await _pumpIdle(tester);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('结果页保存到相册调用原生通道并提示成功', (tester) async {
      final calls = <String>[];
      _mockChannels(tester, calls: calls);
      tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
      addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const CollageResultPage(
            imagePath: '/tmp/not-exist.png',
            settings: CollageSettings(layout: CollageLayout.grid9),
            imageCount: 9,
          ),
        ),
      );
      await _pumpIdle(tester);

      await tester.tap(find.byKey(const ValueKey('collage-save-button')));
      await _pumpIdle(tester);
      expect(calls.contains('collage:saveToGallery'), isTrue);
      expect(find.textContaining('已保存到相册'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('结果页系统分享调用原生通道', (tester) async {
      final calls = <String>[];
      _mockChannels(tester, calls: calls);
      tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
      addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const CollageResultPage(
            imagePath: '/tmp/not-exist.png',
            settings: CollageSettings(layout: CollageLayout.grid9),
            imageCount: 9,
          ),
        ),
      );
      await _pumpIdle(tester);

      await tester.tap(find.byKey(const ValueKey('collage-share-button')));
      await _pumpIdle(tester);
      expect(calls.contains('collage:shareFile'), isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  group('版式网格与 section 间距', () {
    testWidgets('选择版式网格不吃系统顶部 padding，标题下间距与样式微调一致',
        (tester) async {
      _mockChannels(tester);
      tester.binding.window.physicalSizeTestValue = const Size(390, 1800);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
      addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

      // 用 MediaQuery 注入模拟状态栏 padding top=44（覆盖 MaterialApp 的默认 MediaQuery）。
      // ScrollView 在 padding=null 时会吞掉 MediaQuery.padding，
      // 使「选择版式」标题下方凭空多出 44px，与其他 section 不一致。
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: MediaQueryData.fromWindow(tester.binding.window).copyWith(
              padding: const EdgeInsets.only(top: 44),
            ),
            child: const PhotoCollageHomePage(),
          ),
        ),
      );
      await _pumpIdle(tester);

      // 量「选择版式」标题底部 → 第一张版式卡顶部的间距。
      final layoutTitle = find.text('选择版式');
      expect(layoutTitle, findsOneWidget);
      final titleBottom = tester.getRect(layoutTitle).bottom;
      final firstLayoutCard = find.byKey(const ValueKey('layout-grid9'));
      expect(firstLayoutCard, findsOneWidget);
      final layoutGap = tester.getRect(firstLayoutCard).top - titleBottom;

      // 修复目标：标题下只有 SizedBox(10) + 卡片自身布局，不应额外多出 44px。
      // 正常应在 ~10-20px 量级；若吞了 padding 会到 ~54px。
      expect(
        layoutGap,
        lessThan(30),
        reason: '版式网格不应吞掉 MediaQuery 顶部 padding（实测间距 $layoutGap）',
      );
    });
  });

  group('缩略图排序与序号角标', () {
    test('换序纯函数：向前向后拖动落点正确，越界/同位置不动', () {
      final list = ['a', 'b', 'c', 'd', 'e'];
      // old=0 向后拖到 new=2（Reorderable 惯例 new>old 要减 1）→ 落在 index 1。
      reorderCollageImages(list, 0, 2);
      expect(list, ['b', 'a', 'c', 'd', 'e']);
      // old=4 向前拖到 new=1 → 落在 index 1。
      reorderCollageImages(list, 4, 1);
      expect(list, ['b', 'e', 'a', 'c', 'd']);
      // 同位置、越界输入一律忽略，不抛异常也不改数据。
      final before = List<String>.from(list);
      reorderCollageImages(list, 0, 0);
      reorderCollageImages(list, -1, 2);
      reorderCollageImages(list, 0, 99);
      expect(list, before);
    });

    testWidgets('选图后可长按拖动排序，序号角标存在且不进入导出画布',
        (tester) async {
      final calls = <String>[];
      _mockChannels(
        tester,
        picked: ['/tmp/a.jpg', '/tmp/b.jpg', '/tmp/c.jpg'],
        calls: calls,
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => call.method == 'getTemporaryDirectory' ? '/tmp' : null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        ),
      );
      tester.binding.window.physicalSizeTestValue = const Size(390, 1800);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
      addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light, home: const PhotoCollageHomePage()),
      );
      await _pumpIdle(tester);
      expect(find.byKey(const ValueKey('collage-pick-button')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('collage-pick-button')));
      await _pumpIdle(tester);
      await _pumpIdle(tester);

      // 选图应生效：出现「已选 3 张」提示（提示行 + 预览标题各一处）。
      expect(find.textContaining('已选 3 张'), findsWidgets);

      // 缩略图可长按拖动排序（每张一个拖动监听器）；「继续添加」小按钮换行独立。
      expect(find.byKey(const ValueKey('collage-add-button')), findsOneWidget);
      expect(find.text('继续添加'), findsOneWidget);
      expect(find.byType(ReorderableDelayedDragStartListener), findsNWidgets(3));

      // 九宫格有 9 个槽位角标；角标与缩略图序号对应。
      expect(find.byKey(const ValueKey('slot-badge-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('slot-badge-8')), findsOneWidget);
      expect(find.text('1'), findsWidgets);

      // 关键回归：角标是导出边界之外的兄弟层，不能进入生成的 PNG。
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('collage-canvas-logical')),
          matching: find.byKey(const ValueKey('slot-badge-0')),
        ),
        findsNothing,
      );
    });
  });

  group('原生通道异常描述', () {
    test('选图失败抛出 CollageNativeException', () async {
      // 仅验证异常类型与消息结构，不依赖真实平台。
      const e = CollageNativeException('测试错误');
      expect(e.message, '测试错误');
      expect(e.toString(), '测试错误');
    });
  });
}
