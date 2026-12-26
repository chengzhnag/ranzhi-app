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
import 'package:ranzhi_app/features/moments/data/moments_sync.dart';
import 'package:ranzhi_app/features/sync/data/webdav_account.dart';
import 'package:ranzhi_app/features/travel_guides/data/guide_sync.dart';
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

  group('WebDAV 账号选择（三模块统一：默认第一个，可选不同服务）', () {
    testWidgets('无账号为空；默认第一个；各模块选择互不干扰；删除后回退第一个',
        (tester) async {
      _mockSecureStorage(tester);
      expect(await LoanSyncService.pickAccount(), isNull);

      await SecureStore.saveWebDavAccounts([_accA, _accB]);
      // 未做任何选择：三个模块都默认取第一个有效账号。
      expect((await LoanSyncService.pickAccount())?.id, 'dav-a');
      expect((await MomentsSyncService.pickAccount())?.id, 'dav-a');
      expect((await GuideSyncService.pickAccount())?.id, 'dav-a');

      // 借还账本选了第二个，另两个模块不受影响。
      await SecureStore.saveModuleWebDavAccountId(
        LoanSyncService.moduleKey,
        'dav-b',
      );
      expect((await LoanSyncService.pickAccount())?.id, 'dav-b');
      expect((await MomentsSyncService.pickAccount())?.id, 'dav-a');
      expect((await GuideSyncService.pickAccount())?.id, 'dav-a');

      // 时光记也选第二个，行迹攻略仍默认第一个。
      await SecureStore.saveModuleWebDavAccountId(
        MomentsSyncService.moduleKey,
        'dav-b',
      );
      expect((await MomentsSyncService.pickAccount())?.id, 'dav-b');
      expect((await GuideSyncService.pickAccount())?.id, 'dav-a');

      // 选中的服务被删除后，回退到第一个有效账号。
      await SecureStore.deleteWebDavAccount('dav-b');
      expect((await LoanSyncService.pickAccount())?.id, 'dav-a');
      expect((await MomentsSyncService.pickAccount())?.id, 'dav-a');
      expect(
        await SecureStore.readModuleWebDavAccountId(LoanSyncService.moduleKey),
        isNull,
      );
    });

    test('切换服务不沿用旧服务的同步基线', () async {
      final dir = await Directory.systemTemp.createTemp('loan_sync_state_');
      addTearDown(() => dir.delete(recursive: true));
      final store = await LoanStore.forDirectory(dir);

      final svcA = LoanSyncService(store: store, account: _accA);
      final stateFile = File('${store.rootDir.path}/sync_state.json');
      final dirA = LoanSyncService.remoteDirFor(_accA);
      await stateFile.writeAsString(
        jsonEncode(
          LoanSyncState(
            remoteKey: '${_accA.id}|$dirA',
            lastTime: 1000,
            uploadedFiles: const {'a.txt'},
          ).toJson(),
        ),
      );
      expect((await svcA.readState()).lastTime, 1000);
      expect((await svcA.readState()).uploadedFiles, contains('a.txt'));
      svcA.close();

      final svcB = LoanSyncService(store: store, account: _accB);
      expect((await svcB.readState()).lastTime, 0);
      expect((await svcB.readState()).uploadedFiles, isEmpty);
      svcB.close();
    });

    testWidgets('云端备份页展示备份/恢复与 Wi-Fi 自动备份开关，无管理账号', (tester) async {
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

      expect(find.text('云端备份'), findsOneWidget);
      expect(find.text('立即备份到云端'), findsOneWidget);
      expect(find.text('从云端恢复（补齐缺失）'), findsOneWidget);
      expect(find.text('Wi-Fi 下自动备份'), findsOneWidget);
      expect(find.text('管理账号'), findsNothing);
      expect(find.text('启用借还账本同步'), findsNothing);
      // 有多个服务时出现服务选择下拉。
      expect(find.byType(RzSelectField<String>), findsOneWidget);

      await tester.tap(find.byType(RzSelectField<String>));
      await settle();
      await tester.tap(find.text('家里 NAS').last);
      await settle();
      expect(
        await SecureStore.readModuleWebDavAccountId(LoanSyncService.moduleKey),
        'dav-b',
      );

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
      expect(enabledBg.color, isNot(AppTheme.surfaceAlt));
      expect(disabledBg.color, AppTheme.surfaceAlt);
      expect(enabledBg.color, isNot(disabledBg.color));
    });

    test('Wi-Fi 自动备份开关持久化', () async {
      final dir = await Directory.systemTemp.createTemp('loan_autobackup_');
      addTearDown(() => dir.delete(recursive: true));
      final store = await LoanStore.forDirectory(dir);
      expect(store.autoBackup, isFalse);
      await store.setAutoBackup(true);
      expect(store.autoBackup, isTrue);
      final reloaded = await LoanStore.forDirectory(dir);
      expect(reloaded.autoBackup, isTrue);
      await reloaded.setAutoBackup(false);
      expect(reloaded.autoBackup, isFalse);
    });

    testWidgets('主按钮可点态为纯白字，禁用态为灰底灰字', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const LoanPrimaryButton(label: '禁用的借款按钮'),
                LoanPrimaryButton(label: '保存借款', onPressed: () {}),
              ],
            ),
          ),
        ),
      );
      Text enabled = tester.widget<Text>(find.text('保存借款'));
      Text disabled = tester.widget<Text>(find.text('禁用的借款按钮'));
      expect(enabled.style?.color, Colors.white);
      expect(disabled.style?.color, AppTheme.faint);
      final box = tester.widget<DecoratedBox>(
        find.ancestor(
          of: find.text('禁用的借款按钮'),
          matching: find.byType(DecoratedBox),
        ).first,
      );
      expect((box.decoration as BoxDecoration).color, AppTheme.surfaceAlt);
    });

    testWidgets('主按钮支持图标与自定义高度，次级按钮支持通栏', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: const [
                LoanPrimaryButton(
                  label: '立即备份到云端',
                  icon: Icons.cloud_upload_outlined,
                  height: 48,
                  onPressed: null,
                ),
                LoanSecondaryButton(
                  label: '从云端恢复（补齐缺失）',
                  icon: Icons.cloud_download_outlined,
                  height: 46,
                  fullWidth: true,
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.cloud_upload_outlined), findsOneWidget);
      expect(find.byIcon(Icons.cloud_download_outlined), findsOneWidget);
      final primaryBox = tester.widget<DecoratedBox>(
        find.ancestor(
          of: find.text('立即备份到云端'),
          matching: find.byType(DecoratedBox),
        ).first,
      );
      expect(
        tester.widget<SizedBox>(
          find.ancestor(
            of: find.text('立即备份到云端'),
            matching: find.byType(SizedBox),
          ).first,
        ).height,
        48,
      );
      expect(primaryBox.decoration, isA<BoxDecoration>());
      final secondarySized = tester.widget<SizedBox>(
        find.ancestor(
          of: find.text('从云端恢复（补齐缺失）'),
          matching: find.byType(SizedBox),
        ).first,
      );
      expect(secondarySized.height, 46);
      expect(secondarySized.width, double.infinity);
    });

    test('往来人头像按姓名稳定配色，不同人可区分', () {
      expect(LoanAvatar.toneFor('张三'), LoanAvatar.toneFor('张三'));
      expect(LoanAvatar.toneFor('张三'), isNot(LoanAvatar.toneFor('妈妈')));
      expect(LoanAvatar.toneFor(''), isNotNull);
    });
  });
}
