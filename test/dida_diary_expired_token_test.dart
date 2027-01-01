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
  @override
  // ignore: unnecessary_overrides
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context);
}

void main() {
  test('管理锁 token 过期由前置校验清除，网络异常不误清', () async {
    await HttpOverrides.runZoned(() async {
      // 1) 服务端返回 401：应清登录态。
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final base = 'http://127.0.0.1:${server.port}';
      var validateCalls = 0;
      server.listen((req) async {
        if (req.method == 'GET' && req.uri.path == '/api/auth/validate') {
          validateCalls++;
          req.response.statusCode = 401;
        } else {
          req.response.statusCode = 404;
        }
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode(<String, dynamic>{
          'success': false,
          'error': '登录已过期',
        }));
        await req.response.close();
      });

      FlutterSecureStorage.setMockInitialValues(<String, String>{
        'dida_diary_domain': base,
        'dida_diary_token': 'expired-jwt',
      });
      final store = DidaDiaryStore.instance;
      await store.load();
      expect(store.loggedIn, isTrue);

      await store.validateSession();
      expect(validateCalls, 1);
      expect(store.loggedIn, isFalse);
      expect(store.unlocked, isFalse);

      // 2) 正常登录后服务不可达：校验失败不应误清有效凭证。
      final okServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final okBase = 'http://127.0.0.1:${okServer.port}';
      okServer.listen((req) async {
        final raw = await utf8.decoder.bind(req).join();
        final body = raw.isEmpty ? <String, dynamic>{} : jsonDecode(raw);
        dynamic data;
        if (req.uri.path == '/api/health') {
          data = <String, dynamic>{'status': 'healthy'};
        } else if (req.method == 'POST' &&
            req.uri.path == '/api/auth/login' &&
            body['password'] == 'admin') {
          data = <String, dynamic>{'token': 'valid-jwt'};
        } else if (req.method == 'GET' &&
            req.uri.path == '/api/auth/validate') {
          data = true;
        }
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode(<String, dynamic>{
          'success': data != null,
          'data': data,
        }));
        await req.response.close();
      });
      await store.configure(okBase);
      await store.login('admin');
      expect(store.loggedIn, isTrue);
      await okServer.close(force: true);

      await store.validateSession();
      expect(store.loggedIn, isTrue);
    }, createHttpClient: (context) => _RealHttpOverrides().createHttpClient(context));
  });

  testWidgets('登录态失效后进入滴答日记直接显示管理锁页，不先要求解锁时光锁',
      (tester) async {
    tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    final store = DidaDiaryStore.instance;
    expect(store.loaded, isTrue);
    expect(store.loggedIn, isTrue);

    // 模拟 token 恰好在进模块前过期。
    store.invalidateToken();
    expect(store.loggedIn, isFalse);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const DidaDiaryHomePage(),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.text('管理锁'), findsOneWidget);
    expect(find.text('时光锁'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
