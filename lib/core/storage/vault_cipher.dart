import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';

/// 密码库文件加解密（纯 Dart 实现，不依赖任何原生 .so 库）。
///
/// 背景：旧版用 sqflite_sqlcipher 的 libsqlcipher.so，在部分机型上插件注册
/// 阶段（SQLiteDatabase.loadLibs）原生层直接崩溃且无法捕获。改用纯 Dart 的
/// AES-256-GCM 加密整个数据文件后，APK 里不再打包任何加密相关原生库。
///
/// 文件格式（二进制）：
///   [0..3]  魔数 "RZV1"
///   [4..15] 12 字节随机 nonce（每次保存都重新生成，绝不复用）
///   [16..]  AES-256-GCM 密文 + 16 字节认证标签（由 PointyCastle 拼接）
///
/// 密钥：AES-256 密钥 = SHA-256(UTF-8(dbKey))，dbKey 是主密码经 PBKDF2 派生的
/// Base64 字符串。密钥只在内存中使用，绝不上传/落盘（除非用户开启生物识别时
/// 存入系统 Keystore，本版本未启用）。
///
/// WebDAV 同步封装格式（不改动本地 RZV1 文件）：
///   [0..3]   魔数 "RZS1"
///   [4..19]  16 字节盐（设置主密码时的盐，非机密，标准 PBKDF2 公开参数）
///   [20..]   原始 RZV1 加密文件内容
///
/// 盐随文件走，换机/重装后只要主密码一致，就能用「主密码 + 文件里的盐」
/// 重新派生出同一把 dbKey 解密；AES-256-GCM 认证保证主密码错误必失败。
class VaultCipher {
  static const List<int> _magic = [0x52, 0x5A, 0x56, 0x31]; // "RZV1"
  static const List<int> syncMagic = [0x52, 0x5A, 0x53, 0x31]; // "RZS1"
  static const int saltLength = 16;
  static const int _nonceLength = 12;
  static const int _macBits = 128;

  /// 由 dbKey 派生 32 字节 AES 密钥。
  static Uint8List _deriveKey(String dbKey) {
    final digest = sha256.convert(utf8.encode(dbKey));
    return Uint8List.fromList(digest.bytes);
  }

  /// 生成安全随机 nonce。
  static Uint8List _randomNonce() {
    final rnd = Random.secure();
    final nonce = Uint8List(_nonceLength);
    for (int i = 0; i < _nonceLength; i++) {
      nonce[i] = rnd.nextInt(256);
    }
    return nonce;
  }

  /// 加密明文（JSON 字符串），返回完整文件字节。
  static Uint8List encrypt(String plaintext, String dbKey) {
    final key = _deriveKey(dbKey);
    final nonce = _randomNonce();
    final cipher = GCMBlockCipher(AESEngine())
      ..init(
        true,
        AEADParameters(KeyParameter(key), _macBits, nonce, Uint8List(0)),
      );
    final cipherText = cipher.process(Uint8List.fromList(utf8.encode(plaintext)));

    final out = BytesBuilder(copy: false);
    out.add(_magic);
    out.add(nonce);
    out.add(cipherText);
    return out.toBytes();
  }

  /// 解密文件字节，返回明文；密钥错误或文件被篡改时抛异常。
  static String decrypt(Uint8List bytes, String dbKey) {
    if (bytes.length < _magic.length + _nonceLength + _macBits ~/ 8) {
      throw const FormatException('密码库文件格式不正确');
    }
    for (int i = 0; i < _magic.length; i++) {
      if (bytes[i] != _magic[i]) {
        throw const FormatException('密码库文件格式不正确');
      }
    }
    final nonce = bytes.sublist(4, 4 + _nonceLength);
    final cipherText = bytes.sublist(4 + _nonceLength);
    final key = _deriveKey(dbKey);
    final cipher = GCMBlockCipher(AESEngine())
      ..init(
        false,
        AEADParameters(KeyParameter(key), _macBits, nonce, Uint8List(0)),
      );
    final plain = cipher.process(cipherText);
    return utf8.decode(plain);
  }

  /// 把本地 RZV1 加密文件连同派生盐一起封装成 WebDAV 同步格式 RZS1。
  static Uint8List wrapForSync(List<int> vaultBytes, List<int> salt) {
    if (salt.length != saltLength) {
      throw ArgumentError('盐长度不正确');
    }
    final out = BytesBuilder(copy: false)
      ..add(syncMagic)
      ..add(salt)
      ..add(vaultBytes);
    return out.toBytes();
  }

  /// 解析 WebDAV 同步文件：支持带盐的 RZS1 与旧版无盐 RZV1；非法格式返回 null。
  static VaultSyncEnvelope? unwrapSync(List<int> bytes) {
    bool startsWith(List<int> magic) {
      if (bytes.length < magic.length) return false;
      for (int i = 0; i < magic.length; i++) {
        if (bytes[i] != magic[i]) return false;
      }
      return true;
    }

    if (startsWith(syncMagic) && bytes.length > syncMagic.length + saltLength) {
      return VaultSyncEnvelope(
        salt: Uint8List.fromList(
            bytes.sublist(syncMagic.length, syncMagic.length + saltLength)),
        vaultBytes: Uint8List.fromList(
            bytes.sublist(syncMagic.length + saltLength)),
      );
    }
    if (startsWith(_magic)) {
      return VaultSyncEnvelope(
        salt: null,
        vaultBytes: Uint8List.fromList(bytes),
      );
    }
    return null;
  }
}

/// WebDAV 同步文件格式解析结果。
class VaultSyncEnvelope {
  /// 为 null 表示旧版无盐 RZV1 文件，只能用本机当前密钥解开。
  final Uint8List? salt;

  /// 原始 RZV1 加密文件内容。
  final Uint8List vaultBytes;

  const VaultSyncEnvelope({this.salt, required this.vaultBytes});

  bool get hasSalt => salt != null;
}
