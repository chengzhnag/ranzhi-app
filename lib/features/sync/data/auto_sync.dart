import '../../../core/storage/secure_store.dart';
import '../../../core/storage/session.dart';
import '../../../core/storage/vault_database.dart';
import 'sync_config.dart';
import 'sync_repository.dart';

/// 自动同步协调器：解锁后/进入密码库/回到首页时调用。
///
/// 规则：
///  - 只有配置了「解锁后自动同步」且本次会话已解锁才会执行；
///  - 遇到冲突一律取消，不自动覆盖任何一边，由用户到同步设置里手动处理；
///  - 任何异常都包装成 [SyncResult.fail]，调用方只负责展示，不会把 App 打崩。
class AutoSync {
  static Future<SyncResult?> runIfEnabled() async {
    try {
      final resolved = await SecureStore.resolveVaultSync();
      if (resolved == null || !resolved.autoSync) return null;
      final dbKey = Session.dbKey;
      if (dbKey == null || !vaultDatabase.isOpen) return null;
      final cfg = SyncConfig(
        serverUrl: resolved.account.serverUrl,
        username: resolved.account.username,
        password: resolved.account.password,
        remotePath: resolved.remotePath,
        autoSync: true,
      );
      final repo = SyncRepository(config: cfg, database: vaultDatabase);
      try {
        return await repo.sync(
          dbKey: dbKey,
          masterPassword: Session.masterPassword,
          resolveConflict: () async => ConflictChoice.cancel,
        );
      } finally {
        repo.close();
      }
    } catch (e) {
      return SyncResult.fail('自动同步失败：$e');
    }
  }
}
