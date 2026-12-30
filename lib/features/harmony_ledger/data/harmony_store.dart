import 'package:flutter/foundation.dart';

import '../../../core/storage/secure_store.dart';
import 'harmony_api.dart';
import 'harmony_models.dart';

/// 礼尚账本状态管理：读回本机保存的服务地址与登录会话，
/// 维护概览 / 最近记录 / 礼簿 / 联系人 / 统计的内存缓存。
///
/// 按 A/A/A 约定：不做 WebDAV；网络失败时静默保留上次成功的数据，
/// 仅在页面顶部以一行小字提示「暂时没能连上服务」，不打断浏览。
class HarmonyStore extends ChangeNotifier {
  HarmonyStore._();

  static final HarmonyStore instance = HarmonyStore._();

  /// 测试可注入自定义 API 客户端，生产保持 null。
  static HarmonyApi Function(String baseUrl, String token)? apiFactory;

  bool _loaded = false;
  String? _domain;
  String? _rememberedEmail;
  HarmonySession? _session;

  HarmonySummary _summary = const HarmonySummary();
  HarmonyDetailedStats _detailed = const HarmonyDetailedStats();
  List<HarmonyRecord> _recentRecords = const [];
  List<HarmonyLedger> _ledgers = const [];
  List<HarmonyContact> _contacts = const [];
  List<HarmonyReminder> _reminders = const [];
  List<HarmonyFamilySummary> _families = const [];
  HarmonyFamilyInfo? _familyInfo;

  DateTime? _lastSyncedAt;
  String? _lastError;
  bool _refreshing = false;
  int _dataVersion = 0;

  bool get loaded => _loaded;
  bool get configured => _domain != null && _domain!.isNotEmpty;
  bool get loggedIn => _session != null && _session!.token.isNotEmpty;
  String? get domain => _domain;
  String? get rememberedEmail => _rememberedEmail;
  HarmonySession? get session => _session;
  String get familyId => _session?.activeFamilyId ?? '';

  HarmonySummary get summary => _summary;
  HarmonyDetailedStats get detailed => _detailed;
  List<HarmonyRecord> get recentRecords => _recentRecords;
  List<HarmonyLedger> get ledgers => _ledgers;
  List<HarmonyContact> get contacts => _contacts;
  List<HarmonyReminder> get reminders => _reminders;
  List<HarmonyFamilySummary> get families => _families;
  HarmonyFamilyInfo? get familyInfo => _familyInfo;

  /// 当前家庭的可读名称：优先服务端家庭信息，其次列表匹配，最后回退编号。
  String get familyName {
    final active = familyId;
    if (_familyInfo != null && _familyInfo!.id == active &&
        _familyInfo!.name.isNotEmpty) {
      return _familyInfo!.name;
    }
    for (final f in _families) {
      if (f.id == active && f.name.isNotEmpty) return f.name;
    }
    return active;
  }

  DateTime? get lastSyncedAt => _lastSyncedAt;
  String? get lastError => _lastError;
  bool get refreshing => _refreshing;

  /// 首次进入且正在拉取远端数据：页面据此显示 loading，避免先闪一屏全 0。
  bool get initialLoading => loggedIn && _lastSyncedAt == null && _refreshing;

  /// 远端数据成功更新的版本号：列表页据此重拉，避免删除后残留旧记录。
  int get dataVersion => _dataVersion;

  HarmonyApi _makeApi() {
    final api = apiFactory != null
        ? apiFactory!(_domain ?? '', _session?.token ?? '')
        : HarmonyApi(
            baseUrl: _domain ?? '',
            token: _session?.token ?? '',
          );
    return api;
  }

  /// 启动模块时读回本机配置；已登录时静默刷新一次远端数据。
  /// 工具箱首页只传 refreshRemote: false，避免启动时发起网络请求。
  Future<void> load({bool refreshRemote = true}) async {
    if (_loaded) return;
    try {
      final domain = await SecureStore.readHarmonyDomain();
      final token = await SecureStore.readHarmonyToken();
      final rawSession = await SecureStore.readHarmonySession();
      final email = await SecureStore.readHarmonyEmail();
      _domain = (domain == null || domain.isEmpty) ? null : domain;
      _rememberedEmail = (email == null || email.isEmpty) ? null : email;
      _session = (token == null || token.isEmpty || rawSession == null)
          ? null
          : HarmonySession.fromJson(rawSession).copyWithToken(token);
    } catch (_) {
      _domain = null;
      _session = null;
    }
    _loaded = true;
    notifyListeners();
    if (refreshRemote && loggedIn) {
      await refresh(silent: true);
    }
  }

  /// 测试辅助：直接注入已登录状态，避免依赖系统安全存储。
  void seedForTest({
    required String domain,
    required HarmonySession session,
    String? rememberedEmail,
  }) {
    _domain = domain;
    _session = session;
    _rememberedEmail = rememberedEmail;
    _loaded = true;
    notifyListeners();
  }

  Future<void> configure(String domain) async {
    final normalized = HarmonyApi.normalizeBaseUrl(domain);
    final api = apiFactory != null
        ? apiFactory!(normalized, '')
        : HarmonyApi(baseUrl: normalized);
    try {
      await api.probe();
    } finally {
      api.close();
    }
    // 换了服务地址，旧 token / 会话、记住的账号与缓存一并失效（不同部署的账号体系不同）。
    if (normalized != _domain) {
      await SecureStore.clearHarmonyAuth();
      await SecureStore.clearHarmonyEmail().catchError((_) {});
      _session = null;
      _rememberedEmail = null;
      _clearCache();
    }
    _domain = normalized;
    await SecureStore.saveHarmonyDomain(normalized).catchError((_) {});
    notifyListeners();
  }

  Future<void> login({
    required String email,
    required String password,
  }) async {
    final api = _makeApi();
    try {
      final session = await api.login(email: email, password: password);
      await _applySession(session);
      await refresh(silent: true);
    } finally {
      api.close();
    }
  }

  Future<void> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final api = _makeApi();
    try {
      final session = await api.register(
        name: name,
        email: email,
        password: password,
      );
      await _applySession(session);
      await refresh(silent: true);
    } finally {
      api.close();
    }
  }

  Future<void> _applySession(HarmonySession session) async {
    _session = session;
    await SecureStore.saveHarmonyToken(session.token).catchError((_) {});
    await SecureStore.saveHarmonySession(session.toJson())
        .catchError((_) {});
    // 记住邮箱：登录态失效或主动退出后，重新登录只需输入密码。
    if (session.email.isNotEmpty) {
      _rememberedEmail = session.email;
      await SecureStore.saveHarmonyEmail(session.email).catchError((_) {});
    }
    _clearCache();
    _dataVersion++;
    notifyListeners();
  }

  Future<void> logout() async {
    await SecureStore.clearHarmonyAuth().catchError((_) {});
    _session = null;
    _clearCache();
    notifyListeners();
  }

  /// 清空服务地址与登录态（设置页「重新配置」）。
  Future<void> clearConfig() async {
    await SecureStore.clearHarmonyConfig().catchError((_) {});
    _domain = null;
    _session = null;
    _rememberedEmail = null;
    _clearCache();
    notifyListeners();
  }

  /// 登录失效：只清凭据，保留服务地址，方便重新登录。
  void invalidateToken() {
    _session = null;
    _lastError = '登录已过期，请重新登录';
    SecureStore.clearHarmonyAuth().catchError((_) {});
    notifyListeners();
  }

  void _clearCache() {
    _summary = const HarmonySummary();
    _detailed = const HarmonyDetailedStats();
    _recentRecords = const [];
    _ledgers = const [];
    _contacts = const [];
    _reminders = const [];
    _families = const [];
    _familyInfo = null;
    _lastSyncedAt = null;
    _lastError = null;
  }

  /// 一次性拉取全部概览数据；失败时保留旧缓存，只记录状态。
  Future<void> refresh({bool silent = false}) async {
    if (!loggedIn || _refreshing) return;
    _refreshing = true;
    if (!silent) _lastError = null;
    notifyListeners();

    final api = _makeApi();
    final fid = familyId;
    var successCount = 0;
    HarmonyApiException? authError;

    Future<void> run(
      Future<dynamic> Function() task,
      void Function(dynamic data) apply,
    ) async {
      try {
        apply(await task());
        successCount++;
      } on HarmonyApiException catch (e) {
        if (e.isUnauthorized) {
          authError ??= e;
        } else {
          _lastError = e.message;
        }
      } catch (_) {
        _lastError = '暂时没能连上礼尚服务';
      }
    }

    try {
      final tasks = <Future<void>>[
        run(() => api.fetchSummary(fid), (d) => _summary = d as HarmonySummary),
        run(() => api.fetchDetailed(fid),
            (d) => _detailed = d as HarmonyDetailedStats),
        run(() => api.fetchTimeline(fid, limit: 30),
            (d) => _recentRecords = (d as HarmonyRecordPage).records),
        run(() => api.fetchLedgers(fid),
            (d) => _ledgers = List<HarmonyLedger>.from(d as List)),
        run(() => api.fetchContacts(fid),
            (d) => _contacts = List<HarmonyContact>.from(d as List)),
        run(() => api.fetchReminders(fid),
            (d) => _reminders = List<HarmonyReminder>.from(d as List)),
      ];
      // 家庭上下文依赖服务端较新版本；接口不可用时静默跳过，不影响核心数据。
      if (_session?.id.isNotEmpty == true && fid.isNotEmpty) {
        final uid = _session!.id;
        tasks.add(run(() => api.fetchFamilies(uid),
            (d) => _families = List<HarmonyFamilySummary>.from(d as List)));
        tasks.add(run(() => api.fetchFamilyInfo(fid),
            (d) => _familyInfo = d as HarmonyFamilyInfo));
      }
      await Future.wait(tasks);
      if (authError != null) {
        // 服务端要求登录：直接回到登录页，不清空上次成功缓存。
        invalidateToken();
        return;
      }
      if (successCount > 0) {
        _lastSyncedAt = DateTime.now();
        _dataVersion++;
        if (_lastError != null && successCount >= 4) {
          // 核心数据都成功，仅个别扩展接口失败时静默处理。
          _lastError = null;
        }
      } else {
        _lastError ??= '暂时没能连上礼尚服务';
      }
    } finally {
      _refreshing = false;
      api.close();
      notifyListeners();
    }
  }

  /// 新建或编辑一条礼金记录，成功后刷新概览与统计。
  Future<void> saveRecord({
    HarmonyRecord? existing,
    required HarmonyType type,
    required double amount,
    required String personName,
    required String eventType,
    required String description,
    required int timestamp,
    String? ledgerId,
    String? contactId,
  }) async {
    final api = _makeApi();
    final name = personName.trim();
    try {
      if (existing == null) {
        // 手填新姓名时自动建成联系人，备注记「当前时间 自动创建」，
        // 并把新联系人关联到这笔记录；已有同名联系人则直接复用，避免重复。
        var resolvedContactId = contactId;
        if ((resolvedContactId == null || resolvedContactId.isEmpty) &&
            name.isNotEmpty) {
          for (final c in _contacts) {
            if (c.name == name) {
              resolvedContactId = c.id;
              break;
            }
          }
          if (resolvedContactId == null || resolvedContactId.isEmpty) {
            try {
              final createdId = await api.createContact(
                familyId: familyId,
                name: name,
                remarks: '${formatHarmonyDateTime(DateTime.now())} 自动创建',
              );
              if (createdId.isNotEmpty) resolvedContactId = createdId;
            } on HarmonyApiException catch (e) {
              if (e.isUnauthorized) {
                invalidateToken();
                rethrow;
              }
              // 联系人自动创建失败不阻挡记账主流程。
            } catch (_) {
              // 同上，静默降级为无联系人关联的记录。
            }
          }
        }
        await api.createRecord(HarmonyRecord(
          id: '',
          familyId: familyId,
          type: type,
          amount: amount,
          personName: name,
          eventType: eventType,
          description: description.trim(),
          timestamp: timestamp,
          ledgerId: ledgerId,
          contactId: resolvedContactId,
        ));
      } else {
        await api.patchRecord(existing.id, <String, dynamic>{
          'type': type.apiValue,
          'amount': amount,
          'personName': personName.trim(),
          'eventType': eventType,
          'description': description.trim(),
          'ledgerId': ledgerId,
          'contactId': contactId,
        });
      }
    } on HarmonyApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
    await refresh(silent: true);
  }

  Future<void> deleteRecord(String id) async {
    final api = _makeApi();
    try {
      await api.deleteRecord(id);
    } on HarmonyApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
    await refresh(silent: true);
  }

  Future<void> saveLedger({
    HarmonyLedger? existing,
    required String title,
    required int date,
    required String description,
  }) async {
    final api = _makeApi();
    try {
      if (existing == null) {
        await api.createLedger(HarmonyLedger(
          id: '',
          familyId: familyId,
          title: title.trim(),
          date: date,
          description: description.trim(),
        ));
      } else {
        await api.patchLedger(existing.id, <String, dynamic>{
          'title': title.trim(),
          'description': description.trim(),
        });
      }
    } on HarmonyApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
    await refresh(silent: true);
  }

  Future<void> deleteLedger(String id) async {
    final api = _makeApi();
    try {
      await api.deleteLedger(id);
    } on HarmonyApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
    await refresh(silent: true);
  }

  Future<void> saveContact({
    required String name,
    String remarks = '',
  }) async {
    final api = _makeApi();
    try {
      await api.createContact(
        familyId: familyId,
        name: name,
        remarks: remarks,
      );
    } on HarmonyApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
    await refresh(silent: true);
  }

  /// 编辑联系人姓名 / 备注（V3）。
  Future<void> updateContact(
    HarmonyContact contact, {
    required String name,
    String remarks = '',
  }) async {
    final api = _makeApi();
    try {
      await api.patchContact(contact.id, <String, dynamic>{
        'name': name.trim(),
        'remarks': remarks.trim(),
      });
    } on HarmonyApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
    await refresh(silent: true);
  }

  /// 删除联系人（V3）；已有关联记录由服务端保留，仅解除关联。
  Future<void> deleteContact(String id) async {
    final api = _makeApi();
    try {
      await api.deleteContact(id);
    } on HarmonyApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
    await refresh(silent: true);
  }

  /// 分页拉取时间轴记录（V3），服务端额外带回关联礼簿信息。
  Future<HarmonyRecordPage> fetchTimelinePage({
    int page = 1,
    int limit = 30,
    String? ledgerId,
  }) async {
    final api = _makeApi();
    try {
      return await api.fetchTimeline(
        familyId,
        page: page,
        limit: limit,
        ledgerId: ledgerId,
      );
    } on HarmonyApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
  }

  /// 拉取全部分页记录（用于「往来」页的搜索与筛选）。
  Future<HarmonyRecordPage> fetchRecordsPage({
    String? ledgerId,
    String? query,
    HarmonyType? type,
    int page = 1,
    int limit = 30,
  }) async {
    final api = _makeApi();
    try {
      return await api.fetchRecords(
        familyId,
        ledgerId: ledgerId,
        query: query,
        type: type,
        page: page,
        limit: limit,
      );
    } on HarmonyApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
  }

  Future<List<HarmonyRecord>> fetchContactRecords(String contactId) async {
    final api = _makeApi();
    try {
      return await api.fetchByContact(familyId, contactId);
    } on HarmonyApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
  }

  /// 切换活跃家庭；成功后清空本机缓存并重新拉取该家庭的数据。
  Future<void> switchFamily(String familyId) async {
    final api = _makeApi();
    try {
      final updated = await api.switchFamily(familyId);
      await _applySession(updated.copyWithToken(_session?.token ?? ''));
    } on HarmonyApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
    await refresh(silent: true);
  }

  /// 通过邀请码加入家庭；服务端会自动把新家庭设为活跃家庭。返回家庭名称。
  Future<String> joinFamily(String inviteCode) async {
    final api = _makeApi();
    HarmonySession updated;
    try {
      updated = await api.joinFamily(inviteCode);
      await _applySession(updated.copyWithToken(_session?.token ?? ''));
    } on HarmonyApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
    await refresh(silent: true);
    return updated.familyName.isNotEmpty ? updated.familyName : familyName;
  }

  /// 离开指定家庭；服务端会自动切换到其他家庭，不能离开唯一家庭。
  Future<void> leaveFamily(String familyId) async {
    final api = _makeApi();
    try {
      final updated = await api.leaveFamily(familyId);
      await _applySession(updated.copyWithToken(_session?.token ?? ''));
    } on HarmonyApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
      rethrow;
    } finally {
      api.close();
    }
    await refresh(silent: true);
  }
}

extension on HarmonySession {
  HarmonySession copyWithToken(String token) => HarmonySession(
        id: id,
        name: name,
        email: email,
        activeFamilyId: activeFamilyId,
        familyIds: familyIds,
        token: token,
        familyName: familyName,
      );
}
