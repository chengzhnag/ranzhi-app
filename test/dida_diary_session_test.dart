import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranzhi_app/features/dida_diary/data/dida_diary_store.dart';
import 'package:ranzhi_app/features/dida_diary/ui/dida_diary_home_page.dart';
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
  // 先通过本地模拟服务把单例 store 置为「已登录 + 已解锁」，
  // 再关闭底层 HTTP 客户端，避免后续 widget 测试里产生真实 socket 请求。
  test('本地模拟服务完成登录态与时光锁解锁', () async {
    await HttpOverrides.runZoned(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final base = 'http://127.0.0.1:${server.port}';
      const jwt = 'test-jwt-token';

      server.listen((req) async {
        final raw = await utf8.decoder.bind(req).join();
        final body = raw.isEmpty ? <String, dynamic>{} : jsonDecode(raw);
        dynamic data;
        int status = 200;
        if (req.headers.value('authorization') != 'Bearer $jwt') {
          status = 401;
        } else if (req.method == 'POST' &&
            req.uri.path == '/api/diaries/verify-list') {
          data = body['password'] == '1234' ? true : null;
          if (data == null) status = 400;
        } else {
          status = 404;
        }
        req.response.statusCode = status;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode(<String, dynamic>{
          'success': status >= 200 && status < 300,
          'data': data,
          'error': status >= 200 && status < 300 ? null : '请求失败',
        }));
        await req.response.close();
      });

      FlutterSecureStorage.setMockInitialValues(<String, String>{
        'dida_diary_domain': base,
        'dida_diary_token': jwt,
      });
      final store = DidaDiaryStore.instance;
      await store.load();
      expect(store.loaded, isTrue);
      expect(store.loggedIn, isTrue);
      expect(store.unlocked, isFalse);
      await store.verifyList('1234');
      expect(store.unlocked, isTrue);
      await server.close(force: true);
      // 关闭真实 HttpClient，让 widget 测试中的列表请求立即失败而不挂起。
      store.api?.close();
    }, createHttpClient: (context) => _RealHttpOverrides().createHttpClient(context));
  });

  testWidgets('退出滴答日记模块后再进入需要重新解锁时光锁', (tester) async {
    tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    final store = DidaDiaryStore.instance;
    expect(store.unlocked, isTrue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const DidaDiaryHomePage(),
      ),
    );
    await tester.pump();
    // 已解锁时直接进入日记列表（列表请求因客户端已关闭而立即失败，不影响路由判断）。
    expect(find.text('写日记'), findsOneWidget);
    expect(find.text('解锁时光'), findsNothing);

    // 退出模块（HomePage 被销毁）→ 时光锁自动锁回，管理锁登录态保留。
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
    );
    await tester.pump();
    expect(store.unlocked, isFalse);
    expect(store.loggedIn, isTrue);

    // 再次从工具箱进入模块 → 先看到时光锁页，需要重新输入密码。
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const DidaDiaryHomePage(),
      ),
    );
    await tester.pump();
    expect(find.text('解锁时光'), findsOneWidget);
    expect(find.text('写日记'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
