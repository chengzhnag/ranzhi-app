import 'package:flutter/foundation.dart';

import '../../../core/storage/secure_store.dart';
import 'aura_api.dart';
import 'aura_models.dart';

/// Aura Notify 状态管理：读回本机服务地址与 7 天 JWT，维护概览缓存，
/// 并把所有接口调用集中在这里，便于统一处理「登录失效」与数据版本号。
///
/// 按 A/A 约定：JWT 存系统保险箱，管理员密码不落盘；网络失败静默保留
/// 上次成功的数据，仅通过 lastError 在页面上给一行轻提示。
class AuraStore extends ChangeNotifier {
  AuraStore._();

  static final AuraStore instance = AuraStore._();

  /// 测试可注入自定义 API 客户端，生产保持 null。
  static AuraApi Function(String baseUrl, String token)? apiFactory;

  bool _loaded = false;
  String? _domain;
  AuraSession? _session;

  int _activeCount = 0;
  int _totalTasks = 0;
  List<AuraChannel> _channels = const [];
  List<AuraTask> _recentTasks = const [];
  List<AuraLog> _recentLogs = const [];
  List<AuraNoticeTemplate> _templates =
      List<AuraNoticeTemplate>.from(AuraNoticeTemplate.builtins);

  DateTime? _lastSyncedAt;
  String? _lastError;
  bool _refreshing = false;
  int _dataVersion = 0;

  bool get loaded => _loaded;
  bool get configured => _domain != null && _domain!.isNotEmpty;
  bool get loggedIn => _session != null && _session!.token.isNotEmpty;
  String? get domain => _domain;
  AuraSession? get session => _session;

  int get activeCount => _activeCount;
  int get totalTasks => _totalTasks;
  List<AuraChannel> get channels => _channels;
  List<AuraTask> get recentTasks => _recentTasks;
  List<AuraLog> get recentLogs => _recentLogs;
  List<AuraNoticeTemplate> get templates => _templates;

  DateTime? get lastSyncedAt => _lastSyncedAt;
  String? get lastError => _lastError;
  bool get refreshing => _refreshing;
  bool get initialLoading => loggedIn && _lastSyncedAt == null && _refreshing;
  int get dataVersion => _dataVersion;

  AuraApi _makeApi() {
    final api = apiFactory != null
        ? apiFactory!(_domain ?? '', _session?.token ?? '')
        : AuraApi(baseUrl: _domain ?? '', token: _session?.token ?? '');
    return api;
  }

  Future<void> load({bool refreshRemote = true}) async {
    if (_loaded) return;
    try {
      final domain = await SecureStore.readAuraDomain();
      final token = await SecureStore.readAuraToken();
      final rawSession = await SecureStore.readAuraSession();
      _domain = (domain == null || domain.isEmpty) ? null : domain;
      _session = (token == null || token.isEmpty || rawSession == null)
          ? null
          : AuraSession(
              username: _toStr(rawSession['username'], 'admin'),
              role: _toStr(rawSession['role'], 'administrator'),
              token: token,
            );
    } catch (_) {
      _domain = null;
      _session = null;
    }
    _loaded = true;
    await _loadTemplates();
    notifyListeners();
    if (refreshRemote && loggedIn) {
      await refresh(silent: true);
    }
  }

  Future<void> _loadTemplates() async {
    try {
      final saved = await SecureStore.readAuraTemplates();
      if (saved == null) {
        await SecureStore.saveAuraTemplates(_templates).catchError((_) {});
      } else {
        _templates = saved;
      }
    } catch (_) {
      // 保险箱不可用时沿用内存中的内置模板。
    }
  }

  /// 测试辅助：直接注入已登录状态，避免依赖系统安全存储。
  void seedForTest({required String domain, required AuraSession session}) {
    _domain = domain;
    _session = session;
    _loaded = true;
    notifyListeners();
  }

  /// 配置服务地址：先探测 /api/health，换服务时清掉旧凭据与缓存。
  Future<void> configure(String domain) async {
    final normalized = AuraApi.normalizeBaseUrl(domain);
    final api = apiFactory != null
        ? apiFactory!(normalized, '')
        : AuraApi(baseUrl: normalized);
    try {
      await api.probe();
    } finally {
      api.close();
    }
    if (normalized != _domain) {
      await SecureStore.clearAuraAuth().catchError((_) {});
      _session = null;
      _clearCache();
    }
    _domain = normalized;
    _lastError = null;
    await SecureStore.saveAuraDomain(normalized).catchError((_) {});
    notifyListeners();
  }

  Future<void> login({required String password}) async {
    final api = _makeApi();
    try {
      final session = await api.login(password: password);
      await SecureStore.saveAuraToken(session.token).catchError((_) {});
      await SecureStore.saveAuraSession(<String, dynamic>{
        'username': session.username,
        'role': session.role,
      }).catchError((_) {});
      _session = session;
      _lastError = null;
      notifyListeners();
      await refresh(silent: true);
    } finally {
      api.close();
    }
  }

  Future<void> logout() async {
    final api = _makeApi();
    try {
      if (loggedIn) await api.logout();
    } catch (_) {
      // 本地退出不依赖网络成功。
    } finally {
      api.close();
    }
    await SecureStore.clearAuraAuth().catchError((_) {});
    _session = null;
    _lastError = null;
    _clearCache();
    notifyListeners();
  }

  /// 从登录页返回重新配置服务地址：清掉地址与凭据，回到介绍页。
  Future<void> clearDomain() async {
    await SecureStore.clearAuraConfig().catchError((_) {});
    _domain = null;
    _session = null;
    _lastError = null;
    _clearCache();
    notifyListeners();
  }

  /// 登录态失效：清凭据但保留服务地址，界面切回独立登录页。
  void invalidateToken() {
    SecureStore.clearAuraAuth().catchError((_) {});
    _session = null;
    _lastError = '登录已过期，请重新输入管理员密码';
    _clearCache();
    notifyListeners();
  }

  Future<void> refresh({bool silent = false}) async {
    if (!loggedIn || _refreshing) return;
    _refreshing = true;
    if (!silent) notifyListeners();
    final api = _makeApi();
    try {
      final countResult = await Future.wait<int>([
        api.fetchActiveCount(),
        api.fetchTotalTaskCount(),
      ]);
      final channels = await api.fetchAllChannels();
      final tasks = await api.fetchTasks(page: 1, pageSize: 8);
      final logs = await api.fetchLogs(page: 1, pageSize: 8);
      _activeCount = countResult[0];
      _totalTasks = countResult[1];
      _channels = channels;
      _recentTasks = tasks.items;
      _recentLogs = logs.items;
      _lastSyncedAt = DateTime.now();
      _lastError = null;
    } on AuraApiException catch (e) {
      if (e.isUnauthorized) {
        invalidateToken();
        return;
      }
      _lastError = e.message;
    } catch (_) {
      _lastError = '暂时没能连上服务，已保留上次数据';
    } finally {
      api.close();
      _refreshing = false;
      notifyListeners();
    }
  }

  // ---- 任务操作（列表页自行分页，成功后递增 dataVersion 通知其他页）----

  Future<AuraPage<AuraTask>> loadTasks({
    int page = 1,
    int pageSize = 20,
    String? status,
    String? taskType,
    String? keyword,
  }) async {
    final api = _makeApi();
    try {
      return await api.fetchTasks(
        page: page,
        pageSize: pageSize,
        status: status,
        taskType: taskType,
        keyword: keyword,
      );
    } on AuraApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
  }

  Future<void> saveTask({
    int? id,
    required Map<String, dynamic> body,
  }) async {
    final api = _makeApi();
    try {
      if (id == null) {
        await api.createTask(body);
      } else {
        await api.updateTask(id, body);
      }
      _bumpDataVersion();
    } on AuraApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
    await refresh(silent: true);
  }

  Future<void> deleteTask(int id) async {
    final api = _makeApi();
    try {
      await api.deleteTask(id);
      _bumpDataVersion();
    } on AuraApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
    await refresh(silent: true);
  }

  Future<String> toggleTask(int id) async {
    final api = _makeApi();
    late final String next;
    try {
      next = await api.toggleTaskStatus(id);
      _bumpDataVersion();
    } on AuraApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
    await refresh(silent: true);
    return next;
  }

  /// 将任务设为「已结束」，结束后不再参与定时触发。
  Future<void> finishTask(int id) async {
    final api = _makeApi();
    try {
      await api.finishTask(id);
      _bumpDataVersion();
    } on AuraApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
    await refresh(silent: true);
  }

  Future<AuraTriggerResult> triggerTask(int id) async {
    final api = _makeApi();
    try {
      final result = await api.triggerTask(id);
      _bumpDataVersion();
      return result;
    } on AuraApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
  }

  // ---- 渠道操作 ----

  Future<List<AuraChannel>> loadChannels() async {
    final api = _makeApi();
    try {
      return await api.fetchAllChannels();
    } on AuraApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
  }

  Future<void> saveChannel({
    int? id,
    required String name,
    required String type,
    required String config,
    bool isActive = true,
  }) async {
    final api = _makeApi();
    try {
      if (id == null) {
        await api.createChannel(
          name: name,
          type: type,
          config: config,
          isActive: isActive,
        );
      } else {
        await api.updateChannel(
          id,
          name: name,
          type: type,
          config: config,
          isActive: isActive,
        );
      }
      _bumpDataVersion();
    } on AuraApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
    await refresh(silent: true);
  }

  Future<void> toggleChannel(int id) async {
    final api = _makeApi();
    try {
      await api.toggleChannel(id);
      _bumpDataVersion();
    } on AuraApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
    await refresh(silent: true);
  }

  Future<void> deleteChannel(int id) async {
    final api = _makeApi();
    try {
      await api.deleteChannel(id);
      _bumpDataVersion();
    } on AuraApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
    await refresh(silent: true);
  }

  Future<void> testChannel({
    required String type,
    required String config,
  }) async {
    final api = _makeApi();
    try {
      await api.testChannel(type: type, config: config);
    } on AuraApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
  }

  Future<List<AuraSendResult>> sendQuickNotice({
    required String title,
    required String content,
    List<String>? channels,
  }) async {
    final api = _makeApi();
    try {
      final result = await api.sendQuickNotice(
        title: title,
        content: content,
        channels: channels,
      );
      _bumpDataVersion();
      return result;
    } on AuraApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
  }

  // ---- 日志操作 ----

  Future<AuraPage<AuraLog>> loadLogs({
    int page = 1,
    int pageSize = 20,
    int? taskId,
    int? channelId,
    String? status,
  }) async {
    final api = _makeApi();
    try {
      return await api.fetchLogs(
        page: page,
        pageSize: pageSize,
        taskId: taskId,
        channelId: channelId,
        status: status,
      );
    } on AuraApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
  }

  Future<void> deleteLog(int id) async {
    final api = _makeApi();
    try {
      await api.deleteLog(id);
      _bumpDataVersion();
    } on AuraApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
    await refresh(silent: true);
  }

  Future<int> clearLogs({int? taskId, String? status, String? before}) async {
    final api = _makeApi();
    try {
      final deleted = await api.clearLogs(
        taskId: taskId,
        status: status,
        before: before,
      );
      _bumpDataVersion();
      return deleted;
    } on AuraApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
  }

  // ---- 快速通知模板（V2，仅存本机保险箱）----

  Future<void> saveTemplate({
    String? id,
    required String name,
    required String title,
    required String content,
    List<String> channels = const [],
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw const AuraApiException('请给模板起个名字');
    }
    final now = DateTime.now().millisecondsSinceEpoch.toString();
    final template = AuraNoticeTemplate(
      id: id ?? 'tpl_$now',
      name: cleanName,
      title: title.trim(),
      content: content.trim(),
      channels: List<String>.from(channels),
      builtin: false,
    );
    final existingIndex = _templates.indexWhere((t) => t.id == template.id);
    final next = List<AuraNoticeTemplate>.from(_templates);
    if (existingIndex >= 0) {
      next[existingIndex] = template;
    } else {
      next.insert(0, template);
    }
    _templates = next;
    await SecureStore.saveAuraTemplates(_templates).catchError((_) {});
    _bumpDataVersion();
  }

  Future<void> deleteTemplate(String id) async {
    _templates = _templates.where((t) => t.id != id).toList();
    await SecureStore.saveAuraTemplates(_templates).catchError((_) {});
    _bumpDataVersion();
  }

  /// 单个任务的执行统计（V2 任务详情卡）：按该任务最近 50 条日志汇总。
  Future<AuraTaskStats> loadTaskStats(int taskId) async {
    final page = await loadLogs(taskId: taskId, page: 1, pageSize: 50);
    return AuraTaskStats.fromLogs(page.items);
  }

  /// 数据变更统一入口：递增版本号并立即通知监听者，避免只刷新概览缓存
  /// 时任务启停、快速通知、日志清理等操作在其它 Tab 残留旧状态。
  void _bumpDataVersion() {
    _dataVersion++;
    notifyListeners();
  }

  void _clearCache() {
    _activeCount = 0;
    _totalTasks = 0;
    _channels = const [];
    _recentTasks = const [];
    _recentLogs = const [];
    _lastSyncedAt = null;
  }

  static String _toStr(dynamic v, [String fallback = '']) {
    final text = v?.toString() ?? '';
    return text.isNotEmpty ? text : fallback;
  }
}
