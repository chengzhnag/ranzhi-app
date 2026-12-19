import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ranzhi_app/features/travel_guides/data/guide_models.dart';
import 'package:ranzhi_app/features/travel_guides/data/guide_store.dart';
import 'package:ranzhi_app/features/travel_guides/data/guide_text_exploder.dart';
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

  test('FileProvider 允许分享攻略导出图片的缓存目录', () {
    final xml =
        File('android/app/src/main/res/xml/file_paths.xml').readAsStringSync();
    expect(xml, contains('path="travel_guides_share/"'));
    expect(xml, contains('path="moments_share/"'));
  });

  test('原文爆炸分段：按行与句末标点切块，并支持移走选中块', () {
    const raw = '第一天：西湖\n西湖断桥\n早上人少，适合拍照，走一圈约 1 小时。\n\n灵隐寺\n安静，适合慢慢走。';
    final blocks = explodeGuideText(raw);
    expect(blocks.map((b) => b.text).toList(), [
      '第一天：西湖',
      '西湖断桥',
      '早上人少，适合拍照，走一圈约 1 小时。',
      '灵隐寺',
      '安静，适合慢慢走。',
    ]);

    final removed = removeGuideBlocks(raw, blocks.take(2));
    expect(removed.contains('西湖断桥'), isFalse);
    expect(removed, contains('早上人少，适合拍照，走一圈约 1 小时。'));
    expect(removed, contains('灵隐寺'));

    final two = explodeGuideText('第一天去西湖。第二天去灵隐寺！');
    expect(two.map((b) => b.text).toList(), ['第一天去西湖。', '第二天去灵隐寺！']);

    const longLine =
        '上午先到断桥残雪拍照，然后沿着白堤慢慢走到孤山，中午在楼外楼附近吃饭，下午去灵隐寺和飞来峰，傍晚回湖滨看日落，晚上逛河坊街吃小吃。';
    final longBlocks = explodeGuideText(longLine);
    expect(longBlocks.length, greaterThan(1));
    for (final b in longBlocks) {
      expect(b.text.length, lessThanOrEqualTo(40));
    }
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
    const raw = '西湖断桥\n早上人少，适合拍照。\n\n灵隐寺\n安静，适合慢慢走。';
    await tester.enterText(textFields.at(1), raw);
    await tester.pump();

    // 点「分段选择」后原文爆炸成小块，不再依赖长按划线。
    await tester.tap(find.text('分段选择，点选想去的一段'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget); // 只剩攻略名称输入框
    expect(find.text('西湖断桥'), findsOneWidget);
    expect(find.text('早上人少，适合拍照。'), findsOneWidget);
    expect(find.text('灵隐寺'), findsOneWidget);
    expect(find.textContaining('分成了 4 段'), findsOneWidget);

    // 点选两块文字（地点名 + 描述）。
    await tester.tap(find.text('西湖断桥'));
    await tester.pump();
    await tester.tap(find.text('早上人少，适合拍照。'));
    await tester.pump();
    expect(find.textContaining('已选 2 段'), findsOneWidget);
    final splitLabel = find.textContaining('拆成这一节（已选');
    expect(splitLabel, findsOneWidget);
    await tester.tap(splitLabel);
    await tester.pumpAndSettle();

    // 底部弹出拆节面板（不用离开粘贴页）：默认名称与描述已按所选小块带出。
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

    // 确认拆出 -> 面板关闭回到粘贴页：草稿里有 1 节，剩余文字仍以小块展示。
    await tester.tap(find.text('拆出此节'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.textContaining('已拆出的节（1）'), findsOneWidget);
    expect(find.text('西湖断桥'), findsOneWidget); // 只剩草稿卡片里的名称
    expect(find.text('灵隐寺'), findsOneWidget);
    expect(find.textContaining('分成了 2 段'), findsOneWidget);
    expect(find.text('安静，适合慢慢走。'), findsOneWidget);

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
