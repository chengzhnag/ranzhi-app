/// WebDAV 同步配置（凭据由 SecureStore 单独加密保存，不进这个普通模型）。
class SyncConfig {
  final String serverUrl; // 形如 https://dav.jianguoyun.com/dav/
  final String username; // 账号（多数网盘填邮箱）
  final String password; // 应用密码（不是登录密码）
  final String remotePath; // 远程仓库路径，如 ranzhi/vault.db
  final bool autoSync; // 解锁后是否自动同步

  const SyncConfig({
    required this.serverUrl,
    required this.username,
    required this.password,
    this.remotePath = 'ranzhi/vault.db',
    this.autoSync = false,
  });

  bool get isValid =>
      serverUrl.trim().isNotEmpty &&
      username.trim().isNotEmpty &&
      password.isNotEmpty &&
      remotePath.trim().isNotEmpty;

  SyncConfig copyWith({
    String? serverUrl,
    String? username,
    String? password,
    String? remotePath,
    bool? autoSync,
  }) {
    return SyncConfig(
      serverUrl: serverUrl ?? this.serverUrl,
      username: username ?? this.username,
      password: password ?? this.password,
      remotePath: remotePath ?? this.remotePath,
      autoSync: autoSync ?? this.autoSync,
    );
  }
}
