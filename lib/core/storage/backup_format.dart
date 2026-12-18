import 'dart:typed_data';

/// 加密备份文件（.rzbak）格式：
///   [0..3]  魔数 "RZB1"
///   [4..19] 16 字节盐（当初设置主密码时用的盐，用来从「备份密码」派生密钥）
///   [20..]  密码库密文字节（与本地 ranzhi_vault.db 相同的格式）
///
/// 把盐一起放进备份，换手机后只要输入「备份时的主密码」就能解开，
/// 即使新手机设置的主密码/盐不同也不影响恢复。
class BackupFile {
  static const List<int> magic = [0x52, 0x5A, 0x42, 0x31]; // "RZB1"
  static const int saltLength = 16;

  final Uint8List salt;
  final Uint8List cipher;

  const BackupFile({required this.salt, required this.cipher});

  /// 组装备份字节。
  static Uint8List build({required List<int> salt, required List<int> cipher}) {
    if (salt.length != saltLength) {
      throw ArgumentError('盐长度不正确');
    }
    final out = BytesBuilder(copy: false)
      ..add(magic)
      ..add(salt)
      ..add(cipher);
    return out.toBytes();
  }

  /// 解析备份字节；不是合法备份时返回 null。
  static BackupFile? parse(List<int> bytes) {
    if (bytes.length <= magic.length + saltLength) return null;
    for (int i = 0; i < magic.length; i++) {
      if (bytes[i] != magic[i]) return null;
    }
    final salt = Uint8List.fromList(bytes.sublist(4, 4 + saltLength));
    final cipher = Uint8List.fromList(bytes.sublist(4 + saltLength));
    return BackupFile(salt: salt, cipher: cipher);
  }
}
