import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:ranzhi_app/core/storage/secure_store.dart';
import 'package:ranzhi_app/core/storage/session.dart';
import 'package:ranzhi_app/core/storage/vault_database.dart';
import 'package:ranzhi_app/core/utils/app_lock_watcher.dart';
import 'package:ranzhi_app/features/toolbox_home/ui/toolbox_home_page.dart';
import 'package:ranzhi_app/shared/theme.dart';

void main() {
  const secureChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');

  Directory? tempDir;
  late PathProviderPlatform prevPathProvider;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('rz_exit_lock_');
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
        case 'deleteAll':
          box.clear();
          return null;
        case 'readAll':
          return Map<String, String>.from(box);
        default:
          return null;
      }
    });
    messenger.setMockMethodCallHandler(pathChannel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return tempDir!.path;
      }
      if (call.method == 'getTemporaryDirectory') {
        return tempDir!.path;
      }
      throw PlatformException(code: 'unavailable');
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.ranzhi.app/cast'),
      (call) async => true,
    );
  });

  tearDown(() async {
    PathProviderPlatform.instance = prevPathProvider;
    await Session.lockVault();
    final messenger =
        TestWidgetsFlutterBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(secureChannel, null);
    messenger.setMockMethodCallHandler(pathChannel, null);
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.ranzhi.app/cast'),
      null,
    );
    if (tempDir != null && await tempDir!.exists()) {
      await tempDir!.delete(recursive: true);
    }
  });

  test('解锁与锁定都会递增会话代次，旧代次不会误锁新会话', () async {
    final before = Session.epoch;
    Session.unlock('key-a', password: 'pwd');
    expect(Session.dbKey, 'key-a');
    expect(Session.masterPassword, 'pwd');
    expect(Session.epoch, before + 1);

    final oldEpoch = Session.epoch;
    // 模拟期间用户重新解锁（同主密码派生出相同 key）。
    Session.unlock('key-a', password: 'pwd');
    expect(await Session.lockIfSameEpoch(oldEpoch), isFalse);
    expect(Session.dbKey, 'key-a');

    expect(await Session.lockIfSameEpoch(Session.epoch), isTrue);
    expect(Session.dbKey, isNull);
    expect(Session.masterPassword, isNull);
    expect(Session.epoch, before + 3);
  });

  testWidgets('退出密码库模块立即锁定，再次进入需重新解锁', (tester) async {
    tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    const master = 'Vault-Master-123!';
    await SecureStore.setupMaster(master);
    final key = await SecureStore.verifyMaster(master);
    expect(key, isNotNull);
    // 文件 IO 必须放在 runAsync，避免 FakeAsync 中挂起。
    await tester.runAsync(() => vaultDatabase.open(key!));
    Session.unlock(key!, password: master);

    await tester.pumpWidget(MaterialApp(
      navigatorKey: appNavigatorKey,
      navigatorObservers: [appRouteObserver],
      theme: AppTheme.light,
      home: const ToolboxHomePage(),
    ));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(Session.dbKey, key);
    expect(vaultDatabase.isOpen, isTrue);

    // 模拟从首页进入密码库列表（带 vault/ 路由名）。
    appNavigatorKey.currentState!.push(MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'vault/list'),
      builder: (_) => const Scaffold(body: Text('vault list content')),
    ));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(appRouteObserver.isInVault, isTrue);

    // 退出密码库回到首页：应立即锁定并清空内存密钥。
    appNavigatorKey.currentState!.pop();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(appRouteObserver.isInVault, isFalse);
    expect(Session.dbKey, isNull);
    expect(Session.masterPassword, isNull);
    expect(vaultDatabase.isOpen, isFalse);

    // 再次点密码库卡片：进入解锁页，而不是直通列表。
    await tester.tap(find.text('密码库'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('解锁密码库'), findsOneWidget);
    expect(find.text('设置主密码'), findsNothing);
    expect(find.text('vault list content'), findsNothing);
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
