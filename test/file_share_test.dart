import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ranzhi_app/features/file_share/data/file_share_models.dart';
import 'package:ranzhi_app/features/file_share/data/file_share_native.dart';
import 'package:ranzhi_app/features/file_share/data/qr_code.dart';
import 'package:ranzhi_app/features/file_share/ui/file_share_home_page.dart';
import 'package:ranzhi_app/features/file_share/ui/file_share_transfer_page.dart';
import 'package:ranzhi_app/features/file_share/ui/qr_code_view.dart';
import 'package:ranzhi_app/shared/theme.dart';

const MethodChannel _fsChannel = MethodChannel('com.ranzhi.app/fileshare');

Future<void> _pumpUntilIdle(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Map<String, Object> _mockChannel(
  WidgetTester tester, {
  bool wifiEnabled = true,
  String ip = '192.168.1.23',
  List<Map<String, dynamic>> picked = const [],
  List<String> calls = const [],
}) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_fsChannel, (call) async {
    calls.add(call.method);
    switch (call.method) {
      case 'getLanStatus':
        return {'wifiEnabled': wifiEnabled, 'ip': wifiEnabled ? ip : ''};
      case 'pickFiles':
        return picked;
      case 'startServer':
        final args = call.arguments as Map;
        return {
          'url': 'http://$ip:18081',
          'ip': ip,
          'port': 18081,
          'files': args['files'],
        };
      case 'getStatus':
        return {'running': false};
      case 'stopServer':
      case 'requestNotificationPermission':
      case 'openWifiSettings':
        return true;
      default:
        return true;
    }
  });
  addTearDown(() => messenger.setMockMethodCallHandler(_fsChannel, null));
  return {
    'calls': calls,
  };
}

void main() {
  test('二维码编码：常用地址矩阵与已验证基准一致，长文本自动选高版本', () {
    final qr = QrCode.encodeText('http://192.168.1.23:18081');
    expect(qr.version, 2);
    expect(qr.size, 25);
    final rows = qr.modules
        .map((r) => r.map((b) => b ? '1' : '0').join())
        .join('/');
    expect(rows, '1111111000100100101111111/1000001011010100001000001/1011101010100000101011101/1011101010000111101011101/1011101000011010001011101/1000001000100100101000001/1111111010101010101111111/0000000010111010000000000/1000001011101101111001110/0001010010101101110011110/0100101011111101001101011/0001100001001001100011001/1011011111001010111000001/1011000001000011000000010/1001001100011001010101011/1010110100110000100010101/1010111101111100111110100/0000000011101111100010100/1111111000010110101011001/1000001001101000100010011/1011101000100101111111100/1011101001111000001101011/1011101000101000010000101/1000001001001001101110001/1111111011000011101001001');

    // 100 字节需要版本 6（41×41）。
    final long = QrCode.encodeText('a' * 100);
    expect(long.version, 6);
    expect(long.size, 41);
    expect(long.isDark(0, 0), isTrue);

    // 超过版本 10 容量时明确报错。
    expect(() => QrCode.encodeText('a' * 300), throwsArgumentError);
  });

  test('文件模型：大小格式化、类型分类与原生数据解析', () {
    expect(formatShareSize(0), '');
    expect(formatShareSize(900), '900B');
    expect(formatShareSize(1536), '1.5KB');
    expect(formatShareSize(2 * 1024 * 1024), '2.0MB');

    const photo = ShareFileItem(
        id: '1', uri: 'content://a', name: '合影.JPG', mimeType: 'image/jpeg');
    expect(photo.category, 'image');
    const pdf = ShareFileItem(
        id: '2', uri: 'content://b', name: '合同.pdf', mimeType: 'application/pdf');
    expect(pdf.category, 'pdf');
    const zip = ShareFileItem(
        id: '3', uri: 'content://c', name: '资料.zip', mimeType: 'application/octet-stream');
    expect(zip.category, 'archive');
    const other = ShareFileItem(
        id: '4', uri: 'content://d', name: '未知', mimeType: 'application/octet-stream');
    expect(other.category, 'other');

    final parsed = ShareFileItem.fromNativeJson({
      'uri': 'content://x',
      'name': '',
      'size': 2048,
      'mime': 'video/mp4',
    }, 2);
    expect(parsed.name, '未命名文件');
    expect(parsed.sizeBytes, 2048);
    expect(parsed.mimeType, 'video/mp4');
    expect(parsed.toNativeMap()['uri'], 'content://x');
  });

  testWidgets('文件快传首页：选文件后展示清单并可开始传递到传递中页', (tester) async {
    final calls = <String>[];
    _mockChannel(
      tester,
      picked: [
        {'uri': 'content://doc/1', 'name': '旅行照片.jpg', 'size': 2048, 'mime': 'image/jpeg'},
        {'uri': 'content://doc/2', 'name': '报销单.pdf', 'size': 4096, 'mime': 'application/pdf'},
      ],
      calls: calls,
    );
    tester.binding.window.physicalSizeTestValue = const Size(390, 1800);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const FileShareHomePage()),
    );
    await _pumpUntilIdle(tester);

    expect(find.text('文件快传'), findsOneWidget);
    expect(find.text('已连接 Wi-Fi'), findsOneWidget);
    expect(find.textContaining('192.168.1.23'), findsOneWidget);
    expect(find.text('待传文件'), findsOneWidget);
    expect(find.text('还没有选择文件'), findsOneWidget);
    expect(find.text('开始传递（0 个文件）'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('选择文件'));
    await _pumpUntilIdle(tester);
    expect(find.text('旅行照片.jpg'), findsOneWidget);
    expect(find.text('报销单.pdf'), findsOneWidget);
    expect(find.text('已选 2 个 · 共 6.0KB'), findsOneWidget);
    expect(find.text('开始传递（2 个文件）'), findsOneWidget);

    await tester.tap(find.text('开始传递（2 个文件）'));
    await _pumpUntilIdle(tester);
    await tester.pumpAndSettle();

    expect(find.text('正在传递'), findsOneWidget);
    expect(find.text('http://192.168.1.23:18081'), findsOneWidget);
    expect(find.text('复制地址'), findsOneWidget);
    expect(find.text('或用另一台设备扫一扫'), findsOneWidget);
    expect(find.byType(QrCodeView), findsOneWidget);
    expect(find.text('息屏 / 切后台继续传递'), findsOneWidget);
    expect(find.text('可下载文件'), findsOneWidget);
    expect(find.text('停止传递'), findsOneWidget);
    expect(calls.contains('startServer'), isTrue);
    expect(tester.takeException(), isNull);

    // 点停止传递会先确认，确认后关闭服务并返回首页。
    await tester.tap(find.text('停止传递'));
    await tester.pumpAndSettle();
    expect(find.text('停止传递并返回？'), findsOneWidget);
    await tester.tap(find.text('停止并返回'));
    await tester.pumpAndSettle();
    expect(find.text('文件快传'), findsOneWidget);
    expect(find.text('待传文件'), findsOneWidget);
    expect(calls.contains('stopServer'), isTrue);
  });

  testWidgets('文件快传首页：未打开 Wi-Fi 时提示去开启', (tester) async {
    final calls = <String>[];
    _mockChannel(tester, wifiEnabled: false, calls: calls);
    tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const FileShareHomePage()),
    );
    await _pumpUntilIdle(tester);
    expect(find.text('手机还没打开 Wi-Fi'), findsOneWidget);
    expect(find.text('去开启'), findsOneWidget);
    await tester.tap(find.text('去开启'));
    await _pumpUntilIdle(tester);
    expect(calls.contains('openWifiSettings'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('传递中页：通知栏停止事件会把页面切到已停止状态', (tester) async {
    FileShareNative.installHandler();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_fsChannel, (call) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(_fsChannel, null));

    tester.binding.window.physicalSizeTestValue = const Size(390, 1200);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const FileShareTransferPage(
          session: FileShareSession(
            url: 'http://192.168.1.23:18081',
            ip: '192.168.1.23',
            port: 18081,
            files: [
              ShareFileItem(
                id: 'f1',
                uri: 'content://doc/1',
                name: '演示文档.pdf',
                sizeBytes: 4096,
                mimeType: 'application/pdf',
              ),
            ],
          ),
        ),
      ),
    );
    await _pumpUntilIdle(tester);
    expect(find.text('正在传递'), findsOneWidget);

    await messenger.handlePlatformMessage(
      'com.ranzhi.app/fileshare',
      const StandardMethodCodec()
          .encodeMethodCall(const MethodCall('fileServerStopped')),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.text('传递已停止'), findsWidgets);
    expect(find.text('返回文件快传'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
