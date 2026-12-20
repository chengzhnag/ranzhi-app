import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ranzhi_app/features/cast/data/cast_models.dart';
import 'package:ranzhi_app/features/cast/data/cast_native.dart';
import 'package:ranzhi_app/features/cast/data/cast_store.dart';
import 'package:ranzhi_app/features/cast/data/cast_webdav.dart';
import 'package:ranzhi_app/features/cast/ui/cast_ad_picker_page.dart';
import 'package:ranzhi_app/features/cast/ui/cast_device_page.dart';
import 'package:ranzhi_app/features/cast/ui/cast_home_page.dart';
import 'package:ranzhi_app/features/cast/ui/cast_library_page.dart';
import 'package:ranzhi_app/features/cast/ui/cast_player_page.dart';
import 'package:ranzhi_app/features/sync/data/webdav_client.dart';
import 'package:ranzhi_app/shared/theme.dart';

Future<void> _pumpUntilIdle(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

const MethodChannel _castChannel = MethodChannel('com.ranzhi.app/cast');
const MethodChannel _pathProviderChannel =
    MethodChannel('plugins.flutter.io/path_provider');

/// 测试环境里原生通道默认不会回复，会导致页面一直停在加载态；
/// 这里统一 mock 掉路径与投屏原生能力，返回可预期的结果。
void _mockNative(
  WidgetTester tester, {
  List<CastDevice> devices = const [],
  bool wifiEnabled = true,
  bool volumeAvailable = true,
}) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_pathProviderChannel, (call) async {
    throw PlatformException(code: 'unavailable', message: '测试环境无目录');
  });
  messenger.setMockMethodCallHandler(_castChannel, (call) async {
    switch (call.method) {
      case 'isWifiEnabled':
        return wifiEnabled;
      case 'openWifiSettings':
        return true;
      case 'discoverDevices':
        return devices.map((d) => d.toJson()).toList();
      case 'requestNotificationPermission':
        return true;
      case 'publishMedia':
        return {
          'url': 'http://192.168.1.5:18080/media/test',
          'ip': '192.168.1.5',
          'port': 18080,
        };
      case 'upnpPosition':
        return {'positionMs': 0, 'durationMs': 0, 'state': 'PLAYING'};
      case 'upnpGetVolume':
        if (!volumeAvailable) {
          throw PlatformException(
            code: 'NO_RENDERING_CONTROL',
            message: '这台电视不支持音量调节',
          );
        }
        return {'volume': 42, 'muted': false};
      case 'upnpSetVolume':
      case 'upnpSetMute':
        return true;
      default:
        return true;
    }
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(_pathProviderChannel, null);
    messenger.setMockMethodCallHandler(_castChannel, null);
  });
}

void main() {
  group('投屏控制地址合法性（no protocol 回归保护）', () {
    test('isCastableControlUrl 只接受 http(s) 绝对地址', () {
      expect(isCastableControlUrl('http://192.168.1.2:49152/upnp/ctrl'), isTrue);
      expect(isCastableControlUrl('https://tv.local/AVTransport'), isTrue);
      expect(isCastableControlUrl('  HTTP://192.168.1.2/ctrl  '), isTrue);
      // 小米/探乐派等固件：controlURL 是 _urn:..._control，按 UPnP 规范拼到 URLBase
      // 后得到含冒号的路径，仍是合法 http 地址，必须放行（曾因此报 Invalid Action）。
      expect(
          isCastableControlUrl(
              'http://192.168.1.2:49152/_urn:schemas-upnp-org:service:AVTransport_control'),
          isTrue);
      // 部分电视返回的非标准值，必须判为非法，避免原生层 no protocol。
      expect(isCastableControlUrl('urn:schemas-upnp-org:service:AVTransport:1'),
          isFalse);
      expect(isCastableControlUrl('_urn:schemas-upnp-org:service:AVTransport_control'),
          isFalse);
      expect(isCastableControlUrl('/upnp/control/AVTransport'), isFalse);
      expect(isCastableControlUrl(''), isFalse);
      expect(isCastableControlUrl(null), isFalse);
    });

    testWidgets('discoverDevices 过滤掉非 http(s) 的 controlUrl', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_castChannel, (call) async {
        if (call.method == 'discoverDevices') {
          return [
            {
              'id': 'good',
              'name': '正常电视',
              'model': 'TV',
              'controlUrl': 'http://192.168.1.2:49152/upnp/ctrl',
            },
            {
              'id': 'bad',
              'name': '异常电视',
              'model': 'TV',
              'controlUrl': 'urn:schemas-upnp-org:service:AVTransport:1',
            },
          ];
        }
        return null;
      });
      addTearDown(
          () => messenger.setMockMethodCallHandler(_castChannel, null));

      final devices = await CastNative.discoverDevices();
      expect(devices.length, 1);
      expect(devices.first.name, '正常电视');
      expect(devices.first.controlUrl,
          'http://192.168.1.2:49152/upnp/ctrl');
    });
  });

  test('WebDAV 目录 XML 解析：识别中文文件名、大小、修改时间与子目录，跳过目录自身', () {
    const xml = '''<?xml version="1.0" encoding="utf-8"?>
<d:multistatus xmlns:d="DAV:">
  <d:response>
    <d:href>/dav/ranzhi/ads/</d:href>
    <d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype>
    <d:getlastmodified>Tue, 01 Dec 2026 10:00:00 GMT</d:getlastmodified></d:prop></d:propstat>
  </d:response>
  <d:response>
    <d:href>/dav/ranzhi/ads/%E5%A4%8F%E6%97%A5%E7%89%B9%E6%83%A0.mp4</d:href>
    <d:propstat><d:prop><d:resourcetype/>
    <d:getcontentlength>10485760</d:getcontentlength>
    <d:getlastmodified>Wed, 02 Dec 2026 08:30:00 GMT</d:getlastmodified>
    <d:getetag>"abc123"</d:getetag></d:prop></d:propstat>
  </d:response>
  <d:response>
    <d:href>/dav/ranzhi/ads/sub/</d:href>
    <d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat>
  </d:response>
</d:multistatus>''';
    final entries = parseWebDavDirectoryXml(
      xml,
      rootPath: 'https://dav.example.com/dav',
      directoryPath: 'ranzhi/ads',
    );
    expect(entries.length, 2);
    final file = entries.firstWhere((e) => !e.isDir);
    expect(file.name, '夏日特惠.mp4');
    expect(file.path, 'ranzhi/ads/夏日特惠.mp4');
    expect(file.size, 10485760);
    expect(file.etag, '"abc123"');
    expect(
      file.modifiedMs,
      DateTime.utc(2026, 12, 2, 8, 30).millisecondsSinceEpoch,
    );
    final sub = entries.firstWhere((e) => e.isDir);
    expect(sub.path, 'ranzhi/ads/sub');
  });

  test('WebDAV 目录 XML 解析：兼容完整 URL 的 href 与 displayname', () {
    const xml = '''<?xml version="1.0"?>
<D:multistatus xmlns:D="DAV:">
  <D:response>
    <D:href>https://dav.example.com/dav/ranzhi/ads/promo.mov</D:href>
    <D:propstat><D:prop><D:resourcetype/><D:displayname>促销片.mov</D:displayname>
    <D:getcontentlength>2048</D:getcontentlength></D:prop></D:propstat>
  </D:response>
</D:multistatus>''';
    final entries = parseWebDavDirectoryXml(
      xml,
      rootPath: 'https://dav.example.com/dav/',
      directoryPath: 'ranzhi/ads',
    );
    expect(entries.length, 1);
    expect(entries.first.name, '促销片.mov');
    expect(entries.first.path, 'ranzhi/ads/promo.mov');
    expect(entries.first.size, 2048);
  });

  test('广告素材只识别常见视频扩展名', () {
    expect(CastWebDav.isVideoFile('夏日特惠.mp4'), isTrue);
    expect(CastWebDav.isVideoFile('PROMO.MOV'), isTrue);
    expect(CastWebDav.isVideoFile('clip.webm'), isTrue);
    expect(CastWebDav.isVideoFile('说明.txt'), isFalse);
    expect(CastWebDav.isVideoFile('封面.jpg'), isFalse);
    expect(CastWebDav.isVideoFile('无扩展名'), isFalse);
  });

  test('待播视频：自动去重、拖动排序、移除后可撤销放回', () async {
    final store = CastStore.instance;
    await store.ensureLoaded();
    await _clearTestVideos(store);
    final added = await store.addVideos(const [
      CastVideoItem(
          id: 'tv1',
          uri: 'content://cast-test/1',
          name: '第一段',
          durationMs: 60000),
      CastVideoItem(
          id: 'tv2',
          uri: 'content://cast-test/2',
          name: '第二段',
          durationMs: 30000),
      CastVideoItem(
          id: 'tv3',
          uri: 'content://cast-test/1',
          name: '重复',
          durationMs: 1000),
    ]);
    expect(added, 2);
    expect(store.videos.map((v) => v.name).toList(), ['第一段', '第二段']);
    expect(store.totalVideoMs, 90000);

    await store.reorderVideos(0, 2);
    expect(store.videos.map((v) => v.name).toList(), ['第二段', '第一段']);

    final removed = await store.removeVideoAt(0);
    expect(removed, isNotNull);
    expect(store.videos.length, 1);
    await store.insertVideoAt(removed!.key, removed.value);
    expect(store.videos.first.name, '第二段');

    await _clearTestVideos(store);
    expect(store.videos.any((v) => v.uri.startsWith('content://cast-test/')),
        isFalse);
  });

  test('广告素材库：勾选进广告列表，删除素材后失效广告自动被过滤', () async {
    final store = CastStore.instance;
    await store.ensureLoaded();
    while (store.ads.isNotEmpty) {
      await store.removeAdAt(0);
    }
    final stale = store.libraryById('lib-test-1');
    if (stale != null) await store.removeLibraryItem('lib-test-1');

    const lib = CastLibraryItem(
      id: 'lib-test-1',
      title: '夏日特惠',
      fileName: 'lib-test-1.mp4',
      path: '/tmp/ranzhi-cast-test-lib.mp4',
      remotePath: 'ranzhi/ads/夏日特惠.mp4',
      sizeBytes: 100,
      durationMs: 15000,
      remoteModifiedMs: 1000,
    );
    await store.upsertLibraryItem(lib);
    expect(store.library.length, 1);
    expect(
      store.isAdSelected(
        CastAdItem(
          id: 'x',
          title: '夏日特惠',
          source: 'webdav',
          uri: lib.path,
          libraryId: lib.id,
        ),
      ),
      isFalse,
    );

    await store.setLibraryAdSelected(lib, true);
    expect(store.ads.where((a) => a.libraryId == 'lib-test-1').length, 1);
    expect(store.playableAds().length, 1);
    // 重复勾选不会重复加入。
    await store.setLibraryAdSelected(lib, true);
    expect(store.ads.where((a) => a.libraryId == 'lib-test-1').length, 1);

    // 取消勾选。
    await store.setLibraryAdSelected(lib, false);
    expect(store.ads.where((a) => a.libraryId == 'lib-test-1').length, 0);

    // 重新勾选后删掉素材库文件：索引消失，广告被过滤为不可播。
    await store.setLibraryAdSelected(lib, true);
    await store.removeLibraryItem('lib-test-1');
    expect(store.libraryById('lib-test-1'), isNull);
    expect(
        store.playableAds().any((a) => a.libraryId == 'lib-test-1'), isFalse);

    while (store.ads.isNotEmpty) {
      await store.removeAdAt(0);
    }
  });

  test('播放规则：间隔限制在 1–120 分钟，广告顺序与开关可保存', () async {
    final store = CastStore.instance;
    await store.ensureLoaded();
    await store.setIntervalMinutes(0);
    expect(store.intervalMinutes, 1);
    await store.setIntervalMinutes(999);
    expect(store.intervalMinutes, 120);
    await store.setIntervalMinutes(15);
    expect(store.intervalMinutes, 15);
    await store.setShuffleAds(true);
    expect(store.shuffleAds, isTrue);
    await store.setShuffleAds(false);
    await store.setLoopVideos(false);
    expect(store.loopVideos, isFalse);
    await store.setLoopVideos(true);
    await store.setAdsEnabled(false);
    expect(store.adsEnabled, isFalse);
    await store.setAdsEnabled(true);
    await store.setIntervalMinutes(5);
    expect(store.intervalMinutes, 5);
  });

  testWidgets('投屏排播首页显示分区与规则，可进入选择广告页', (tester) async {
    _mockNative(tester);
    tester.binding.window.physicalSizeTestValue = const Size(390, 1800);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const CastHomePage()),
    );
    await _pumpUntilIdle(tester);

    expect(find.text('投屏排播'), findsOneWidget);
    expect(find.text('待播视频'), findsOneWidget);
    expect(find.text('广告列表'), findsOneWidget);
    expect(find.text('播放规则'), findsOneWidget);
    expect(find.text('插播间隔'), findsOneWidget);
    expect(find.text('开始投屏播放'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('选择广告'));
    await tester.pumpAndSettle();
    expect(find.text('内部广告库'), findsOneWidget);
    expect(find.text('广告库管理'), findsOneWidget);
  });

  testWidgets('选择广告页在素材库为空时给出下载引导', (tester) async {
    _mockNative(tester);
    tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const CastAdPickerPage()),
    );
    await _pumpUntilIdle(tester);
    expect(find.text('选择广告'), findsOneWidget);
    expect(find.text('还没有广告'), findsOneWidget);
    expect(find.text('去广告库添加广告'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('选择电视页搜不到设备时显示空态与重试', (tester) async {
    _mockNative(tester);
    tester.binding.window.physicalSizeTestValue = const Size(390, 900);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const CastDevicePage()),
    );
    await _pumpUntilIdle(tester);
    expect(find.text('没有发现电视'), findsOneWidget);
    expect(find.text('重新搜索'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('投屏播放页可正常渲染当前内容与控制按钮', (tester) async {
    _mockNative(tester);
    tester.binding.window.physicalSizeTestValue = const Size(390, 1400);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const CastPlayerPage(
          device: CastDevice(
            id: 'dev-1',
            name: '客厅电视',
            controlUrl: 'http://192.168.1.2:49152/upnp/control/AVTransport1',
          ),
        ),
      ),
    );
    await _pumpUntilIdle(tester);
    expect(find.text('客厅电视'), findsOneWidget);
    expect(find.text('暂停'), findsOneWidget);
    expect(find.text('上一视频'), findsOneWidget);
    expect(find.text('下一视频'), findsOneWidget);
    expect(find.text('立即息屏'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 销毁页面，取消内部定时器。
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('投屏启动失败页提供「重新选择电视」入口', (tester) async {
    // 预置一个视频，否则 _playVideoAt 会因列表为空直接返回，不走 publishMedia。
    final store = CastStore.instance;
    await _clearTestVideos(store);
    addTearDown(() => _clearTestVideos(store));
    await store.addVideos(const [
      CastVideoItem(
        id: 'tv-fatal',
        uri: 'content://cast-test/fatal',
        name: '测试视频',
        durationMs: 60000,
      ),
    ]);

    _mockNative(tester);
    // 覆盖 publishMedia 抛错，走 _boot 的 fatal 分支。
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      _castChannel,
      (call) async {
        switch (call.method) {
          case 'publishMedia':
            throw PlatformException(code: 'FAIL', message: '模拟发布失败');
          default:
            return true;
        }
      },
    );
    tester.binding.window.physicalSizeTestValue = const Size(390, 1400);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const CastPlayerPage(
          device: CastDevice(
            id: 'd',
            name: '客厅电视',
            controlUrl: 'http://192.168.1.2:49152/upnp/control/AVTransport',
          ),
        ),
      ),
    );
    // _boot 串行 await 多个原生调用，先让真实异步（microtask/timer）彻底跑完，
    // 再 pump 帧把 setState 渲染出来。
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('投屏启动失败'), findsOneWidget);
    expect(find.text('重新选择电视'), findsOneWidget);
    expect(find.text('重试连接'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  test('内部广告库：本地添加去重、勾选后按库中信息播放、移除同步取消勾选', () async {
    final store = CastStore.instance;
    await store.ensureLoaded();
    while (store.ads.isNotEmpty) {
      await store.removeAdAt(0);
    }
    for (final item in List<CastLibraryItem>.from(store.library)) {
      if (item.path.startsWith('content://lib-test/')) {
        await store.removeLibraryItem(item.id);
      }
    }
    final added = await store.addLocalLibraryItems(const [
      CastVideoItem(
          id: 'x1',
          uri: 'content://lib-test/1',
          name: '本地广告一',
          durationMs: 8000,
          sizeBytes: 200),
      CastVideoItem(
          id: 'x2', uri: 'content://lib-test/1', name: '重复', durationMs: 8000),
      CastVideoItem(
          id: 'x3',
          uri: 'content://lib-test/2',
          name: '本地广告二',
          durationMs: 9000),
    ]);
    expect(added, 2);
    // 再次添加同一地址不会重复入库。
    final again = await store.addLocalLibraryItems(const [
      CastVideoItem(
          id: 'x4', uri: 'content://lib-test/2', name: '本地广告二'),
    ]);
    expect(again, 0);

    final lib = store.library.firstWhere((e) => e.path == 'content://lib-test/1');
    expect(lib.isLocal, isTrue);
    expect(lib.source, 'local');
    expect(store.isLibrarySelected(lib.id), isFalse);

    await store.setLibraryAdSelected(lib, true);
    expect(store.isLibrarySelected(lib.id), isTrue);
    expect(store.ads.single.source, 'local');
    expect(store.ads.single.libraryId, lib.id);
    expect(store.playableAds().single.uri, 'content://lib-test/1');
    expect(store.playableAds().single.title, '本地广告一');

    // 从广告库移除后，已选广告同步取消。
    await store.removeLibraryItem(lib.id);
    expect(store.libraryById(lib.id), isNull);
    expect(store.isLibrarySelected(lib.id), isFalse);
    expect(store.ads.where((a) => a.libraryId == lib.id), isEmpty);

    for (final item in List<CastLibraryItem>.from(store.library)) {
      if (item.path.startsWith('content://lib-test/')) {
        await store.removeLibraryItem(item.id);
      }
    }
    while (store.ads.isNotEmpty) {
      await store.removeAdAt(0);
    }
  });

  test('广告库条目序列化：保留来源字段，旧数据按 remotePath 推断', () {
    const local = CastLibraryItem(
      id: 'l1',
      title: '本地',
      source: 'local',
      fileName: '',
      path: 'content://x',
      remotePath: '',
    );
    final round = CastLibraryItem.fromJson(local.toJson());
    expect(round.source, 'local');
    expect(round.isLocal, isTrue);

    final legacy = CastLibraryItem.fromJson({
      'id': 'w1',
      'title': '旧素材',
      'path': '/tmp/a.mp4',
      'remotePath': 'ranzhi/ads/a.mp4',
    });
    expect(legacy.source, 'webdav');

    final legacyLocal = CastLibraryItem.fromJson({
      'id': 'l2',
      'title': '旧本地',
      'path': 'content://y',
    });
    expect(legacyLocal.source, 'local');
  });

  testWidgets('选择广告页从内部广告库勾选本地广告，再点取消', (tester) async {
    _mockNative(tester);
    tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    final store = CastStore.instance;
    await store.ensureLoaded();
    while (store.ads.isNotEmpty) {
      await store.removeAdAt(0);
    }
    for (final item in List<CastLibraryItem>.from(store.library)) {
      if (item.path.startsWith('content://picker-test/')) {
        await store.removeLibraryItem(item.id);
      }
    }
    await store.addLocalLibraryItems(const [
      CastVideoItem(
          id: 'p1',
          uri: 'content://picker-test/1',
          name: '勾选测试广告',
          durationMs: 3000),
    ]);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const CastAdPickerPage()),
    );
    await _pumpUntilIdle(tester);
    expect(find.text('勾选测试广告'), findsOneWidget);
    expect(find.text('本地'), findsOneWidget);

    await tester.tap(find.text('勾选测试广告'));
    await tester.pumpAndSettle();
    expect(store.ads.length, 1);
    expect(store.ads.first.libraryId, isNotNull);
    expect(store.ads.first.source, 'local');

    await tester.tap(find.text('勾选测试广告'));
    await tester.pumpAndSettle();
    expect(store.ads.length, 0);

    for (final item in List<CastLibraryItem>.from(store.library)) {
      if (item.path.startsWith('content://picker-test/')) {
        await store.removeLibraryItem(item.id);
      }
    }
  });

  testWidgets('广告库页展示内部广告数据与添加入口', (tester) async {
    _mockNative(tester);
    tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const CastLibraryPage()),
    );
    await _pumpUntilIdle(tester);
    expect(find.text('广告库'), findsOneWidget);
    expect(find.text('从手机添加'), findsOneWidget);
    expect(find.text('WebDAV 下载'), findsOneWidget);
    expect(find.text('内部广告数据'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('首页待播视频与广告列表都可以长按拖动排序', (tester) async {
    _mockNative(tester);
    final store = CastStore.instance;
    await store.ensureLoaded();
    while (store.videos.isNotEmpty) {
      await store.removeVideoAt(0);
    }
    while (store.ads.isNotEmpty) {
      await store.removeAdAt(0);
    }
    for (final item in List<CastLibraryItem>.from(store.library)) {
      if (item.path.startsWith('content://drag-test/')) {
        await store.removeLibraryItem(item.id);
      }
    }
    await store.addVideos(const [
      CastVideoItem(
          id: 'd1',
          uri: 'content://drag-test/v1',
          name: '拖拽视频一',
          durationMs: 1000),
      CastVideoItem(
          id: 'd2',
          uri: 'content://drag-test/v2',
          name: '拖拽视频二',
          durationMs: 1000),
      CastVideoItem(
          id: 'd3',
          uri: 'content://drag-test/v3',
          name: '拖拽视频三',
          durationMs: 1000),
    ]);
    await store.addLocalLibraryItems(const [
      CastVideoItem(
          id: 'da1',
          uri: 'content://drag-test/a1',
          name: '拖拽广告一',
          durationMs: 500),
      CastVideoItem(
          id: 'da2',
          uri: 'content://drag-test/a2',
          name: '拖拽广告二',
          durationMs: 500),
      CastVideoItem(
          id: 'da3',
          uri: 'content://drag-test/a3',
          name: '拖拽广告三',
          durationMs: 500),
    ]);
    for (final item in store.library
        .where((e) => e.path.startsWith('content://drag-test/a'))) {
      await store.setLibraryAdSelected(item, true);
    }

    tester.binding.window.physicalSizeTestValue = const Size(390, 2400);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const CastHomePage()),
    );
    await _pumpUntilIdle(tester);

    Future<void> dragRowByText(String text, double dy) async {
      final center = tester.getCenter(find.text(text));
      final gesture = await tester.startGesture(center);
      await tester.pump(const Duration(milliseconds: 650));
      await gesture.moveBy(Offset(0, dy));
      await tester.pump(const Duration(milliseconds: 60));
      await gesture.moveBy(Offset(0, dy));
      await tester.pump(const Duration(milliseconds: 60));
      await gesture.up();
      await tester.pumpAndSettle();
    }

    // 长按整行（不是小手柄）拖动视频。
    await dragRowByText('拖拽视频一', 70);
    expect(store.videos.map((v) => v.name).toList(), ['拖拽视频二', '拖拽视频一', '拖拽视频三']);

    // 广告列表同样支持长按拖动。
    await dragRowByText('拖拽广告一', 70);
    expect(store.ads.map((a) => a.title).toList(), ['拖拽广告二', '拖拽广告一', '拖拽广告三']);

    while (store.videos.isNotEmpty) {
      await store.removeVideoAt(0);
    }
    while (store.ads.isNotEmpty) {
      await store.removeAdAt(0);
    }
    for (final item in List<CastLibraryItem>.from(store.library)) {
      if (item.path.startsWith('content://drag-test/')) {
        await store.removeLibraryItem(item.id);
      }
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('选择设备前检查手机 Wi-Fi：关闭时提示去开启且不发起搜索', (tester) async {
    var discoverCalled = false;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_pathProviderChannel, (call) async {
      throw PlatformException(code: 'unavailable', message: '测试环境无目录');
    });
    messenger.setMockMethodCallHandler(_castChannel, (call) async {
      switch (call.method) {
        case 'isWifiEnabled':
          return false;
        case 'discoverDevices':
          discoverCalled = true;
          return <dynamic>[];
        default:
          return true;
      }
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(_pathProviderChannel, null);
      messenger.setMockMethodCallHandler(_castChannel, null);
    });

    tester.binding.window.physicalSizeTestValue = const Size(390, 900);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const CastDevicePage()),
    );
    await _pumpUntilIdle(tester);
    expect(find.text('手机还没打开 Wi-Fi'), findsOneWidget);
    expect(find.text('去开启 Wi-Fi'), findsOneWidget);
    expect(discoverCalled, isFalse);

    // 打开 Wi-Fi 后再点重新搜索，正常进入局域网发现。
    messenger.setMockMethodCallHandler(_castChannel, (call) async {
      switch (call.method) {
        case 'isWifiEnabled':
          return true;
        case 'discoverDevices':
          return <dynamic>[];
        default:
          return true;
      }
    });
    await tester.tap(find.text('我已开启，重新搜索'));
    await _pumpUntilIdle(tester);
    expect(find.text('没有发现电视'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('投屏进度与电视对齐（不抢跑回归保护）', () {
    test('本地计时远超电视上报（抢跑）时信电视，避免进度失真', () {
      final r = resolveCastProgress(
        tvPositionMs: 5000,
        tvState: 'PLAYING',
        durationMs: 60000,
        localElapsedMs: 20000, // 本地抢跑 15 秒，远超容差
        justStarted: false,
      );
      expect(r.positionMs, 5000); // 差距过大，只认电视的 5 秒
      expect(r.ended, isFalse);
    });

    test('电视上报为真相源：本地计时超前 2 秒也不让 App 抢跑（不再快 2 秒）', () {
      final r = resolveCastProgress(
        tvPositionMs: 25000, // 电视上报的真实位置
        tvState: 'PLAYING',
        durationMs: 60000,
        localElapsedMs: 27000, // 本地计时因起播基准偏早而超前 2 秒
        justStarted: false,
      );
      // 回归：旧策略会在容差内用本地计时 27000，导致 App 快 2 秒。
      // 新策略只认电视上报，本地时钟只做有界平滑（此处 0），绝不再抢跑。
      expect(r.positionMs, 25000);
      expect(r.ended, isFalse);
    });

    test('有界平滑只在两次上报之间补间隙，且不超上限', () {
      final r = resolveCastProgress(
        tvPositionMs: 25000,
        tvState: 'PLAYING',
        durationMs: 60000,
        localElapsedMs: 99000, // 本地计时严重失真，完全不能采信
        justStarted: false,
        smoothLeadMs: 800, // 距上次上报 800ms，本地时钟补的间隙
      );
      expect(r.positionMs, 25800); // 上报 + 有界平滑，与本地计时无关
      expect(r.ended, isFalse);
    });

    test('起播保护窗内不叠加平滑增量，避免加载期抢跑', () {
      final r = resolveCastProgress(
        tvPositionMs: 0,
        tvState: 'PLAYING',
        durationMs: 60000,
        localElapsedMs: 8000,
        justStarted: true,
        smoothLeadMs: 900,
      );
      expect(r.positionMs, 0); // 起播期报 0 就停在 0
      expect(r.ended, isFalse);
    });

    test('电视加载期报 0 时 App 停在 0，不用本地时间顶上', () {
      final r = resolveCastProgress(
        tvPositionMs: 0,
        tvState: 'PLAYING',
        durationMs: 60000,
        localElapsedMs: 8000,
        justStarted: false,
      );
      expect(r.positionMs, 0);
      expect(r.ended, isFalse);
    });

    test('电视完全不上报进度时才用本地计时兜底', () {
      final r = resolveCastProgress(
        tvPositionMs: -1,
        tvState: 'PLAYING',
        durationMs: 60000,
        localElapsedMs: 12000,
        justStarted: false,
      );
      expect(r.positionMs, 12000);
      expect(r.ended, isFalse);
    });

    test('电视上报临近结尾才判结束，本地跑满不提前切', () {
      final r = resolveCastProgress(
        tvPositionMs: 30000,
        tvState: 'PLAYING',
        durationMs: 60000,
        localElapsedMs: 59500, // 本地以为快结束了
        justStarted: false,
      );
      expect(r.positionMs, 30000);
      expect(r.ended, isFalse); // 电视才播一半，不切
    });

    test('电视上报播放结束立即判结束', () {
      final r = resolveCastProgress(
        tvPositionMs: 59500,
        tvState: 'PLAYING',
        durationMs: 60000,
        localElapsedMs: 59500,
        justStarted: false,
      );
      expect(r.ended, isTrue);
    });

    test('电视报 STOPPED 时结束，起播保护窗内不误判', () {
      expect(
        resolveCastProgress(
          tvPositionMs: 0,
          tvState: 'STOPPED',
          durationMs: 60000,
          localElapsedMs: 500,
          justStarted: true,
        ).ended,
        isFalse,
      );
      expect(
        resolveCastProgress(
          tvPositionMs: 0,
          tvState: 'STOPPED',
          durationMs: 60000,
          localElapsedMs: 5000,
          justStarted: false,
        ).ended,
        isTrue,
      );
    });

    test('电视不上报时本地计时仍可兜底判结束', () {
      final r = resolveCastProgress(
        tvPositionMs: -1,
        tvState: 'PLAYING',
        durationMs: 60000,
        localElapsedMs: 59600,
        justStarted: false,
      );
      expect(r.ended, isTrue);
    });
  });

  group('电视音量控制（RenderingControl）', () {
    test('CastDevice 序列化保留音量地址，旧数据兼容为空', () {
      const d = CastDevice(
        id: 'dev',
        name: '电视',
        controlUrl: 'http://1.2.3.4/ctrl',
        renderingControlUrl: 'http://1.2.3.4/rc',
      );
      expect(d.supportsVolume, isTrue);
      final restored = CastDevice.fromJson(d.toJson());
      expect(restored.renderingControlUrl, 'http://1.2.3.4/rc');
      expect(restored.supportsVolume, isTrue);

      final old = CastDevice.fromJson({
        'id': 'old',
        'name': '老电视',
        'controlUrl': 'http://1.2.3.4/ctrl',
      });
      expect(old.renderingControlUrl, '');
      expect(old.supportsVolume, isFalse);
    });

    test('CastVolumeState 使用原生返回的音量与静音状态', () {
      // 通过 CastNative 的解析结果验证模型字段（原生层 map 已在 upnpGetVolume 转换）。
      const v = CastVolumeState(volume: 42, muted: true);
      expect(v.volume, 42);
      expect(v.muted, isTrue);
    });

    testWidgets('支持音量服务的电视显示音量卡片，可点加减与静音', (tester) async {
      _mockNative(tester);
      tester.binding.window.physicalSizeTestValue = const Size(390, 1500);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
      addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const CastPlayerPage(
            device: CastDevice(
              id: 'dev-1',
              name: '客厅电视',
              controlUrl: 'http://192.168.1.2:49152/upnp/control/AVTransport1',
              renderingControlUrl:
                  'http://192.168.1.2:49152/upnp/control/RenderingControl1',
            ),
          ),
        ),
      );
      await _pumpUntilIdle(tester);
      expect(find.text('电视音量'), findsOneWidget);
      expect(find.text('静音'), findsOneWidget);
      expect(find.text('减小'), findsOneWidget);
      expect(find.text('增大'), findsOneWidget);

      // 点增大：乐观更新音量显示 42 -> 47。
      await tester.tap(find.text('增大'));
      await _pumpUntilIdle(tester);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('音量按钮可连续点击，连点不丢、按钮不禁用', (tester) async {
      _mockNative(tester);
      tester.binding.window.physicalSizeTestValue = const Size(390, 1500);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
      addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const CastPlayerPage(
            device: CastDevice(
              id: 'dev-repeat',
              name: '客厅电视',
              controlUrl: 'http://192.168.1.2:49152/upnp/control/AVTransport1',
              renderingControlUrl:
                  'http://192.168.1.2:49152/upnp/control/RenderingControl1',
            ),
          ),
        ),
      );
      await _pumpUntilIdle(tester);
      // mock 初始音量 42，连点 3 次「增大」应累加到 57（42+5*3），
      // 证明按钮在请求进行中仍可点、每次点击都不被丢弃。
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('增大'));
        await tester.pump();
      }
      await _pumpUntilIdle(tester);
      expect(find.text('57'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('发现阶段未解析到 RC 地址但电视实际支持音量时仍显示卡片', (tester) async {
      // 回归：国产电视（如探乐派）UPnP 描述不声明 RenderingControl，
      // 但原生层可按 AVTransport 地址兜底推导端点读到音量。此时必须显示卡片。
      _mockNative(tester); // upnpGetVolume 默认返回 42
      tester.binding.window.physicalSizeTestValue = const Size(390, 1500);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
      addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const CastPlayerPage(
            device: CastDevice(
              id: 'dev-fallback',
              name: '探乐派',
              // 关键：不传 renderingControlUrl，supportsVolume 为 false
              controlUrl:
                  'http://192.168.1.2:49152/_urn:schemas-upnp-org:service:AVTransport_control',
            ),
          ),
        ),
      );
      await _pumpUntilIdle(tester);
      // 即使发现阶段没有 RC 地址，读取成功也应显示音量卡片。
      expect(find.text('电视音量'), findsOneWidget);
      expect(find.text('增大'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('电视确实不支持音量时显示降级提示，不报错', (tester) async {
      _mockNative(tester, volumeAvailable: false);
      tester.binding.window.physicalSizeTestValue = const Size(390, 1400);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
      addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const CastPlayerPage(
            device: CastDevice(
              id: 'dev-1',
              name: '客厅电视',
              controlUrl:
                  'http://192.168.1.2:49152/upnp/control/AVTransport1',
            ),
          ),
        ),
      );
      await _pumpUntilIdle(tester);
      // 读取失败时显示降级提示，而不是完全空白。
      expect(find.text('电视音量'), findsNothing);
      expect(find.text('这台电视不支持音量调节'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

  });
}

Future<void> _clearTestVideos(CastStore store) async {
  var guard = 0;
  while (guard < 20) {
    final idx = store.videos
        .indexWhere((v) => v.uri.startsWith('content://cast-test/'));
    if (idx < 0) break;
    await store.removeVideoAt(idx);
    guard++;
  }
}
