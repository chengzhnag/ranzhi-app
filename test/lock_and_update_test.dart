import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ranzhi_app/features/settings/data/app_update_service.dart';
import 'package:ranzhi_app/features/settings/ui/app_update_page.dart';
import 'package:ranzhi_app/features/settings/ui/app_update_prompt.dart';
import 'package:ranzhi_app/shared/theme.dart';
import 'package:ranzhi_app/core/utils/app_lock_watcher.dart';

void main() {
  testWidgets('更新弹窗在窄屏下完整展示且不溢出', (tester) async {
    tester.binding.window.physicalSizeTestValue = const Size(360, 640);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    const release = AppRelease(
      version: '1.7.2',
      tagName: 'v1.7.2',
      releaseUrl: 'https://github.com/chengzhnag/ranzhi-app/releases/tag/v1.7.2',
      publishedAt: '2026-12-19T05:00:50Z',
      apkUrl: 'https://example.com/a.apk',
      apkSize: 100,
      notes: [
        '修复已自动锁定密码库提示在非密码库页面也会出现的问题',
        '启动时自动检查 App 更新，有新版弹窗展示更新点并可直接跳转更新页',
        '优化长文本更新点的折行显示，测试第二条很长的更新说明是否能够正常换行不溢出',
        '版本号升级为 1.7.2',
      ],
    );

    bool? result;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                result = await showDialog<bool>(
                  context: ctx,
                  builder: (_) => const AppUpdateDialog(
                    currentVersion: '1.7.1',
                    release: release,
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('发现新版本'), findsOneWidget);
    expect(find.textContaining('v1.7.2'), findsWidgets);
    expect(find.text('立即更新'), findsOneWidget);
    expect(find.text('暂不更新'), findsOneWidget);
    // 弹窗卡片收窄、左右留白更多，不占满整屏。
    final card = find.descendant(
      of: find.byType(Dialog),
      matching: find.byWidgetPredicate(
        (w) => w is Material && w.type == MaterialType.card,
      ),
    );
    expect(tester.getRect(card).width, lessThan(300));
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('立即更新'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('路由观察者只把 vault/ 前缀路由视为密码库内', (tester) async {
    final observer = VaultRouteObserver();
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navKey,
      navigatorObservers: [observer],
      home: const Scaffold(body: Text('home')),
    ));
    expect(observer.isInVault, isFalse);

    navKey.currentState!.push(MaterialPageRoute(
      settings: const RouteSettings(name: 'vault/list'),
      builder: (_) => const Scaffold(body: Text('vault')),
    ));
    await tester.pumpAndSettle();
    expect(observer.isInVault, isTrue);

    // 叠在密码库页面上的对话框不影响判断
    showDialog<void>(
      context: navKey.currentState!.overlay!.context,
      builder: (_) => const AlertDialog(content: Text('dialog')),
    );
    await tester.pumpAndSettle();
    expect(observer.isInVault, isTrue);
    navKey.currentState!.pop();
    await tester.pumpAndSettle();

    navKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(observer.isInVault, isFalse);

    navKey.currentState!.push(MaterialPageRoute(
      settings: const RouteSettings(name: 'moments/home'),
      builder: (_) => const Scaffold(body: Text('moments')),
    ));
    await tester.pumpAndSettle();
    expect(observer.isInVault, isFalse);
  });

  testWidgets('更新页下载中可取消，取消后恢复可再次下载', (tester) async {
    // installHandler 会占用该通道的 Dart 侧 handler，先注册一次再挂 mock。
    AppUpdateService.installHandler();
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = MethodChannel('com.ranzhi.app/update');
    final gate = Completer<void>();
    bool cancelCalled = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'getVersion':
          return {'versionName': '1.0.0', 'versionCode': 1};
        case 'downloadApk':
          await gate.future;
          throw PlatformException(code: 'CANCELLED', message: '已取消下载');
        case 'cancelUpdateDownload':
          cancelCalled = true;
          if (!gate.isCompleted) gate.complete();
          return true;
        default:
          return null;
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    const release = AppRelease(
      version: '1.7.2',
      tagName: 'v1.7.2',
      releaseUrl: '',
      publishedAt: '',
      apkUrl: 'https://example.com/a.apk',
      apkSize: 100,
      notes: ['测试更新点'],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const AppUpdatePage(initialRelease: release),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('下载并安装更新'), findsOneWidget);

    await tester.tap(find.text('下载并安装更新'));
    // 下载中按钮含无限转圈动画，不能用 pumpAndSettle。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('取消下载'), findsOneWidget);

    await tester.tap(find.text('取消下载'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(cancelCalled, isTrue);
    expect(find.text('下载并安装更新'), findsOneWidget);
    // 主动取消不弹错误提示。
    expect(find.text('已取消下载'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('原生下载实现支持取消并清理连接', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/MainActivity.kt',
    ).readAsStringSync();
    expect(kt, contains('"cancelUpdateDownload"'));
    expect(kt, contains('updateCancelRequested'));
    expect(kt, contains('updateConn?.disconnect()'));
    expect(kt, contains('result.error("CANCELLED"'));
  });
}
