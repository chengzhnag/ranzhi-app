import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranzhi_app/features/aura_notify/data/aura_api.dart';
import 'package:ranzhi_app/features/aura_notify/data/aura_models.dart';
import 'package:ranzhi_app/features/aura_notify/data/aura_store.dart';
import 'package:ranzhi_app/features/aura_notify/ui/aura_channel_editor_page.dart';
import 'package:ranzhi_app/features/aura_notify/ui/aura_home_page.dart';
import 'package:ranzhi_app/features/aura_notify/ui/aura_logs_tab.dart';
import 'package:ranzhi_app/features/aura_notify/ui/aura_login_page.dart';
import 'package:ranzhi_app/features/aura_notify/ui/aura_main_page.dart';
import 'package:ranzhi_app/features/aura_notify/ui/aura_setup_page.dart';
import 'package:ranzhi_app/features/aura_notify/ui/aura_tasks_tab.dart';
import 'package:ranzhi_app/features/aura_notify/ui/aura_markdown_view.dart';
import 'package:ranzhi_app/features/aura_notify/ui/aura_task_detail_page.dart';
import 'package:ranzhi_app/features/aura_notify/ui/aura_task_editor_page.dart';
import 'package:ranzhi_app/features/aura_notify/ui/aura_time_grid_picker.dart';
import 'package:ranzhi_app/features/aura_notify/ui/aura_widgets.dart';
import 'package:ranzhi_app/features/toolbox_home/data/home_order_store.dart';
import 'package:ranzhi_app/features/toolbox_home/ui/toolbox_home_page.dart';
import 'package:ranzhi_app/shared/theme.dart';

const _jwt = 'aura-test-jwt-7d';

/// 在 flutter_test 的 HttpClient 拦截之外创建真实客户端，用于本地回环模拟服务。
class _RealHttpOverrides extends HttpOverrides {
  @override
  // ignore: unnecessary_overrides
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context);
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

/// 富文本行内样式（粗体 / 行内代码 / 链接）不在 Text widget 中，
/// 直接检查 RichText 的纯文本以验证 Markdown 解析结果。
void _expectRichTextContains(WidgetTester tester, String needle) {
  final matches = tester
      .widgetList<RichText>(find.byType(RichText))
      .where((w) => w.text.toPlainText().contains(needle));
  expect(matches, isNotEmpty, reason: '应渲染包含「$needle」的富文本');
}

void _resetStore() {
  AuraStore.apiFactory = null;
  AuraStore.instance.seedForTest(
    domain: 'https://aura.test',
    session: const AuraSession(token: _jwt),
  );
}

void main() {
  tearDown(() async {
    AuraStore.apiFactory = null;
    await AuraStore.instance.clearDomain();
  });

  group('Aura Notify 数据模型', () {
    test('渠道配置与任务 JSON 字符串字段正确解析', () {
      final channel = AuraChannel.fromJson(<String, dynamic>{
        'id': 3,
        'name': '工作群',
        'type': 'dingtalk',
        'config': '{"webhookUrl":"https://hook.test","secret":"s"}',
        'is_active': 1,
      });
      expect(channel.isActive, isTrue);
      expect(channel.typeLabel, '钉钉机器人');
      expect(channel.configMap()['webhookUrl'], 'https://hook.test');

      final task = AuraTask.fromJson(<String, dynamic>{
        'id': 7,
        'name': '每日站会',
        'title': '站会提醒',
        'content': '请准时参加',
        'task_type': 'recurring',
        'start_date': '2026-01-01',
        'end_date': '2026-12-31',
        'frequency': '["09:00","14:30"]',
        'channel_ids': '[1,3]',
        'date_types': 'workday',
        'status': 'active',
      });
      expect(task.frequencyList(), ['09:00', '14:30']);
      expect(task.channelIdList(), [1, 3]);
      expect(task.taskTypeLabel, '周期任务');
      expect(task.dateTypeLabel, '工作日');
      expect(task.scheduleCaption, contains('2026-01-01 ~ 2026-12-31'));
      expect(task.scheduleCaption, contains('09:00 · 14:30'));

      final trigger = AuraTriggerResult.fromJson(<String, dynamic>{
        'total': 2,
        'success': 1,
        'failed': 1,
        'results': [
          <String, dynamic>{
            'channelId': 1,
            'channelName': '钉钉',
            'success': true,
          },
          <String, dynamic>{
            'channelId': 2,
            'channelName': '邮件',
            'success': false,
            'error': 'invalid key',
          },
        ],
      });
      expect(trigger.summaryText, '成功 1 / 共 2 个渠道，失败 1 个');
      expect(trigger.results.last.error, 'invalid key');
      expect(AuraConst.channelTypes.length, 7);
    });
  });

  group('Aura Notify API（本地回环模拟服务）', () {
    test('健康检查、Set-Cookie 登录、Bearer 鉴权与核心接口', () async {
      await HttpOverrides.runZoned(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final base = 'http://127.0.0.1:${server.port}';
        Map<String, dynamic>? lastTaskBody;
        Map<String, dynamic>? lastNoticeBody;
        String? lastLogQuery;

        server.listen((req) async {
          final raw = await utf8.decoder.bind(req).join();
          final body = raw.isEmpty
              ? <String, dynamic>{}
              : jsonDecode(raw) as Map<String, dynamic>;
          final q = req.uri.queryParameters;
          final authorized =
              req.headers.value('authorization') == 'Bearer $_jwt';
          final path = req.uri.path;
          Map<String, dynamic> envelope(dynamic data,
                  {Map<String, dynamic>? meta, String message = 'ok'}) =>
              <String, dynamic>{
                'code': 0,
                'success': true,
                'message': message,
                'data': data,
                if (meta != null) 'meta': meta,
              };
          Map<String, dynamic> fail(String message, [int status = 400]) =>
              <String, dynamic>{
                'code': -1,
                'success': false,
                'message': message,
                'data': null,
              };

          dynamic payload;
          int status = 200;
          if (path == '/api/health') {
            payload =
                envelope(<String, dynamic>{'service': 'notification-api'});
          } else if (path == '/api/auth/login') {
            if (body['password'] != '123456') {
              status = 401;
              payload = fail('密码错误', 401);
            } else {
              req.response.headers.add(
                'Set-Cookie',
                'token=$_jwt; HttpOnly; Path=/; Max-Age=604800; SameSite=Lax',
              );
              payload = envelope(<String, dynamic>{
                'username': 'admin',
                'role': 'administrator',
              }, message: '登录成功');
            }
          } else if (req.method == 'POST' && path == '/api/common/notice') {
            // 后端 /api/common/* 未挂 authMiddleware，公开可调用。
            lastNoticeBody = body;
            payload = envelope(<String, dynamic>{
              'results': <dynamic>[
                <String, dynamic>{
                  'channelId': 1,
                  'channelName': '钉钉群',
                  'success': true,
                },
              ],
            });
          } else if (!authorized) {
            status = 401;
            payload = fail('未授权访问', 401);
          } else if (req.method == 'GET' && path == '/api/tasks/active-count') {
            payload =
                envelope(<String, dynamic>{'activeCount': 2, 'totalCount': 3});
          } else if (req.method == 'GET' && path == '/api/channels/all') {
            payload = envelope(<dynamic>[
              <String, dynamic>{
                'id': 1,
                'name': '钉钉群',
                'type': 'dingtalk',
                'config': '{"webhookUrl":"https://hook.test"}',
                'is_active': 1,
              },
            ]);
          } else if (req.method == 'GET' && path == '/api/tasks') {
            payload = envelope(
              <dynamic>[
                <String, dynamic>{
                  'id': 11,
                  'name': '每日提醒',
                  'title': '提醒',
                  'content': '内容',
                  'task_type': 'permanent',
                  'frequency': '["09:00"]',
                  'channel_ids': '[1]',
                  'date_types': 'all',
                  'status': 'active',
                },
              ],
              meta: <String, dynamic>{
                'total': 1,
                'page': 1,
                'pageSize': 20,
                'totalPages': 1,
              },
            );
          } else if (req.method == 'POST' && path == '/api/tasks') {
            lastTaskBody = body;
            payload = envelope(<String, dynamic>{
              'id': 12,
              ...body,
            });
          } else if (req.method == 'POST' && path == '/api/tasks/11/trigger') {
            payload = envelope(<String, dynamic>{
              'total': 1,
              'success': 1,
              'failed': 0,
              'results': <dynamic>[
                <String, dynamic>{
                  'channelId': 1,
                  'channelName': '钉钉群',
                  'success': true,
                }
              ],
            });
          } else if (req.method == 'GET' && path == '/api/logs') {
            lastLogQuery = q.toString();
            payload = envelope(
              <dynamic>[
                <String, dynamic>{
                  'id': 99,
                  'task_id': 11,
                  'channel_id': 1,
                  'task_name': '每日提醒',
                  'channel_name': '钉钉群',
                  'status': 'success',
                  'executed_at': '2026-12-31 09:00:00',
                },
              ],
              meta: <String, dynamic>{
                'total': 1,
                'page': 1,
                'pageSize': 20,
                'totalPages': 1,
              },
            );
          } else if (req.method == 'DELETE' && path == '/api/logs') {
            payload = envelope(<String, dynamic>{'deleted': 3});
          } else {
            status = 404;
            payload = fail('not found', 404);
          }
          req.response.statusCode = status;
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode(payload));
          await req.response.close();
        });

        final api = AuraApi(baseUrl: base);
        await api.probe();

        // 未登录时访问业务接口应被识别为 401。
        await expectLater(
          api.fetchAllChannels(),
          throwsA(predicate<dynamic>(
            (e) => e is AuraApiException && e.isUnauthorized,
          )),
        );
        final session = await api.login(password: '123456');
        expect(session.token, _jwt);
        expect(session.username, 'admin');

        final authed = AuraApi(baseUrl: base, token: session.token);
        expect(await authed.fetchActiveCount(), 2);
        expect((await authed.fetchAllChannels()).single.name, '钉钉群');
        final tasks = await authed.fetchTasks(page: 1, pageSize: 20);
        expect(tasks.total, 1);
        expect(tasks.items.single.frequencyList(), ['09:00']);
        await authed.createTask(<String, dynamic>{
          'name': '新任务',
          'title': '标题',
          'content': '内容',
          'task_type': 'permanent',
          'frequency': '["08:00"]',
          'channel_ids': '[1]',
          'date_types': 'all',
        });
        expect(lastTaskBody!['frequency'], '["08:00"]');
        expect(lastTaskBody!['channel_ids'], '[1]');
        expect((await authed.triggerTask(11)).summaryText, '成功 1 / 共 1 个渠道');
        final logs = await authed.fetchLogs(status: 'success');
        expect(logs.items.single.taskName, '每日提醒');
        expect(lastLogQuery, contains('status: success'));
        expect(await authed.clearLogs(status: 'failed'), 3);
        final quick = await authed.sendQuickNotice(
            title: '标题', content: '内容', channels: ['dingtalk']);
        expect(quick.single.success, isTrue);
        expect(lastNoticeBody!['channels'], ['dingtalk']);
        authed.close();
        api.close();
      },
          createHttpClient: (context) =>
              _RealHttpOverrides().createHttpClient(context));
    });
  });

  group('Aura Notify 状态与三态入口', () {
    testWidgets('未配置时展示项目介绍与服务地址页', (tester) async {
      _setTestViewport(tester);
      await AuraStore.instance.clearDomain();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const AuraHomePage(),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(AuraSetupPage), findsOneWidget);
      expect(find.text('Aura Notify · 通知中心'), findsOneWidget);
      expect(find.text('测试连接'), findsOneWidget);
      expect(find.text('连接并继续'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('已配置未登录时进入独立管理员密码登录页', (tester) async {
      _setTestViewport(tester);
      AuraStore.instance.seedForTest(
          domain: 'https://aura.test', session: const AuraSession(token: ''));
      AuraStore.apiFactory = (_, __) => _FakeAuraApi();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const AuraHomePage(),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(AuraLoginPage), findsOneWidget);
      expect(find.text('管理员密码'), findsOneWidget);
      expect(find.text('换一个服务地址'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('四个 Tab 的头部名称与描述各不相同且带刷新设置', (tester) async {
      _setTestViewport(tester);
      _resetStore();
      final store = AuraStore.instance;
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await store.refresh();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: store),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final headers = [
        ['概览', 'Aura Notify', 'AURA NOTIFY'],
        ['任务', '通知任务', 'TASKS'],
        ['渠道', '推送渠道', 'CHANNELS'],
        ['日志', '执行历史', 'HISTORY'],
      ];
      for (final h in headers) {
        await tester.tap(find.text(h[0]));
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.text(h[1]), findsWidgets);
        expect(find.text(h[2]), findsOneWidget);
        expect(find.byTooltip('设置'), findsOneWidget);
        expect(find.byTooltip('刷新数据'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('头部刷新按钮点击后给出 toast 反馈', (tester) async {
      _setTestViewport(tester);
      _resetStore();
      AuraStore.apiFactory = (_, __) => _FakeAuraApi();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.byTooltip('刷新数据'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(SnackBar), findsOneWidget);
      expect(
          (tester.widget<SnackBar>(find.byType(SnackBar)).content as Text).data,
          anyOf('已刷新 Aura Notify 数据', '已是最新数据'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('概览快速发一条可发送即时通知并弹结果', (tester) async {
      _setTestViewport(tester, height: 1400);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await AuraStore.instance.refresh();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.enterText(
          find.byKey(const ValueKey<String>('aura_field_通知标题')), '临时提醒');
      await tester.enterText(
          find.byKey(const ValueKey<String>('aura_field_通知内容（支持 Markdown）')),
          '记得打卡');
      await tester.tap(find.text('立即发送'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('即时通知已发送'), findsOneWidget);
      expect(find.text('成功 1 / 共 1 个渠道'), findsOneWidget);
      expect(fake.lastNoticeTitle, '临时提醒');
      expect(tester.takeException(), isNull);
    });

    testWidgets('任务编辑页可新建单次任务并提交 JSON 字符串', (tester) async {
      _setTestViewport(tester, height: 1500);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraTaskEditorPage(
          store: AuraStore.instance,
          channels: fake.channels,
        ),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.enterText(
          find.byKey(const ValueKey<String>('aura_field_任务名称 *')), '交房租提醒');
      await tester.tap(find.text('单次执行'));
      await tester.pump();
      await tester.enterText(
          find.byKey(const ValueKey<String>('aura_field_执行日期 *')),
          '2026-12-31');
      await tester.enterText(
          find.byKey(const ValueKey<String>('aura_field_通知标题 *')), '该交房租啦');
      await tester.enterText(
          find.byKey(const ValueKey<String>('aura_field_通知内容 *（支持 Markdown）')),
          '本月房租');
      await tester.tap(find.text('保存任务'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(fake.createdTask, isNotNull);
      expect(fake.createdTask!['name'], '交房租提醒');
      expect(fake.createdTask!['task_type'], 'single');
      expect(fake.createdTask!['execute_date'], '2026-12-31');
      expect(jsonDecode(fake.createdTask!['frequency'] as String), ['09:00']);
      expect(jsonDecode(fake.createdTask!['channel_ids'] as String), [1]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('渠道编辑页切换类型时显示对应配置字段并支持测试消息', (tester) async {
      _setTestViewport(tester, height: 1500);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraChannelEditorPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Webhook URL *'), findsOneWidget);
      await tester.tap(find.text('Telegram 机器人'));
      await tester.pump();
      expect(find.text('Bot Token *'), findsOneWidget);
      expect(find.text('Chat ID *'), findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey<String>('aura_field_渠道名称 *')),
          '我的 Telegram');
      await tester.enterText(
          find.byKey(const ValueKey<String>('aura_field_Bot Token *')),
          'bot-token');
      await tester.enterText(
          find.byKey(const ValueKey<String>('aura_field_Chat ID *')), '-1001');
      await tester.tap(find.text('发送测试消息'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(fake.lastTestType, 'telegram');
      expect(jsonDecode(fake.lastTestConfig!)['chatId'], '-1001');
      expect(find.text('测试消息已发送，请到对应 App 查收'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('登录态失效时回到登录页', (tester) async {
      _setTestViewport(tester);
      _resetStore();
      AuraStore.apiFactory = (_, __) => _FakeAuraApi(unauthorized: true);
      final store = AuraStore.instance;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const AuraHomePage(),
      ));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(store.loggedIn, isFalse);
      expect(find.byType(AuraLoginPage), findsOneWidget);
      expect(find.text('登录态已失效，请输入管理员密码重新登录'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('首页出现第 12 张 Aura Notify 卡片并显示运行中任务数', (tester) async {
      _setTestViewport(tester, height: 2400);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await AuraStore.instance.refresh();
      await HomeOrderStore.instance.reset();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const ToolboxHomePage(),
      ));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(HomeOrderStore.instance.order.length, 12);
      expect(HomeOrderStore.instance.order.last, 'aura_notify');
      expect(find.text('Aura Notify'), findsWidgets);
      expect(find.text('定时提醒与多渠道推送中心'), findsOneWidget);
      expect(find.text('运行中任务'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('任务 Tab 可筛选、手动触发并展示各渠道结果', (tester) async {
      _setTestViewport(tester, height: 1400);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await AuraStore.instance.refresh();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('任务'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('每日提醒'), findsWidgets);
      expect(find.text('共 1 个任务'), findsOneWidget);
      await tester.tap(find.text('立即触发'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('已手动触发「每日提醒」'), findsOneWidget);
      expect(find.text('成功 1 / 共 1 个渠道'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('渠道 Tab 可发起测试消息并删除渠道', (tester) async {
      _setTestViewport(tester, height: 1400);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await AuraStore.instance.refresh();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('渠道'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('钉钉群'), findsOneWidget);
      await tester.tap(find.text('测试消息'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(fake.lastTestType, 'dingtalk');
      expect(find.text('测试消息已发送，请到对应 App 查收'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('日志 Tab 可按失败筛选并打开清理确认', (tester) async {
      _setTestViewport(tester, height: 1400);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await AuraStore.instance.refresh();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('日志'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('每日提醒'), findsWidgets);
      expect(find.text('共 1 条记录'), findsOneWidget);
      await tester.tap(find.text('清理'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('清理执行日志'), findsOneWidget);
      expect(find.text('仅失败'), findsOneWidget);
      expect(find.text('30天前'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('设置页退出登录后回到独立登录页', (tester) async {
      _setTestViewport(tester, height: 1400);
      _resetStore();
      AuraStore.apiFactory = (_, __) => _FakeAuraApi();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const AuraHomePage(),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.byTooltip('设置'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Aura Notify 设置'), findsOneWidget);
      await tester.tap(find.text('退出登录'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('确认退出登录'), findsNothing);
      expect(find.text('退出后需要重新输入管理员密码才能进入，确定吗？'), findsOneWidget);
      await tester.tap(find.text('退出'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(AuraStore.instance.loggedIn, isFalse);
      expect(find.byType(AuraLoginPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Aura Notify 体验与视觉优化', () {
    test('写操作递增 dataVersion 并通知界面刷新', () async {
      _resetStore();
      AuraStore.apiFactory = (_, __) => _FakeAuraApi();
      final store = AuraStore.instance;
      await store.refresh();
      var notified = 0;
      store.addListener(() => notified++);
      final before = store.dataVersion;
      await store.toggleTask(11);
      await store.sendQuickNotice(title: '测试', content: '内容');
      expect(store.dataVersion, before + 2);
      expect(notified, greaterThanOrEqualTo(2));
    });

    testWidgets('任务搜索输入即筛选，清空后恢复列表', (tester) async {
      _setTestViewport(tester, height: 1400);
      _resetStore();
      AuraStore.apiFactory = (_, __) => _FakeAuraApi();
      await AuraStore.instance.refresh();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('任务'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('共 1 个任务'), findsOneWidget);
      final field = find.byKey(const ValueKey<String>('aura_task_search'));
      await tester.enterText(field, '不存在的任务');
      await tester.pump(const Duration(milliseconds: 320));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('共 0 个任务'), findsOneWidget);
      expect(find.text('没有找到匹配的任务'), findsOneWidget);
      await tester.tap(find.byTooltip('清空搜索'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('共 1 个任务'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('长表单校验错误就地显示在固定底部操作栏', (tester) async {
      _setTestViewport(tester);
      _resetStore();
      AuraStore.apiFactory = (_, __) => _FakeAuraApi();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraTaskEditorPage(
          store: AuraStore.instance,
          channels: const [],
        ),
      ));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('保存任务'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('任务名称、通知标题与通知内容均为必填'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('敏感配置字段支持显示与隐藏切换', (tester) async {
      _setTestViewport(tester, height: 1500);
      _resetStore();
      AuraStore.apiFactory = (_, __) => _FakeAuraApi();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraChannelEditorPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('Telegram 机器人'));
      await tester.pump();
      expect(find.byTooltip('显示内容'), findsWidgets);
      await tester.tap(find.byTooltip('显示内容').last);
      await tester.pump();
      expect(find.byTooltip('隐藏内容'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Aura Notify V2', () {
    test('快速通知模板序列化与任务执行统计', () async {
      _resetStore();
      AuraStore.apiFactory = (_, __) => _FakeAuraApi();
      expect(AuraNoticeTemplate.builtins.length, 3);

      final tpl = AuraNoticeTemplate.builtins.first;
      final restored = AuraNoticeTemplate.fromJson(tpl.toJson());
      expect(restored.name, tpl.name);
      expect(restored.builtin, isTrue);

      final stats = AuraTaskStats.fromLogs(const [
        AuraLog(id: 1, taskId: 1, channelId: 1, status: 'success'),
        AuraLog(
            id: 2,
            taskId: 1,
            channelId: 1,
            status: 'failed',
            errorMessage: 'bad token'),
        AuraLog(id: 3, taskId: 1, channelId: 1, status: 'success'),
      ]);
      expect(stats.total, 3);
      expect(stats.success, 2);
      expect(stats.failed, 1);
      expect(stats.successPercent, 67);
      expect(stats.lastStatus, 'success');

      final store = AuraStore.instance;
      await store.refresh();
      final taskStats = await store.loadTaskStats(11);
      expect(taskStats.total, 1);
      expect(taskStats.successPercent, 100);

      final before = store.dataVersion;
      await store.saveTemplate(
        name: '磁盘告警',
        title: '告警',
        content: '**磁盘满**',
        channels: const ['dingtalk'],
      );
      expect(store.templates.length, 4);
      expect(store.dataVersion, before + 1);
      final saved = store.templates.firstWhere((t) => t.name == '磁盘告警');
      expect(saved.channels, ['dingtalk']);
      await store.deleteTemplate(saved.id);
      expect(store.templates.length, 3);
    });

    testWidgets('Markdown 渲染支持标题、粗体、列表、引用与代码块', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: SingleChildScrollView(
            child: AuraMarkdownView(
              data: '# 标题\n\n**加粗** 与 `代码`\n\n- 项目一\n- 项目二\n\n'
                  '> 引用说明\n\n```dart\nprint(1);\n```\n\n'
                  '[项目主页](https://example.com)',
            ),
          ),
        ),
      ));
      expect(find.text('标题'), findsOneWidget);
      _expectRichTextContains(tester, '加粗');
      _expectRichTextContains(tester, '代码');
      _expectRichTextContains(tester, '项目一');
      _expectRichTextContains(tester, '引用说明');
      expect(find.text('print(1);'), findsOneWidget);
      _expectRichTextContains(tester, '项目主页');
      expect(tester.takeException(), isNull);
    });

    testWidgets('任务编辑器时间点网格多选与 Markdown 预览', (tester) async {
      _setTestViewport(tester, height: 1500);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraTaskEditorPage(
          store: AuraStore.instance,
          channels: fake.channels,
        ),
      ));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(AuraTimeGridPicker), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('aura_time_chip_09:00')),
          findsOneWidget);
      expect(find.textContaining('每 30 分钟检查一次'), findsOneWidget);
      final tenOClock =
          find.byKey(const ValueKey<String>('aura_time_cell_10:00'));
      await tester.tap(tenOClock);
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('aura_time_chip_10:00')),
          findsOneWidget);
      // 再点一次可以取消选中
      await tester.tap(tenOClock);
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('aura_time_chip_10:00')),
          findsNothing);
      await tester.tap(tenOClock);
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('aura_time_chip_10:00')),
          findsOneWidget);

      await tester.enterText(
          find.byKey(const ValueKey<String>('aura_field_任务名称 *')), '网格时间提醒');
      await tester.enterText(
          find.byKey(const ValueKey<String>('aura_field_通知标题 *')), '提醒');
      await tester.enterText(
          find.byKey(const ValueKey<String>('aura_field_通知内容 *（支持 Markdown）')),
          '**记得打卡**');
      await tester.tap(find.text('预览'));
      await tester.pump();
      expect(find.byType(AuraMarkdownView), findsOneWidget);
      _expectRichTextContains(tester, '记得打卡');
      await tester.tap(find.text('编辑'));
      await tester.pump();

      await tester.enterText(
          find.byKey(const ValueKey<String>('aura_field_任务名称 *')), '网格时间提醒');
      await tester.tap(find.text('保存任务'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(fake.createdTask, isNotNull);
      expect(jsonDecode(fake.createdTask!['frequency'] as String),
          ['09:00', '10:00']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('快速通知模板可一键填入、Markdown 预览与保存', (tester) async {
      _setTestViewport(tester, height: 1500);
      _resetStore();
      AuraStore.apiFactory = (_, __) => _FakeAuraApi();
      await AuraStore.instance.refresh();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('模板'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('服务告警'), findsWidgets);
      await tester.tap(find.text('服务告警').first);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
          (tester
                  .widget<TextField>(
                      find.byKey(const ValueKey<String>('aura_field_通知标题')))
                  .controller!)
              .text,
          '服务告警');
      await tester.tap(find.text('预览'));
      await tester.pump();
      _expectRichTextContains(tester, '告警');
      expect(find.byType(AuraMarkdownView), findsOneWidget);

      await tester.tap(find.text('存为模板'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.enterText(
          find.byKey(const ValueKey<String>('aura_field_模板名称')), '磁盘告警');
      await tester.tap(find.text('保存'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(AuraStore.instance.templates.length, 4);
      await tester.tap(find.text('模板'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('磁盘告警'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('任务详情卡展示成功率、执行计划与原文切换', (tester) async {
      _setTestViewport(tester, height: 1500);
      _resetStore();
      AuraStore.apiFactory = (_, __) => _FakeAuraApi();
      await AuraStore.instance.refresh();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('任务'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.byTooltip('查看详情与成功率'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(AuraTaskDetailPage), findsOneWidget);
      expect(find.text('执行成功率'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      expect(find.text('最近执行结果'), findsOneWidget);
      expect(find.text('执行计划'), findsOneWidget);
      expect(find.byType(AuraMarkdownView), findsOneWidget);
      await tester.tap(find.text('查看原文'));
      await tester.pump();
      expect(find.byType(AuraMarkdownView), findsNothing);
      await tester.tap(find.text('预览效果'));
      await tester.pump();
      expect(find.byType(AuraMarkdownView), findsOneWidget);
      await tester.tap(find.text('立即触发'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('已手动触发「每日提醒」'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('头部显示上次更新时间且刷新保持同步', (tester) async {
      _setTestViewport(tester);
      _resetStore();
      AuraStore.apiFactory = (_, __) => _FakeAuraApi();
      await AuraStore.instance.refresh();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.textContaining('上次更新 ·'), findsOneWidget);
      await tester.tap(find.byTooltip('刷新数据'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.textContaining('上次更新 ·'), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('启停任务后概览运行中数字即时同步', (tester) async {
      _setTestViewport(tester);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await AuraStore.instance.refresh();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('2'), findsOneWidget);
      await tester.tap(find.text('任务'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.byTooltip('暂停任务'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(AuraStore.instance.activeCount, 1);
      expect(find.text('任务已暂停'), findsOneWidget);
      await tester.tap(find.text('概览'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // 运行中任务、全部任务、渠道三张卡都应为 1，不应残留旧数字 2。
      expect(find.text('1'), findsNWidgets(3));
      expect(find.text('2'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('任务详情首屏可启停与删除，日志只请求一次', (tester) async {
      _setTestViewport(tester, height: 1500);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await AuraStore.instance.refresh();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('任务'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final logsBeforeDetail = fake.logRequests;
      await tester.tap(find.byTooltip('查看详情与成功率'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // 成功率与最近 5 条共用同一次日志请求，不再重复调用两次接口。
      expect(fake.logRequests - logsBeforeDetail, 1);
      expect(find.text('暂停'), findsOneWidget);
      expect(find.byTooltip('更多操作'), findsOneWidget);
      await tester.tap(find.text('暂停'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(fake.activeCount, 1);
      await tester.tap(find.byTooltip('更多操作'));
      await tester.pump();
      expect(find.text('删除任务'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('半小时时间点网格支持取消、统一渠道选择与等高输入行', (tester) async {
      _setTestViewport(tester, height: 1900);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      final channels = [
        ...fake.channels,
        const AuraChannel(
          id: 2,
          name: '备用飞书',
          type: 'feishu',
          config: '{}',
          isActive: false,
        ),
        const AuraChannel(
          id: 3,
          name: '邮件通知',
          type: 'resend',
          config: '{}',
          isActive: true,
        ),
      ];
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraTaskEditorPage(
          store: AuraStore.instance,
          channels: channels,
        ),
      ));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.textContaining('每 30 分钟检查一次'), findsOneWidget);
      final halfPastNine =
          find.byKey(const ValueKey<String>('aura_time_cell_09:30'));
      expect(halfPastNine, findsOneWidget);
      await tester.tap(halfPastNine);
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('aura_time_chip_09:30')),
          findsOneWidget);
      await tester.tap(halfPastNine);
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('aura_time_chip_09:30')),
          findsNothing);

      // 日期输入行左右高度完全一致
      await tester.tap(find.text('单次执行'));
      await tester.pump();
      final dateRow = find.ancestor(
        of: find.byKey(const ValueKey<String>('aura_field_执行日期 *')),
        matching: find.byType(Row),
      );
      expect(
        tester
            .getSize(find
                .descendant(of: dateRow, matching: find.byType(TextField))
                .first)
            .height,
        tester
            .getSize(find
                .descendant(
                    of: dateRow, matching: find.byType(AuraSecondaryButton))
                .first)
            .height,
      );

      // 渠道选择与快速发一条统一为点击选中 / 再点取消
      expect(find.byType(AuraChannelSelector), findsOneWidget);
      final firstChannelChip =
          find.byKey(const ValueKey<String>('aura_channel_option_1'));
      expect(find.text('已选 2 个 · 再点一次可取消'), findsOneWidget);
      await tester.tap(firstChannelChip);
      await tester.pump();
      expect(find.text('已选 1 个 · 再点一次可取消'), findsOneWidget);
      await tester.tap(firstChannelChip);
      await tester.pump();
      expect(find.text('已选 2 个 · 再点一次可取消'), findsOneWidget);

      expect(find.byType(AuraMarkdownEditor), findsOneWidget);
      expect(tester.getSize(find.byType(AuraChoiceChip).first).height,
          greaterThanOrEqualTo(40));
      expect(find.textContaining('已停用'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Aura Notify 第四轮体验修复', () {
    testWidgets('快速发一条输入框更高且渠道可选中再取消', (tester) async {
      _setTestViewport(tester, height: 1400);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await AuraStore.instance.refresh();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.getSize(find.byType(AuraMarkdownEditor)).height,
          greaterThanOrEqualTo(160));
      expect(find.text('点击渠道选中，再点一次可取消'), findsOneWidget);
      final dingtalk =
          find.byKey(const ValueKey<String>('aura_channel_option_dingtalk'));
      await tester.tap(dingtalk);
      await tester.pump();
      expect(find.text('已选 1 个 · 再点一次可取消'), findsOneWidget);
      await tester.tap(dingtalk);
      await tester.pump();
      expect(find.text('点击渠道选中，再点一次可取消'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('四个 Tab 首次加载均展示骨架屏', (tester) async {
      _setTestViewport(tester, height: 1000);
      _resetStore();
      final fake = _FakeAuraApi()
        ..fetchDelay = const Duration(milliseconds: 600);
      AuraStore.apiFactory = (_, __) => fake;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: AuraStore.instance),
      ));
      expect(find.byType(AuraSkeletonList), findsWidgets);
      for (final label in ['任务', '渠道', '日志']) {
        await tester.tap(find.text(label));
        await tester.pump();
        expect(find.byType(AuraSkeletonList), findsWidgets);
      }
      // 骨架断言完成后关闭注入延迟，排空所有在途请求，避免遗留 timer。
      fake.fetchDelay = null;
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('切换任务状态 Tab 显示骨架屏并按状态筛选', (tester) async {
      _setTestViewport(tester, height: 1200);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await AuraStore.instance.refresh();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('任务'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final taskName = find.descendant(
        of: find.byType(AuraTasksTab),
        matching: find.text('每日提醒'),
      );
      expect(taskName, findsOneWidget);
      fake.fetchDelay = const Duration(milliseconds: 200);
      await tester.tap(find.text('已结束').first);
      await tester.pump();
      expect(find.byType(AuraSkeletonList), findsWidgets);
      fake.fetchDelay = null;
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(taskName, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('任务启停有 loading 且列表状态同步更新', (tester) async {
      _setTestViewport(tester, height: 1200);
      _resetStore();
      final fake = _FakeAuraApi()..delay = const Duration(milliseconds: 250);
      AuraStore.apiFactory = (_, __) => fake;
      await AuraStore.instance.refresh();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('任务'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.byTooltip('暂停任务'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      fake.delay = null;
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byTooltip('启用任务'), findsOneWidget);
      expect(fake.tasks.first.status, 'inactive');
      expect(tester.takeException(), isNull);
    });

    testWidgets('设为已结束后任务不再显示立即触发', (tester) async {
      _setTestViewport(tester, height: 1300);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await AuraStore.instance.refresh();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('任务'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('立即触发'), findsOneWidget);
      await tester.tap(find.byTooltip('设为已结束'));
      await tester.pump();
      expect(find.text('结束通知任务'), findsOneWidget);
      await tester.tap(find.text('设为已结束').last);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(fake.tasks.first.status, 'finished');
      expect(find.text('立即触发'), findsNothing);
      expect(find.byTooltip('设为已结束'), findsNothing);
      expect(find.byTooltip('已结束的任务无法切换状态'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('渠道启停有 loading 且状态卡片即时更新', (tester) async {
      _setTestViewport(tester, height: 1200);
      _resetStore();
      final fake = _FakeAuraApi()..delay = const Duration(milliseconds: 250);
      AuraStore.apiFactory = (_, __) => fake;
      await AuraStore.instance.refresh();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('渠道'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.byTooltip('停用渠道'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      fake.delay = null;
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('已停用'), findsOneWidget);
      expect(find.byTooltip('启用渠道'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('7 类渠道均配置官方文档说明链接', () {
      expect(AuraConst.channelDocLinks.length, AuraConst.channelTypes.length);
      for (final type in AuraConst.channelTypes.keys) {
        expect(AuraConst.channelDocLink(type), startsWith('https://'));
      }
      expect(
          AuraConst.channelDocLink('dingtalk'), contains('open.dingtalk.com'));
      expect(AuraConst.channelDocLink('wxpusher'),
          contains('wxpusher.zjiecode.com'));
      expect(AuraConst.nearestHalfHour('09:15'), '09:30');
      expect(AuraConst.nearestHalfHour('09:45'), '10:00');
    });

    testWidgets('新建渠道显示配置说明入口，旧任务非半小时时间自动对齐', (tester) async {
      _setTestViewport(tester, height: 1500);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraChannelEditorPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('配置说明'), findsOneWidget);
      await tester.tap(find.text('飞书机器人'));
      await tester.pump();
      expect(find.text('配置说明'), findsOneWidget);

      const legacyTask = AuraTask(
        id: 22,
        name: '旧时间点任务',
        title: '提醒',
        content: '内容',
        taskType: 'permanent',
        frequency: '["09:15"]',
        channelIds: '[1]',
        dateTypes: 'all',
        status: 'active',
      );
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraTaskEditorPage(
          store: AuraStore.instance,
          task: legacyTask,
          channels: fake.channels,
        ),
      ));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.textContaining('已自动对齐到最近的整点 / 半点'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('aura_time_chip_09:30')),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Aura Notify 第五轮体验修复', () {
    Future<void> openTab(WidgetTester tester, String label) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraMainPage(store: AuraStore.instance),
      ));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text(label));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('选中的 Tag 不再显示勾选图标', (tester) async {
      _setTestViewport(tester, height: 1200);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await AuraStore.instance.refresh();
      await openTab(tester, '任务');
      expect(
        find.descendant(
          of: find.byType(AuraChoiceChip),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('已暂停与已结束空态不引导创建任务', (tester) async {
      _setTestViewport(tester, height: 1200);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await AuraStore.instance.refresh();
      await openTab(tester, '任务');

      await tester.tap(find.text('已暂停').first);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('暂无已暂停的任务'), findsOneWidget);
      expect(find.text('创建第一个任务'), findsNothing);
      expect(find.text('查看全部任务'), findsOneWidget);

      await tester.tap(find.text('已结束').first);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('暂无已结束的任务'), findsOneWidget);
      expect(find.text('创建第一个任务'), findsNothing);

      await tester.tap(find.text('查看全部任务'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        find.descendant(
          of: find.byType(AuraTasksTab),
          matching: find.text('每日提醒'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('日期输入框与按钮等高且渠道不重复展示类型名', (tester) async {
      _setTestViewport(tester, height: 1500);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AuraTaskEditorPage(
          store: AuraStore.instance,
          channels: fake.channels,
        ),
      ));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('单次执行'));
      await tester.pump();

      final input = find.byKey(const ValueKey<String>('aura_field_执行日期 *'));
      final decorator = find.descendant(
        of: input,
        matching: find.byType(InputDecorator),
      );
      expect(tester.getSize(decorator.first).height, 44);
      expect(find.textContaining('每 30 分钟检查一次'), findsOneWidget);

      final chip = find.byKey(const ValueKey<String>('aura_channel_option_1'));
      final chipText = tester.widget<Text>(
        find.descendant(of: chip, matching: find.byType(Text)).first,
      );
      expect(chipText.data, '钉钉群');
      expect(tester.takeException(), isNull);
    });

    testWidgets('日志 Tab 切换状态显示骨架屏', (tester) async {
      _setTestViewport(tester, height: 1200);
      _resetStore();
      final fake = _FakeAuraApi();
      AuraStore.apiFactory = (_, __) => fake;
      await AuraStore.instance.refresh();
      await openTab(tester, '日志');
      expect(
        find.descendant(
          of: find.byType(AuraLogsTab),
          matching: find.text('每日提醒'),
        ),
        findsOneWidget,
      );
      fake.fetchDelay = const Duration(milliseconds: 200);
      await tester.tap(find.text('失败').first);
      await tester.pump();
      expect(find.byType(AuraSkeletonList), findsWidgets);
      fake.fetchDelay = null;
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        find.descendant(
          of: find.byType(AuraLogsTab),
          matching: find.text('每日提醒'),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  });
}

/// UI 测试用固定假客户端，覆盖 store 与页面调用的完整接口面。
class _FakeAuraApi extends AuraApi {
  final bool unauthorized;
  String? lastNoticeTitle;
  String? lastTestType;
  String? lastTestConfig;
  Map<String, dynamic>? createdTask;
  int activeCount = 2;
  int logRequests = 0;

  /// 动作延迟：用于验证启停 loading 态。
  Duration? delay;

  /// 读取延迟：用于验证首屏与状态切换骨架屏。
  Duration? fetchDelay;

  Future<void> _actionWait() async {
    if (delay != null) await Future<void>.delayed(delay!);
  }

  Future<void> _fetchWait() async {
    if (fetchDelay != null) await Future<void>.delayed(fetchDelay!);
  }

  _FakeAuraApi({this.unauthorized = false})
      : super(baseUrl: 'https://aura.test', token: _jwt);

  List<AuraChannel> channels = const [
    AuraChannel(
      id: 1,
      name: '钉钉群',
      type: 'dingtalk',
      config: '{"webhookUrl":"https://hook.test"}',
      isActive: true,
    ),
  ];

  List<AuraTask> tasks = const [
    AuraTask(
      id: 11,
      name: '每日提醒',
      title: '提醒',
      content: '内容',
      taskType: 'permanent',
      frequency: '["09:00"]',
      channelIds: '[1]',
      dateTypes: 'all',
      status: 'active',
    ),
  ];

  List<AuraLog> logs = const [
    AuraLog(
      id: 99,
      taskId: 11,
      channelId: 1,
      taskName: '每日提醒',
      channelName: '钉钉群',
      status: 'success',
      executedAt: '2026-12-31 09:00:00',
    ),
  ];

  @override
  Future<void> probe() async {}

  @override
  Future<AuraSession> login({required String password}) async =>
      const AuraSession(token: _jwt);

  @override
  Future<void> logout() async {}

  void _check() {
    if (unauthorized) {
      throw const AuraApiException('未授权访问',
          statusCode: 401, isUnauthorized: true);
    }
  }

  @override
  Future<int> fetchActiveCount() async {
    _check();
    await _fetchWait();
    return activeCount;
  }

  @override
  Future<int> fetchTotalTaskCount() async {
    _check();
    await _fetchWait();
    return tasks.length;
  }

  @override
  Future<List<AuraChannel>> fetchAllChannels() async {
    _check();
    await _fetchWait();
    return channels;
  }

  @override
  Future<AuraPage<AuraTask>> fetchTasks({
    int page = 1,
    int pageSize = 20,
    String? taskType,
    String? status,
    String? dateTypes,
    String? keyword,
  }) async {
    _check();
    await _fetchWait();
    final kw = (keyword ?? '').trim();
    final filtered = tasks.where((t) {
      if (status != null && status.isNotEmpty && t.status != status) {
        return false;
      }
      return kw.isEmpty || t.name.contains(kw) || t.title.contains(kw);
    }).toList();
    return AuraPage<AuraTask>(
      items: filtered,
      total: filtered.length,
      page: 1,
      pageSize: 20,
      totalPages: 1,
    );
  }

  @override
  Future<AuraPage<AuraLog>> fetchLogs({
    int page = 1,
    int pageSize = 20,
    int? taskId,
    int? channelId,
    String? status,
    String? startTime,
    String? endTime,
  }) async {
    _check();
    await _fetchWait();
    logRequests++;
    final filtered = status == null || status.isEmpty
        ? logs
        : logs.where((l) => l.status == status).toList();
    return AuraPage<AuraLog>(
      items: filtered,
      total: filtered.length,
      page: 1,
      pageSize: 20,
      totalPages: 1,
    );
  }

  @override
  Future<AuraTask> createTask(Map<String, dynamic> body) async {
    _check();
    createdTask = body;
    return AuraTask.fromJson(<String, dynamic>{'id': 12, ...body});
  }

  @override
  Future<AuraTask> updateTask(int id, Map<String, dynamic> body) async {
    _check();
    createdTask = body;
    final nextStatus = body['status']?.toString();
    if (nextStatus != null) {
      tasks = tasks
          .map((t) => t.id == id
              ? AuraTask(
                  id: t.id,
                  name: t.name,
                  description: t.description,
                  title: t.title,
                  content: t.content,
                  taskType: t.taskType,
                  executeDate: t.executeDate,
                  startDate: t.startDate,
                  endDate: t.endDate,
                  frequency: t.frequency,
                  channelIds: t.channelIds,
                  dateTypes: t.dateTypes,
                  status: nextStatus,
                  createdAt: t.createdAt,
                  updatedAt: t.updatedAt,
                )
              : t)
          .toList();
      if (nextStatus == 'finished') {
        activeCount = activeCount > 0 ? activeCount - 1 : 0;
      }
    }
    return AuraTask.fromJson(<String, dynamic>{'id': id, ...body});
  }

  @override
  Future<String> toggleTaskStatus(int id) async {
    _check();
    await _actionWait();
    String next = 'inactive';
    tasks = tasks.map((t) {
      if (t.id != id) return t;
      next = t.isActive ? 'inactive' : 'active';
      return AuraTask(
        id: t.id,
        name: t.name,
        description: t.description,
        title: t.title,
        content: t.content,
        taskType: t.taskType,
        executeDate: t.executeDate,
        startDate: t.startDate,
        endDate: t.endDate,
        frequency: t.frequency,
        channelIds: t.channelIds,
        dateTypes: t.dateTypes,
        status: next,
        createdAt: t.createdAt,
        updatedAt: t.updatedAt,
      );
    }).toList();
    activeCount = activeCount > 0 ? activeCount - 1 : 0;
    return next;
  }

  @override
  Future<void> toggleChannel(int id) async {
    _check();
    await _actionWait();
    channels = channels
        .map((c) => c.id == id
            ? AuraChannel(
                id: c.id,
                name: c.name,
                type: c.type,
                config: c.config,
                isActive: !c.isActive,
                createdAt: c.createdAt,
                updatedAt: c.updatedAt,
              )
            : c)
        .toList();
  }

  @override
  Future<void> finishTask(int id) async {
    _check();
    await updateTask(id, <String, dynamic>{'status': 'finished'});
  }

  @override
  Future<void> deleteTask(int id) async => _check();

  @override
  Future<AuraTriggerResult> triggerTask(int id) async {
    _check();
    return const AuraTriggerResult(
      total: 1,
      success: 1,
      failed: 0,
      results: [
        AuraSendResult(channelId: 1, channelName: '钉钉群', success: true),
      ],
    );
  }

  @override
  Future<void> testChannel({
    required String type,
    required String config,
  }) async {
    _check();
    lastTestType = type;
    lastTestConfig = config;
  }

  @override
  Future<List<AuraSendResult>> sendQuickNotice({
    required String title,
    required String content,
    List<String>? channels,
  }) async {
    _check();
    lastNoticeTitle = title;
    return const [
      AuraSendResult(channelId: 1, channelName: '钉钉群', success: true),
    ];
  }

  @override
  Future<int> clearLogs({int? taskId, String? status, String? before}) async {
    _check();
    return 1;
  }
}
