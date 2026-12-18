import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// 密钥派生工具：把用户设置的「主密码」加工成数据库加密密钥。
///
/// 用 PBKDF2-HMAC-SHA256 做「密钥拉伸」：
///  - 目的：让暴力破解变慢（迭代 10 万次），即使主密码不够复杂也难以被猜出。
///  - salt（盐）：一段随机数，和主密码一起参与计算，防止彩虹表攻击。
///  - 输出：32 字节（256 位）密钥，正好作为 SQLCipher 的 AES-256 密码。
///
/// 这里自己实现 PBKDF2（基于 crypto 包的 Hmac），避免依赖特定版本 API，
/// 保证在 Dart 2.17 上也能编译。
class KeyDerivation {
  /// 迭代次数：越高越安全，但解锁越慢。10 万次是移动端常用平衡点。
  static const int iterations = 100000;

  /// 派生出的密钥长度（字节）：32 字节 = 256 位。
  static const int keyLength = 32;

  /// 派生密钥，返回原始字节。
  static Uint8List derive(String password, Uint8List salt) {
    final hmac = Hmac(sha256, utf8.encode(password));
    return _pbkdf2(hmac, salt, iterations, keyLength);
  }

  /// 派生密钥并转成 Base64 字符串（SQLCipher 的 password 参数是字符串）。
  static String deriveBase64(String password, Uint8List salt) {
    return base64Encode(derive(password, salt));
  }

  /// 用主密码派生密钥算一个「校验值」，用于判断用户输入的主密码是否正确。
  /// 注意：这里校验的是密钥本身，绝不保存主密码明文。
  static String buildVerifier(String dbKeyBase64) {
    return Hmac(sha256, utf8.encode(dbKeyBase64))
        .convert(utf8.encode('ranzhi-master-verifier'))
        .toString();
  }

  /// PBKDF2 标准算法实现（RFC 2898）。
  static Uint8List _pbkdf2(
    Hmac hmac,
    Uint8List salt,
    int iterations,
    int dkLen,
  ) {
    const int hLen = 32; // SHA-256 输出 32 字节
    final int blocks = (dkLen / hLen).ceil();
    final output = BytesBuilder(copy: false);

    for (int i = 1; i <= blocks; i++) {
      // 每块输入 = salt + 块序号（4 字节大端）
      final blockInput = Uint8List(salt.length + 4);
      blockInput.setAll(0, salt);
      blockInput[salt.length] = (i >> 24) & 0xff;
      blockInput[salt.length + 1] = (i >> 16) & 0xff;
      blockInput[salt.length + 2] = (i >> 8) & 0xff;
      blockInput[salt.length + 3] = i & 0xff;

      // U1 = HMAC(password, salt || INT(i))
      List<int> u = hmac.convert(blockInput).bytes;
      // T = U1，然后 T = T XOR U2 ... U(iterations)
      final t = Uint8List.fromList(u);
      for (int j = 1; j < iterations; j++) {
        u = hmac.convert(u).bytes;
        for (int k = 0; k < hLen; k++) {
          t[k] ^= u[k];
        }
      }
      output.add(t);
    }

    final all = output.takeBytes();
    return Uint8List.fromList(all.sublist(0, dkLen));
  }
}
