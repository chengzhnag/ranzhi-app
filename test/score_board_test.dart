import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:ranzhi_app/features/score_board/data/score_models.dart';
import 'package:ranzhi_app/features/score_board/data/score_native.dart';

/// 「多人计分」核心逻辑测试：模型序列化、结算模板、变更记录、存档往返。
void main() {
  ScorePlayer p(String id, String name, int score, {bool host = false}) {
    return ScorePlayer(
      id: id,
      name: name,
      score: score,
      isHost: host,
      claimed: true,
      connected: true,
    );
  }

  ScoreRecord r(String id, String actor, String target, int delta, int score) {
    return ScoreRecord(
      id: id,
      actorId: actor,
      actorName: actor,
      targetId: target,
      targetName: target,
      delta: delta,
      score: score,
      at: 1700000000000,
    );
  }

  ScoreRoom roomWith(List<ScorePlayer> players, {SettleTemplate tpl = SettleTemplate.rank}) {
    return ScoreRoom(
      phase: 'ended',
      players: players,
      records: [
        r('r1', '张三', '张三', 10, 10),
        r('r2', '李四', '李四', -5, -5),
      ],
      settleTemplate: tpl,
      startedAt: 1700000000000,
      endedAt: 1700000100000,
      playerCount: players.length,
      hostIsPlayer: players.any((p) => p.isHost),
    );
  }

  group('结算模板', () {
    final players = [p('p1', '张三', 30), p('p2', '李四', 50), p('p3', '王五', -10)];

    test('rank 按分数从高到低排名', () {
      final room = roomWith(players, tpl: SettleTemplate.rank);
      final settled = room.settledPlayers();
      expect(settled.map((e) => e.name).toList(), ['李四', '张三', '王五']);
    });

    test('winner 只保留正分玩家', () {
      final room = roomWith(players, tpl: SettleTemplate.winner);
      final settled = room.settledPlayers();
      expect(settled.map((e) => e.name).toList(), ['李四', '张三']);
      expect(settled.every((e) => e.score > 0), isTrue);
    });

    test('all 保持原始加入顺序', () {
      final room = roomWith(players, tpl: SettleTemplate.all);
      final settled = room.settledPlayers();
      expect(settled.map((e) => e.name).toList(), ['张三', '李四', '王五']);
    });

    test('结算模板值往返解析', () {
      for (final t in SettleTemplate.values) {
        expect(SettleTemplate.fromValue(t.value), t);
      }
      // 未知值回退到 rank
      expect(SettleTemplate.fromValue('unknown'), SettleTemplate.rank);
    });
  });

  group('房间状态', () {
    test('每人从 0 开始，分数独立', () {
      final room = ScoreRoom.fromJson({
        'phase': 'playing',
        'players': [
          {'id': 'p1', 'name': 'A', 'score': 0},
          {'id': 'p2', 'name': 'B', 'score': 0},
        ],
        'records': [],
      });
      expect(room.players.length, 2);
      expect(room.players.every((p) => p.score == 0), isTrue);
    });

    test('在线/认领人数统计正确', () {
      final room = roomWith([
        p('p1', 'A', 10),
        p('p2', 'B', 0),
        const ScorePlayer(id: 'p3', name: 'C', score: 0), // 未认领未在线
      ]);
      expect(room.connectedCount, 2);
      expect(room.claimedCount, 2);
    });
  });

  group('序列化往返', () {
    test('ScoreRoom toJson -> fromJson 保留分数与记录', () {
      final original = roomWith([p('p1', '张三', 10, host: true), p('p2', '李四', -5)]);
      final decoded = ScoreRoom.fromJson(original.toJson());
      expect(decoded.phase, 'ended');
      expect(decoded.players.map((e) => e.score).toList(), [10, -5]);
      expect(decoded.records.length, 2);
      expect(decoded.records.first.delta, 10);
      expect(decoded.settleTemplate, SettleTemplate.rank);
      expect(decoded.hostIsPlayer, isTrue);
    });

    test('ScoreArchive 序列化往返', () {
      final archive = ScoreArchive(
        id: 'a1',
        createdAt: 1700000200000,
        title: '张三 · 10分',
        room: roomWith([p('p1', '张三', 10), p('p2', '李四', -5)]),
      );
      final decoded = ScoreArchive.tryParse(archive.serialize());
      expect(decoded, isNotNull);
      expect(decoded!.id, 'a1');
      expect(decoded.title, '张三 · 10分');
      expect(decoded.room.players.length, 2);
    });

    test('非法 JSON 返回 null', () {
      expect(ScoreArchive.tryParse('not json'), isNull);
    });

    test('兼容旧数据：缺失字段用默认值', () {
      final room = ScoreRoom.fromJson({});
      expect(room.phase, 'waiting');
      expect(room.players, isEmpty);
      expect(room.settleTemplate, SettleTemplate.rank);
      expect(room.playerCount, 0);
    });
  });

  group('扫码识别：房间号隔离', () {
    test('纯地址追加主题参数用 ? 开头', () {
      expect(
        ScoreNative.appendThemeParams('http://192.168.1.5:18082', 'a,b,c'),
        'http://192.168.1.5:18082?t=a,b,c',
      );
    });

    test('带房间号的地址追加主题参数用 & 且保留房间号', () {
      expect(
        ScoreNative.appendThemeParams('http://192.168.1.5:18082/?r=AB12CD', '0F766E'),
        'http://192.168.1.5:18082/?r=AB12CD&t=0F766E',
      );
    });

    test('不同房间号产生不同的隔离 key，同房间号保持一致', () {
      // 网页端座位 key = rz_score_id_<host>_<房间号>，这里验证其构造规则稳定。
      String seatKey(String host, String room) => 'rz_score_id_${host}_$room';
      expect(seatKey('192.168.1.5:18082', 'AB12CD'),
          isNot(seatKey('192.168.1.5:18082', 'ZZ99YY')));
      expect(seatKey('192.168.1.5:18082', 'AB12CD'),
          seatKey('192.168.1.5:18082', 'AB12CD'));
    });

    test('Session 解析兼容带房间号与主题参数的 URL', () {
      final s = ScoreSession.fromJson({
        'url': 'http://192.168.1.5:18082/?r=AB12CD&t=0F766E',
        'ip': '192.168.1.5',
        'port': 18082,
        'room': {},
      });
      expect(s.url.contains('r=AB12CD'), isTrue);
      expect(s.url.split('?').first, 'http://192.168.1.5:18082/');
      expect(s.port, 18082);
    });
  });

  group('变更记录', () {
    test('记录保留操作人、对象与增减值', () {
      final room = roomWith([p('p1', '张三', 10)]);
      final rec = room.records.first;
      expect(rec.actorName, '张三');
      expect(rec.targetName, '张三');
      expect(rec.delta, 10);
      expect(rec.score, 10);
    });

    test('负数增减正确解析', () {
      final rec = r('r1', 'A', 'B', -20, -15);
      expect(rec.delta, -20);
      expect(rec.score, -15);
    });
  });

  /// 娱乐计分原生层/网页的契约校验：这些逻辑在无 Android SDK 的环境无法编译，
/// 用静态源码断言守住关键点，避免打包后才暴露（参考 v1.13.5 的教训）。
group('娱乐计分原生契约', () {
  test('FileProvider 声明了结算图共享目录，分享图片才不会失败', () {
    final xml = File('android/app/src/main/res/xml/file_paths.xml').readAsStringSync();
    expect(xml, contains('name="score_share"'));
    expect(xml, contains('path="score_share/"'));
  });

  test('网页 raw string 不含 Kotlin 插值符与提前结束符', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    final start = kt.indexOf('private fun buildPageHtml(): String = """');
    final bodyStart = start + 'private fun buildPageHtml(): String = """'.length;
    final end = kt.indexOf('\n""".trimIndent()', bodyStart);
    final html = kt.substring(bodyStart, end);
    expect(html.contains(r'$'), isFalse);
    expect(html.contains('"""'), isFalse);
  });

  test('网页支持自定义分数输入与在线人数展示', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    expect(kt, contains('id="amountInput"'));
    expect(kt, contains('currentAmount()'));
    expect(kt, contains('connectedCount'));
    expect(kt, contains('r.playerCount'));
  });

  test('开房前请求通知权限（切后台保活关键）', () {
    final dart = File(
      'lib/features/score_board/ui/score_setup_page.dart',
    ).readAsStringSync();
    expect(dart, contains('ScoreNative.requestNotificationPermission()'));
    final native = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/MainActivity.kt',
    ).readAsStringSync();
    expect(native, contains('"requestNotificationPermission" -> requestNotificationPermission(result)'));
  });

  test('原生开始计分必须全员到齐（按已认领席位数）', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    expect(kt, contains('"claimedCount" to players.values.count'));
    // startGame 里用 claimed < total 拦截，防止绕过 UI 提前开始。
    expect(kt, contains('if (claimed < total)'));
    // 等待页按钮按 claimedCount 判断到齐。
    final wait = File(
      'lib/features/score_board/ui/score_waiting_page.dart',
    ).readAsStringSync();
    expect(wait, contains('_room.claimedCount >= _room.playerCount'));
    expect(wait, contains('等待玩家到齐'));
  });

  test('网页等待页支持改名且不再干等（显示名字/在线/玩家列表）', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    expect(kt, contains('id="waitMyName"'));
    expect(kt, contains('renderWait(r)'));
    // 改名改为弹窗：等待页与计分页共用同一弹窗入口。
    expect(kt, contains('id="renameMask"'));
    expect(kt, contains('id="renameInput"'));
    expect(kt, contains("byId('waitMyName').onclick=openRename;"));
    expect(kt, contains("byId('myName').onclick=openRename;"));
  });

  test('WebSocket 升级后取消读超时，避免 15 秒误断线导致玩家反复重连', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    // 升级成功后必须把 soTimeout 归零，掉线交给心跳线程，而不是 15 秒读超时。
    expect(kt, contains('socket.soTimeout = 0'));
    // 归零语句必须出现在 WS 升级分支内（upgraded = true 之后）。
    final upgradeAt = kt.indexOf('upgraded = true');
    final resetAt = kt.indexOf('socket.soTimeout = 0');
    expect(upgradeAt, greaterThan(0));
    expect(resetAt, greaterThan(upgradeAt));
  });

  test('等待页与计分页拦截系统返回，服务运行时不直接退出', () {
    final wait = File(
      'lib/features/score_board/ui/score_waiting_page.dart',
    ).readAsStringSync();
    final play = File(
      'lib/features/score_board/ui/score_play_page.dart',
    ).readAsStringSync();
    expect(wait, contains('WillPopScope'));
    expect(wait, contains('onWillPop: _onWillPop'));
    expect(play, contains('WillPopScope'));
    expect(play, contains('onWillPop: _onWillPop'));
  });

  test('切后台保活：电池优化白名单引导与前台服务加固', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    final act = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/MainActivity.kt',
    ).readAsStringSync();
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    final native = File(
      'lib/features/score_board/data/score_native.dart',
    ).readAsStringSync();
    final setup = File(
      'lib/features/score_board/ui/score_setup_page.dart',
    ).readAsStringSync();
    // 白名单权限 + 原生查询/申请 + Dart 封装 + setup 页引导。
    expect(manifest, contains('REQUEST_IGNORE_BATTERY_OPTIMIZATIONS'));
    expect(act, contains('ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS'));
    expect(act, contains('"isBatteryOptimized"'));
    expect(act, contains('"requestBatteryWhitelist"'));
    expect(native, contains('isBatteryOptimized()'));
    expect(native, contains('requestBatteryWhitelist()'));
    expect(setup, contains('_batteryHintCard'));
    expect(setup, contains('未获得通知权限'));
    // 前台服务失败重试 + START_STICKY 保活。
    expect(kt, contains('startForeground 重试失败'));
    expect(kt, contains('return START_STICKY'));
  });

  test('网页有本局席位时自动重连回到牌桌，否则停在加入页', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    // connect() 用局部 socket 捕获，避免 onopen 闭包引用被覆盖的全局 ws。
    expect(kt, contains('var socket;'));
    expect(kt, contains('socket=new WebSocket'));
    expect(kt, contains('socket.send(JSON.stringify({action:\'join\''));
    // 已有连接时不重复建立。
    expect(kt, contains('ws.readyState===0||ws.readyState===1'));
    // 有席位号（已加入过）才自动重连，没席位号停在加入页避免空名字占位。
    expect(kt, contains("if(savedName())byId('nameInput').value=savedName();"));
    expect(kt, contains("if(savedId()){show('wait');connect()}"));
    // doJoin 已连接时补发 join，否则才新建连接。
    expect(kt, contains('if(ws&&ws.readyState===1){ws.send'));
  });

  test('网页切回前台主动丢弃僵尸连接并立即重连，避免刷新延迟', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    expect(kt, contains('function resume(){'));
    expect(kt, contains("document.addEventListener('visibilitychange'"));
    expect(kt, contains("window.addEventListener('focus'"));
    expect(kt, contains("window.addEventListener('pageshow'"));
    // 旧连接可能看着还开着但已收不到消息：解绑 onclose 后直接关闭重建。
    expect(kt, contains('old.onclose=null;old.close()'));
    // 重连后 join 会立刻带回服务端最新快照。
    expect(kt, contains('reconnectMs=800;\n  connect();'));
  });

  test('刷新重进同一席位时接管旧连接，已开局也能直接回到计分页', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    expect(kt, contains('it !== client && it.playerId == requestedId'));
    expect(kt, contains('old.playerId = null'));
    expect(kt, contains('old.closeQuietly()'));
  });

  test('房主席位始终在线，网页与 App 不再显示房主离线', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    expect(kt, contains('"connected" to isHost, // 房主就在运行服务的本机，始终在线'));
    // 房主席位不允许网页端认领覆盖。
    expect(kt, contains('if (p["isHost"] != true)'));
  });

  test('改名后变更记录里的名字同步更新', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    expect(kt, contains('if (r["actorId"] == playerId) r["actorName"] = next'));
    expect(kt, contains('if (r["targetId"] == playerId) r["targetName"] = next'));
  });

  test('只能给别人给分，不能给自己加分也不能减分（原生与网页）', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    // 不能给自己加分。
    expect(kt, contains('if (actorId == playerId) return false'));
    // 只能加分（给分），不能减少别人分数：房间层与消息层双重校验。
    expect(kt, contains('if (delta <= 0) return false'));
    expect(kt, contains('只能给其他玩家给分，不能给自己加分'));
    expect(kt, contains('只能给分，不能减少别人的分数'));
    // 网页只保留「给分」，不再有减分入口。
    expect(kt, contains('id="giveBtn"'));
    expect(kt, contains('function giveScore()'));
    expect(kt, isNot(contains('id="minusBtn"')));
    expect(kt, isNot(contains('id="plusBtn"')));
    final play = File(
      'lib/features/score_board/ui/score_play_page.dart',
    ).readAsStringSync();
    expect(play, contains('_room.players.where((p) => !p.isHost)'));
    expect(play, contains("'目标'"));
    expect(play, isNot(contains('只能给别人，不能给自己')));
    // App 端也只有一个「给分」按钮，没有减少按钮。
    expect(play, contains("'给分 +\$_amount'"));
    expect(play, isNot(contains('− 减少')));
    expect(play, isNot(contains('+ 增加')));
  });

  test('网页与 App 统一记分交互：滚轮选分、预设分值、点击可录入', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    expect(kt, contains('id="ruler"'));
    expect(kt, contains('buildRuler()'));
    expect(kt, contains('id="presets"'));
    expect(kt, contains('id="targets"'));
    expect(kt, contains('targetId:targetId,delta:v'));
    final play = File(
      'lib/features/score_board/ui/score_play_page.dart',
    ).readAsStringSync();
    expect(play, contains('_rulerController'));
    // App 滚轮改为固定行高连续滚动 + 吸附，比 PageView 整页跳动更顺滑。
    expect(play, contains('ScrollController? _rulerController'));
    expect(play, contains('class _RulerScrollPhysics'));
    expect(play, contains('ListView.builder'));
    expect(play, contains('_onRulerScroll'));
    expect(play, isNot(contains('PageView.builder')));
    expect(play, contains('本次分值 · 可点击修改'));
    expect(play, contains('_editAmount'));
  });

  test('等待页房主视为在场，在线数包含房主', () {
    final wait = File(
      'lib/features/score_board/ui/score_waiting_page.dart',
    ).readAsStringSync();
    expect(wait, contains('bool _present(ScorePlayer p) => p.isHost || p.connected'));
    expect(wait, contains('int get _presentCount'));
    expect(wait, contains(r"'$_presentCount/${_room.playerCount} 在线'"));
  });

  test('状态推送走主线程：ScoreBridge 用 mainHandler.post 回调 Dart', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    // 根因回归：MethodChannel 原生回调必须在主线程，否则后台线程调用被吞，
    // 玩家加入状态推不到 App，导致无法开局。
    expect(kt, contains('import android.os.Handler'));
    expect(kt, contains('import android.os.Looper'));
    expect(kt, contains('private val mainHandler = Handler(Looper.getMainLooper())'));
    // 两个 notify 方法都必须在 mainHandler.post 内 invokeMethod。
    expect(kt, contains('fun notifyStateChanged(state: Map<String, Any>)'));
    expect(kt, contains('fun notifyStopped(finalState: Map<String, Any>)'));
    // 至少出现两次 mainHandler.post（两个 notify 方法各一次）。
    expect(
      'mainHandler.post'.allMatches(kt).length,
      greaterThanOrEqualTo(2),
    );
  });

  test('等待页有 getStatus 轮询兜底，防止状态推送丢失卡住开局', () {
    final wait = File(
      'lib/features/score_board/ui/score_waiting_page.dart',
    ).readAsStringSync();
    expect(wait, contains('Timer? _pollTimer'));
    expect(wait, contains('Timer.periodic'));
    expect(wait, contains('_pollTimer?.cancel()'));
    expect(wait, contains('(_) => _refresh()'));
  });

  test('网页整页跟随 App 主题：主题参数带全套色值，网页逐项应用', () {
    final native = File(
      'lib/features/score_board/data/score_native.dart',
    ).readAsStringSync();
    expect(native, contains('hex(p.surface.value)'));
    expect(native, contains('hex(p.surfaceAlt.value)'));
    expect(native, contains('hex(p.ink.value)'));
    expect(native, contains('hex(p.inkSoft.value)'));
    expect(native, contains('hex(p.muted.value)'));
    expect(native, contains('hex(p.hairline.value)'));
    expect(native, contains('hex(p.faint.value)'));
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    expect(kt, contains("set(5,'--surface')"));
    expect(kt, contains("set(7,'--ink')"));
    expect(kt, contains("set(10,'--line')"));
    // 我的分数卡与品牌标跟随主题渐变，不再固定墨色。
    expect(kt, contains('background:linear-gradient(135deg,var(--bs),var(--be))'));
  });

  test('给分记录与存档记录时间精确到秒', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    expect(kt, contains("('0'+d.getSeconds()).slice(-2)"));
    final play = File(
      'lib/features/score_board/ui/score_play_page.dart',
    ).readAsStringSync();
    expect(play, contains("time.second.toString().padLeft(2, '0')"));
    final archive = File(
      'lib/features/score_board/ui/score_archive_page.dart',
    ).readAsStringSync();
    expect(archive, contains("time.second.toString().padLeft(2, '0')"));
  });

  test('目标标题不再带只能给别人的提示；App 预设分值铺满整行', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    expect(kt, contains('<div class="sec"><b>目标</b></div>'));
    expect(kt, isNot(contains('<b>给谁给分</b>')));
    final play = File(
      'lib/features/score_board/ui/score_play_page.dart',
    ).readAsStringSync();
    expect(play, contains('static const List<int> _presets = [1, 5, 10, 20, 50]'));
    expect(play, contains('for (int i = 0; i < _presets.length; i++)'));
  });

  test('结算页返回不再卡在计分页，而是回到模块第一层首页', () {
    final result = File(
      'lib/features/score_board/ui/score_result_page.dart',
    ).readAsStringSync();
    expect(result, contains('WillPopScope'));
    expect(result, contains('_done();'));
    final play = File(
      'lib/features/score_board/ui/score_play_page.dart',
    ).readAsStringSync();
    // 结算页无论怎么返回，计分页都直接退出。
    expect(play, contains('if (mounted) Navigator.of(context).pop(true);'));
    final setup = File(
      'lib/features/score_board/ui/score_setup_page.dart',
    ).readAsStringSync();
    // 配置页收到结束信号后继续退一层，回到「娱乐计分」模块首页。
    expect(setup, contains('if (ended == true)'));
    expect(setup, contains('Navigator.of(context).pop(true);'));
    expect(setup, contains('回到模块首页'));
    expect(setup, isNot(contains('通知首页可能已开新局')));
  });

  test('房主参与对局时能看到自己的分数并修改名字', () {
    final play = File(
      'lib/features/score_board/ui/score_play_page.dart',
    ).readAsStringSync();
    expect(play, contains('_myScoreCard(host)'));
    expect(play, contains("'我的分数'"));
    expect(play, contains('_rename(me)'));
    expect(play, contains('_room.hostIsPlayer && host != null'));
    expect(play, contains('Icons.edit_outlined'));
  });

  test('房主不参与时作为管理员可给所有玩家加分或减分，文案不叫给分', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    // 管理员身份可加减任意分数；普通玩家仍只能加分且不能改自己。
    expect(kt, contains('val isManager = actorId == HOST_ACTOR'));
    expect(kt, contains('delta < -999 || delta > 999'));
    final play = File(
      'lib/features/score_board/ui/score_play_page.dart',
    ).readAsStringSync();
    expect(play, contains('bool get _isManager => !_room.hostIsPlayer'));
    expect(play, contains("'选择玩家'"));
    expect(play, contains("'加分 +\$_amount'"));
    expect(play, contains("'减分 -\$_amount'"));
    expect(play, contains('_apply(-1)'));
    expect(play, contains("'调整记录（全员可见）'"));
    // 房主管理模式下所有玩家都可被选中。
    expect(play, contains('final selectable = _isManager || !p.isHost;'));
  });

  test('已开局新增玩家：带口令 k 的链接才能加入，历史链接被拒', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    // 开局生成口令，加入链接带 k 参数。
    expect(kt, contains('joinKey = randomJoinKey()'));
    expect(kt, contains(r'return "$base${sep}k=$key"'));
    // 已开局无口令的新玩家被拒绝；老玩家可凭席位号重连。
    expect(kt, contains('本局已开始，请使用房主提供的新加入链接'));
    expect(kt, contains('val reconnect = room.isReconnectSeat(requestedId)'));
    expect(kt, contains('val validKey = joinKey.isNotEmpty() && key == joinKey'));
    // 有效口令可追加新席位。
    expect(kt, contains('if (phase == "playing" && allowAdd)'));
    expect(kt, contains('allowAdd = playing && validKey'));
    // 网页端把地址栏里的 k 带进 join 消息。
    expect(kt, contains('function joinKeyParam()'));
    expect(kt, contains('key:joinKeyParam()'));
    // App 端底部抽屉：二维码 + 复制链接。
    final play = File(
      'lib/features/score_board/ui/score_play_page.dart',
    ).readAsStringSync();
    expect(play, contains('showModalBottomSheet'));
    expect(play, contains('class _AddPlayerSheet'));
    expect(play, contains('QrCodeView(data: _joinUrl!, size: 190)'));
    expect(play, contains("'复制链接'"));
    expect(play, contains('Clipboard.setData'));
    expect(play, contains('ScoreNative.getJoinUrl()'));
    expect(play, isNot(contains('endDrawer:')));
    final native = File(
      'lib/features/score_board/data/score_native.dart',
    ).readAsStringSync();
    expect(native, contains('getJoinUrl()'));
    expect(native, contains("invokeMethod<String>('getJoinUrl')"));
    final act = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/MainActivity.kt',
    ).readAsStringSync();
    expect(act, contains('"getJoinUrl"'));
  });

  test('增减分记录支持负数显示与「调整」措辞', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    expect(kt, contains("var verb=x.actorId==='host'?' 调整 ':' 给 ';"));
    expect(kt, contains("var dv=(x.delta>0?'+':'')+x.delta;"));
    final play = File(
      'lib/features/score_board/ui/score_play_page.dart',
    ).readAsStringSync();
    expect(play, contains("final verb = r.actorId == 'host' ? ' 调整 ' : ' 给 ';"));
    expect(play, contains("'\${r.delta > 0 ? '+' : ''}\${r.delta}'"));
  });

  test('给分从自己的分数里扣，自己的分数可以为负数', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    // 玩家给分：目标加分、自己扣分，不校验余额，允许扣成负数。
    expect(kt, contains('给分是从自己的分数里扣'));
    expect(kt, contains('val actor = if (isManager) null else (players[actorId] ?: return false)'));
    expect(kt, contains('actor["score"] = (ac - delta).coerceIn(-999999, 999999)'));
    // 房主不参与时作为管理员加减分，不扣自己。
    expect(kt, contains('if (actor != null)'));
    // 网页端演示数据同样扣自己。
    expect(kt, contains('else if(room.players[i].id===myId){room.players[i].score-=v}'));
    expect(kt, contains('给分从自己的分里扣，自己的分可以为负'));
  });

  test('结束对局网页端可感知并展示结算卡片', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    // 停止前先标记结束并广播 ended 快照，稍等再断开，网页才收得到。
    expect(kt, contains('fun markEnded(): Map<String, Any>'));
    expect(kt, contains('val hasClients = synchronized(clients) { clients.isNotEmpty() }'));
    expect(kt, contains('Thread.sleep(450)'));
    expect(kt, contains('val finalState = s?.markEnded() ?: emptyMap()'));
    // 网页渲染最终结算卡片，结束后不再重连。
    expect(kt, contains('function renderEnd(r)'));
    expect(kt, contains("if(r.phase==='ended'){ended=true;show('end');renderEnd(r)"));
    expect(kt, contains('id="endList"'));
    expect(kt, contains("byId('endFoot').textContent='共 '"));
    expect(kt, contains('if(timer||DEMO||ended||'));
    expect(kt, contains("byId('netTxt').textContent='已结束'"));
  });

  test('主题由服务端注入网页，加入链接不再带 t 参数', () {
    final native = File(
      'lib/features/score_board/data/score_native.dart',
    ).readAsStringSync();
    expect(native, contains("'theme': _themeValues()"));
    expect(native, isNot(contains('_withTheme')));
    expect(native, isNot(contains('return appendThemeParams(url')));
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    expect(kt, contains('val theme: String = ""'));
    expect(kt, contains("var t=new URLSearchParams(location.search).get('t')||'__THEME__';"));
    expect(kt, contains('.trimIndent().replace("__THEME__", config.theme)'));
    final act = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/MainActivity.kt',
    ).readAsStringSync();
    expect(act, contains('call.argument<String>("theme")'));
    expect(act, contains('ScoreConfig(playerCount, hostIsPlayer, hostName, settleTemplate, theme)'));
  });

  test('网页字号整体缩小，顶部分数卡更紧凑', () {
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    expect(kt, contains('font-size:12px;line-height:1.55'));
    expect(kt, contains('h1{font-size:17px'));
    expect(kt, contains('.big{font-size:56px'));
    expect(kt, contains('#amountInput{width:116px'));
    expect(kt, contains('font-size:30px;font-weight:620'));
    expect(kt, contains('padding:12px 16px 11px'));
  });

  test('结算页与网页结算卡片优化：冠军位、统计栏、我的最终成绩', () {
    final result = File(
      'lib/features/score_board/ui/score_result_page.dart',
    ).readAsStringSync();
    expect(result, contains('本局冠军'));
    expect(result, contains('本局赢家'));
    expect(result, contains('参与人数'));
    expect(result, contains('分数变更'));
    expect(result, contains('对局用时'));
    expect(result, contains('_champion('));
    expect(result, contains('同分并列'));
    final kt = File(
      'android/app/src/main/kotlin/com/ranzhi/ranzhi_app/ScoreBoard.kt',
    ).readAsStringSync();
    expect(kt, contains('class="card end-hero"'));
    expect(kt, contains('id="endMe"'));
    expect(kt, contains('我的最终成绩'));
    expect(kt, contains('id="endDate"'));
    expect(kt, contains('class="erow'));
    expect(kt, contains("byId('endMeRank').textContent=rankTxt"));
  });
  });
}
