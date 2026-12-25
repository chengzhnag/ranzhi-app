import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranzhi_app/features/dida_diary/data/dida_diary_models.dart';
import 'package:ranzhi_app/features/dida_diary/data/dida_diary_store.dart';
import 'package:ranzhi_app/features/dida_diary/ui/dida_diary_home_page.dart';
import 'package:ranzhi_app/features/dida_diary/ui/dida_diary_preview_sheet.dart';
import 'package:ranzhi_app/features/dida_diary/ui/dida_diary_widgets.dart';
import 'package:ranzhi_app/shared/theme.dart';

/// 多个测试共享同一份内存数据源：单例 store 持有的 HttpClient 跨测试复用，
/// 共享列表可保证它始终读到当前测试的数据。
final List<Map<String, dynamic>> _diaries = <Map<String, dynamic>>[];
final List<String> _calls = <String>[];

/// 内存 HTTP 模拟：在 flutter_test 的 FakeAsync 环境里同步返回 JSON，
/// 不依赖真实 socket，避免 pumpAndSettle 卡在回环请求上。
class _MemoryHttpHeaders implements HttpHeaders {
  final Map<String, List<String>> _values = <String, List<String>>{};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name.toLowerCase()] = <String>[value.toString()];
  }

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    _values.putIfAbsent(name.toLowerCase(), () => <String>[]).add(value.toString());
  }

  @override
  String? value(String name) => _values[name.toLowerCase()]?.first;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _MemoryHttpResponse extends Stream<List<int>>
    implements HttpClientResponse {
  final Stream<List<int>> _delegate;

  _MemoryHttpResponse(this.statusCode, String body)
      : _delegate = Stream<List<int>>.fromIterable(<List<int>>[
          utf8.encode(body),
        ]);

  @override
  final int statusCode;

  @override
  final HttpHeaders headers = _MemoryHttpHeaders();

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      _delegate.listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      (_delegate as dynamic).noSuchMethod(invocation);
}

class _MemoryHttpRequest extends HttpClientRequest {
  @override
  final String method;
  @override
  final Uri uri;
  final List<Map<String, dynamic>> diaries;
  final List<String> calls;
  final StringBuffer _body = StringBuffer();

  _MemoryHttpRequest(this.method, this.uri, this.diaries, this.calls);

  @override
  final HttpHeaders headers = _MemoryHttpHeaders();

  @override
  void add(List<int> data) => _body.write(String.fromCharCodes(data));

  @override
  void write(Object? obj) => _body.write(obj);

  @override
  Future<HttpClientResponse> close() async {
    calls.add('$method ${uri.path}');
    dynamic data;
    int status = 200;
    if (method == 'GET' && uri.path == '/api/diaries') {
      data = <String, dynamic>{
        'items': diaries,
        'total': diaries.length,
        'page': 1,
        'limit': 10,
        'hasMore': false,
      };
    } else if (method == 'DELETE' && uri.path.startsWith('/api/diaries/')) {
      final id = uri.path.split('/').last;
      diaries.removeWhere((d) => d['id'] == id);
      data = true;
    } else if (method == 'POST' &&
        uri.path == '/api/diaries/verify-list') {
      data = true;
    } else {
      status = 404;
    }
    final payload = jsonEncode(<String, dynamic>{
      'success': status >= 200 && status < 300,
      'data': data,
      'error': status >= 200 && status < 300 ? null : '请求失败',
    });
    return _MemoryHttpResponse(status, payload);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _MemoryHttpClient implements HttpClient {
  final List<Map<String, dynamic>> diaries;
  final List<String> calls;

  _MemoryHttpClient(this.diaries, this.calls);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _MemoryHttpRequest(method, url, diaries, calls);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<void> _loginStore() async {
  FlutterSecureStorage.setMockInitialValues(<String, String>{
    'dida_diary_domain': 'https://mock.dida.test',
    'dida_diary_token': 'test-jwt-token',
  });
  final store = DidaDiaryStore.instance;
  await store.load();
  await store.verifyList('1234');
}

Future<void> _runWithMock(
  List<Map<String, dynamic>> entries,
  Future<void> Function() body,
) async {
  _diaries
    ..clear()
    ..addAll(entries);
  _calls.clear();
  await HttpOverrides.runZoned(body,
      createHttpClient: (context) => _MemoryHttpClient(_diaries, _calls));
}

Map<String, dynamic> _entry({
  required String id,
  required String title,
  required String content,
  required String date,
}) =>
    <String, dynamic>{
      'id': id,
      'title': title,
      'content': content,
      'isMarkdown': false,
      'tags': '["心情"]',
      'categories': '["生活"]',
      'date': date,
      'createdAt': 1766574240000,
      'isLocked': true,
    };

void main() {
  test('正文预览保留换行，摘要压成一行，记录时间可读', () {
    const entry = DiaryEntry(
      id: 'abcdefgh1234',
      title: '冬日',
      content: '第一行\n第二行\n\n第三段',
      date: '2026-12-24',
      createdAt: 1766574240000,
    );
    expect(entry.previewText, '第一行\n第二行\n\n第三段');
    expect(entry.summary, '第一行 第二行 第三段');
    expect(entry.createdLabel, isNotEmpty);
    expect(
      entry.createdLabel,
      matches(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$')),
    );
  });

  testWidgets('卡片正文保留换行，且卡片高度有上限', (tester) async {
    const entry = DiaryEntry(
      id: '1',
      title: '冬至',
      content: '第一行\n第二行\n第三行\n第四行\n第五行\n第六行',
      date: '2025-12-24',
      createdAt: 1766574240000,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: DidaDiaryCard(entry: entry, onTap: () {})),
      ),
    );
    // Flutter 的 Text 会保留 \n 换行并按 maxLines 截断。
    final textWidgets = tester.widgetList<Text>(find.byType(Text));
    expect(
      textWidgets.any((t) => (t.data ?? '').contains('\n第二行')),
      isTrue,
    );
    final card = tester.getSize(find.byType(DidaDiaryCard));
    expect(card.height, lessThanOrEqualTo(240));
    expect(find.text('2025'), findsNothing); // 年份头由列表页插入
  });

  testWidgets('点击卡片先底部抽屉预览，点编辑时光才进入编辑页', (tester) async {
    tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await _runWithMock([
      _entry(
        id: 'abcd12345678',
        title: '第一行标题',
        content: '第一段\n第二段',
        date: '2025-12-24',
      ),
      _entry(
        id: 'efgh12345678',
        title: '今年日记',
        content: '今年的内容',
        date: '2026-12-25',
      ),
    ], () async {
      await _loginStore();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const DidaDiaryHomePage(),
        ),
      );
      await tester.pumpAndSettle();

      // 年份分组头与卡片都展示，筛选条右侧不再重复显示总数。
      expect(find.text('2025'), findsOneWidget);
      expect(find.text('2026'), findsOneWidget);
      expect(find.text('日期筛选'), findsOneWidget);
      expect(find.text('2 篇'), findsNothing);

      // 点击卡片 → 先弹出底部抽屉预览，而不是直接进编辑页。
      await tester.tap(find.text('第一行标题'));
      await tester.pumpAndSettle();
      expect(find.text('编辑时光'), findsOneWidget);
      expect(find.text('抹除记忆'), findsOneWidget);
      expect(find.text('2025年12月24日 周三'), findsOneWidget);
      // 卡片与抽屉都保留换行展示。
      expect(find.text('第一段\n第二段'), findsNWidgets(2));
      expect(find.text('ID: abcd1234'), findsOneWidget);
      expect(find.text('保存日记'), findsNothing);

      // 点「编辑时光」→ 抽屉关闭并进入编辑页（编辑态显示「保存修改」）。
      await tester.tap(find.text('编辑时光'));
      await tester.pumpAndSettle();
      expect(find.text('保存修改'), findsOneWidget);
      expect(find.text('第一行标题'), findsOneWidget);
    });
  });

  testWidgets('预览抽屉抹除记忆需二次确认，确认后删除并刷新列表', (tester) async {
    tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await _runWithMock([
      _entry(
        id: 'del123456789',
        title: '待删除日记',
        content: '内容',
        date: '2026-12-25',
      ),
    ], () async {
      await _loginStore();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const DidaDiaryHomePage(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('待删除日记'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('抹除记忆'));
      await tester.pumpAndSettle();
      expect(find.text('抹除这段时光？'), findsOneWidget);

      // 取消不删除。
      await tester.tap(find.text('留着它'));
      await tester.pumpAndSettle();
      expect(_calls.contains('DELETE /api/diaries/del123456789'), isFalse);

      // 再次打开并确认删除。
      await tester.tap(find.text('抹除记忆'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定抹除'));
      await tester.pumpAndSettle();
      expect(_calls.contains('DELETE /api/diaries/del123456789'), isTrue);
      expect(find.text('还没有日记'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('预览抽屉入口可独立调用并返回编辑动作', (tester) async {
    const entry = DiaryEntry(
      id: '1',
      title: '预览标题',
      content: '带\n换行',
      date: '2026-12-25',
      createdAt: 1766574240000,
    );
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showDidaDiaryPreviewSheet(
                  context,
                  entry: entry,
                  onUnauthorized: () {},
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.text('带\n换行'), findsOneWidget);
    await tester.tap(find.text('编辑时光'));
    await tester.pumpAndSettle();
    expect(result, didaPreviewEdit);
  });
}
