import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ranzhi_app/features/moments_cloud/data/moments_cloud_api.dart';
import 'package:ranzhi_app/features/moments_cloud/data/moments_cloud_models.dart';
import 'package:ranzhi_app/features/moments_cloud/ui/moments_cloud_login_page.dart';
import 'package:ranzhi_app/features/moments_cloud/ui/moments_cloud_setup_page.dart';
import 'package:ranzhi_app/features/moments_cloud/ui/moments_cloud_widgets.dart';

void main() {
  group('云端瞬间 · 域名规范化', () {
    test('自动补 https 并去掉尾部斜杠', () {
      expect(
        MomentsCloudApi.normalizeBaseUrl('  m.example.com/api/  '),
        'https://m.example.com/api',
      );
    });

    test('保留用户显式填写的 http 与端口', () {
      expect(
        MomentsCloudApi.normalizeBaseUrl('http://192.168.1.9:8787/'),
        'http://192.168.1.9:8787',
      );
    });

    test('空地址被拒绝', () {
      expect(
        () => MomentsCloudApi.normalizeBaseUrl('   '),
        throwsA(isA<MomentsCloudApiException>()),
      );
    });
  });

  group('云端瞬间 · 数据解析', () {
    test('记录里的 JSON 字符串媒体与 extra_data 能解析成对象', () {
      final record = MomentRecord.fromJson(<String, dynamic>{
        'id': 3,
        'creator_id': 2,
        'creator_name': '小明',
        'content_text': '今天很开心',
        'content_media':
            '[{"key":"1.png","url":"https://x/api/file/1.png","type":"image"}]',
        'extra_data':
            '{"likes":[{"userId":1,"userName":"我","timestamp":"t"}],'
            '"comments":[{"id":9,"userId":1,"userName":"我","content":"赞","timestamp":"t"}]}',
        'created_at': '2026-07-01 12:00:00',
        'updated_at': '2026-07-01 12:00:00',
      });
      expect(record.id, 3);
      expect(record.medias.length, 1);
      expect(record.medias.first.isVideo, false);
      expect(record.likes.length, 1);
      expect(record.comments.length, 1);
      expect(record.likedBy(1), true);
      expect(record.likedBy(2), false);
    });

    test('数字 id 与字符串 id 都能正确解析', () {
      final user = MomentUser.fromJson(<String, dynamic>{
        'id': '12',
        'account': 'admin',
        'name': '管理员',
        'role': 'admin',
      });
      expect(user.id, 12);
      expect(user.isAdmin, true);
    });

    test('分页信息解析与 hasMore 判断', () {
      final page = MomentPage.fromJson(<String, dynamic>{
        'records': <dynamic>[],
        'pagination': <String, dynamic>{
          'page': 1,
          'limit': 10,
          'total': 25,
          'pages': 3,
        },
      });
      expect(page.total, 25);
      expect(page.pages, 3);
      expect(page.hasMore, true);
    });

    test('copyWithExtra 只替换互动数据', () {
      final record = MomentRecord.fromJson(<String, dynamic>{
        'id': 1,
        'creator_id': 1,
        'creator_name': '甲',
        'content_text': '内容',
        'created_at': 't',
      });
      final updated = record.copyWithExtra(<String, dynamic>{
        'likes': <dynamic>[
          <String, dynamic>{'userId': 7}
        ],
      });
      expect(updated.id, record.id);
      expect(updated.contentText, record.contentText);
      expect(updated.likedBy(7), true);
    });
  });

  group('云端瞬间 · 项目接入', () {
    test('工具箱有独立入口且放在娱乐计分之后', () {
      final home = File(
        'lib/features/toolbox_home/ui/toolbox_home_page.dart',
      ).readAsStringSync();
      expect(home, contains('moments_cloud_home_page.dart'));
      expect(home, contains('const MomentsCloudHomePage()'));
      expect(home, contains("title: '云端瞬间'"));
      expect(home, contains('_buildMomentsCloudTile('));
      final order = File(
        'lib/features/toolbox_home/data/home_order_store.dart',
      ).readAsStringSync();
      expect(order.indexOf("'score'"),
          lessThan(order.indexOf("'moments_cloud'")));
    });

    test('模块入口按域名、登录态自动选择页面', () {
      final entry = File(
        'lib/features/moments_cloud/ui/moments_cloud_home_page.dart',
      ).readAsStringSync();
      expect(entry, contains('MomentsCloudSetupPage(onDone: _refresh)'));
      expect(entry, contains('MomentsCloudLoginPage(onDone: _refresh)'));
      expect(entry, contains('MomentsCloudFeedPage(onSessionChanged: _refresh)'));
    });

    test('首次打开展示开源项目信息与部署说明', () {
      final setup = File(
        'lib/features/moments_cloud/ui/moments_cloud_setup_page.dart',
      ).readAsStringSync();
      expect(setup, contains('MomentsProjectInfoCard()'));
      expect(setup, contains('你的服务域名'));
      expect(setup, contains('查看完整部署教程'));
      final widgets = File(
        'lib/features/moments_cloud/ui/moments_cloud_widgets.dart',
      ).readAsStringSync();
      expect(widgets, contains('moments-workers'));
      expect(widgets, contains('https://github.com/chengzhnag/moments-workers'));
      expect(widgets, contains('https://m.952737.xyz'));
      expect(widgets, contains('怎么开始用'));
    });

    test('API 路径与开源项目后端一致', () {
      final api = File(
        'lib/features/moments_cloud/data/moments_cloud_api.dart',
      ).readAsStringSync();
      for (final path in [
        '/api/auth/login',
        '/api/auth/init-admin',
        '/api/auth/me',
        '/api/records',
        '/api/upload-file',
      ]) {
        expect(api, contains(path), reason: '缺少接口 $path');
      }
      expect(api, contains('Authorization'));
      expect(api, contains('multipart/form-data; boundary='));
    });

    testWidgets('首次配置页与登录页可以正常渲染', (tester) async {
      // 放大视口，确保信息卡展开后滚动区里的按钮也在树中。
      tester.binding.window.physicalSizeTestValue = const Size(780, 2200);
      tester.binding.window.devicePixelRatioTestValue = 2.0;
      addTearDown(() {
        tester.binding.window.clearPhysicalSizeTestValue();
        tester.binding.window.clearDevicePixelRatioTestValue();
      });

      await tester.pumpWidget(
        MaterialApp(home: MomentsCloudSetupPage(onDone: () {})),
      );
      expect(find.text('连接并继续'), findsOneWidget);
      expect(find.text('moments-workers'), findsWidgets);

      await tester.pumpWidget(
        MaterialApp(home: MomentsCloudLoginPage(onDone: () {})),
      );
      expect(find.text('登录'), findsOneWidget);
      expect(find.text('首次使用？初始化管理员'), findsOneWidget);
    });

    test('依赖与双端外链/选图权限已配置', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('file_picker:'));
      expect(pubspec, contains('url_launcher:'));
      expect(pubspec, contains('cached_network_image:'),
          reason: '列表图片需要磁盘缓存，避免反复加载');
      expect(pubspec, contains('video_player:'),
          reason: '视频需要 App 内播放，不能跳浏览器');
      final manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      expect(manifest, contains('android.intent.action.VIEW'));
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(plist, contains('NSPhotoLibraryUsageDescription'));
    });

    test('记录 extra_data.avatar 能解析为创建者头像', () {
      final record = MomentRecord.fromJson(<String, dynamic>{
        'id': 1,
        'creator_name': '小明',
        'content_text': '你好',
        'extra_data': '{"avatar":"/api/file/avatar-key","likes":[],"comments":[]}',
      });
      expect(record.creatorAvatar, '/api/file/avatar-key');
      final noAvatar = MomentRecord.fromJson(<String, dynamic>{
        'id': 2,
        'extra_data': <String, dynamic>{},
      });
      expect(noAvatar.creatorAvatar, isNull);
    });

    test('媒体列表走磁盘缓存缩略图与视频播放页，不再裸用 Image.network', () {
      final widgets = File(
        'lib/features/moments_cloud/ui/moments_cloud_widgets.dart',
      ).readAsStringSync();
      expect(widgets, contains('CachedNetworkImage'));
      expect(widgets, contains('MomentsAvatar'));
      expect(widgets, contains('onVideo'),
          reason: '视频点击应回调 App 内播放，而不是跳浏览器');
      expect(widgets, isNot(contains('Image.network')),
          reason: '媒体加载不应再用裸 Image.network，会反复请求');
      expect(widgets, isNot(contains('Icons.broken_image')),
          reason: '图片加载失败不要碎图提示');
      final video = File(
        'lib/features/moments_cloud/ui/moments_cloud_video_page.dart',
      ).readAsStringSync();
      expect(video, contains('VideoPlayerController.network'));
      expect(video, contains('VideoProgressIndicator'));
      expect(video, contains('.dispose()'), reason: '退出播放器要释放控制器');
    });

    testWidgets('头像组件加载失败时静默回退到文字首字母', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: MomentsAvatar(name: '小明', size: 34),
        ),
      ));
      expect(find.text('小'), findsOneWidget);
    });

    test('删除瞬间接口与管理员入口已接入', () {
      final api = File(
        'lib/features/moments_cloud/data/moments_cloud_api.dart',
      ).readAsStringSync();
      expect(api, contains('Future<void> deleteRecord(int id)'));
      expect(api, contains("'DELETE', '/api/records/\$id'"));
      final feed = File(
        'lib/features/moments_cloud/ui/moments_cloud_feed_page.dart',
      ).readAsStringSync();
      expect(feed, contains('deleteRecord(record.id)'));
      expect(feed, contains('删除这条瞬间？'));
      expect(feed, contains('_user?.isAdmin == true'));
    });

    test('新建瞬间可换行、缩略图按像素密度解码、评论抽屉随键盘收缩', () {
      final compose = File(
        'lib/features/moments_cloud/ui/moments_cloud_compose_page.dart',
      ).readAsStringSync();
      expect(compose, contains('TextInputType.multiline'));
      expect(compose, contains('TextInputAction.newline'));
      expect(compose, contains('minLines: 8'));
      expect(compose, contains('maxLines: null'));

      final widgets = File(
        'lib/features/moments_cloud/ui/moments_cloud_widgets.dart',
      ).readAsStringSync();
      expect(widgets, contains('cacheWidth * MediaQuery.of(context).devicePixelRatio'));
      expect(widgets, contains('size * MediaQuery.of(context).devicePixelRatio'));

      final feed = File(
        'lib/features/moments_cloud/ui/moments_cloud_feed_page.dart',
      ).readAsStringSync();
      expect(feed, contains('(mq.size.height - keyboard)'));
      expect(feed, contains('mq.viewInsets.bottom'));
    });

    testWidgets('卡片多行正文正常显示，删除按钮只在外传入时出现', (tester) async {
      final record = MomentRecord.fromJson(<String, dynamic>{
        'id': 1,
        'creator_id': 1,
        'creator_name': '小明',
        'content_text': '第一行\n第二行',
        'created_at': '2026-12-20 12:00:00',
      });
      Widget buildCard(VoidCallback? onDelete) => MaterialApp(
            home: Scaffold(
              body: MomentsRecordCard(
                record: record,
                user: null,
                domain: '',
                onLike: () {},
                onComment: () {},
                onOpenVideo: (_) {},
                onDelete: onDelete,
              ),
            ),
          );

      await tester.pumpWidget(buildCard(null));
      expect(find.text('第一行\n第二行'), findsOneWidget);
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);

      var deleted = false;
      await tester.pumpWidget(buildCard(() => deleted = true));
      expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      expect(deleted, true);
    });

    test('图片视频预览真正全屏、带下载按钮且关闭不闪跳', () {
      final widgets = File(
        'lib/features/moments_cloud/ui/moments_cloud_widgets.dart',
      ).readAsStringSync();
      expect(widgets, contains('openMomentsImagePreview'));
      expect(widgets, contains('Icons.download_rounded'));
      expect(widgets, contains('MomentsCloudDownload.saveToGallery'));
      expect(widgets, isNot(contains('Dialog(')),
          reason: '图片预览不再用 Dialog，避免预留状态栏');
      expect(widgets, isNot(contains('MediaQuery.of(context).padding.top')),
          reason: '全屏预览不应给关闭按钮预留状态栏高度');

      final video = File(
        'lib/features/moments_cloud/ui/moments_cloud_video_page.dart',
      ).readAsStringSync();
      expect(video, contains('Icons.download_rounded'));
      expect(video, contains('MomentsCloudDownload.saveToGallery'));
      expect(video, contains('MomentsFullscreen.enter()'));
      expect(video, contains('MomentsFullscreen.leave()'));

      final fullscreen = File(
        'lib/features/moments_cloud/ui/moments_cloud_fullscreen.dart',
      ).readAsStringSync();
      expect(fullscreen, contains('SystemUiMode.immersiveSticky'));
      expect(fullscreen, contains('FadeTransition'),
          reason: '淡入淡出转场避免从左侧闪一下');
      expect(fullscreen, contains('Duration(milliseconds: 320)'),
          reason: '退出动画结束后再恢复系统栏');

      final feed = File(
        'lib/features/moments_cloud/ui/moments_cloud_feed_page.dart',
      ).readAsStringSync();
      expect(feed, contains('MomentsFullscreen.fadeRoute'));
    });

    test('下载能力已打通原生相册保存', () {
      final dart = File(
        'lib/features/moments_cloud/data/moments_cloud_download.dart',
      ).readAsStringSync();
      expect(dart, contains("MethodChannel('com.ranzhi.app/moments_cloud')"));
      expect(dart, contains("invokeMethod<void>('saveMedia'"));
      final main = File(
        'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/MainActivity.kt',
      ).readAsStringSync();
      expect(main, contains('MOMENTS_CLOUD_CHANNEL'));
      expect(main, contains('saveMediaToGallery'));
      expect(main, contains('MediaStore.Video.Media.EXTERNAL_CONTENT_URI'));
    });

    test('评论骨架占位与发送/删除独立 loading', () {
      final compose = File(
        'lib/features/moments_cloud/ui/moments_cloud_compose_page.dart',
      ).readAsStringSync();
      expect(compose, contains('minLines: 8'), reason: '发布内容区起始高度更大');
      final widgets = File(
        'lib/features/moments_cloud/ui/moments_cloud_widgets.dart',
      ).readAsStringSync();
      expect(widgets, contains('class MomentsCommentSkeleton'));
      final feed = File(
        'lib/features/moments_cloud/ui/moments_cloud_feed_page.dart',
      ).readAsStringSync();
      expect(feed, contains('bool _sending = false;'));
      expect(feed, contains('dynamic _deletingId;'));
      expect(feed, contains('const MomentsCommentSkeleton()'));
      expect(feed, contains('loading: _sending'));
      expect(feed, contains('AnimatedContainer'),
          reason: '键盘收起时抽屉高度平滑过渡');
      expect(feed, isNot(contains('keyboard > 0 ?')),
          reason: '不再按键盘状态切换高度比例，避免收起时跳一下');
    });

    testWidgets('评论骨架占位可以正常渲染', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: MomentsCommentSkeleton()),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(MomentsCommentSkeleton), findsOneWidget);
    });
  });
}
