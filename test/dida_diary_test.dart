import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranzhi_app/features/dida_diary/data/dida_diary_api.dart';
import 'package:ranzhi_app/features/dida_diary/data/dida_diary_models.dart';
import 'package:ranzhi_app/features/dida_diary/ui/dida_diary_editor_page.dart';
import 'package:ranzhi_app/features/dida_diary/ui/dida_diary_login_page.dart';
import 'package:ranzhi_app/features/dida_diary/ui/dida_diary_setup_page.dart';
import 'package:ranzhi_app/features/dida_diary/ui/dida_diary_verify_page.dart';
import 'package:ranzhi_app/features/dida_diary/ui/dida_diary_widgets.dart';
import 'package:ranzhi_app/features/toolbox_home/data/home_order_store.dart';
import 'package:ranzhi_app/shared/theme.dart';

/// 在 flutter_test 的 HttpClient 拦截之外创建真实客户端，供本地回环模拟服务测试使用。
class _RealHttpOverrides extends HttpOverrides {
  // 故意走基类实现以绕过 flutter_test 的 400 拦截，需要保留覆写。
  @override
  // ignore: unnecessary_overrides
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context);
}

void main() {
  group('滴答日记数据模型', () {
    test('正确解析 tags/categories JSON 字符串与布尔标记', () {
      final entry = DiaryEntry.fromJson(<String, dynamic>{
        'id': 'abc-123',
        'title': '冬日午后',
        'content': '## 阳光\n\n晒着太阳读书，很惬意。',
        'isMarkdown': 1,
        'tags': '["心情","读书"]',
        'categories': '["生活"]',
        'date': '2026-12-24',
        'createdAt': 1766540000000,
        'isLocked': 1,
      });
      expect(entry.id, 'abc-123');
      expect(entry.title, '冬日午后');
      expect(entry.isMarkdown, isTrue);
      expect(entry.isLocked, isTrue);
      expect(entry.tags, ['心情', '读书']);
      expect(entry.categories, ['生活']);
      expect(entry.date, '2026-12-24');
      expect(entry.createdAt, 1766540000000);
      expect(entry.summary, contains('晒着太阳读书'));
      expect(entry.summary, isNot(contains('##')));
    });

    test('分页结果解析与 hasMore', () {
      final page = DiaryPage.fromJson(<String, dynamic>{
        'items': [
          <String, dynamic>{
            'id': '1',
            'title': '第一篇',
            'content': '内容',
            'date': '2026-12-24',
            'createdAt': 1,
          },
        ],
        'total': 25,
        'page': 1,
        'limit': 10,
        'hasMore': true,
      });
      expect(page.items.length, 1);
      expect(page.items.first.title, '第一篇');
      expect(page.total, 25);
      expect(page.hasMore, isTrue);
    });
  });

  group('滴答日记 API 配置', () {
    test('域名规范化自动补 https 并去尾部斜杠', () {
      expect(
        DidaDiaryApi.normalizeBaseUrl('  d.241125.xyz///  '),
        'https://d.241125.xyz',
      );
      expect(
        DidaDiaryApi.normalizeBaseUrl('http://127.0.0.1:8787/'),
        'http://127.0.0.1:8787',
      );
    });

    test('空域名或非法协议给出可读提示', () {
      expect(
        () => DidaDiaryApi.normalizeBaseUrl('   '),
        throwsA(isA<DidaDiaryApiException>()
            .having((e) => e.message, 'message', contains('请输入服务域名'))),
      );
      expect(
        () => DidaDiaryApi.normalizeBaseUrl('ftp://example.com'),
        throwsA(isA<DidaDiaryApiException>()
            .having((e) => e.message, 'message', contains('只支持 http 或 https'))),
      );
    });
  });

  test('首页入口与模块排序包含滴答日记', () {
    expect(HomeOrderStore.defaultOrder, contains('dida_diary'));
    final home = File('lib/features/toolbox_home/ui/toolbox_home_page.dart')
        .readAsStringSync();
    expect(home, contains('dida_diary_home_page.dart'));
    expect(home, contains('_buildDidaDiaryTile'));
    expect(home, contains("case 'dida_diary':"));
    expect(home, contains("'dida_diary', '滴答日记'"));
    final order = File('lib/features/toolbox_home/data/home_order_store.dart')
        .readAsStringSync();
    expect(order.indexOf("'moments_cloud'"),
        lessThan(order.indexOf("'dida_diary'")));
  });

  testWidgets('域名配置页展示开源项目信息与双重密码说明', (tester) async {
    tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: DidaDiarySetupPage(onDone: () {}),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('滴答日记 · dida-diary'), findsOneWidget);
    expect(find.text('你的服务域名'), findsOneWidget);
    expect(find.text('双重密码：管理密码登录 + 时光锁查看日记，两道保护'), findsOneWidget);
    expect(find.text('连接并继续'), findsOneWidget);
    expect(find.text('GitHub 项目'), findsOneWidget);
    expect(find.text('在线演示'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('域名为空时给出提示', (tester) async {
    tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: DidaDiarySetupPage(onDone: () {}),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('连接并继续'));
    await tester.pumpAndSettle();
    expect(find.text('请先填写你部署的域名'), findsOneWidget);
  });

  testWidgets('管理锁与时光锁页展示对应说明', (tester) async {
    tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: DidaDiaryLoginPage(onDone: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('管理锁'), findsOneWidget);
    expect(find.text('开启滴答之旅'), findsOneWidget);
    await tester.tap(find.text('开启滴答之旅'));
    await tester.pumpAndSettle();
    // 输入框 hint 与错误提示条都含这句话。
    expect(find.text('请输入管理密码'), findsNWidgets(2));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: DidaDiaryVerifyPage(onDone: () {}, onLogout: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('时光锁'), findsOneWidget);
    expect(find.text('解锁时光'), findsOneWidget);
    await tester.tap(find.text('解锁时光'));
    await tester.pumpAndSettle();
    expect(find.text('请输入时光锁密码'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('日记卡片展示日期、标题、分类与标签', (tester) async {
    const entry = DiaryEntry(
      id: '1',
      title: '冬日午后',
      content: '晒着太阳读书',
      tags: ['心情'],
      categories: ['生活'],
      date: '2026-12-24',
      createdAt: 1,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: DidaDiaryCard(entry: entry, onTap: () {})),
      ),
    );
    expect(find.text('24'), findsOneWidget);
    expect(find.text('12月'), findsOneWidget);
    expect(find.text('冬日午后'), findsOneWidget);
    expect(find.text('分类 · 生活'), findsOneWidget);
    expect(find.text('#心情'), findsOneWidget);
  });

  testWidgets('编辑页空内容保存给出提示，编辑态可弹出删除确认', (tester) async {
    tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: DidaDiaryEditorPage(
          onUnauthorized: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存日记'));
    await tester.pumpAndSettle();
    expect(find.text('写点什么再保存吧'), findsOneWidget);

    const entry = DiaryEntry(
      id: '1',
      title: '冬日午后',
      content: '晒着太阳读书',
      date: '2026-12-24',
      createdAt: 1,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: DidaDiaryEditorPage(
          entry: entry,
          onUnauthorized: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('删除日记'));
    await tester.pumpAndSettle();
    expect(find.text('删除这篇日记？'), findsOneWidget);
    expect(find.text('保存修改'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('滴答日记 API 全流程（本地模拟服务）', () {
    test('健康检查、管理锁、时光锁、列表、新建、编辑、删除', () async {
      // flutter_test 默认把所有 HttpClient 请求拦成 400；这里在独立 zone 中
      // 恢复真实客户端，才能访问本测试内起的回环模拟服务。
      await HttpOverrides.runZoned(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final base = 'http://127.0.0.1:${server.port}';
        final entries = <String, Map<String, dynamic>>{};
        const jwt = 'test-jwt-token';

        server.listen((req) async {
          final raw = await utf8.decoder.bind(req).join();
          final body = raw.isEmpty
              ? <String, dynamic>{}
              : jsonDecode(raw) as Map<String, dynamic>;
          final authorized =
              req.headers.value('authorization') == 'Bearer $jwt';
          dynamic data;
          String? error;
          int status = 200;

          if (req.uri.path == '/api/health') {
            data = <String, dynamic>{'status': 'healthy'};
          } else if (!authorized && req.uri.path != '/api/auth/login') {
            status = 401;
            error = '登录已过期';
          } else if (req.method == 'POST' &&
              req.uri.path == '/api/auth/login') {
            if (body['password'] == 'admin') {
              data = <String, dynamic>{'token': jwt};
            } else {
              status = 400;
              error = '管理密码错误';
            }
          } else if (req.method == 'GET' &&
              req.uri.path == '/api/auth/validate') {
            data = true;
          } else if (req.method == 'POST' &&
              req.uri.path == '/api/diaries/verify-list') {
            if (body['password'] == '1234') {
              data = true;
            } else {
              status = 400;
              error = '访问密码错误';
            }
          } else if (req.method == 'GET' && req.uri.path == '/api/diaries') {
            final items = entries.values.toList();
            data = <String, dynamic>{
              'items': items,
              'total': items.length,
              'page': 1,
              'limit': 20,
              'hasMore': false,
            };
          } else if (req.method == 'POST' && req.uri.path == '/api/diaries') {
            final id = 'diary-${entries.length + 1}';
            final entry = <String, dynamic>{
              'id': id,
              'title': body['title'],
              'content': body['content'],
              'isMarkdown': body['isMarkdown'] == true ? 1 : 0,
              'tags': jsonEncode(body['tags'] ?? <String>[]),
              'categories': jsonEncode(body['categories'] ?? <String>[]),
              'date': body['date'],
              'createdAt': 1766540000000,
              'isLocked': 1,
            };
            entries[id] = entry;
            data = entry;
          } else if (req.method == 'PUT' &&
              req.uri.path.startsWith('/api/diaries/')) {
            final id = req.uri.path.split('/').last;
            final entry = entries[id];
            if (entry == null) {
              status = 404;
              error = 'Not Found';
            } else {
              entry['title'] = body['title'];
              entries[id] = entry;
              data = entry;
            }
          } else if (req.method == 'DELETE' &&
              req.uri.path.startsWith('/api/diaries/')) {
            final id = req.uri.path.split('/').last;
            entries.remove(id);
            data = <String, dynamic>{'id': id, 'deleted': true};
          } else {
            status = 404;
            error = 'Not Found';
          }

          req.response.headers.contentType = ContentType.json;
          req.response.statusCode = status;
          req.response.write(
            jsonEncode(<String, dynamic>{
              'success': error == null,
              if (error != null) 'error': error,
              if (data != null) 'data': data,
            }),
          );
          await req.response.close();
        });

        final probe = DidaDiaryApi(baseUrl: base);
        await probe.probe();
        probe.close();

        final auth = DidaDiaryApi(baseUrl: base);
        try {
          await auth.login('wrong');
          fail('错误的管理密码应当抛异常');
        } on DidaDiaryApiException catch (e) {
          expect(e.message, '管理密码错误');
        }
        final token = await auth.login('admin');
        expect(token, jwt);
        auth.close();

        final api = DidaDiaryApi(baseUrl: base, token: token);
        await api.validateToken();
        try {
          await api.verifyList('0000');
          fail('错误的时光锁密码应当抛异常');
        } on DidaDiaryApiException catch (e) {
          expect(e.message, '访问密码错误');
        }
        await api.verifyList('1234');

        final created = await api.createDiary(
          title: '第一篇',
          content: '今天天气很好',
          isMarkdown: false,
          tags: const ['心情'],
          categories: const ['生活'],
          date: '2026-12-24',
        );
        expect(created, isNotNull);
        expect(created!.id, 'diary-1');
        expect(created.tags, ['心情']);

        final page = await api.fetchDiaries(q: '天气');
        expect(page.items.length, 1);
        expect(page.items.first.title, '第一篇');

        final updated = await api.updateDiary(created.id, <String, dynamic>{
          'title': '改了标题',
        });
        expect(updated?.title, '改了标题');

        await api.deleteDiary(created.id);
        final empty = await api.fetchDiaries();
        expect(empty.items, isEmpty);
        api.close();
      },
          createHttpClient: (context) =>
              _RealHttpOverrides().createHttpClient(context));
    });
  });
}
