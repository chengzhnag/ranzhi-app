import 'package:flutter/foundation.dart';

import '../../../core/storage/secure_store.dart';
import 'moments_cloud_api.dart';
import 'moments_cloud_models.dart';

/// 云端瞬间的配置与登录态（单个站点，可在设置页切换）。
///
/// 域名、token、用户信息都放系统保险箱；API 客户端按当前域名/token 重建，
/// 页面只认 store.api，不会各自保存过期的连接。
class MomentsCloudStore extends ChangeNotifier {
  MomentsCloudStore._();

  static final MomentsCloudStore instance = MomentsCloudStore._();

  String? _domain;
  String? _token;
  MomentUser? _user;
  MomentsCloudApi? _api;
  bool _loaded = false;

  bool get loaded => _loaded;
  bool get configured => _domain != null && _domain!.isNotEmpty;
  bool get loggedIn => _token != null && _token!.isNotEmpty && _user != null;
  String? get domain => _domain;
  MomentUser? get user => _user;
  MomentsCloudApi? get api => _api;

  Future<void> load() async {
    if (_loaded) return;
    _domain = await SecureStore.readMomentsDomain();
    _token = await SecureStore.readMomentsToken();
    final rawUser = await SecureStore.readMomentsUser();
    if (rawUser != null) _user = MomentUser.fromJson(rawUser);
    _rebuildApi();
    _loaded = true;
    notifyListeners();
  }

  /// 填写域名 → 探测服务 → 保存；若已有 token，顺带验证是否仍有效。
  Future<void> configure(String raw) async {
    final normalized = MomentsCloudApi.normalizeBaseUrl(raw);
    final probe = MomentsCloudApi(baseUrl: normalized);
    try {
      await probe.probe();
    } finally {
      probe.close();
    }

    _domain = normalized;
    await SecureStore.saveMomentsDomain(normalized);

    // 换域名后旧 token 不一定有效：验证失败就当未登录，避免反复报 401。
    if (_token != null && _token!.isNotEmpty) {
      final check = MomentsCloudApi(baseUrl: normalized, token: _token!);
      try {
        _user = await check.me();
        await SecureStore.saveMomentsUser(_user!.toJson());
      } catch (_) {
        await SecureStore.clearMomentsAuth();
        _token = null;
        _user = null;
      } finally {
        check.close();
      }
    }
    _rebuildApi();
    notifyListeners();
  }

  Future<MomentUser> login(String account, String password) async {
    final domain = _domain;
    if (domain == null) throw StateError('尚未配置服务域名');
    final api = MomentsCloudApi(baseUrl: domain);
    try {
      final user = await api.login(account, password);
      final token = api.issuedToken;
      if (token == null || token.isEmpty) {
        throw StateError('服务未返回登录凭证');
      }
      _token = token;
      _user = user;
      await SecureStore.saveMomentsToken(token);
      await SecureStore.saveMomentsUser(user.toJson());
      _rebuildApi();
      notifyListeners();
      return user;
    } finally {
      api.close();
    }
  }

  Future<MomentUser> initAdmin(String password, String secret) async {
    final domain = _domain;
    if (domain == null) throw StateError('尚未配置服务域名');
    final api = MomentsCloudApi(baseUrl: domain);
    try {
      final user = await api.initAdmin(password, secret);
      final token = api.issuedToken;
      if (token == null || token.isEmpty) {
        throw StateError('服务未返回登录凭证');
      }
      _token = token;
      _user = user;
      await SecureStore.saveMomentsToken(token);
      await SecureStore.saveMomentsUser(user.toJson());
      _rebuildApi();
      notifyListeners();
      return user;
    } finally {
      api.close();
    }
  }

  Future<void> logout() async {
    _token = null;
    _user = null;
    await SecureStore.clearMomentsAuth();
    _rebuildApi();
    notifyListeners();
  }

  /// 只清除登录态，保留域名（切回登录页重新登录）。
  void invalidateToken() {
    if (_token == null && _user == null) return;
    _token = null;
    _user = null;
    SecureStore.clearMomentsAuth();
    _rebuildApi();
    notifyListeners();
  }

  void _rebuildApi() {
    _api?.close();
    _api = configured
        ? MomentsCloudApi(baseUrl: _domain!, token: _token ?? '')
        : null;
  }
}
