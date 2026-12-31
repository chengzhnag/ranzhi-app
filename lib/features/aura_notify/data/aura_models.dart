import 'dart:convert';

/// Aura Notify（aura-notify-workers）数据模型与常量。
/// 后端字段为下划线命名，且 frequency / channel_ids / config 均为 JSON 字符串。

class AuraConst {
  AuraConst._();

  static const Map<String, String> channelTypes = <String, String>{
    'dingtalk': '钉钉机器人',
    'feishu': '飞书机器人',
    'telegram': 'Telegram 机器人',
    'resend': 'Resend 邮件',
    'wxpush': '微信测试号',
    'wxpusher': 'WxPusher',
    'pushme': 'PushMe',
  };

  static const Map<String, String> taskTypes = <String, String>{
    'single': '单次执行',
    'recurring': '周期任务',
    'permanent': '长期任务',
  };

  static const Map<String, String> dateTypes = <String, String>{
    'all': '每天',
    'workday': '工作日',
    'holiday': '节假日（周末）',
  };

  static const Map<String, String> status = <String, String>{
    'active': '启用',
    'inactive': '已暂停',
    'finished': '已结束',
  };

  /// 与上游 aura-notify-workers 前端 CHANNEL_TYPE_OPTIONS 保持一致的配置文档地址。
  static const Map<String, String> channelDocLinks = <String, String>{
    'dingtalk':
        'https://open.dingtalk.com/document/development/custom-bot-to-send-group-chat-messages',
    'feishu':
        'https://open.feishu.cn/document/client-docs/bot-v3/add-custom-bot',
    'telegram':
        'https://chengzhnag.github.io/collect/2025-9-15-1757907416553.html',
    'resend': 'https://resend.com/docs/send-with-hono',
    'wxpush':
        'https://chengzhnag.github.io/collect/2026-7-16-1784190432345.html',
    'wxpusher': 'https://wxpusher.zjiecode.com/docs',
    'pushme': 'https://push.i-i.me',
  };

  /// 后端 Worker 的 scheduled 触发器为 `*/30 * * * *`，
  /// 每 30 分钟才检查一次，因此可生效的时间点只有整点与半点。
  static const List<String> halfHourTimes = <String>[
    '00:00',
    '00:30',
    '01:00',
    '01:30',
    '02:00',
    '02:30',
    '03:00',
    '03:30',
    '04:00',
    '04:30',
    '05:00',
    '05:30',
    '06:00',
    '06:30',
    '07:00',
    '07:30',
    '08:00',
    '08:30',
    '09:00',
    '09:30',
    '10:00',
    '10:30',
    '11:00',
    '11:30',
    '12:00',
    '12:30',
    '13:00',
    '13:30',
    '14:00',
    '14:30',
    '15:00',
    '15:30',
    '16:00',
    '16:30',
    '17:00',
    '17:30',
    '18:00',
    '18:30',
    '19:00',
    '19:30',
    '20:00',
    '20:30',
    '21:00',
    '21:30',
    '22:00',
    '22:30',
    '23:00',
    '23:30',
  ];

  static String channelLabel(String type) => channelTypes[type] ?? type;
  static String channelDocLink(String type) =>
      channelDocLinks[type] ??
      'https://github.com/chengzhnag/aura-notify-workers';
  static String taskTypeLabel(String type) => taskTypes[type] ?? type;
  static String dateTypeLabel(String type) => dateTypes[type] ?? type;
  static String statusLabel(String value) => status[value] ?? value;

  /// 把任意 HH:mm 规整到最近的半小时档位，避免旧任务的非半小时时间永不触发。
  static String nearestHalfHour(String value) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value.trim());
    if (match == null) return value;
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    if (hour > 23 || minute > 59) return value;
    final roundedMinute =
        minute >= 15 && minute < 45 ? 30 : (minute >= 45 ? 60 : 0);
    final totalMinutes = hour * 60 + roundedMinute;
    final normalized = totalMinutes >= 24 * 60 ? 0 : totalMinutes;
    return '${(normalized ~/ 60).toString().padLeft(2, '0')}:'
        '${(normalized % 60).toString().padLeft(2, '0')}';
  }
}

/// 登录会话：后端 login 只在 Set-Cookie 里下发 7 天 JWT，
/// 客户端提取后统一作为 Bearer token 保存。
class AuraSession {
  final String username;
  final String role;
  final String token;

  const AuraSession({
    this.username = 'admin',
    this.role = 'administrator',
    required this.token,
  });
}

/// 分页信封：后端 data 为列表，meta 包含 total / page / pageSize / totalPages。
class AuraPage<T> {
  final List<T> items;
  final int total;
  final int page;
  final int pageSize;
  final int totalPages;

  const AuraPage({
    required this.items,
    this.total = 0,
    this.page = 1,
    this.pageSize = 20,
    this.totalPages = 1,
  });
}

class AuraChannel {
  final int id;
  final String name;
  final String type;
  final String config;
  final bool isActive;
  final String createdAt;
  final String updatedAt;

  const AuraChannel({
    required this.id,
    required this.name,
    required this.type,
    required this.config,
    required this.isActive,
    this.createdAt = '',
    this.updatedAt = '',
  });

  factory AuraChannel.fromJson(Map<String, dynamic> json) {
    return AuraChannel(
      id: _toInt(json['id']),
      name: _toStr(json['name']),
      type: _toStr(json['type']),
      config: _toStr(json['config']),
      isActive: _toInt(json['is_active']) == 1,
      createdAt: _toStr(json['created_at']),
      updatedAt: _toStr(json['updated_at']),
    );
  }

  Map<String, dynamic> configMap() {
    try {
      final parsed = jsonDecode(config);
      if (parsed is Map) return Map<String, dynamic>.from(parsed);
    } catch (_) {}
    return <String, dynamic>{};
  }

  String get typeLabel => AuraConst.channelLabel(type);
}

class AuraTask {
  final int id;
  final String name;
  final String description;
  final String title;
  final String content;
  final String taskType;
  final String executeDate;
  final String startDate;
  final String endDate;
  final String frequency;
  final String channelIds;
  final String dateTypes;
  final String status;
  final String createdAt;
  final String updatedAt;

  const AuraTask({
    required this.id,
    required this.name,
    this.description = '',
    required this.title,
    required this.content,
    required this.taskType,
    this.executeDate = '',
    this.startDate = '',
    this.endDate = '',
    required this.frequency,
    required this.channelIds,
    required this.dateTypes,
    required this.status,
    this.createdAt = '',
    this.updatedAt = '',
  });

  factory AuraTask.fromJson(Map<String, dynamic> json) {
    return AuraTask(
      id: _toInt(json['id']),
      name: _toStr(json['name']),
      description: _toStr(json['description']),
      title: _toStr(json['title']),
      content: _toStr(json['content']),
      taskType: _toStr(json['task_type']),
      executeDate: _toStr(json['execute_date']),
      startDate: _toStr(json['start_date']),
      endDate: _toStr(json['end_date']),
      frequency: _toStr(json['frequency']),
      channelIds: _toStr(json['channel_ids']),
      dateTypes: _toStr(json['date_types']),
      status: _toStr(json['status']),
      createdAt: _toStr(json['created_at']),
      updatedAt: _toStr(json['updated_at']),
    );
  }

  List<String> frequencyList() {
    try {
      final parsed = jsonDecode(frequency);
      if (parsed is List) {
        return parsed.map((e) => e.toString()).toList();
      }
    } catch (_) {}
    return const <String>[];
  }

  List<int> channelIdList() {
    try {
      final parsed = jsonDecode(channelIds);
      if (parsed is List) {
        return parsed.map(_toInt).where((v) => v > 0).toList();
      }
    } catch (_) {}
    return const <int>[];
  }

  String get taskTypeLabel => AuraConst.taskTypeLabel(taskType);
  String get dateTypeLabel => AuraConst.dateTypeLabel(dateTypes);
  String get statusLabel => AuraConst.statusLabel(status);
  bool get isActive => status == 'active';
  bool get isFinished => status == 'finished';

  /// 卡片副标题：按任务类型描述执行时间。
  String get scheduleCaption {
    final times = frequencyList();
    final timeText = times.isEmpty ? '未设置时间' : times.join(' · ');
    switch (taskType) {
      case 'single':
        return '${executeDate.isEmpty ? '未设日期' : executeDate} · $timeText';
      case 'recurring':
        return '${startDate.isEmpty ? '?' : startDate} ~ ${endDate.isEmpty ? '?' : endDate} · $timeText';
      default:
        return '长期 · $timeText';
    }
  }
}

class AuraLog {
  final int id;
  final int taskId;
  final int channelId;
  final String taskName;
  final String channelName;
  final String status;
  final String response;
  final String errorMessage;
  final String scheduledTime;
  final String executedAt;

  const AuraLog({
    required this.id,
    required this.taskId,
    required this.channelId,
    this.taskName = '',
    this.channelName = '',
    required this.status,
    this.response = '',
    this.errorMessage = '',
    this.scheduledTime = '',
    this.executedAt = '',
  });

  factory AuraLog.fromJson(Map<String, dynamic> json) {
    return AuraLog(
      id: _toInt(json['id']),
      taskId: _toInt(json['task_id']),
      channelId: _toInt(json['channel_id']),
      taskName: _toStr(json['task_name']),
      channelName: _toStr(json['channel_name']),
      status: _toStr(json['status']),
      response: _toStr(json['response']),
      errorMessage: _toStr(json['error_message']),
      scheduledTime: _toStr(json['scheduled_time']),
      executedAt: _toStr(json['executed_at']),
    );
  }

  bool get isSuccess => status == 'success';
  String get displayTitle => taskName.isNotEmpty ? taskName : '任务 #$taskId';
  String get displayChannel =>
      channelName.isNotEmpty ? channelName : '渠道 #$channelId';
}

/// 单个渠道的发送结果（手动触发 / 快速通知 / 测试消息共用）。
class AuraSendResult {
  final int channelId;
  final String channelName;
  final String channelType;
  final bool success;
  final String error;

  const AuraSendResult({
    required this.channelId,
    required this.channelName,
    this.channelType = '',
    required this.success,
    this.error = '',
  });

  factory AuraSendResult.fromJson(Map<String, dynamic> json) {
    return AuraSendResult(
      channelId: _toInt(json['channelId'] ?? json['channel_id']),
      channelName: _toStr(json['channelName'] ?? json['channel_name']),
      channelType: _toStr(json['channelType'] ?? json['channel_type']),
      success: json['success'] == true,
      error: _toStr(json['error'] ?? json['error_message']),
    );
  }
}

class AuraTriggerResult {
  final int total;
  final int success;
  final int failed;
  final List<AuraSendResult> results;

  const AuraTriggerResult({
    required this.total,
    required this.success,
    required this.failed,
    required this.results,
  });

  factory AuraTriggerResult.fromJson(Map<String, dynamic> json) {
    final list = json['results'];
    return AuraTriggerResult(
      total: _toInt(json['total']),
      success: _toInt(json['success']),
      failed: _toInt(json['failed']),
      results: list is List
          ? list
              .whereType<Map>()
              .map((e) => AuraSendResult.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const <AuraSendResult>[],
    );
  }

  String get summaryText => '成功 $success / 共 $total 个渠道'
      '${failed > 0 ? '，失败 $failed 个' : ''}';
}

/// 快速通知模板（V2）：标题、内容与可选渠道类型保存在本机保险箱，
/// 让常用的告警 / 发布文案一键填充，不必每次重新输入。
class AuraNoticeTemplate {
  final String id;
  final String name;
  final String title;
  final String content;
  final List<String> channels;
  final bool builtin;

  const AuraNoticeTemplate({
    required this.id,
    required this.name,
    required this.title,
    required this.content,
    this.channels = const [],
    this.builtin = false,
  });

  /// 首次使用时的示例模板，可根据需要删除或改名。
  static const List<AuraNoticeTemplate> builtins = <AuraNoticeTemplate>[
    AuraNoticeTemplate(
      id: 'builtin_alert',
      name: '服务告警',
      title: '服务告警',
      content: '**告警**：服务出现异常，请尽快检查。\n\n- 时间：\n- 影响范围：',
      builtin: true,
    ),
    AuraNoticeTemplate(
      id: 'builtin_release',
      name: '发布通知',
      title: '版本发布',
      content: '### 版本已发布\n\n- 版本号：\n- 更新内容：\n- 注意事项：',
      builtin: true,
    ),
    AuraNoticeTemplate(
      id: 'builtin_daily',
      name: '每日提醒',
      title: '每日提醒',
      content: '该做今天的例行检查了，完成后记得打卡。',
      builtin: true,
    ),
  ];

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'title': title,
        'content': content,
        'channels': channels,
        'builtin': builtin,
      };

  factory AuraNoticeTemplate.fromJson(Map<String, dynamic> json) {
    final rawChannels = json['channels'];
    return AuraNoticeTemplate(
      id: _toStr(json['id']),
      name: _toStr(json['name']),
      title: _toStr(json['title']),
      content: _toStr(json['content']),
      channels: rawChannels is List
          ? rawChannels.map((e) => e.toString()).toList()
          : const <String>[],
      builtin: json['builtin'] == true,
    );
  }
}

/// 单个任务的执行统计（V2 任务详情卡）：基于该任务最近 N 条日志汇总。
class AuraTaskStats {
  final int total;
  final int success;
  final int failed;
  final String lastStatus;
  final String lastExecutedAt;
  final String lastError;

  const AuraTaskStats({
    this.total = 0,
    this.success = 0,
    this.failed = 0,
    this.lastStatus = '',
    this.lastExecutedAt = '',
    this.lastError = '',
  });

  double get successRate => total == 0 ? 0 : success / total;
  int get successPercent => (successRate * 100).round();
  bool get hasRecords => total > 0;

  factory AuraTaskStats.fromLogs(List<AuraLog> logs) {
    var success = 0;
    var failed = 0;
    for (final log in logs) {
      if (log.isSuccess) {
        success++;
      } else {
        failed++;
      }
    }
    final latest = logs.isEmpty ? null : logs.first;
    return AuraTaskStats(
      total: logs.length,
      success: success,
      failed: failed,
      lastStatus: latest?.status ?? '',
      lastExecutedAt: latest?.executedAt ?? '',
      lastError: latest?.errorMessage ?? '',
    );
  }
}

int _toInt(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v?.toString() ?? '') ?? 0;
}

String _toStr(dynamic v) => v == null ? '' : v.toString();
