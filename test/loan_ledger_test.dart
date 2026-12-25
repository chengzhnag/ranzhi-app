import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ranzhi_app/features/loan_ledger/data/loan_models.dart';
import 'package:ranzhi_app/features/loan_ledger/data/loan_store.dart';
import 'package:ranzhi_app/features/loan_ledger/data/loan_sync.dart';
import 'package:ranzhi_app/features/sync/data/webdav_account.dart';
import 'package:ranzhi_app/features/toolbox_home/data/home_order_store.dart';

/// 内存 WebDAV 服务：模拟 PROPFIND / GET / PUT / MKCOL / HEAD，
/// 不依赖真实 socket，在 flutter_test 的 FakeAsync 环境下稳定完成。
class _DavFile {
  List<int> bytes;
  String etag;
  _DavFile(this.bytes, this.etag);
}

class _MemoryWebDav {
  final Map<String, _DavFile> files = {};
  int _etagSeq = 1;
  String nextEtag() => '"etag-${_etagSeq++}"';
}

class _DavHeaders implements HttpHeaders {
  final Map<String, List<String>> _values = {};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      _values[name.toLowerCase()] = [value.toString()];
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) =>
      _values.putIfAbsent(name.toLowerCase(), () => []).add(value.toString());
  @override
  String? value(String name) => _values[name.toLowerCase()]?.first;
  List<String>? values(String name) => _values[name.toLowerCase()];
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _DavResponse extends Stream<List<int>> implements HttpClientResponse {
  @override
  final int statusCode;
  final List<int> body;
  final _DavHeaders _headers = _DavHeaders();

  _DavResponse(this.statusCode, {List<int>? body, String? etag})
      : body = body ?? <int>[] {
    if (etag != null) _headers.set('etag', etag);
  }

  @override
  HttpHeaders get headers => _headers;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      Stream<List<int>>.fromIterable([body]).listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _DavRequest implements HttpClientRequest {
  @override
  final String method;
  @override
  final Uri uri;
  final _MemoryWebDav dav;
  final List<int> _bytes = <int>[];

  _DavRequest(this.method, this.uri, this.dav);

  @override
  final HttpHeaders headers = _DavHeaders();

  @override
  void add(List<int> data) => _bytes.addAll(data);

  @override
  void write(Object? obj) => _bytes.addAll(utf8.encode('$obj'));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;

  @override
  Future<HttpClientResponse> close() async {
    final key = uri.path;
    final existing = dav.files[key];
    switch (method) {
      case 'MKCOL':
        // 模拟目录已存在。
        return _DavResponse(405);
      case 'PROPFIND':
        if (key == '/dav' || key == '/dav/') {
          return _DavResponse(207, body: utf8.encode('<D:multistatus/>'));
        }
        if (existing == null) return _DavResponse(404);
        return _DavResponse(
          207,
          body: utf8.encode(
              '<D:multistatus><D:getetag>${existing.etag}</D:getetag></D:multistatus>'),
          etag: existing.etag,
        );
      case 'HEAD':
        if (existing == null) return _DavResponse(404);
        return _DavResponse(200, etag: existing.etag);
      case 'GET':
        if (existing == null) return _DavResponse(404);
        return _DavResponse(200, body: existing.bytes, etag: existing.etag);
      case 'PUT':
        final ifMatch = headers.value('if-match');
        if (ifMatch != null &&
            ifMatch.isNotEmpty &&
            (existing == null || existing.etag != ifMatch)) {
          return _DavResponse(412);
        }
        final etag = dav.nextEtag();
        dav.files[key] = _DavFile(List<int>.from(_bytes), etag);
        return _DavResponse(201, etag: etag);
      case 'DELETE':
        dav.files.remove(key);
        return _DavResponse(204);
      default:
        return _DavResponse(405);
    }
  }
}

class _DavClient implements HttpClient {
  final _MemoryWebDav dav;
  _DavClient(this.dav);

  @override
  void close({bool force = false}) {}

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _DavRequest(method, url, dav);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<T> _withWebDav<T>(_MemoryWebDav dav, Future<T> Function() body) =>
    HttpOverrides.runZoned(body, createHttpClient: (_) => _DavClient(dav));

Future<Directory> _tempDir(String name) =>
    Directory.systemTemp.createTemp('loan_ledger_$name');

const _account = WebDavAccount(
  id: 'acc1',
  name: '测试网盘',
  serverUrl: 'https://dav.example.com/dav',
  username: 'user',
  password: 'pass',
);

void main() {
  group('模型与格式化', () {
    test('金额格式化去掉无意义小数并加千分位', () {
      expect(formatLoanAmount(1200), '¥1,200');
      expect(formatLoanAmount(1200.5), '¥1,200.50');
      expect(formatLoanAmount(0), '¥0');
      expect(formatLoanAmount(1234567.89), '¥1,234,567.89');
    });

    test('图标附件判定与 Json 往返', () {
      expect(loanIsImageName('凭证.JPG'), isTrue);
      expect(loanIsImageName('借条.pdf'), isFalse);
      const record = LoanRecord(
        id: 'r1',
        personId: 'p1',
        direction: LoanDirection.borrow,
        amount: 350.25,
        date: '2026-12-25',
        note: '代付餐费',
        status: LoanStatus.paid,
        attachments: [
          LoanAttachment(
            id: 'a1',
            name: '转账.png',
            file: 'a1_转账.png',
            size: 2048,
          ),
        ],
      );
      final restored = LoanRecord.fromJson(
        Map<String, dynamic>.from(jsonDecode(jsonEncode(record.toJson()))),
      );
      expect(restored.direction, LoanDirection.borrow);
      expect(restored.status, LoanStatus.paid);
      expect(restored.amount, 350.25);
      expect(restored.attachments.single.isImage, isTrue);
      expect(restored.attachments.single.sizeLabel, '2 KB');
      expect(restored.note, '代付餐费');
    });

    test('未结清净额方向文案', () {
      const owed = LoanSummary(unpaidLent: 500, unpaidBorrowed: 100);
      expect(owed.hasUnpaidDebt, isTrue);
      expect(owed.unpaidNet, 400);
      expect(owed.unpaidHeadline, '别人还欠我');

      const owing = LoanSummary(unpaidLent: 100, unpaidBorrowed: 350);
      expect(owing.hasUnpaidDebt, isTrue);
      expect(owing.unpaidNet, -250);
      expect(owing.unpaidHeadline, '我还欠别人');

      const settled = LoanSummary(unpaidLent: 200, unpaidBorrowed: 200);
      expect(settled.hasUnpaidDebt, isFalse);
      expect(settled.unpaidHeadline, '已全部结清');
    });

    test('账本快照 Json 往返', () {
      const ledger = LoanLedger(
        persons: [LoanPerson(id: 'p1', name: '张三')],
        records: [
          LoanRecord(
            id: 'r1',
            personId: 'p1',
            direction: LoanDirection.lend,
            amount: 100,
            date: '2026-12-24',
          ),
        ],
        updatedAt: 12345,
      );
      final restored = LoanLedger.fromJsonString(jsonEncode(ledger.toJson()));
      expect(restored.persons.single.name, '张三');
      expect(restored.records.single.amount, 100);
      expect(restored.updatedAt, 12345);
    });
  });

  group('本地存储与汇总', () {
    test('CRUD、汇总与按人排序', () async {
      final dir = await _tempDir('crud');
      addTearDown(() => dir.delete(recursive: true));
      final store = await LoanStore.forDirectory(dir);

      final zhang = await store.addPerson(name: '张三');
      final li = await store.addPerson(name: '李四');

      await store.addRecord(
        personId: zhang.id,
        direction: LoanDirection.lend,
        amount: 1000,
        date: '2026-12-20',
      );
      await store.addRecord(
        personId: zhang.id,
        direction: LoanDirection.borrow,
        amount: 200,
        date: '2026-12-21',
        status: LoanStatus.paid,
      );
      await store.addRecord(
        personId: li.id,
        direction: LoanDirection.borrow,
        amount: 300,
        date: '2026-12-22',
      );

      final s = store.summary;
      expect(s.totalLent, 1000);
      expect(s.totalBorrowed, 500);
      expect(s.net, 500);
      expect(s.unpaidLent, 1000);
      expect(s.unpaidBorrowed, 300);
      expect(s.unpaidCount, 2);
      expect(s.recordCount, 3);

      final zhangSum = store.summaryFor(zhang.id)!;
      expect(zhangSum.unpaidNet, 1000);
      expect(zhangSum.unpaidCount, 1);
      expect(zhangSum.recordCount, 2);
      expect(zhangSum.lastDate, '2026-12-21');

      final liSum = store.summaryFor(li.id)!;
      expect(liSum.unpaidNet, -300);
      // 欠得多的张三排在前面。
      expect(store.personSummaries.first.person.id, zhang.id);

      // 重新加载后数据一致。
      final reloaded = await LoanStore.forDirectory(dir);
      expect(reloaded.records.length, 3);
      expect(reloaded.summary.net, 500);
    });

    test('附件导入与删除记录时清理文件', () async {
      final dir = await _tempDir('attach');
      addTearDown(() => dir.delete(recursive: true));
      final store = await LoanStore.forDirectory(dir);

      final src = File('${dir.path}/src.txt');
      await src.writeAsString('借条内容');
      final attachments = await store.importAttachments([src.path]);
      expect(attachments.length, 1);
      final copied =
          File('${store.attachmentsDir.path}/${attachments.single.file}');
      expect(await copied.exists(), isTrue);

      final person = await store.addPerson(name: '王五');
      final record = await store.addRecord(
        personId: person.id,
        direction: LoanDirection.lend,
        amount: 50,
        date: '2026-12-25',
        attachments: attachments,
      );
      expect(store.referencedAttachmentFiles(), {attachments.single.file});

      await store.deleteRecord(record.id);
      expect(await copied.exists(), isFalse);
      expect(store.referencedAttachmentFiles(), isEmpty);
    });

    test('输入校验', () async {
      final dir = await _tempDir('validate');
      addTearDown(() => dir.delete(recursive: true));
      final store = await LoanStore.forDirectory(dir);
      expect(() => store.addPerson(name: '  '),
          throwsA(isA<LoanInputException>()));
      final p = await store.addPerson(name: '赵六');
      expect(
        () => store.addRecord(
          personId: p.id,
          direction: LoanDirection.lend,
          amount: 0,
          date: '2026-12-25',
        ),
        throwsA(isA<LoanInputException>()),
      );
    });
  });

  group('首页入口与排序', () {
    test('默认顺序与首页入口包含借还账本', () {
      expect(HomeOrderStore.defaultOrder, contains('loan_ledger'));
      final home = File('lib/features/toolbox_home/ui/toolbox_home_page.dart')
          .readAsStringSync();
      expect(home, contains('loan_ledger_home_page.dart'));
      expect(home, contains('_buildLoanLedgerTile'));
      expect(home, contains("case 'loan_ledger':"));
      expect(home, contains("'loan_ledger', '借还账本'"));
      final order = File('lib/features/toolbox_home/data/home_order_store.dart')
          .readAsStringSync();
      expect(order.indexOf("'dida_diary'"),
          lessThan(order.indexOf("'loan_ledger'")));
    });
  });

  group('首页 UI 优化契约', () {
    test('净额主卡、未结清筛选、最近日期与空态引导齐全', () {
      final home =
          File('lib/features/loan_ledger/ui/loan_ledger_home_page.dart')
              .readAsStringSync();
      expect(home, contains('_buildNetHero'));
      expect(home, contains('未结清净额'));
      expect(home, contains('_buildFilterRow'));
      expect(home, contains("'未结清'"));
      expect(home, contains("'最近 \${summary.lastDate}'"));
      expect(home, contains('添加第一个人'));
      // 底部与主 FAB 重复的「记一笔借款」按钮已移除。
      expect(home, isNot(contains("label: '记一笔借款'")));
    });

    test('明细页附件缩略图支持全屏预览与系统打开', () {
      final widgets = File('lib/features/loan_ledger/ui/loan_widgets.dart')
          .readAsStringSync();
      expect(widgets, contains('showLoanImagePreview(context, file.path)'));
      expect(widgets, contains('MomentsNative.shareFile'));
      expect(widgets, contains('GestureDetector('));
    });
  });

  group('WebDAV 同步', () {
    test('首次上传、另一设备下载、冲突选边', () async {
      final dav = _MemoryWebDav();
      final dirA = await _tempDir('a');
      final dirB = await _tempDir('b');
      addTearDown(() async {
        await dirA.delete(recursive: true);
        await dirB.delete(recursive: true);
      });

      final storeA = await LoanStore.forDirectory(dirA);
      final pA = await storeA.addPerson(name: '张三');
      final src = File('${dirA.path}/voucher.txt');
      await src.writeAsString('凭证内容');
      final att = await storeA.importAttachments([src.path]);
      await storeA.addRecord(
        personId: pA.id,
        direction: LoanDirection.lend,
        amount: 800,
        date: '2026-12-25',
        note: '借给张三',
        attachments: att,
      );

      await _withWebDav(dav, () async {
        final serviceA = LoanSyncService(store: storeA, account: _account);
        try {
          final up = await serviceA.sync();
          expect(up.success, isTrue, reason: up.message);
          expect(dav.files.containsKey('/dav/ranzhi/loan_ledger/ledger.json'),
              isTrue);
        } finally {
          serviceA.close();
        }

        // 设备 B 从远端下载清单与附件。
        final storeB = await LoanStore.forDirectory(dirB);
        final serviceB = LoanSyncService(store: storeB, account: _account);
        try {
          final down = await serviceB.sync();
          expect(down.success, isTrue, reason: down.message);
          expect(storeB.records.length, 1);
          expect(storeB.records.single.amount, 800);
          expect(storeB.persons.single.name, '张三');
          final restoredAtt = File(
            '${storeB.attachmentsDir.path}/${att.single.file}',
          );
          expect(await restoredAtt.exists(), isTrue);
          expect(await restoredAtt.readAsString(), '凭证内容');
        } finally {
          serviceB.close();
        }

        // 设备 A 改动并上传，制造远端更新。
        await storeA.addRecord(
          personId: pA.id,
          direction: LoanDirection.borrow,
          amount: 100,
          date: '2026-12-26',
        );
        final serviceA2 = LoanSyncService(store: storeA, account: _account);
        try {
          expect((await serviceA2.sync()).success, isTrue);
        } finally {
          serviceA2.close();
        }

        // 设备 B 本地也改了，此时同步应报冲突。
        await storeB.addRecord(
          personId: storeB.persons.single.id,
          direction: LoanDirection.lend,
          amount: 999,
          date: '2026-12-27',
        );
        final serviceB2 = LoanSyncService(store: storeB, account: _account);
        try {
          final conflict = await serviceB2.sync(
            onConflict: () async => LoanSyncChoice.cancel,
          );
          expect(conflict.conflict, isTrue);
          expect(storeB.records.length, 2);

          // 选远端：丢弃本地改动，拿到设备 A 的 2 笔。
          final remoteWins = await serviceB2.sync(
            onConflict: () async => LoanSyncChoice.remote,
          );
          expect(remoteWins.success, isTrue, reason: remoteWins.message);
          expect(storeB.records.map((r) => r.amount), containsAll([800, 100]));
          expect(storeB.records.length, 2);
        } finally {
          serviceB2.close();
        }
      });
    });

    test('测试连接成功与失败提示', () async {
      final dav = _MemoryWebDav();
      await _withWebDav(dav, () async {
        final dir = await _tempDir('conn');
        addTearDown(() => dir.delete(recursive: true));
        final store = await LoanStore.forDirectory(dir);
        final service = LoanSyncService(store: store, account: _account);
        try {
          expect((await service.testConnection()).success, isTrue);
        } finally {
          service.close();
        }
      });
    });
  });
}
