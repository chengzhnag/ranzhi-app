import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:ranzhi_app/core/storage/secure_store.dart';
import 'package:ranzhi_app/core/storage/session.dart';
import 'package:ranzhi_app/core/storage/vault_database.dart';
import 'package:ranzhi_app/core/utils/app_lock_watcher.dart';
import 'package:ranzhi_app/core/utils/backup_io.dart';

void main() {
  const secureChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  Directory? tempDir;
  late PathProviderPlatform prevPathProvider;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('rz_backup_picker_');
    prevPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TempPathProvider(() => tempDir!.path);
    final box = <String, String>{};
    final messenger =
        TestWidgetsFlutterBinding.instance.defaultBinaryMessenger;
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
  });

  tearDown(() async {
    PathProviderPlatform.instance = prevPathProvider;
    await Session.lockVault();
    final messenger =
        TestWidgetsFlutterBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(secureChannel, null);
    if (tempDir != null && await tempDir!.exists()) {
      await tempDir!.delete(recursive: true);
    }
    TestWidgetsFlutterBinding.instance
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  test('系统文件选择器计数可嵌套且异常后必释放', () async {
    expect(SystemPickerGuard.isActive, isFalse);
    SystemPickerGuard.enter();
    SystemPickerGuard.enter();
    expect(SystemPickerGuard.isActive, isTrue);
    SystemPickerGuard.exit();
    expect(SystemPickerGuard.isActive, isTrue);
    SystemPickerGuard.exit();
    expect(SystemPickerGuard.isActive, isFalse);
    SystemPickerGuard.exit(); // 多调一次不应变成负数
    expect(SystemPickerGuard.isActive, isFalse);

    const channel = MethodChannel('com.ranzhi.app/backup');
    final messenger =
        TestWidgetsFlutterBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(SystemPickerGuard.isActive, isTrue);
      if (call.method == 'exportBackup') return 'content://backup.rzbak';
      if (call.method == 'importBackup') {
        throw PlatformException(code: 'CANCELLED');
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    expect(await BackupIo.exportBackup([1, 2, 3], 'test.rzbak'), isTrue);
    expect(SystemPickerGuard.isActive, isFalse);
    await expectLater(
      BackupIo.importBackup(),
      throwsA(isA<PlatformException>()),
    );
    expect(SystemPickerGuard.isActive, isFalse);
  });

  testWidgets('导出备份期间的系统文件界面不会触发自动锁定和跳首页', (tester) async {
    await SecureStore.saveAutoLockSeconds(0); // 立即锁定，最容易复现误锁
    await tester.runAsync(() => vaultDatabase.open('dummy-key'));
    Session.unlock('dummy-key', password: 'dummy-master');

    await tester.pumpWidget(AppLockWatcher(
      child: MaterialApp(
        navigatorKey: appNavigatorKey,
        navigatorObservers: [appRouteObserver],
        home: const Scaffold(body: Text('home')),
      ),
    ));
    appNavigatorKey.currentState!.push(MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'vault/backup'),
      builder: (_) => const Scaffold(body: Text('backup page')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('backup page'), findsOneWidget);

    // 模拟调起系统保存界面：paused 后耗时 2 秒再 resumed，期间 picker 仍在前台。
    SystemPickerGuard.enter();
    TestWidgetsFlutterBinding.instance
        .handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1200)));
    TestWidgetsFlutterBinding.instance
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(Session.dbKey, 'dummy-key');
    expect(vaultDatabase.isOpen, isTrue);
    expect(find.text('backup page'), findsOneWidget);
    SystemPickerGuard.exit();

    // 对照：真正切出 App 2 秒后回来，仍会按设置锁定并退回首页。
    TestWidgetsFlutterBinding.instance
        .handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1200)));
    TestWidgetsFlutterBinding.instance
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(Session.dbKey, isNull);
    expect(find.text('home'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _TempPathProvider extends PathProviderPlatform {
  final String Function() _path;

  _TempPathProvider(this._path);

  @override
  Future<String?> getApplicationDocumentsPath() async => _path();

  @override
  Future<String?> getTemporaryPath() async => _path();
}
