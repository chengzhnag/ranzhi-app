import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ranzhi_app/features/travel_guides/data/guide_models.dart';
import 'package:ranzhi_app/features/travel_guides/data/guide_store.dart';
import 'package:ranzhi_app/features/travel_guides/ui/guide_detail_page.dart';
import 'package:ranzhi_app/features/travel_guides/ui/guide_home_page.dart';
import 'package:ranzhi_app/features/travel_guides/ui/guide_image_preview_page.dart';
import 'package:ranzhi_app/features/travel_guides/ui/guide_paste_page.dart';
import 'package:ranzhi_app/features/travel_guides/ui/guide_sync_page.dart';
import 'package:ranzhi_app/shared/theme.dart';

void main() {
  test('划选文字默认拆成首行名称 + 其余描述', () {
    final two = deriveSectionFromSelection('西湖断桥\n早上人少，适合拍照。\n走一圈约 1 小时。');
    expect(two['name'], '西湖断桥');
    expect(two['description'], '早上人少，适合拍照。\n走一圈约 1 小时。');

    final singleLong = deriveSectionFromSelection(
      '这是一个特别特别长的地点名称需要被截成短一点的名称并且整段文字保留到描述里面去',
    );
    expect(singleLong['name']!.length, 24);
    expect(singleLong['description'], startsWith('这是一个特别特别长的地点名称'));
  });

  test('备份合并：补齐缺失攻略，较新版本覆盖，较旧版本忽略', () async {
    final store = TravelGuideStore.instance;
    await store.ensureLoaded();
    final local = await store.createGuide(
      title: '本地攻略',
      sections: [GuideSection(id: 'a', name: '旧地点', description: '')],
    );
    final report = await store.mergeBackup({
      'app': 'ranzhi-guides',
      'guides': [
        {
          'id': 'remote-added',
          'title': '云端新增',
          'sections': [
            {'id': 'r1', 'name': '云端地点', 'description': '描述'}
          ],
          'createdAt': 100,
          'updatedAt': 200,
        },
        {
          'id': local.id,
          'title': '云端更新标题',
          'sections': [
            {'id': 'a', 'name': '新地点', 'description': '新描述'}
          ],
          'createdAt': local.createdAt,
          'updatedAt': local.updatedAt + 1000,
        },
      ],
    });
    expect(report.guidesAdded, 1);
    expect(report.guidesUpdated, 1);
    expect(store.guideById(local.id)!.title, '云端更新标题');
    expect(store.guideById(local.id)!.sections.first.name, '新地点');

    // 较旧版本的备份不会覆盖本机较新的内容。
    final older = await store.mergeBackup({
      'app': 'ranzhi-guides',
      'guides': [
        {
          'id': local.id,
          'title': '旧备份标题',
          'sections': [],
          'createdAt': local.createdAt,
          'updatedAt': local.updatedAt - 1000,
        },
      ],
    });
    expect(older.guidesUpdated, 0);
    expect(store.guideById(local.id)!.title, '云端更新标题');

    await store.deleteGuide(local.id);
    await store.deleteGuide('remote-added');
  });

  testWidgets('粘贴原文划线拆节、移出原文并保存进攻略', (tester) async {
    tester.binding.window.physicalSizeTestValue = const Size(390, 844);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    final store = TravelGuideStore.instance;
    await store.ensureLoaded();

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: const GuidePastePage(),
    ));
    await tester.pump();

    // 定位原文输入框（第二个 TextField：第一个是攻略名称）。
    final textFields = find.byType(TextField);
    expect(textFields, findsNWidgets(2));
    final rawField = tester.widget<TextField>(textFields.at(1));
    const raw = '西湖断桥\n早上人少，适合拍照。\n\n灵隐寺\n安静，适合慢慢走。';
    await tester.enterText(textFields.at(1), raw);
    await tester.pump();

    // 模拟长按划线选中第一段（「西湖断桥」+ 描述）。
    final selectedEnd = raw.indexOf('\n\n灵隐寺');
    rawField.controller!.selection = TextSelection(
      baseOffset: 0,
      extentOffset: selectedEnd,
    );
    await tester.pump();

    final splitLabel = find.textContaining('拆成这一节（已选');
    expect(splitLabel, findsOneWidget);
    await tester.tap(splitLabel);
    await tester.pumpAndSettle();

    // 底部弹出拆节面板（不用离开粘贴页）：默认名称与描述已按选区带出。
    expect(find.text('拆出一节'), findsOneWidget);
    final sheetFields = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(TextField),
    );
    expect(sheetFields, findsNWidgets(2));
    expect(
      tester.widget<TextField>(sheetFields.at(0)).controller!.text,
      '西湖断桥',
    );
    expect(
      tester.widget<TextField>(sheetFields.at(1)).controller!.text,
      contains('早上人少'),
    );

    // 确认拆出 -> 面板关闭回到粘贴页：草稿里有 1 节，原文里该段已被移走。
    await tester.tap(find.text('拆出此节'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.textContaining('已拆出的节（1）'), findsOneWidget);
    expect(find.text('西湖断桥'), findsWidgets);
    final remainField = tester.widget<TextField>(find.byType(TextField).at(1));
    expect(remainField.controller!.text, contains('灵隐寺'));
    expect(remainField.controller!.text.contains('西湖断桥'), isFalse);

    // 保存（原文还有剩余文字，确认后仍然保存）-> 进入攻略详情页。
    await tester.tap(find.textContaining('保存攻略'));
    await tester.pumpAndSettle();
    expect(find.text('还有未拆出的文字'), findsOneWidget);
    await tester.tap(find.text('仍然保存'));
    await tester.pumpAndSettle();

    expect(store.guides.length, 1);
    final saved = store.guides.first;
    expect(saved.sections.length, 1);
    expect(saved.sections.first.name, '西湖断桥');
    expect(saved.sections.first.description, contains('早上人少'));
    expect(find.text(saved.title), findsWidgets);
    expect(find.textContaining('共 1 节'), findsWidgets);

    // 清掉测试写入的内存数据，避免影响其他测试。
    await store.deleteGuide(saved.id);
  });

  testWidgets('粘贴页有未保存内容时返回会先确认', (tester) async {
    tester.binding.window.physicalSizeTestValue = const Size(390, 844);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(ctx).push(
                MaterialPageRoute(builder: (_) => const GuidePastePage()),
              ),
              child: const Text('打开粘贴页'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开粘贴页'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(1), '还没拆的攻略原文');
    await tester.pump();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    expect(find.text('离开这次拆节？'), findsOneWidget);
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(find.text('粘贴攻略文本'), findsOneWidget);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('离开'));
    await tester.pumpAndSettle();
    expect(find.text('打开粘贴页'), findsOneWidget);
  });

  test('删除攻略后可通过 restoreGuide 原样恢复', () async {
    final store = TravelGuideStore.instance;
    await store.ensureLoaded();
    final guide = await store.createGuide(
      title: '待撤销的攻略',
      sections: [GuideSection(id: 'x1', name: '地点一', description: '说明')],
    );
    await store.deleteGuide(guide.id);
    expect(store.guideById(guide.id), isNull);

    await store.restoreGuide(guide);
    expect(store.guideById(guide.id), isNotNull);
    expect(store.guideById(guide.id)!.sections.first.name, '地点一');

    await store.deleteGuide(guide.id);
  });

  testWidgets('旅游攻略DIY 首页空态与新建按钮正常显示', (tester) async {
    tester.binding.window.physicalSizeTestValue = const Size(390, 844);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: const GuideHomePage(),
    ));
    await tester.pumpAndSettle();
    expect(find.text('旅游攻略DIY'), findsWidgets);
    expect(find.textContaining('新建攻略'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('攻略详情支持拖动排序，图片预览与云备份页正常渲染', (tester) async {
    tester.binding.window.physicalSizeTestValue = const Size(390, 844);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    final store = TravelGuideStore.instance;
    await store.ensureLoaded();
    final guide = await store.createGuide(
      title: '周末杭州',
      sections: [
        GuideSection(id: 's1', name: '西湖断桥', description: '早上人少'),
        GuideSection(id: 's2', name: '灵隐寺', description: '适合慢慢走'),
      ],
    );

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: GuideDetailPage(guideId: guide.id),
    ));
    await tester.pumpAndSettle();
    expect(find.text('周末杭州'), findsOneWidget);
    expect(find.textContaining('共 2 节'), findsOneWidget);
    expect(find.text('西湖断桥'), findsOneWidget);
    expect(find.text('灵隐寺'), findsOneWidget);

    // 触发排序回调：把第一节拖到末尾。
    final list = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    list.onReorder(0, 2);
    await tester.pumpAndSettle();
    expect(store.guideById(guide.id)!.sections.first.name, '灵隐寺');

    // 图片预览页正常显示标题、节内容和操作按钮。
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: GuideImagePreviewPage(guideId: guide.id),
    ));
    await tester.pumpAndSettle();
    expect(find.text('攻略图片预览'), findsOneWidget);
    expect(find.text('分享图片'), findsOneWidget);
    expect(find.text('另存为图片'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 云备份页在测试环境（无 WebDAV 账号）也能安全渲染。
    await tester.pumpWidget(const MaterialApp(
      home: GuideSyncPage(),
    ));
    await tester.pump();
    // 测试环境没有安全存储插件，等待加载超时后页面应回退到未配置账号状态。
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(find.text('云备份与恢复'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('还没有可用的 WebDAV 服务器'), findsOneWidget);
    expect(find.textContaining('本地备份文件'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await store.deleteGuide(guide.id);
  });
}
