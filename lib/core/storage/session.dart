/// 会话内存：保存本次解锁后的数据库密钥（仅存在内存里，App 被杀掉即消失）。
/// 用途：用户在密码库页开启"指纹/面容解锁"时，需要把当前密钥写进 Keystore。
class Session {
  static String? dbKey;

  static void clear() {
    dbKey = null;
  }
}
