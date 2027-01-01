import 'package:flutter/foundation.dart';

import '../../../core/storage/secure_store.dart';
import 'dida_diary_api.dart';

/// 滴答日记的配置与登录态（单个站点，可在设置页切换）。
///
/// 与云端瞬间一致：域名、token 放系统保险箱；API 客户端按当前域名/token 重建。
/// 不同之处：时光锁（日记列表访问密码）仅保存在本会话内存中，
/// 每次退出模块、退出登录或重开 App 都需要重新验证，贴合原网页的双重密码设计。
class DidaDiaryStore extends ChangeNotifier {
  DidaDiaryStore._();

  static final DidaDiaryStore instance = DidaDiaryStore._();

  String? _domain;
  String? _token;
  DidaDiaryApi? _api;
  bool _loaded = false;
  bool _unlocked = false;

  bool get loaded => _loaded;
  bool get configured => _domain != null && _domain!.isNotEmpty;
  bool get loggedIn => _token != null && _token!.isNotEmpty;
  bool get unlocked => _unlocked;
  String? get domain => _domain;
  DidaDiaryApi? get api => _api;

  Future<void> load() async {
    if (_loaded) return;
    _domain = await SecureStore.readDidaDomain();
    _token = await SecureStore.readDidaToken();
    _rebuildApi();
    _loaded = true;
    notifyListeners();
  }

  /// 填写域名 → 探测服务 → 保存；若已有 token，顺带验证是否仍有效。
  Future<void> configure(String raw) async {
    final normalized = DidaDiaryApi.normalizeBaseUrl(raw);
    final probe = DidaDiaryApi(baseUrl: normalized);
    try {
      await probe.probe();
    } finally {
      probe.close();
    }

    _domain = normalized;
    await SecureStore.saveDidaDomain(normalized);

    // 换域名后旧 token 不一定有效：验证失败就当未登录，避免反复报 401。
    if (_token != null && _token!.isNotEmpty) {
      final check = DidaDiaryApi(baseUrl: normalized, token: _token!);
      try {
        await check.validateToken();
      } catch (_) {
        await SecureStore.clearDidaAuth();
        _token = null;
        _unlocked = false;
      } finally {
        check.close();
      }
    }
    _rebuildApi();
    notifyListeners();
  }

  /// 管理锁登录：用 ADMIN_PASS 换 JWT 并持久化。
  Future<void> login(String password) async {
    final domain = _domain;
    if (domain == null) throw StateError('尚未配置服务域名');
    final api = DidaDiaryApi(baseUrl: domain);
    try {
      final token = await api.login(password);
      _token = token;
      _unlocked = false;
      await SecureStore.saveDidaToken(token);
      _rebuildApi();
      notifyListeners();
    } finally {
      api.close();
    }
  }

  /// 进入模块时提前校验管理锁 token：过期就直接清登录态回到「管理锁」页面，
  /// 不让用户先输完时光锁密码、进到列表页才被 401 踢出。
  /// 仅把 401 视为过期；网络不可达时保留凭证，避免误清登录态。
  Future<void> validateSession() async {
    if (!configured || !loggedIn) return;
    final check = DidaDiaryApi(
      baseUrl: _domain!,
      token: _token!,
      timeout: const Duration(seconds: 5),
    );
    try {
      await check.validateToken();
    } on DidaDiaryApiException catch (e) {
      if (e.isUnauthorized) invalidateToken();
    } catch (_) {
      // 连不上服务不判定为登录过期，保留 token 交由后续请求提示。
    } finally {
      check.close();
    }
  }

  /// 时光锁验证：仅本会话有效，不落盘。
  Future<void> verifyList(String password) async {
    final api = _api;
    if (api == null) throw StateError('尚未配置服务域名');
    await api.verifyList(password);
    _unlocked = true;
    notifyListeners();
  }

  Future<void> logout() async {
    _token = null;
    _unlocked = false;
    await SecureStore.clearDidaAuth();
    _rebuildApi();
    notifyListeners();
  }

  /// token 过期时清登录态，保留域名回到登录页。
  void invalidateToken() {
    if (_token == null && !_unlocked) return;
    _token = null;
    _unlocked = false;
    SecureStore.clearDidaAuth();
    _rebuildApi();
    notifyListeners();
  }

  /// 锁回时光锁（退出模块 / 设置页手动锁定，保留管理锁 token）。
  /// 退出模块发生在 widget dispose 阶段，此时传 notify: false 避免多余的监听通知。
  void lockList({bool notify = true}) {
    if (!_unlocked) return;
    _unlocked = false;
    if (notify) notifyListeners();
  }

  void _rebuildApi() {
    _api?.close();
    _api = configured
        ? DidaDiaryApi(baseUrl: _domain!, token: _token ?? '')
        : null;
  }
}
