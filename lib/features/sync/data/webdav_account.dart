/// 全局 WebDAV 服务器配置（可配置多个，供各个模块复用）。
/// 凭据由 SecureStore（系统保险箱）整体加密保存，不写进普通存储。
class WebDavAccount {
  final String id;
  final String name; // 显示名称，如“坚果云”“家里 NAS”
  final String serverUrl; // 形如 https://dav.jianguoyun.com/dav/
  final String username;
  final String password; // 应用密码
  final String basePath; // 可选：服务器上的全局根目录，如 mytools

  const WebDavAccount({
    required this.id,
    required this.name,
    required this.serverUrl,
    required this.username,
    required this.password,
    this.basePath = '',
  });

  bool get isValid =>
      serverUrl.trim().isNotEmpty &&
      username.trim().isNotEmpty &&
      password.isNotEmpty;

  String get displayName => name.trim().isEmpty ? '未命名 WebDAV' : name.trim();

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'serverUrl': serverUrl,
        'username': username,
        'password': password,
        'basePath': basePath,
      };

  factory WebDavAccount.fromJson(Map<String, dynamic> json) {
    return WebDavAccount(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      serverUrl: (json['serverUrl'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      password: (json['password'] ?? '').toString(),
      basePath: (json['basePath'] ?? '').toString(),
    );
  }

  WebDavAccount copyWith({
    String? id,
    String? name,
    String? serverUrl,
    String? username,
    String? password,
    String? basePath,
  }) {
    return WebDavAccount(
      id: id ?? this.id,
      name: name ?? this.name,
      serverUrl: serverUrl ?? this.serverUrl,
      username: username ?? this.username,
      password: password ?? this.password,
      basePath: basePath ?? this.basePath,
    );
  }
}

/// 模块同步绑定：某个模块选用哪个全局 WebDAV 配置，以及额外配置目录。
/// 例如密码库选择“坚果云” + 目录 ranzhi → 远程文件为 <basePath>/ranzhi/vault.db。
class VaultSyncBinding {
  final String accountId;
  final String directory; // 模块的额外同步目录，如 ranzhi
  final bool autoSync;

  const VaultSyncBinding({
    required this.accountId,
    this.directory = 'ranzhi',
    this.autoSync = false,
  });

  Map<String, dynamic> toJson() => {
        'accountId': accountId,
        'directory': directory,
        'autoSync': autoSync,
      };

  factory VaultSyncBinding.fromJson(Map<String, dynamic> json) {
    return VaultSyncBinding(
      accountId: (json['accountId'] ?? '').toString(),
      directory: (json['directory'] ?? 'ranzhi').toString(),
      autoSync: json['autoSync'] == true || json['autoSync'] == '1',
    );
  }
}

/// 借还账本模块的服务选择偏好：记住用户在多个全局 WebDAV 服务里选中的那个。
/// 不是开关（账号都在外层「设置 → WebDAV 服务器」里自己配置），
/// 与密码库绑定相互独立，互不干扰。
class LoanSyncBinding {
  final String accountId;
  final bool enabled;

  const LoanSyncBinding({
    required this.accountId,
    this.enabled = true,
  });

  Map<String, dynamic> toJson() => {
        'accountId': accountId,
        'enabled': enabled,
      };

  factory LoanSyncBinding.fromJson(Map<String, dynamic> json) {
    return LoanSyncBinding(
      accountId: (json['accountId'] ?? '').toString(),
      enabled: json['enabled'] == true || json['enabled'] == '1',
    );
  }
}

/// 解析后的密码库同步配置（账号 + 完整远程路径 + 自动同步开关）。
class VaultSyncResolved {
  final WebDavAccount account;
  final String remotePath;
  final bool autoSync;

  const VaultSyncResolved({
    required this.account,
    required this.remotePath,
    required this.autoSync,
  });
}

/// 拼接远程路径：自动去掉空段和多余斜杠。
/// joinRemotePath(['tools', 'ranzhi', 'vault.db']) → 'tools/ranzhi/vault.db'
String joinRemotePath(List<String> parts) {
  final segments = <String>[];
  for (final part in parts) {
    for (final s in part.trim().split('/')) {
      final t = s.trim();
      if (t.isNotEmpty) segments.add(t);
    }
  }
  return segments.join('/');
}
