import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranzhi_app/features/harmony_ledger/data/harmony_api.dart';
import 'package:ranzhi_app/features/harmony_ledger/data/harmony_models.dart';
import 'package:ranzhi_app/features/harmony_ledger/data/harmony_store.dart';
import 'package:ranzhi_app/features/harmony_ledger/ui/harmony_charts.dart';
import 'package:ranzhi_app/features/harmony_ledger/ui/harmony_contact_detail_page.dart';
import 'package:ranzhi_app/features/harmony_ledger/ui/harmony_families_page.dart';
import 'package:ranzhi_app/features/harmony_ledger/ui/harmony_home_page.dart';
import 'package:ranzhi_app/features/harmony_ledger/ui/harmony_ledger_export_page.dart';
import 'package:ranzhi_app/features/harmony_ledger/ui/harmony_ledgers_page.dart';
import 'package:ranzhi_app/features/harmony_ledger/ui/harmony_main_page.dart';
import 'package:ranzhi_app/features/harmony_ledger/ui/harmony_record_editor_page.dart';
import 'package:ranzhi_app/features/harmony_ledger/ui/harmony_settings_page.dart';
import 'package:ranzhi_app/features/harmony_ledger/ui/harmony_setup_page.dart';
import 'package:ranzhi_app/features/harmony_ledger/ui/harmony_stats_page.dart';
import 'package:ranzhi_app/features/harmony_ledger/ui/harmony_timeline_page.dart';
import 'package:ranzhi_app/features/toolbox_home/data/home_order_store.dart';
import 'package:ranzhi_app/features/toolbox_home/ui/toolbox_home_page.dart';
import 'package:ranzhi_app/shared/theme.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 在 flutter_test 的 HttpClient 拦截之外创建真实客户端，用于本地回环模拟服务。
class _RealHttpOverrides extends HttpOverrides {
  @override
  // ignore: unnecessary_overrides
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context);
}

void main() {
  tearDown(() {
    HarmonyStore.apiFactory = null;
  });

  group('礼尚账本数据模型', () {
    test('正确解析登录会话与 JWT', () {
      final session = HarmonySession.fromJson(<String, dynamic>{
        'id': 'u-1',
        'name': '张三',
        'email': 'z@example.com',
        'activeFamilyId': 'f-1',
        'familyIds': ['f-1', 'f-2'],
        'token': 'jwt-abc',
      });
      expect(session.id, 'u-1');
      expect(session.name, '张三');
      expect(session.activeFamilyId, 'f-1');
      expect(session.familyIds, ['f-1', 'f-2']);
      expect(session.token, 'jwt-abc');
      expect(session.toJson()['email'], 'z@example.com');
    });

    test('解析毫秒时间戳、summary、detailed 统计', () {
      final ts = DateTime(2026, 12, 25, 10, 30).millisecondsSinceEpoch;
      final record = HarmonyRecord.fromJson(<String, dynamic>{
        'id': 'r-1',
        'familyId': 'f-1',
        'type': 'receive',
        'amount': 600.5,
        'personName': '王五',
        'eventType': 'wedding',
        'description': '新婚贺礼',
        'timestamp': ts,
      });
      expect(record.type, HarmonyType.receive);
      expect(record.type.label, '收到');
      expect(record.amount, 600.5);
      expect(record.dateTime, DateTime(2026, 12, 25, 10, 30));
      expect(record.dateText, '2026-12-25');
      expect(record.monthKey, '2026-12');
      expect(record.ledger, isNull);

      final summary = HarmonySummary.fromJson(<String, dynamic>{
        'totalGiven': 10000,
        'totalReceived': 25000,
        'netBalance': 15000,
      });
      expect(summary.totalReceived, 25000);
      expect(formatHarmonySigned(summary.netBalance), '+¥15000');
      expect(formatHarmonyAmount(600.5), '¥600.50');
      expect(formatHarmonyAmount(600), '¥600');
      expect(formatHarmonyFlow(600, HarmonyType.receive), '+¥600');
      expect(formatHarmonyFlow(600, HarmonyType.give), '-¥600');

      final detailed = HarmonyDetailedStats.fromJson(<String, dynamic>{
        'monthlyTrends': [
          <String, dynamic>{'month': '2026-12', 'give': 3000, 'receive': 8000},
        ],
        'categoryDistribution': [
          <String, dynamic>{'name': 'wedding', 'value': 15000},
        ],
        'topEventType': 'wedding',
        'maxAmount': 5000,
        'netBalance': 15000,
      });
      expect(detailed.monthlyTrends.length, 1);
      expect(detailed.categoryDistribution.first.label, '结婚');
      expect(detailed.topEventType, 'wedding');
      expect(detailed.maxAmount, 5000);
    });

    test('10 种事项类型与后端字符串一一对应', () {
      expect(harmonyEvents.length, 10);
      expect(harmonyEvents.map((e) => e.key), containsAll([
            'wedding',
            'birthday',
            'graduation',
            'baby',
            'first_birthday',
            'festival',
            'moving',
            'visit',
            'funeral',
            'other',
          ]));
      expect(harmonyEventLabel('first_birthday'), '周岁');
      expect(harmonyEventLabel('unknown'), 'unknown');
      expect(HarmonyTypeX.fromApi('give'), HarmonyType.give);
      expect(HarmonyTypeX.fromApi('receive'), HarmonyType.receive);
    });

    test('礼簿与联系人解析正确', () {
      final ledger = HarmonyLedger.fromJson(<String, dynamic>{
        'id': 'l-1',
        'familyId': 'f-1',
        'title': '表哥婚礼',
        'date': 1711000000000,
        'description': '婚礼',
        'totalGiven': 5000,
        'totalReceived': 15000,
      });
      expect(ledger.title, '表哥婚礼');
      expect(ledger.dateText, formatHarmonyDate(ledger.dateTime));
      expect(ledger.toCreateBody('f-1')['familyId'], 'f-1');

      final contact = HarmonyContact.fromJson(<String, dynamic>{
        'id': 'c-1',
        'familyId': 'f-1',
        'name': '王五',
        'remarks': '表哥',
        'updatedAt': 1712000000000,
      });
      expect(contact.name, '王五');
      expect(contact.remarks, '表哥');
    });
  });

  group('礼尚账本 API 配置', () {
    test('地址规范化自动补 https 并去尾部斜杠', () {
      expect(
        HarmonyApi.normalizeBaseUrl('  ledge.952737.xyz///  '),
        'https://ledge.952737.xyz',
      );
      expect(
        HarmonyApi.normalizeBaseUrl('http://127.0.0.1:8787/'),
        'http://127.0.0.1:8787',
      );
    });

    test('空地址或非法协议给出可读提示', () {
      expect(
        () => HarmonyApi.normalizeBaseUrl('   '),
        throwsA(isA<HarmonyApiException>()
            .having((e) => e.message, 'message', contains('请输入礼尚服务地址'))),
      );
      expect(
        () => HarmonyApi.normalizeBaseUrl('ftp://example.com'),
        throwsA(isA<HarmonyApiException>()
            .having((e) => e.message, 'message', contains('只支持 http 或 https'))),
      );
    });
  });

  group('礼尚账本 API 全流程（本地模拟服务）', () {
    test('健康检查、登录、概览、记一笔、礼簿、联系人、401', () async {
      await HttpOverrides.runZoned(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final base = 'http://127.0.0.1:${server.port}';
        const jwt = 'harmony-test-jwt';
        final records = <String, Map<String, dynamic>>{};
        final ledgers = <String, Map<String, dynamic>>{};
        final contacts = <String, Map<String, dynamic>>{
          'c-1': <String, dynamic>{
            'id': 'c-1',
            'familyId': 'f-1',
            'name': '王五',
            'remarks': '表哥',
            'updatedAt': 1712000000000,
          },
        };
        int seq = 1;

        server.listen((req) async {
          final raw = await utf8.decoder.bind(req).join();
          final body = raw.isEmpty ? <String, dynamic>{} : jsonDecode(raw);
          final q = req.uri.queryParameters;
          final authorized =
              req.headers.value('authorization') == 'Bearer $jwt';
          dynamic data;
          String? error;
          int status = 200;

          if (req.uri.path == '/api/health') {
            data = <String, dynamic>{'status': 'healthy'};
          } else if (!authorized &&
              req.uri.path != '/api/auth/login' &&
              req.uri.path != '/api/auth/register') {
            status = 401;
            error = 'Unauthorized';
          } else if (req.method == 'POST' && req.uri.path == '/api/auth/login') {
            if (body['email'] == 'a@b.com' && body['password'] == 'secret') {
              data = <String, dynamic>{
                'id': 'u-1',
                'name': '张三',
                'email': 'a@b.com',
                'activeFamilyId': 'f-1',
                'familyIds': ['f-1'],
                'token': jwt,
              };
            } else {
              status = 400;
              error = 'Invalid email or password';
            }
          } else if (req.method == 'POST' &&
              req.uri.path == '/api/auth/register') {
            data = <String, dynamic>{
              'id': 'u-new',
              'name': body['name'],
              'email': body['email'],
              'activeFamilyId': 'f-1',
              'familyIds': ['f-1'],
              'token': jwt,
            };
          } else if (req.method == 'GET' &&
              req.uri.path == '/api/stats/summary') {
            final given = records.values
                .where((r) => r['type'] == 'give')
                .fold<double>(0, (s, r) => s + (r['amount'] as num).toDouble());
            final received = records.values
                .where((r) => r['type'] == 'receive')
                .fold<double>(0, (s, r) => s + (r['amount'] as num).toDouble());
            data = <String, dynamic>{
              'totalGiven': given,
              'totalReceived': received,
              'netBalance': received - given,
            };
          } else if (req.method == 'GET' &&
              req.uri.path == '/api/stats/detailed') {
            data = <String, dynamic>{
              'monthlyTrends': [
                <String, dynamic>{'month': '2026-12', 'give': 600, 'receive': 1000},
              ],
              'categoryDistribution': [
                <String, dynamic>{'name': 'wedding', 'value': 1600},
              ],
              'topEventType': 'wedding',
              'maxAmount': 1000,
              'netBalance': 400,
            };
          } else if (req.method == 'GET' &&
              req.uri.path == '/api/stats/reminders') {
            data = ledgers.values.take(5).toList();
          } else if (req.method == 'GET' &&
              req.uri.path == '/api/records/timeline') {
            final list = records.values.toList()
              ..sort((a, b) => (b['timestamp'] as int)
                  .compareTo(a['timestamp'] as int));
            data = <String, dynamic>{
              'records': list,
              'total': list.length,
              'page': 1,
              'limit': 30,
              'totalPages': 1,
            };
          } else if (req.method == 'GET' &&
              req.uri.path == '/api/records') {
            var list = records.values.toList()
              ..sort((a, b) => (b['timestamp'] as int)
                  .compareTo(a['timestamp'] as int));
            if (q['query'] != null && q['query']!.isNotEmpty) {
              list = list
                  .where((r) => (r['personName'] as String).contains(q['query']!))
                  .toList();
            }
            if (q['type'] != null) {
              list = list.where((r) => r['type'] == q['type']).toList();
            }
            data = <String, dynamic>{
              'records': list,
              'total': list.length,
              'page': 1,
              'limit': 30,
              'totalPages': 1,
            };
          } else if (req.method == 'POST' && req.uri.path == '/api/records') {
            final id = 'r-${seq++}';
            final rec = Map<String, dynamic>.from(body)
              ..['id'] = id
              ..['timestamp'] = body['timestamp'] ?? 1712000000000;
            records[id] = rec;
            data = <String, dynamic>{'id': id};
          } else if (req.method == 'PATCH' &&
              req.uri.path.startsWith('/api/records/')) {
            final id = req.uri.path.split('/').last;
            records[id]?.addAll(Map<String, dynamic>.from(body));
            data = true;
          } else if (req.method == 'DELETE' &&
              req.uri.path.startsWith('/api/records/')) {
            records.remove(req.uri.path.split('/').last);
            data = true;
          } else if (req.method == 'GET' && req.uri.path == '/api/ledgers') {
            data = ledgers.values.toList();
          } else if (req.method == 'POST' && req.uri.path == '/api/ledgers') {
            final id = 'l-${seq++}';
            ledgers[id] = Map<String, dynamic>.from(body)
              ..['id'] = id
              ..['totalGiven'] = 0
              ..['totalReceived'] = 0;
            data = <String, dynamic>{'id': id};
          } else if (req.method == 'PATCH' &&
              req.uri.path.startsWith('/api/ledgers/')) {
            ledgers[req.uri.path.split('/').last]
                ?.addAll(Map<String, dynamic>.from(body));
            data = true;
          } else if (req.method == 'DELETE' &&
              req.uri.path.startsWith('/api/ledgers/')) {
            ledgers.remove(req.uri.path.split('/').last);
            data = true;
          } else if (req.method == 'GET' &&
              req.uri.path == '/api/contacts/search') {
            var list = contacts.values.toList();
            if (q['q'] != null && q['q']!.isNotEmpty) {
              list = list
                  .where((c) => (c['name'] as String).contains(q['q']!))
                  .toList();
            }
            data = list;
          } else if (req.method == 'POST' && req.uri.path == '/api/contacts') {
            final id = 'c-${seq++}';
            contacts[id] = Map<String, dynamic>.from(body)..['id'] = id;
            data = <String, dynamic>{'id': id};
          } else if (req.method == 'GET' &&
              req.uri.path.startsWith('/api/records/by-contact/')) {
            final cid = req.uri.path.split('/').last;
            data = records.values
                .where((r) => r['contactId'] == cid)
                .toList();
          } else {
            status = 404;
            error = 'Not found: ${req.method} ${req.uri.path}';
          }

          req.response.statusCode = status;
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode(<String, dynamic>{
            'success': status >= 200 && status < 300,
            'data': data,
            'error': error,
          }));
          await req.response.close();
        });

        final api = HarmonyApi(baseUrl: base);
        addTearDown(api.close);

        await api.probe();
        await expectLater(
          api.login(email: 'a@b.com', password: 'wrong'),
          throwsA(isA<HarmonyApiException>()
              .having((e) => e.message, 'message', contains('Invalid email'))),
        );

        final session = await api.login(email: 'a@b.com', password: 'secret');
        expect(session.token, jwt);
        expect(session.activeFamilyId, 'f-1');

        final authed = HarmonyApi(baseUrl: base, token: session.token);
        addTearDown(authed.close);

        final summary = await authed.fetchSummary(session.activeFamilyId);
        expect(summary.netBalance, 0);

        final ledgerId = await authed.createLedger(HarmonyLedger(
          id: '',
          familyId: session.activeFamilyId,
          title: '表哥婚礼',
          date: 1711000000000,
          description: '婚礼',
        ));
        expect(ledgerId, 'l-1');

        final recordId = await authed.createRecord(HarmonyRecord(
          id: '',
          familyId: session.activeFamilyId,
          ledgerId: ledgerId,
          contactId: 'c-1',
          type: HarmonyType.give,
          amount: 600,
          personName: '王五',
          eventType: 'wedding',
          timestamp: 1712000000000,
        ));
        expect(recordId, 'r-2');

        final afterGive = await authed.fetchSummary(session.activeFamilyId);
        expect(afterGive.totalGiven, 600);
        expect(afterGive.netBalance, -600);

        await authed.patchRecord(recordId, <String, dynamic>{
          'type': 'receive',
          'amount': 1000,
        });
        final afterPatch = await authed.fetchSummary(session.activeFamilyId);
        expect(afterPatch.totalReceived, 1000);
        expect(afterPatch.totalGiven, 0);
        expect(afterPatch.netBalance, 1000);

        final page = await authed.fetchRecords(session.activeFamilyId);
        expect(page.records.length, 1);
        expect(page.records.first.type, HarmonyType.receive);

        final timeline = await authed.fetchTimeline(session.activeFamilyId);
        expect(timeline.records.length, 1);

        final byContact =
            await authed.fetchByContact(session.activeFamilyId, 'c-1');
        expect(byContact.length, 1);

        final ledgerList = await authed.fetchLedgers(session.activeFamilyId);
        expect(ledgerList.first.title, '表哥婚礼');

        final contactList = await authed.fetchContacts(session.activeFamilyId);
        expect(contactList.length, 1);
        expect(contactList.first.name, '王五');

        final newContactId = await authed.createContact(
          familyId: session.activeFamilyId,
          name: '李四',
        );
        expect(newContactId, 'c-3');

        await authed.deleteRecord(recordId);
        expect((await authed.fetchRecords(session.activeFamilyId)).records, isEmpty);
        await authed.deleteLedger(ledgerId);
        expect(await authed.fetchLedgers(session.activeFamilyId), isEmpty);

        final expired = HarmonyApi(baseUrl: base, token: 'bad-token');
        addTearDown(expired.close);
        await expectLater(
          expired.fetchSummary('f-1'),
          throwsA(isA<HarmonyApiException>()
              .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue)),
        );
      },
          createHttpClient: (context) =>
              _RealHttpOverrides().createHttpClient(context));
    });
  });

  group('礼尚账本状态缓存与失败静默', () {
    test('刷新失败时保留上次成功的数据并给出一行提示', () async {
      final store = HarmonyStore.instance;
      await store.logout();
      var shouldFail = false;
      const session = HarmonySession(
        id: 'u-1',
        name: '张三',
        email: 'a@b.com',
        activeFamilyId: 'f-1',
        familyIds: ['f-1'],
        token: 'jwt',
      );
      HarmonyStore.apiFactory = (baseUrl, token) =>
          _FakeHarmonyApi(shouldFail: () => shouldFail);
      store.seedForTest(domain: 'https://ledge.test', session: session);

      await store.refresh();
      expect(store.summary.netBalance, 400);
      expect(store.recentRecords.length, 1);
      expect(store.ledgers.length, 1);
      expect(store.contacts.length, 1);
      expect(store.lastError, isNull);
      expect(store.lastSyncedAt, isNotNull);

      shouldFail = true;
      await store.refresh();
      expect(store.summary.netBalance, 400);
      expect(store.recentRecords.length, 1);
      expect(store.lastError, contains('暂时没能连上'));
      expect(store.loggedIn, isTrue);

      await store.logout();
      expect(store.loggedIn, isFalse);
      expect(store.summary.netBalance, 0);
      expect(store.lastError, isNull);
    });
  });

  group('礼尚账本页面与首页入口', () {
    testWidgets('配置页只展示项目介绍与服务地址，不带登录表单', (tester) async {
      const secureChannel =
          MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(secureChannel, (call) async => null);
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(secureChannel, null));
      tester.binding.window.physicalSizeTestValue = const Size(390, 1600);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
      addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);
      final store = HarmonyStore.instance;
      store.invalidateToken();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: HarmonySetupPage(store: store, onDone: () {}),
      ));
      await tester.pump();

      expect(find.text('礼尚账本'), findsWidgets);
      expect(find.text('HARMONY LEDGER'), findsOneWidget);
      expect(find.text('礼尚账本 · Harmony Ledger'), findsOneWidget);
      expect(find.text('你的服务域名'), findsOneWidget);
      expect(find.text('连接并继续'), findsOneWidget);
      expect(find.text('测试连接'), findsNothing);
      expect(find.text('还没有账号？去注册'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('记一笔页日期可直接点选且选人入口收进输入框', (tester) async {
      final store = HarmonyStore.instance;
      tester.binding.window.physicalSizeTestValue = const Size(390, 1400);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
      addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: HarmonyRecordEditorPage(store: store),
      ));
      await tester.pump();

      expect(find.text('金额（元）'), findsOneWidget);
      expect(find.text('点击上方日期框可另选日期'), findsOneWidget);
      expect(find.byTooltip('从通讯录选择'), findsOneWidget);
      expect(find.text('选择日期'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('模块入口已登录时直接展示概览与最近活动', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      const secureChannel =
          MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
      messenger.setMockMethodCallHandler(secureChannel, (call) async => null);
      addTearDown(() =>
          messenger.setMockMethodCallHandler(secureChannel, null));

      final store = HarmonyStore.instance;
      const session = HarmonySession(
        id: 'u-1',
        name: '张三',
        email: 'a@b.com',
        activeFamilyId: 'f-1',
        familyIds: ['f-1'],
        token: 'jwt',
      );
      store.seedForTest(domain: 'https://ledge.test', session: session);
      HarmonyStore.apiFactory = (baseUrl, token) =>
          _FakeHarmonyApi(shouldFail: () => false);
            await store.refresh();

      tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
      addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

            await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const HarmonyHomePage(),
      ));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('当前结余'), findsNWidgets(2));
      expect(find.text('+¥400'), findsNWidgets(2));
      expect(find.text('总收到'), findsNWidgets(2));
      expect(find.text('总送出'), findsNWidgets(2));
      expect(find.text('礼簿归档'), findsOneWidget);
      expect(find.text('常来常往'), findsOneWidget);
      expect(find.text('最近活动'), findsOneWidget);
      expect(find.text('王五'), findsNWidgets(2));
      expect(find.text('记一笔'), findsOneWidget);
      expect(find.text('概览'), findsOneWidget);
      expect(find.text('礼簿'), findsOneWidget);
      expect(find.text('往来'), findsOneWidget);
      expect(find.text('统计'), findsOneWidget);
      expect(tester.takeException(), isNull);

      store.invalidateToken();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('工具箱首页出现礼尚账本卡片并支持排序', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      const secureChannel =
          MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
      messenger.setMockMethodCallHandler(secureChannel, (call) async => null);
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

      tester.binding.window.physicalSizeTestValue = const Size(390, 1400);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
      addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

      await HomeOrderStore.instance.reset();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const ToolboxHomePage(),
      ));
      await tester.pump();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(HomeOrderStore.instance.order.length, 12);
      expect(HomeOrderStore.instance.order.last, 'aura_notify');
      expect(find.text('礼尚账本'), findsOneWidget);
      expect(find.text('人情礼金，收送结余一目了然'), findsOneWidget);
      expect(find.text('11'), findsOneWidget);
      expect(find.text('12'), findsNWidgets(2));

      await tester.tap(find.text('排序'));
      await tester.pumpAndSettle();
      expect(find.text('礼尚账本'), findsNWidgets(2));
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });
group('礼尚账本 V2 数据聚合', () {
  test('家庭列表与邀请码解析兼容驼峰与下划线', () {
    final f = HarmonyFamilySummary.fromJson(<String, dynamic>{
      'id': 'f-1',
      'name': '张家',
    });
    expect(f.id, 'f-1');
    expect(f.name, '张家');
    final info = HarmonyFamilyInfo.fromJson(<String, dynamic>{
      'id': 'f-1',
      'name': '张家',
      'invite_code': 'ABC123',
    });
    expect(info.inviteCode, 'ABC123');
    expect(HarmonyFamilyInfo.fromJson(<String, dynamic>{
      'id': 'f-1',
      'name': '张家',
      'inviteCode': 'XYZ',
    }).inviteCode, 'XYZ');
  });

  test('月度趋势补齐最近 6 个月并正确汇总收送', () {
    final now = DateTime(2026, 12, 25);
    final records = [
      HarmonyRecord(
        id: 'r1',
        familyId: 'f-1',
        type: HarmonyType.receive,
        amount: 1000,
        personName: '王五',
        eventType: 'wedding',
        timestamp: DateTime(2026, 12, 10).millisecondsSinceEpoch,
      ),
      HarmonyRecord(
        id: 'r2',
        familyId: 'f-1',
        type: HarmonyType.give,
        amount: 600,
        personName: '王五',
        eventType: 'birthday',
        timestamp: DateTime(2026, 12, 20).millisecondsSinceEpoch,
      ),
      HarmonyRecord(
        id: 'r3',
        familyId: 'f-1',
        type: HarmonyType.give,
        amount: 200,
        personName: '赵六',
        eventType: 'festival',
        timestamp: DateTime(2025, 8, 1).millisecondsSinceEpoch,
      ),
    ];
    final trends = harmonyMonthlyTrends(records, months: 6, now: now);
    expect(trends.length, 6);
    expect(trends.first.month, '2026-07');
    expect(trends.last.month, '2026-12');
    expect(trends.last.receive, 1000);
    expect(trends.last.give, 600);
    expect(trends.first.receive, 0);
    expect(harmonyMonthShortLabel('2026-12'), '12月');
    expect(
      harmonyMonthShortLabel('2027-01', previousMonth: '2026-12'),
      '27/1',
    );
  });

  test('事项分布按金额降序并映射中文名', () {
    final cats = harmonyCategoryDistribution([
      const HarmonyRecord(
        id: 'r1',
        familyId: 'f-1',
        type: HarmonyType.give,
        amount: 300,
        personName: '甲',
        eventType: 'birthday',
        timestamp: 1,
      ),
      const HarmonyRecord(
        id: 'r2',
        familyId: 'f-1',
        type: HarmonyType.receive,
        amount: 1000,
        personName: '乙',
        eventType: 'wedding',
        timestamp: 2,
      ),
      const HarmonyRecord(
        id: 'r3',
        familyId: 'f-1',
        type: HarmonyType.give,
        amount: 500,
        personName: '丙',
        eventType: 'wedding',
        timestamp: 3,
      ),
    ]);
    expect(cats.length, 2);
    expect(cats.first.name, 'wedding');
    expect(cats.first.value, 1500);
    expect(cats.first.label, '结婚');
    expect(cats.last.label, '生日');
    expect(harmonyChartPalette(3).length, 3);
  });
});

group('礼尚账本 V2 家庭 API 与状态', () {
  test('家庭列表、邀请码、切换、加入、离开接口', () async {
    await HttpOverrides.runZoned(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final base = 'http://127.0.0.1:${server.port}';
      const jwt = 'harmony-v2-jwt';
      final calls = <String>[];

      server.listen((req) async {
        final raw = await utf8.decoder.bind(req).join();
        final body = raw.isEmpty ? <String, dynamic>{} : jsonDecode(raw);
        final key = '${req.method} ${req.uri.path}';
        calls.add(key);
        dynamic data;
        if (key == 'POST /api/auth/login') {
          data = <String, dynamic>{
            'id': 'u-1',
            'name': '张三',
            'email': 'a@b.com',
            'activeFamilyId': 'f-1',
            'familyIds': ['f-1'],
            'token': jwt,
          };
        } else if (key == 'GET /api/user/families') {
          data = [
            <String, dynamic>{'id': 'f-1', 'name': '张家'},
            <String, dynamic>{'id': 'f-2', 'name': '李家'},
          ];
        } else if (key == 'GET /api/family/info') {
          data = <String, dynamic>{
            'id': req.uri.queryParameters['familyId'],
            'name': '张家',
            'inviteCode': 'CODE-ZHANG',
          };
        } else if (key == 'POST /api/family/switch') {
          data = <String, dynamic>{
            'id': 'u-1',
            'name': '张三',
            'email': 'a@b.com',
            'activeFamilyId': body['familyId'],
            'familyIds': ['f-1', 'f-2'],
          };
        } else if (key == 'POST /api/family/join') {
          data = <String, dynamic>{
            'id': 'u-1',
            'name': '张三',
            'email': 'a@b.com',
            'activeFamilyId': 'f-2',
            'familyIds': ['f-1', 'f-2'],
            'familyName': '李家',
          };
        } else if (key == 'POST /api/family/leave/f-2') {
          data = <String, dynamic>{
            'id': 'u-1',
            'name': '张三',
            'email': 'a@b.com',
            'activeFamilyId': 'f-1',
            'familyIds': ['f-1'],
          };
        }
        final encoded = jsonEncode(<String, dynamic>{
          'success': data != null,
          'data': data,
          'error': data == null ? 'not found' : null,
        });
        req.response.headers.set('Content-Type', 'application/json');
        req.response.add(utf8.encode(encoded));
        await req.response.close();
      });

      final api = HarmonyApi(baseUrl: base);
      final session = await api.login(email: 'a@b.com', password: 'x');
      final authed = HarmonyApi(baseUrl: base, token: session.token);
      try {
        final families = await authed.fetchFamilies(session.id);
        expect(families.map((f) => f.name), ['张家', '李家']);
        final info = await authed.fetchFamilyInfo('f-1');
        expect(info.inviteCode, 'CODE-ZHANG');
        final switched = await authed.switchFamily('f-2');
        expect(switched.activeFamilyId, 'f-2');
        final joined = await authed.joinFamily('  CODE-LI  ');
        expect(joined.familyName, '李家');
        final left = await authed.leaveFamily('f-2');
        expect(left.activeFamilyId, 'f-1');
        expect(calls, contains('POST /api/family/leave/f-2'));
      } finally {
        api.close();
        authed.close();
      }
    }, createHttpClient: (context) =>
        _RealHttpOverrides().createHttpClient(context));
  });

  test('切换与加入家庭后刷新缓存并保留登录令牌', () async {
    _seedV2Store();
    final store = HarmonyStore.instance;
    await store.refresh();
    expect(store.families.length, 2);
    expect(store.familyName, '张家');
    expect(store.familyInfo?.inviteCode, 'CODE-ZHANG');

    await store.switchFamily('f-2');
    expect(store.familyId, 'f-2');
    expect(store.familyName, '李家');
    expect(store.familyInfo?.inviteCode, 'CODE-LI');
    expect(store.session?.token, 'jwt');

    final joinedName = await store.joinFamily('CODE-LI');
    expect(joinedName, '李家');
    expect(store.familyId, 'f-2');

    await store.leaveFamily('f-2');
    expect(store.familyId, 'f-1');
    expect(store.familyName, '张家');
    await store.logout();
  });
});

group('礼尚账本 V2 页面', () {
  testWidgets('家庭管理页展示邀请码、家庭列表与加入入口', (tester) async {
    _seedV2Store();
    final store = HarmonyStore.instance;
    await store.refresh();
    _setTestViewport(tester);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: HarmonyFamiliesPage(store: store),
    ));
    await tester.pump();

    expect(find.text('当前家庭'), findsOneWidget);
    expect(find.text('CODE-ZHANG'), findsOneWidget);
    expect(find.text('我的家庭'), findsOneWidget);
    expect(find.text('张家'), findsWidgets);
    expect(find.text('李家'), findsWidgets);
    expect(find.text('加入其它家庭'), findsOneWidget);
    expect(find.text('加入家庭'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await store.logout();
  });

  testWidgets('设置页显示家庭名称并开放家庭协作入口', (tester) async {
    _seedV2Store();
    final store = HarmonyStore.instance;
    await store.refresh();
    _setTestViewport(tester);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: HarmonySettingsPage(store: store),
    ));
    await tester.pump();

    expect(find.text('家庭与邀请码'), findsOneWidget);
    expect(find.text('张家'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await store.logout();
  });

  testWidgets('联系人详情展示月度柱状图、事项环形图与时间轴', (tester) async {
    _seedV2Store();
    final store = HarmonyStore.instance;
    _setTestViewport(tester, height: 1600);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: HarmonyContactDetailPage(
        store: store,
        contact: const HarmonyContact(
          id: 'c-1',
          familyId: 'f-1',
          name: '王五',
          remarks: '表哥',
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('月度收送'), findsOneWidget);
    expect(find.text('事项分布'), findsOneWidget);
    expect(find.text('往来时间轴'), findsOneWidget);
    expect(find.text('表哥 · 2 笔往来'), findsOneWidget);
    expect(find.text('收到'), findsWidgets);
    expect(find.text('送出'), findsWidgets);
    expect(find.text('结余'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await store.logout();
  });

  testWidgets('统计页升级为柱状图与环形图且提醒可点进礼簿', (tester) async {
    _seedV2Store();
    final store = HarmonyStore.instance;
    await store.refresh();
    _setTestViewport(tester, height: 1600);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: HarmonyStatsPage(store: store),
    ));
    await tester.pump();

    expect(find.text('月度趋势'), findsOneWidget);
    expect(find.text('事项分布'), findsOneWidget);
    expect(find.text('最近礼簿'), findsOneWidget);
    await tester.tap(find.text('表哥婚礼'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('LEDGER DETAIL'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await store.logout();
  });

  testWidgets('礼簿详情提供导出长图入口并可预览', (tester) async {
    _seedV2Store();
    final store = HarmonyStore.instance;
    await store.refresh();
    _setTestViewport(tester, height: 1400);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: HarmonyLedgerDetailPage(store: store, ledgerId: 'l-1'),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byTooltip('导出长图'), findsOneWidget);
    await tester.tap(find.byTooltip('导出长图'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('导出礼簿长图'), findsOneWidget);
    expect(find.text('保存到相册'), findsOneWidget);
    expect(find.text('系统分享这张长图'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await store.logout();
  });

  testWidgets('概览展示即将到来提醒并可点开对应礼簿', (tester) async {
    _seedV2Store();
    final store = HarmonyStore.instance;
    await store.refresh();
    _setTestViewport(tester, height: 1400);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: HarmonyMainPage(store: store),
    ));
    await tester.pump();

    expect(find.text('即将到来'), findsOneWidget);
    expect(find.text('表哥婚礼'), findsWidgets);
    await tester.tap(find.text('表哥婚礼').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('LEDGER DETAIL'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await store.logout();
  });
});


  group('礼尚账本体验修复', () {
    testWidgets('未配置进配置页，配置后进独立登录页并记住账号', (tester) async {
      _setTestViewport(tester);
      final store = HarmonyStore.instance;
      await store.clearConfig();
      HarmonyStore.apiFactory = (_, __) =>
          _FakeHarmonyApi(shouldFail: () => false);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const HarmonyHomePage(),
      ));
      await tester.pump();
      await tester.pump();

      expect(find.text('你的服务域名'), findsOneWidget);
      expect(find.text('连接并继续'), findsOneWidget);
      expect(find.text('登录'), findsNothing);

      // 已配置未登录：独立登录页，记住账号时只需输入密码。
      const noTokenSession = HarmonySession(
        id: 'u-1',
        name: '张三',
        email: 'a@b.com',
        activeFamilyId: 'f-1',
        familyIds: ['f-1'],
        token: '',
      );
      store.seedForTest(
        domain: 'https://ledge.test',
        session: noTokenSession,
        rememberedEmail: 'a@b.com',
      );
      await tester.pump();
      expect(find.text('登录礼尚账本'), findsOneWidget);
      expect(find.text('已记住上次登录的账号，输入密码即可进入'), findsOneWidget);
      expect(find.text('a@b.com'), findsOneWidget);
      expect(find.text('换账号'), findsOneWidget);
      expect(find.text('邮箱'), findsNothing);

      // 登录态失效：仍保留账号，提示重新登录。
      store.invalidateToken();
      await tester.pump();
      expect(find.text('登录态已失效，请输入密码重新登录'), findsOneWidget);
      expect(find.text('a@b.com'), findsOneWidget);

      await tester.tap(find.text('换账号'));
      await tester.pump();
      expect(find.text('邮箱'), findsOneWidget);
      await store.logout();
    });

    test('首页头部描述不重复拼接用户名与家庭名', () async {
      _seedV2Store();
      final store = HarmonyStore.instance;
      await store.refresh();
      final caption = HarmonyOverviewTab.sessionCaption(store);
      expect(caption, contains('张家'));
      expect(caption, isNot(contains('张三 的')));
      expect(caption, contains('人情往来'));
      await store.logout();
    });

    testWidgets('四个 Tab 头部名称与描述各不相同且右侧都是设置', (tester) async {
      _seedV2Store();
      final store = HarmonyStore.instance;
      await store.refresh();
      _setTestViewport(tester);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: HarmonyMainPage(store: store),
      ));
      await tester.pump();

      final headers = <List<String>>[
        ['概览', '礼尚账本', 'HARMONY LEDGER', '张家 · 人情往来 · 数据存在你自己的礼尚服务'],
        ['礼簿', '礼簿', 'LEDGERS', '按宴席归档，收送明细一目了然'],
        ['往来', '往来', 'RECORDS & CONTACTS', '按记录与联系人查人情往来'],
        ['统计', '统计', 'INSIGHTS', '收送趋势与事项分布，看清人情账'],
      ];
      for (final item in headers) {
        await tester.tap(find.text(item[0]));
        await tester.pump();
        expect(
          find.descendant(
            of: find.byType(RzHeader),
            matching: find.text(item[1]),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(RzHeader),
            matching: find.text(item[2]),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(RzHeader),
            matching: find.text(item[3]),
          ),
          findsOneWidget,
        );
        expect(find.byTooltip('设置'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await store.logout();
    });

    testWidgets('首页常来常往直接落到往来下的联系人 Tab', (tester) async {
      _seedV2Store();
      final store = HarmonyStore.instance;
      await store.refresh();
      _setTestViewport(tester);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: HarmonyMainPage(store: store),
      ));
      await tester.pump();

      await tester.tap(find.text('常来常往'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final tabBar = tester.widget<TabBar>(find.byType(TabBar));
      expect(tabBar.controller!.index, 1);
      expect(tester.takeException(), isNull);
      await store.logout();
    });

    testWidgets('新建礼簿与新建联系人弹窗更宽且内边距减半', (tester) async {
      _seedV2Store();
      final store = HarmonyStore.instance;
      await store.refresh();
      _setTestViewport(tester);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: HarmonyMainPage(store: store),
      ));
      await tester.pump();

      await tester.tap(find.text('礼簿'));
      await tester.pump();
      await tester.tap(find.text('新建礼簿'));
      await tester.pump();
            AlertDialog dialog = tester.widget(find.byType(AlertDialog));
            expect(dialog.insetPadding.resolve(TextDirection.ltr).left, lessThanOrEqualTo(10));
      expect(dialog.titlePadding!.resolve(TextDirection.ltr).left, lessThanOrEqualTo(16));
      expect(dialog.contentPadding.resolve(TextDirection.ltr).left, lessThanOrEqualTo(12));
      await tester.tap(find.text('取消'));
      await tester.pump();

      await tester.tap(find.text('往来'));
      await tester.pump();
      await tester.tap(find.text('联系人'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('新建联系人'));
      await tester.pump();
      dialog = tester.widget(find.byType(AlertDialog));
      expect(dialog.insetPadding.resolve(TextDirection.ltr).left, lessThanOrEqualTo(10));
      expect(dialog.contentPadding.resolve(TextDirection.ltr).left, lessThanOrEqualTo(12));
      expect(dialog.buttonPadding, EdgeInsets.zero);
      expect(dialog.actionsPadding.resolve(TextDirection.ltr).bottom, lessThanOrEqualTo(6));
      expect(tester.takeException(), isNull);
      await store.logout();
    });

    testWidgets('从最近活动或礼簿删除后往来列表同步移除', (tester) async {
      final deleted = <String>{};
      _seedV2Store();
      HarmonyStore.apiFactory = (_, __) => _FakeHarmonyApi(
        shouldFail: () => false,
        deletedIds: deleted,
      );
      final store = HarmonyStore.instance;
      await store.refresh();
      _setTestViewport(tester);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: HarmonyMainPage(store: store),
      ));
      await tester.pump();
      await tester.tap(find.text('往来'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('王五'), findsWidgets);

      await store.deleteRecord('r-1');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('还没有礼金记录'), findsNWidgets(2));
      expect(find.text('王五'), findsNothing);
      expect(tester.takeException(), isNull);
      await store.logout();
    });

    testWidgets('首页与统计页首次拉取数据时显示 loading', (tester) async {
      _setTestViewport(tester);
      final store = HarmonyStore.instance;
      await store.logout();
      store.seedForTest(domain: 'https://ledge.test', session: _v2Session);
      HarmonyStore.apiFactory = (_, __) => _FakeHarmonyApi(
        shouldFail: () => false,
        latency: const Duration(milliseconds: 300),
      );
      final pending = store.refresh(silent: true);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: HarmonyMainPage(store: store),
      ));
      await tester.pump();
            expect(find.text('正在拉取礼尚数据…'), findsWidgets);
      await tester.pump(const Duration(milliseconds: 400));
      await pending;
      await tester.pump();
      expect(find.text('正在拉取礼尚数据…'), findsNothing);
      expect(find.text('当前结余'), findsNWidgets(2));

      // 统计页同样有首次加载态。
      await store.logout();
      store.seedForTest(domain: 'https://ledge.test', session: _v2Session);
      final pendingStats = store.refresh(silent: true);
      await tester.tap(find.text('统计'));
      await tester.pump();
            expect(find.text('正在拉取礼尚数据…'), findsWidgets);
      await tester.pump(const Duration(milliseconds: 400));
      await pendingStats;
      await tester.pump();
      expect(find.text('正在拉取礼尚数据…'), findsNothing);
      expect(find.text('关键数字'), findsOneWidget);
      await store.logout();
      await tester.pump(const Duration(milliseconds: 400));
    });
  });

  group('礼尚账本 V3 与问题修复', () {
    test('新建记录手填新姓名自动建联系人并备注当前时间+自动创建', () async {
      final createdContacts = <Map<String, String>>[];
      final createdRecords = <HarmonyRecord>[];
      _seedV2Store();
      HarmonyStore.apiFactory = (_, __) => _FakeHarmonyApi(
        shouldFail: () => false,
        createdContacts: createdContacts,
        createdRecords: createdRecords,
      );
      final store = HarmonyStore.instance;
      await store.refresh();
      Future<void> add(String name) => store.saveRecord(
            type: HarmonyType.give,
            amount: 600,
            personName: name,
            eventType: 'wedding',
            description: '',
            timestamp: DateTime(2026, 12, 30).millisecondsSinceEpoch,
            ledgerId: null,
            contactId: null,
          );
      await add('赵六');
      expect(createdContacts, hasLength(1));
      expect(createdContacts.first['name'], '赵六');
      expect(
        RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2} 自动创建$')
            .hasMatch(createdContacts.first['remarks'] ?? ''),
        isTrue,
      );
      expect(createdRecords.first.contactId, 'c-auto-1');
      // 同名联系人复用，不重复建。
      await add('赵六');
      expect(createdContacts, hasLength(1));
      expect(createdRecords.last.contactId, 'c-auto-1');
      await store.logout();
    });

    test('联系人编辑与删除走 PATCH / DELETE 并刷新缓存', () async {
      final patched = <Map<String, dynamic>>[];
      final deleted = <String>[];
      _seedV2Store();
      HarmonyStore.apiFactory = (_, __) => _FakeHarmonyApi(
        shouldFail: () => false,
        patchedContacts: patched,
        deletedContacts: deleted,
      );
      final store = HarmonyStore.instance;
      await store.refresh();
      const contact = HarmonyContact(id: 'c-1', familyId: 'f-1', name: '王五');
      await store.updateContact(contact, name: '王五五', remarks: '表哥');
      expect(patched, hasLength(1));
      expect(patched.first['id'], 'c-1');
      expect(patched.first['name'], '王五五');
      await store.deleteContact('c-1');
      expect(deleted, ['c-1']);
      await store.logout();
    });

    testWidgets('礼簿页首次拉取显示 loading', (tester) async {
      _setTestViewport(tester);
      final store = HarmonyStore.instance;
      await store.logout();
      store.seedForTest(domain: 'https://ledge.test', session: _v2Session);
      HarmonyStore.apiFactory = (_, __) => _FakeHarmonyApi(
        shouldFail: () => false,
        latency: const Duration(milliseconds: 300),
      );
      final pending = store.refresh(silent: true);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: HarmonyMainPage(store: store),
      ));
      await tester.pump();
      await tester.tap(find.text('礼簿'));
      await tester.pump();
      expect(find.text('正在拉取礼簿…'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      await pending;
      await tester.pump();
      expect(find.text('正在拉取礼簿…'), findsNothing);
      expect(find.text('全部礼簿'), findsOneWidget);
      await store.logout();
      await tester.pump(const Duration(milliseconds: 400));
    });

    test('礼簿导出目录已在 FileProvider 白名单，系统分享可用', () {
      final xml =
          File('android/app/src/main/res/xml/file_paths.xml').readAsStringSync();
      expect(xml, contains('<cache-path name="harmony_ledger_export"'));
    });

    testWidgets('联系人卡片可打开编辑弹窗并有删除入口', (tester) async {
      _seedV2Store();
      final store = HarmonyStore.instance;
      await store.refresh();
      _setTestViewport(tester);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: HarmonyMainPage(store: store),
      ));
      await tester.pump();
      await tester.tap(find.text('往来'));
      await tester.pump();
      await tester.tap(find.text('联系人'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.byTooltip('编辑联系人'));
      await tester.pump();
      expect(find.text('编辑联系人'), findsOneWidget);
      expect(find.text('删除'), findsOneWidget);
      expect(find.text('保存'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await store.logout();
    });

    test('时间轴按年与月分组并保持倒序', () {
      final records = [
        HarmonyRecord(
          id: 'r-1',
          familyId: 'f-1',
          type: HarmonyType.give,
          amount: 600,
          personName: '张三',
          eventType: 'wedding',
          timestamp: DateTime(2026, 12, 20).millisecondsSinceEpoch,
        ),
        HarmonyRecord(
          id: 'r-2',
          familyId: 'f-1',
          type: HarmonyType.receive,
          amount: 1000,
          personName: '王五',
          eventType: 'birthday',
          timestamp: DateTime(2025, 3, 5).millisecondsSinceEpoch,
        ),
        HarmonyRecord(
          id: 'r-3',
          familyId: 'f-1',
          type: HarmonyType.give,
          amount: 200,
          personName: '李四',
          eventType: 'festival',
          timestamp: DateTime(2026, 12, 2).millisecondsSinceEpoch,
        ),
      ];
      final groups = groupTimelineByYearMonth(records);
      expect(groups.keys.toList(), ['2026', '2025']);
      expect(groups['2026']!.keys.toList(), ['12']);
      expect(groups['2026']!['12']!.map((r) => r.id).toList(), ['r-1', 'r-3']);
    });

    testWidgets('时间轴入口可进入年月视图并打开导出长图预览', (tester) async {
      _seedV2Store();
      final store = HarmonyStore.instance;
      await store.refresh();
      _setTestViewport(tester);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: HarmonyMainPage(store: store),
      ));
      await tester.pump();
      await tester.tap(find.text('时间轴').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('往来时间轴'), findsOneWidget);
      expect(find.text('2024 年'), findsOneWidget);
      await tester.tap(find.byTooltip('导出时间轴长图'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('导出往来时间轴'), findsOneWidget);
      expect(find.text('系统分享这张长图'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await store.logout();
    });

    testWidgets('头部刷新按钮点击后给出 toast 提示', (tester) async {
      _seedV2Store();
      final store = HarmonyStore.instance;
      await store.refresh();
      _setTestViewport(tester);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: HarmonyMainPage(store: store),
      ));
      await tester.pump();
      await tester.tap(find.byTooltip('刷新数据'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(SnackBar), findsOneWidget);
      final snack = tester.widget<SnackBar>(find.byType(SnackBar));
      expect((snack.content as Text).data,
          anyOf('已刷新礼尚数据', '已是最新数据'));
      await store.logout();
    });

    testWidgets('礼簿与时间轴导出页保存分享按钮常驻底部', (tester) async {
      _seedV2Store();
      final store = HarmonyStore.instance;
      await store.refresh();
      _setTestViewport(tester, height: 700);
      final records = List<HarmonyRecord>.generate(
        40,
        (i) => HarmonyRecord(
          id: 'r-export-$i',
          familyId: store.familyId,
          type: i.isEven ? HarmonyType.give : HarmonyType.receive,
          amount: 100 + i.toDouble(),
          personName: '亲友 $i',
          eventType: 'wedding',
          description: '',
          timestamp: DateTime(2025, 1, 1).add(Duration(days: i)).millisecondsSinceEpoch,
        ),
      );

      for (final page in <Widget>[
        HarmonyLedgerExportPage(ledger: store.ledgers.first, records: records),
        HarmonyTimelineExportPage(records: records, total: records.length),
      ]) {
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.light,
          home: page,
        ));
        await tester.pump();
        final before = tester.getBottomLeft(find.text('保存到相册')).dy;
        await tester.drag(find.byType(ListView), const Offset(0, -1600));
        await tester.pump();
        final after = tester.getBottomLeft(find.text('保存到相册')).dy;
        expect(after, closeTo(before, 1));
        expect(after, lessThan(700));
        expect(find.text('系统分享这张长图'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await store.logout();
    });
  });

}

/// 用于状态缓存与 UI 测试的轻量假客户端。
class _FakeHarmonyApi extends HarmonyApi {
  final bool Function() shouldFail;
  final Set<String> deletedIds;
  final Duration latency;
  final List<Map<String, String>> createdContacts;
  final List<Map<String, dynamic>> patchedContacts;
  final List<String> deletedContacts;
  final List<HarmonyRecord> createdRecords;

  _FakeHarmonyApi({
    required this.shouldFail,
    Set<String>? deletedIds,
    this.latency = Duration.zero,
    List<Map<String, String>>? createdContacts,
    List<Map<String, dynamic>>? patchedContacts,
    List<String>? deletedContacts,
    List<HarmonyRecord>? createdRecords,
  })  : deletedIds = deletedIds ?? <String>{},
        createdContacts = createdContacts ?? <Map<String, String>>[],
        patchedContacts = patchedContacts ?? <Map<String, dynamic>>[],
        deletedContacts = deletedContacts ?? <String>[],
        createdRecords = createdRecords ?? <HarmonyRecord>[],
        super(baseUrl: 'https://ledge.test', token: 'jwt');

  @override
  Future<void> probe() async {}

  @override
  Future<void> deleteRecord(String id) async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    deletedIds.add(id);
  }

  @override
  Future<String> createContact({
    required String familyId,
    required String name,
    String remarks = '',
  }) async {
    final id = 'c-auto-${createdContacts.length + 1}';
    createdContacts.add(<String, String>{
      'familyId': familyId,
      'name': name,
      'remarks': remarks,
    });
    return id;
  }

  @override
  Future<void> patchContact(String id, Map<String, dynamic> updates) async {
    patchedContacts.add(<String, dynamic>{'id': id, ...updates});
  }

  @override
  Future<void> deleteContact(String id) async {
    deletedContacts.add(id);
  }

  @override
  Future<String> createRecord(HarmonyRecord record) async {
    createdRecords.add(record);
    return 'r-auto-${createdRecords.length + 1}';
  }

  @override
  Future<HarmonySummary> fetchSummary(String familyId) async {
    if (shouldFail()) throw const HarmonyApiException('暂时没能连上礼尚服务');
    return const HarmonySummary(
      totalGiven: 600,
      totalReceived: 1000,
      netBalance: 400,
    );
  }

  @override
  Future<HarmonyDetailedStats> fetchDetailed(String familyId) async {
    if (shouldFail()) throw const HarmonyApiException('暂时没能连上礼尚服务');
    return const HarmonyDetailedStats(
      monthlyTrends: [
        HarmonyMonthlyTrend(month: '2026-12', give: 600, receive: 1000),
      ],
      categoryDistribution: [
        HarmonyCategoryItem(name: 'wedding', value: 1600),
      ],
      topEventType: 'wedding',
      maxAmount: 1000,
      netBalance: 400,
    );
  }

  @override
  Future<HarmonyRecordPage> fetchTimeline(
    String familyId, {
    String? ledgerId,
    int page = 1,
    int limit = 30,
  }) async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    if (shouldFail()) throw const HarmonyApiException('暂时没能连上礼尚服务');
    final records = [
      HarmonyRecord(
        id: 'r-1',
        familyId: familyId,
        type: HarmonyType.receive,
        amount: 1000,
        personName: '王五',
        eventType: 'wedding',
        timestamp: 1712000000000,
      ),
    ].where((r) => !deletedIds.contains(r.id)).toList();
    return HarmonyRecordPage(records: records, total: records.length);
  }

  @override
  Future<HarmonyRecordPage> fetchRecords(
    String familyId, {
    String? ledgerId,
    String? query,
    HarmonyType? type,
    int page = 1,
    int limit = 30,
  }) =>
      fetchTimeline(familyId, ledgerId: ledgerId, page: page, limit: limit);

  @override
  Future<List<HarmonyLedger>> fetchLedgers(String familyId) async {
    if (shouldFail()) throw const HarmonyApiException('暂时没能连上礼尚服务');
    return [
      HarmonyLedger(
        id: 'l-1',
        familyId: familyId,
        title: '表哥婚礼',
        date: 1711000000000,
        totalReceived: 1000,
      ),
    ];
  }

  @override
  Future<List<HarmonyContact>> fetchContacts(
    String familyId, {
    String query = '',
  }) async {
    if (shouldFail()) throw const HarmonyApiException('暂时没能连上礼尚服务');
    return [
      HarmonyContact(
        id: 'c-1',
        familyId: familyId,
        name: '王五',
        remarks: '表哥',
      ),
      for (var i = 0; i < createdContacts.length; i++)
        HarmonyContact(
          id: 'c-auto-${i + 1}',
          familyId: familyId,
          name: createdContacts[i]['name'] ?? '',
          remarks: createdContacts[i]['remarks'] ?? '',
        ),
    ];
  }

  @override
  Future<List<HarmonyReminder>> fetchReminders(String familyId) async {
    if (shouldFail()) throw const HarmonyApiException('暂时没能连上礼尚服务');
    return const [
      HarmonyReminder(id: 'l-1', title: '表哥婚礼', date: 1711000000000),
    ];
  }

  @override
  Future<List<HarmonyRecord>> fetchByContact(
    String familyId,
    String contactId,
  ) async {
    if (shouldFail()) throw const HarmonyApiException('暂时没能连上礼尚服务');
    return [
      HarmonyRecord(
        id: 'r-1',
        familyId: familyId,
        contactId: contactId,
        type: HarmonyType.receive,
        amount: 1000,
        personName: '王五',
        eventType: 'wedding',
        timestamp: DateTime(2026, 11, 12).millisecondsSinceEpoch,
      ),
      HarmonyRecord(
        id: 'r-2',
        familyId: familyId,
        contactId: contactId,
        type: HarmonyType.give,
        amount: 600,
        personName: '王五',
        eventType: 'birthday',
        timestamp: DateTime(2026, 12, 20).millisecondsSinceEpoch,
      ),
    ];
  }

  @override
  Future<List<HarmonyFamilySummary>> fetchFamilies(String userId) async {
    if (shouldFail()) throw const HarmonyApiException('暂时没能连上礼尚服务');
    return const [
      HarmonyFamilySummary(id: 'f-1', name: '张家'),
      HarmonyFamilySummary(id: 'f-2', name: '李家'),
    ];
  }

  @override
  Future<HarmonyFamilyInfo> fetchFamilyInfo(String familyId) async {
    if (shouldFail()) throw const HarmonyApiException('暂时没能连上礼尚服务');
    return HarmonyFamilyInfo(
      id: familyId,
      name: familyId == 'f-2' ? '李家' : '张家',
      inviteCode: familyId == 'f-2' ? 'CODE-LI' : 'CODE-ZHANG',
    );
  }

  @override
  Future<HarmonySession> switchFamily(String familyId) async =>
      HarmonySession(
        id: 'u-1',
        name: '张三',
        email: 'a@b.com',
        activeFamilyId: familyId,
        familyIds: const ['f-1', 'f-2'],
      );

  @override
  Future<HarmonySession> joinFamily(String inviteCode) async =>
      const HarmonySession(
        id: 'u-1',
        name: '张三',
        email: 'a@b.com',
        activeFamilyId: 'f-2',
        familyIds: ['f-1', 'f-2'],
        familyName: '李家',
      );

  @override
  Future<HarmonySession> leaveFamily(String familyId) async =>
      const HarmonySession(
        id: 'u-1',
        name: '张三',
        email: 'a@b.com',
        activeFamilyId: 'f-1',
        familyIds: ['f-1'],
      );
}

/// V2 测试用固定会话，避免依赖系统安全存储。
const _v2Session = HarmonySession(
  id: 'u-1',
  name: '张三',
  email: 'a@b.com',
  activeFamilyId: 'f-1',
  familyIds: ['f-1', 'f-2'],
  token: 'jwt',
);

void _seedV2Store() {
  final store = HarmonyStore.instance;
  store.seedForTest(domain: 'https://ledge.test', session: _v2Session);
  HarmonyStore.apiFactory = (baseUrl, token) =>
      _FakeHarmonyApi(shouldFail: () => false);
}

void _setTestViewport(WidgetTester tester, {double height = 1200}) {
  tester.binding.window.physicalSizeTestValue = Size(390, height);
  tester.binding.window.devicePixelRatioTestValue = 1.0;
  addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
  addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);
  const secureChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  tester.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(secureChannel, (call) async => null);
  addTearDown(() => tester.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(secureChannel, null));
}
