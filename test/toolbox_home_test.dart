import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranzhi_app/core/storage/secure_store.dart';
import 'package:ranzhi_app/features/sync/data/webdav_account.dart';
import 'package:ranzhi_app/features/toolbox_home/data/home_order_store.dart';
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
    expect(find.text('同一 Wi-Fi 扫码实时计分'), findsOneWidget);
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
    // 第四行：娱乐计分与其它模块同款半宽卡，占左格（与文件快传同列），右侧留白。
    final score = tester.getCenter(find.text('娱乐计分'));
    expect(score.dy > share.dy, isTrue);
    expect((score.dx - share.dx).abs() < 1, isTrue);
    expect(find.text('免安装'), findsNothing);
    expect(
      (tester.getTopLeft(find.text('文件快传')).dx -
              tester.getTopLeft(find.text('时光记')).dx)
          .abs() <
          1,
      isTrue,
    );
    expect(find.text('05'), findsOneWidget);
    expect(find.text('06'), findsOneWidget);
    expect(find.text('07'), findsOneWidget);
    expect(find.text('11'), findsOneWidget);
    expect(find.text('12'), findsNWidgets(2));
    expect(find.text('礼尚账本'), findsOneWidget);
    expect(find.text('Aura Notify'), findsWidgets);
    expect(find.text('08'), findsOneWidget);
    expect(find.text('排序'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('首页模块可调整顺序并恢复默认', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    const secureChannel =
        MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    final box = <String, String>{};
    messenger.setMockMethodCallHandler(secureChannel, (call) async {
      final args = call.arguments as Map<dynamic, dynamic>?;
      final key = args?['key'] as String?;
      switch (call.method) {
        case 'read':
          return key == null ? null : box[key];
        case 'write':
          if (key != null) box[key] = (args?['value'] ?? '').toString();
          return null;
        case 'delete':
          if (key != null) box.remove(key);
          return null;
        default:
          return null;
      }
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => throw PlatformException(code: 'unavailable'),
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.ranzhi.app/cast'),
      (call) async => true,
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(secureChannel, null);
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

    await HomeOrderStore.instance.reset();
    // 即便已配置密码库 WebDAV 同步与上次同步时间，首页也不该展示该模块状态。
    await SecureStore.saveWebDavAccounts([
      const WebDavAccount(
        id: 'dav-1',
        name: '测试云',
        serverUrl: 'https://dav.test/',
        username: 'u',
        password: 'p',
      ),
    ]);
    await SecureStore.saveVaultSyncBinding(
      const VaultSyncBinding(
        accountId: 'dav-1',
        directory: 'ranzhi',
        autoSync: false,
      ),
    );
    await SecureStore.saveSyncState('ranzhi/vault.db', 'etag-1');
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const ToolboxHomePage()),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('云同步'), findsNothing);
    expect(
      tester.getCenter(find.text('时光记')).dx,
      lessThan(tester.getCenter(find.text('行迹攻略')).dx),
    );

    await tester.tap(find.text('排序'));
    await tester.pumpAndSettle();
    expect(find.text('调整模块顺序'), findsOneWidget);
    await tester.tap(find.byTooltip('下移时光记'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();

    expect(HomeOrderStore.instance.order.first, 'guides');
    expect(box['home_module_order'], startsWith('guides,moments'));
    expect(
      tester.getCenter(find.text('行迹攻略')).dx,
      lessThan(tester.getCenter(find.text('时光记')).dx),
    );

    await tester.tap(find.text('排序'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(HomeOrderStore.instance.order.first, 'moments');
    expect(
      tester.getCenter(find.text('时光记')).dx,
      lessThan(tester.getCenter(find.text('行迹攻略')).dx),
    );

    // 长按整行并纵向拖动：不能再出现「必须横滑才能触发拖拽」的问题。
    await tester.tap(find.text('排序'));
    await tester.pumpAndSettle();
    final rowText = find.descendant(
      of: find.byType(ReorderableListView),
      matching: find.text('时光记'),
    );
    final gesture = await tester.startGesture(tester.getCenter(rowText));
    await tester.pump(const Duration(milliseconds: 650));
    await gesture.moveBy(const Offset(0, 130));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(HomeOrderStore.instance.order.first, isNot('moments'));
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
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
