import 'dart:convert';

/// 结算模板：决定结束页如何排名与展示。
enum SettleTemplate {
  rank('rank', '按分数排名'),
  winner('winner', '只看赢家'),
  all('all', '完整名单');

  final String value;
  final String label;
  const SettleTemplate(this.value, this.label);

  static SettleTemplate fromValue(String? v) {
    return SettleTemplate.values.firstWhere(
      (e) => e.value == v,
      orElse: () => SettleTemplate.rank,
    );
  }
}

/// 一名玩家。
class ScorePlayer {
  final String id;
  final String name;
  final int score;
  final bool isHost;
  final bool claimed;
  final bool connected;

  const ScorePlayer({
    required this.id,
    required this.name,
    required this.score,
    this.isHost = false,
    this.claimed = false,
    this.connected = false,
  });

  factory ScorePlayer.fromJson(Map<String, dynamic> j) {
    return ScorePlayer(
      id: (j['id'] ?? '').toString(),
      name: (j['name'] ?? '').toString(),
      score: (j['score'] as num?)?.toInt() ?? 0,
      isHost: j['isHost'] == true,
      claimed: j['claimed'] == true,
      connected: j['connected'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'score': score,
        'isHost': isHost,
        'claimed': claimed,
        'connected': connected,
      };
}

/// 一条分数变更记录。
class ScoreRecord {
  final String id;
  final String actorId;
  final String actorName;
  final String targetId;
  final String targetName;
  final int delta;
  final int score;
  final int at;

  const ScoreRecord({
    required this.id,
    required this.actorId,
    required this.actorName,
    required this.targetId,
    required this.targetName,
    required this.delta,
    required this.score,
    required this.at,
  });

  factory ScoreRecord.fromJson(Map<String, dynamic> j) {
    return ScoreRecord(
      id: (j['id'] ?? '').toString(),
      actorId: (j['actorId'] ?? '').toString(),
      actorName: (j['actorName'] ?? '').toString(),
      targetId: (j['targetId'] ?? '').toString(),
      targetName: (j['targetName'] ?? '').toString(),
      delta: (j['delta'] as num?)?.toInt() ?? 0,
      score: (j['score'] as num?)?.toInt() ?? 0,
      at: (j['at'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'actorId': actorId,
        'actorName': actorName,
        'targetId': targetId,
        'targetName': targetName,
        'delta': delta,
        'score': score,
        'at': at,
      };
}

/// 房间状态（原生层为唯一真相源，Dart 只做展示与序列化）。
class ScoreRoom {
  final String phase; // waiting / playing / ended
  final List<ScorePlayer> players;
  final List<ScoreRecord> records;
  final SettleTemplate settleTemplate;
  final int startedAt;
  final int endedAt;
  final int playerCount;
  final bool hostIsPlayer;

  const ScoreRoom({
    required this.phase,
    required this.players,
    required this.records,
    required this.settleTemplate,
    this.startedAt = 0,
    this.endedAt = 0,
    this.playerCount = 0,
    this.hostIsPlayer = true,
  });

  factory ScoreRoom.empty() => const ScoreRoom(
        phase: 'waiting',
        players: <ScorePlayer>[],
        records: <ScoreRecord>[],
        settleTemplate: SettleTemplate.rank,
      );

  factory ScoreRoom.fromJson(Map<String, dynamic> j) {
    final players = <ScorePlayer>[];
    final ps = j['players'];
    if (ps is List) {
      for (final e in ps) {
        if (e is Map) players.add(ScorePlayer.fromJson(Map<String, dynamic>.from(e)));
      }
    }
    final records = <ScoreRecord>[];
    final rs = j['records'];
    if (rs is List) {
      for (final e in rs) {
        if (e is Map) records.add(ScoreRecord.fromJson(Map<String, dynamic>.from(e)));
      }
    }
    return ScoreRoom(
      phase: (j['phase'] ?? 'waiting').toString(),
      players: players,
      records: records,
      settleTemplate: SettleTemplate.fromValue(j['settleTemplate'] as String?),
      startedAt: (j['startedAt'] as num?)?.toInt() ?? 0,
      endedAt: (j['endedAt'] as num?)?.toInt() ?? 0,
      playerCount: (j['playerCount'] as num?)?.toInt() ?? players.length,
      hostIsPlayer: j['hostIsPlayer'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'phase': phase,
        'players': players.map((p) => p.toJson()).toList(),
        'records': records.map((r) => r.toJson()).toList(),
        'settleTemplate': settleTemplate.value,
        'startedAt': startedAt,
        'endedAt': endedAt,
        'playerCount': playerCount,
        'hostIsPlayer': hostIsPlayer,
      };

  /// 按结算模板产出有序名单；rank 降序、winner 只取正分、all 原始顺序。
  List<ScorePlayer> settledPlayers() {
    switch (settleTemplate) {
      case SettleTemplate.rank:
        final sorted = List<ScorePlayer>.from(players);
        sorted.sort((a, b) => b.score.compareTo(a.score));
        return sorted;
      case SettleTemplate.winner:
        final winners = players.where((p) => p.score > 0).toList();
        winners.sort((a, b) => b.score.compareTo(a.score));
        return winners;
      case SettleTemplate.all:
        return List<ScorePlayer>.from(players);
    }
  }

  int get connectedCount => players.where((p) => p.connected).length;
  int get claimedCount => players.where((p) => p.claimed).length;
}

/// 一次开服务会话信息。
class ScoreSession {
  final String url;
  final String ip;
  final int port;
  final ScoreRoom room;

  const ScoreSession({
    required this.url,
    required this.ip,
    required this.port,
    required this.room,
  });

  factory ScoreSession.fromJson(Map<String, dynamic> j) {
    final roomMap = j['room'];
    return ScoreSession(
      url: (j['url'] ?? '').toString(),
      ip: (j['ip'] ?? '').toString(),
      port: (j['port'] as num?)?.toInt() ?? 0,
      room: roomMap is Map
          ? ScoreRoom.fromJson(Map<String, dynamic>.from(roomMap))
          : ScoreRoom.empty(),
    );
  }
}

/// 一条已归档的对局（对局存档）。
class ScoreArchive {
  final String id;
  final int createdAt;
  final String title;
  final ScoreRoom room;

  const ScoreArchive({
    required this.id,
    required this.createdAt,
    required this.title,
    required this.room,
  });

  factory ScoreArchive.fromJson(Map<String, dynamic> j) {
    final roomMap = j['room'];
    return ScoreArchive(
      id: (j['id'] ?? '').toString(),
      createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
      title: (j['title'] ?? '').toString(),
      room: roomMap is Map
          ? ScoreRoom.fromJson(Map<String, dynamic>.from(roomMap))
          : ScoreRoom.empty(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'createdAt': createdAt,
        'title': title,
        'room': room.toJson(),
      };

  String serialize() => jsonEncode(toJson());

  static ScoreArchive? tryParse(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return ScoreArchive.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
    return null;
  }
}
