import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranzhi_app/features/dida_diary/data/dida_diary_api.dart';
import 'package:ranzhi_app/features/dida_diary/data/dida_diary_models.dart';
import 'package:ranzhi_app/features/dida_diary/ui/dida_diary_editor_page.dart';
import 'package:ranzhi_app/features/dida_diary/ui/dida_diary_markdown.dart';
import 'package:ranzhi_app/features/dida_diary/ui/dida_diary_polish_sheet.dart';
import 'package:ranzhi_app/features/dida_diary/ui/dida_diary_settings_page.dart';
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

    test('默认标题按所选日期命名，与网页版保持一致', () {
      expect(DiaryEntry.defaultTitle('2026-12-24'), '2026-12-24日记');
      expect(DiaryEntry.defaultTitle('  '), '无题');
      const blank = DiaryEntry(
        id: '1',
        title: '',
        content: '正文',
        date: '2026-12-24',
        createdAt: 1,
      );
      expect(blank.displayTitle, '2026-12-24日记');
      const named = DiaryEntry(
        id: '2',
        title: '冬日午后',
        content: '正文',
        date: '2026-12-24',
        createdAt: 1,
      );
      expect(named.displayTitle, '冬日午后');
    });

    test('正确解析 AI 润色风格与结果', () {
      const style = PolishStyle(
        id: 'concise',
        name: '简洁有力',
        description: '删除冗余表述',
      );
      final styleFromJson = PolishStyle.fromJson(<String, dynamic>{
        'id': 'concise',
        'name': '简洁有力',
        'description': '删除冗余表述',
      });
      expect(styleFromJson.id, style.id);
      expect(styleFromJson.name, style.name);

      final result = PolishResult.fromJson(<String, dynamic>{
        'original': '今天天气不错',
        'polished': '晴。',
        'styleId': 'concise',
        'styleName': '简洁有力',
        'wordCountBefore': 6,
        'wordCountAfter': 2,
      });
      expect(result.polished, '晴。');
      expect(result.styleName, '简洁有力');
      expect(result.wordCountBefore, 6);
      expect(result.wordCountAfter, 2);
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
    expect(find.text('周四'), findsOneWidget);
    expect(find.text('冬日午后'), findsOneWidget);
    expect(find.text('分类 · 生活'), findsOneWidget);
    expect(find.text('#心情'), findsOneWidget);
  });

  testWidgets('日记卡片空标题回退到日期默认标题并显示 Markdown 标记', (tester) async {
    const entry = DiaryEntry(
      id: '2',
      title: '',
      content: '## 随手记',
      isMarkdown: true,
      date: '2026-12-24',
      createdAt: 1,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: DidaDiaryCard(entry: entry, onTap: () {})),
      ),
    );
    expect(find.text('2026-12-24日记'), findsOneWidget);
    expect(find.text('MD'), findsOneWidget);
    expect(tester.takeException(), isNull);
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
    // 标题留空时按当前日期自动命名，与网页版一致。
    expect(find.textContaining('留空则自动命名为'), findsOneWidget);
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

  testWidgets('Markdown 预览渲染标题、加粗、列表与引用', (tester) async {
    const md = '# 今日小结\n\n**开心**的一天，写点 *随笔* 与 `代码`。\n\n'
        '> 引用一句话\n\n- 第一项\n- 第二项\n\n---\n\n```\nfinal a = 1;\n```';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: SingleChildScrollView(
            child: DidaMarkdownView(markdown: md),
          ),
        ),
      ),
    );
    expect(find.text('今日小结'), findsOneWidget);
    // 引用与行内加粗都走 RichText 的 TextSpan，按纯文本查找。
    expect(
      find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().contains('引用一句话'),
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().contains('第一项'),
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().contains('第二项'),
      ),
      findsOneWidget,
    );
    expect(find.text('final a = 1;'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('编辑页提供 AI 润色与 Markdown 预览切换', (tester) async {
    tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: DidaDiaryEditorPage(onUnauthorized: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('AI 润色'), findsOneWidget);
    expect(find.text('预览'), findsOneWidget);
    // 顶部右上角快捷保存 + 底部主按钮，长文无需滚到底。
    expect(find.byTooltip('保存日记'), findsOneWidget);
    // 正文为空时 AI 润色按钮禁用，不出现字数统计。
    expect(find.text('0 字'), findsNothing);

    await tester.enterText(
      find.byWidgetPredicate(
        (w) => w is TextField && w.maxLines == null,
      ),
      '# 今日小结\n\n**加粗**正文',
    );
    await tester.pump();
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Text &&
            w.data != null &&
            w.data!.endsWith('字') &&
            w.data!.contains(' '),
      ),
      findsWidgets,
    );
    await tester.tap(find.text('预览'));
    await tester.pumpAndSettle();
    expect(find.text('今日小结'), findsOneWidget);
    expect(find.text('继续编辑'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('设置页提供 JSON 导出备份与导入恢复入口', (tester) async {
    tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: DidaDiarySettingsPage(onSessionChanged: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('导出备份'), findsOneWidget);
    expect(find.text('导入恢复'), findsOneWidget);
    // 分组标题让备份与站点操作层次更清晰。
    expect(find.text('数据备份'), findsOneWidget);
    expect(find.text('站点与账号'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('AI 润色抽屉内置 3 个自定义提示词示例', () {
    expect(kDidaPolishExamples.length, 3);
    expect(kDidaPolishExamples.map((e) => e['title']), [
      '古文言风格',
      '科技术语风格',
      '儿童故事风格',
    ]);
    for (final example in kDidaPolishExamples) {
      expect(example['prompt'], contains('仅输出重写后的内容'));
    }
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
          final body = raw.isEmpty ? <String, dynamic>{} : jsonDecode(raw);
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
          } else if (req.method == 'GET' &&
              req.uri.path == '/api/polish-styles') {
            data = [
              <String, dynamic>{
                'id': 'concise',
                'name': '简洁有力',
                'description': '删除冗余表述',
              },
              <String, dynamic>{
                'id': 'poetic',
                'name': '诗意优美',
                'description': '提升文字意境',
              },
            ];
          } else if (req.method == 'POST' && req.uri.path == '/api/polish') {
            final text = (body['content'] ?? '').toString();
            final custom = body['customSystemPrompt']?.toString();
            final styleId = body['styleId']?.toString();
            if (text.isEmpty) {
              status = 400;
              error = '缺少必要参数：content';
            } else if (text.length > 5000) {
              status = 400;
              error = '内容过长，请限制在5000字以内';
            } else if (custom == null && styleId == null) {
              status = 400;
              error = '必须提供 styleId 或 customSystemPrompt';
            } else {
              final polished =
                  custom != null ? '【自定义】$text' : '【$styleId】$text';
              data = <String, dynamic>{
                'original': text,
                'polished': polished,
                'styleId': styleId,
                'styleName': custom != null ? '自定义风格' : '简洁有力',
                'wordCountBefore': text.length,
                'wordCountAfter': polished.length,
              };
            }
          } else if (req.method == 'GET' &&
              req.uri.path == '/api/diaries-export') {
            data = entries.values.toList();
          } else if (req.method == 'POST' &&
              req.uri.path == '/api/diaries/import') {
            if (body is! List) {
              status = 400;
              error = '无效的数据格式';
            } else {
              for (final it in body) {
                final id = 'import-${entries.length + 1}';
                entries[id] = <String, dynamic>{
                  'id': id,
                  'title': it['title'] ?? '无题',
                  'content': it['content'] ?? '',
                  'isMarkdown': it['isMarkdown'] ?? 0,
                  'tags': it['tags'] ?? '[]',
                  'categories': it['categories'] ?? '[]',
                  'date': it['date'] ?? '2026-12-24',
                  'createdAt': 1766540000000,
                  'isLocked': 1,
                };
              }
              data = <String, dynamic>{'count': body.length};
            }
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

        // V2：AI 润色风格与预设 / 自定义润色。
        final styles = await api.fetchPolishStyles();
        expect(styles.length, 2);
        expect(styles.first.name, '简洁有力');
        final preset = await api.polish(
          content: '今天天气很好',
          styleId: 'concise',
        );
        expect(preset.polished, '【concise】今天天气很好');
        expect(preset.styleName, '简洁有力');
        expect(preset.wordCountBefore, 6);
        final custom = await api.polish(
          content: '今天天气很好',
          customSystemPrompt: '用文言重写',
        );
        expect(custom.polished, '【自定义】今天天气很好');
        expect(custom.styleName, '自定义风格');

        // V2：导出与导入 JSON 备份（服务端直接接收数组）。
        final exported = await api.exportDiaries();
        expect(exported.length, 1);
        expect(exported.first.title, '改了标题');
        final count = await api.importDiaries(exported);
        expect(count, 1);
        final afterImport = await api.fetchDiaries();
        expect(afterImport.total, 2);

        // 清理全部日记，验证删除生效。
        for (final item in afterImport.items) {
          await api.deleteDiary(item.id);
        }
        final empty = await api.fetchDiaries();
        expect(empty.items, isEmpty);
        api.close();
      },
          createHttpClient: (context) =>
              _RealHttpOverrides().createHttpClient(context));
    });
  });
}
