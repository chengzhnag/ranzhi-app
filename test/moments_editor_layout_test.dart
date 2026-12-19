import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ranzhi_app/features/moments/ui/moments_entry_editor_page.dart';
import 'package:ranzhi_app/shared/theme.dart';

void main() {
  testWidgets('编辑记录页缩略图为正方形，删除按钮完整位于缩略图内，加照片随列表滚动', (tester) async {
    tester.binding.window.physicalSizeTestValue = const Size(390, 844);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: const MomentsEntryEditorPage(
        themeId: 't1',
        initialPhotoPaths: ['/tmp/not-exist-1.jpg', '/tmp/not-exist-2.jpg'],
      ),
    ));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));

    // 所有 74×74 的缩略图 / 加照片方块实际渲染尺寸都应是正方形 74×74。
    final boxes = find.byWidgetPredicate(
      (w) => w is SizedBox && w.width == 74 && w.height == 74,
    );
    expect(boxes, findsNWidgets(3)); // 2 张缩略图 + 1 个加照片
    for (var i = 0; i < 3; i++) {
      final size = tester.getSize(boxes.at(i));
      expect(size, const Size(74, 74), reason: '第 $i 个方块应保持 74×74 正方形');
    }

    // 删除按钮完整落在缩略图范围内（不会被裁剪）。
    final closeIcons = find.byIcon(Icons.close_rounded);
    expect(closeIcons, findsNWidgets(2));
    final thumbRect = tester.getRect(boxes.at(0));
    final closeRect = tester.getRect(closeIcons.at(0));
    expect(closeRect.left >= thumbRect.left, isTrue);
    expect(closeRect.top >= thumbRect.top, isTrue);
    expect(closeRect.right <= thumbRect.right + 0.01, isTrue);
    expect(closeRect.bottom <= thumbRect.bottom + 0.01, isTrue);

    // 「加照片」与缩略图在同一个横向可滚动列表内（同一 ReorderableListView）。
    final listFinder = find.byType(ReorderableListView);
    expect(listFinder, findsOneWidget);
    expect(
      find.descendant(of: listFinder, matching: find.text('加照片')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: listFinder, matching: find.byIcon(Icons.close_rounded)),
      findsNWidgets(2),
    );
  });
}
