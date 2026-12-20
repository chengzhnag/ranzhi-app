import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranzhi_app/features/toolbox_home/ui/toolbox_home_page.dart';
import 'package:ranzhi_app/shared/theme.dart';

void main() {
  testWidgets('工具箱首页展示全部七个模块且不再出现即将上线', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => throw PlatformException(code: 'unavailable'),
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.ranzhi.app/cast'),
      (call) async => true,
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.ranzhi.app/cast'),
        null,
      );
    });

    tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const ToolboxHomePage()),
    );
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('然之'), findsOneWidget);
    expect(find.text('全部模块'), findsOneWidget);
    expect(find.text('时光记'), findsOneWidget);
    expect(find.text('行迹攻略'), findsOneWidget);
    expect(find.text('投屏排播'), findsOneWidget);
    expect(find.text('密码库'), findsOneWidget);
    expect(find.text('文件快传'), findsOneWidget);
    expect(find.text('拼图工坊'), findsOneWidget);
    expect(find.text('娱乐计分'), findsOneWidget);
    expect(find.text('同一 Wi-Fi 开玩'), findsOneWidget);
    expect(find.text('扫码进网页 · 实时同步'), findsOneWidget);
    expect(find.text('多图拼接，九宫格长图'), findsOneWidget);
    expect(find.text('选文件开服务，局域网下载'), findsOneWidget);
    expect(find.text('本地加密，点开查看'), findsOneWidget);
    expect(find.text('条记录'), findsOneWidget);
    expect(find.text('未解锁'), findsNothing);
    expect(find.text('即将上线'), findsNothing);
    expect(find.text('已上线'), findsNothing);
    // 首页不再有右上角锁定按钮与「点一下直接进入」提示。
    expect(find.text('点一下直接进入'), findsNothing);
    expect(find.byTooltip('锁定密码库'), findsNothing);
    expect(find.byIcon(Icons.lock_outline_rounded), findsNothing);

    // 模块按两列网格排列：每行两个，第三行为「文件快传」+「拼图工坊」。
    final moments = tester.getCenter(find.text('时光记'));
    final guides = tester.getCenter(find.text('行迹攻略'));
    final cast = tester.getCenter(find.text('投屏排播'));
    final vault = tester.getCenter(find.text('密码库'));
    final share = tester.getCenter(find.text('文件快传'));
    final collage = tester.getCenter(find.text('拼图工坊'));
    expect((moments.dy - guides.dy).abs() < 1, isTrue);
    expect((cast.dy - vault.dy).abs() < 1, isTrue);
    expect(cast.dy > moments.dy, isTrue);
    expect(share.dy > cast.dy, isTrue);
    expect((share.dy - collage.dy).abs() < 1, isTrue);
    expect(share.dx < collage.dx, isTrue);
    expect(moments.dx < guides.dx, isTrue);
    expect(cast.dx < vault.dx, isTrue);
    // 第四行：娱乐计分 + 玩法提示卡，与其它模块同款两列网格。
    final score = tester.getCenter(find.text('娱乐计分'));
    final scoreTip = tester.getCenter(find.text('同一 Wi-Fi 开玩'));
    expect(score.dy > share.dy, isTrue);
    expect((score.dy - scoreTip.dy).abs() < 1, isTrue);
    expect(score.dx < scoreTip.dx, isTrue);
    expect(
      (tester.getTopLeft(find.text('文件快传')).dx -
              tester.getTopLeft(find.text('时光记')).dx)
          .abs() <
          1,
      isTrue,
    );
    expect(find.text('05'), findsOneWidget);
    expect(find.text('06'), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  test('启动图标使用品牌资源名，避免系统沿用旧缓存图标', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:icon="@mipmap/ic_launcher_ranzhi"'));
    expect(
      manifest,
      contains('android:roundIcon="@mipmap/ic_launcher_ranzhi_round"'),
    );
    for (final d in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      expect(
        File('android/app/src/main/res/mipmap-$d/ic_launcher_ranzhi.png')
            .existsSync(),
        isTrue,
      );
      expect(
        File('android/app/src/main/res/mipmap-$d/ic_launcher_ranzhi_round.png')
            .existsSync(),
        isTrue,
      );
      expect(
        File(
          'android/app/src/main/res/mipmap-$d/ic_launcher_ranzhi_foreground.png',
        ).existsSync(),
        isTrue,
      );
    }
    final adaptive = File(
      'android/app/src/main/res/mipmap-anydpi-v26/ic_launcher_ranzhi.xml',
    ).readAsStringSync();
    expect(adaptive, contains('@mipmap/ic_launcher_ranzhi_foreground'));
  });
}
