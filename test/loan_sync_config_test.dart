import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranzhi_app/core/storage/secure_store.dart';
import 'package:ranzhi_app/features/loan_ledger/data/loan_store.dart';
import 'package:ranzhi_app/features/loan_ledger/data/loan_sync.dart';
import 'package:ranzhi_app/features/loan_ledger/ui/loan_sync_page.dart';
import 'package:ranzhi_app/features/loan_ledger/ui/loan_widgets.dart';
import 'package:ranzhi_app/features/sync/data/webdav_account.dart';
import 'package:ranzhi_app/shared/theme.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

const _secureChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

/// 测试里不发真实网络请求，仅构造 LoanSyncService 读取本地同步基线；
/// 用假 HttpClient 避免在 FakeAsync 下创建真实 HttpClient 卡住。
class _FakeHttpClient implements HttpClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _FakeHttpClient();
}

Map<String, String> _mockSecureStorage(WidgetTester tester) {
  final box = <String, String>{};
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    _secureChannel,
    (call) async {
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
    },
  );
  addTearDown(() {
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(_secureChannel, null);
  });
  return box;
}

const _accA = WebDavAccount(
  id: 'dav-a',
  name: '坚果云',
  serverUrl: 'https://dav.jianguoyun.com/dav/',
  username: 'a@example.com',
  password: 'secret-a',
);

const _accB = WebDavAccount(
  id: 'dav-b',
  name: '家里 NAS',
  serverUrl: 'https://nas.local/dav/',
  username: 'b@example.com',
  password: 'secret-b',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = _FakeHttpOverrides());
  tearDownAll(() => HttpOverrides.global = null);

  group('WebDAV 手动开启与选服务', () {
    testWidgets('绑定序列化与默认关闭语义', (tester) async {
      final box = _mockSecureStorage(tester);
      expect(await SecureStore.readLoanSyncBinding(), isNull);
      expect(await LoanSyncService.resolveAccount(), isNull);

      await SecureStore.saveWebDavAccounts([_accA, _accB]);
      // 未开启时，即使存在有效账号也不会自动套用第一个。
      await SecureStore.saveLoanSyncBinding(
        const LoanSyncBinding(accountId: 'dav-a', enabled: false),
      );
      expect(await LoanSyncService.resolveAccount(), isNull);

      // 打开开关并选定服务后，解析出该服务。
      await SecureStore.saveLoanSyncBinding(
        const LoanSyncBinding(accountId: 'dav-b', enabled: true),
      );
      expect((await LoanSyncService.resolveAccount())?.id, 'dav-b');

      // 绑定账号被删除后不再返回其它账号。
      await SecureStore.deleteWebDavAccount('dav-b');
      expect(await SecureStore.readLoanSyncBinding(), isNull);
      expect(await LoanSyncService.resolveAccount(), isNull);
      expect(box.containsKey('loan_sync_binding'), isFalse);
    });

    test('切换服务不沿用旧服务的同步基线', () async {
      final dir = await Directory.systemTemp.createTemp('loan_sync_state_');
      addTearDown(() => dir.delete(recursive: true));
      final store = await LoanStore.forDirectory(dir);

      final svcA = LoanSyncService(store: store, account: _accA);
      await svcA.readState();
      // 模拟上次同步基线写入。
      final stateFile = File('${store.rootDir.path}/sync_state.json');
      await stateFile.writeAsString(
        jsonEncode(
          const LoanSyncState(
            accountId: 'dav-a',
            lastEtag: '"etag-a"',
            lastSyncAt: 1000,
          ).toJson(),
        ),
      );
      expect((await svcA.readState()).lastEtag, '"etag-a"');
      svcA.close();

      final svcB = LoanSyncService(store: store, account: _accB);
      expect((await svcB.readState()).lastEtag, isNull);
      expect((await svcB.readState()).lastSyncAt, 0);
      svcB.close();
    });

    testWidgets('同步页默认关闭，打开后可选择不同服务并记住', (tester) async {
      _mockSecureStorage(tester);
      final dir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('loan_sync_page_'),
      ) as Directory;
      addTearDown(() => dir.delete(recursive: true));
      final store = await tester.runAsync(
        () => LoanStore.forDirectory(dir),
      ) as LoanStore;
      await SecureStore.saveWebDavAccounts([_accA, _accB]);

      tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
      addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

      Future<void> settle() async {
        // _load 内部要读本地同步基线文件，FakeAsync 下需切到真实 zone 让 IO 完成。
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
      }
      await tester.pumpWidget(
        MaterialApp(home: LoanSyncPage(store: store)),
      );
      await settle();

      expect(find.text('启用借还账本同步'), findsOneWidget);
      expect(find.text('立即同步'), findsNothing);
      expect(find.byType(RzSelectField<String>), findsNothing);

      // 打开开关：出现服务选择与同步操作。
      await tester.tap(find.byType(Switch));
      await settle();
      expect(find.byType(RzSelectField<String>), findsOneWidget);
      expect(find.text('立即同步'), findsOneWidget);
      expect((await SecureStore.readLoanSyncBinding())?.enabled, isTrue);

      // 切换到第二个服务，绑定随之更新。
      await tester.tap(find.byType(RzSelectField<String>));
      await settle();
      await tester.tap(find.text('家里 NAS').last);
      await settle();
      expect((await SecureStore.readLoanSyncBinding())?.accountId, 'dav-b');

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('次级按钮可点击态与禁用态视觉区分明显', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const LoanSecondaryButton(
                  icon: Icons.cloud_sync_outlined,
                  label: '禁用的按钮',
                ),
                LoanSecondaryButton(
                  icon: Icons.cloud_sync_outlined,
                  label: '启用的按钮',
                  onPressed: () {},
                ),
              ],
            ),
          ),
        ),
      );
      Material enabledBg = tester.widget<Material>(
        find.ancestor(
          of: find.text('启用的按钮'),
          matching: find.byType(Material),
        ).first,
      );
      Material disabledBg = tester.widget<Material>(
        find.ancestor(
          of: find.text('禁用的按钮'),
          matching: find.byType(Material),
        ).first,
      );
      // 可点击按钮有主色浅底，禁用按钮为中性灰底。
      expect(enabledBg.color, isNot(AppTheme.surfaceAlt));
      expect(disabledBg.color, AppTheme.surfaceAlt);
      expect(enabledBg.color, isNot(disabledBg.color));
    });
  });
}
