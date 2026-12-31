import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ranzhi_app/core/crypto/key_derivation.dart';
import 'package:ranzhi_app/core/storage/vault_cipher.dart';

/// 判断 haystack 中是否包含连续子序列 needle。
bool _containsBytes(List<int> haystack, List<int> needle) {
  for (int i = 0; i <= haystack.length - needle.length; i++) {
    bool match = true;
    for (int j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        match = false;
        break;
      }
    }
    if (match) return true;
  }
  return false;
}

void main() {
  const key = 'c2FsdHktZGVyaXZlZC1rZXktYmFzZTY0LXN0cmluZy0xMjM0NTY=';
  const plain = '{"entries":[{"title":"微信","username":"me","password":"p@ss"}]}';

  test('加密后能原样解密', () {
    final enc = VaultCipher.encrypt(plain, key);
    // 每次加密 nonce 随机不同，同一明文两次结果应不同
    final enc2 = VaultCipher.encrypt(plain, key);
    expect(enc, isNot(equals(enc2)));
    expect(enc, isNot(equals(utf8.encode(plain))));
    expect(_containsBytes(enc, utf8.encode('微信')), isFalse);
    expect(VaultCipher.decrypt(enc, key), plain);
  });

  test('错误密钥解密失败', () {
    final enc = VaultCipher.encrypt(plain, key);
    expect(() => VaultCipher.decrypt(enc, 'wrong-key'), throwsA(anything));
  });

  test('密文被篡改解密失败', () {
    final enc = VaultCipher.encrypt(plain, key);
    final tampered = Uint8List.fromList(enc);
    tampered[tampered.length - 20] ^= 0xff;
    expect(() => VaultCipher.decrypt(tampered, key), throwsA(anything));
  });

  test('WebDAV 同步封装携带盐且能还原原始密文', () {
    final salt = Uint8List.fromList(List<int>.generate(16, (i) => i + 1));
    final enc = VaultCipher.encrypt(plain, key);
    final wrapped = VaultCipher.wrapForSync(enc, salt);
    expect(wrapped.sublist(0, 4), VaultCipher.syncMagic);
    expect(wrapped.sublist(4, 20), salt);

    final parsed = VaultCipher.unwrapSync(wrapped);
    expect(parsed, isNotNull);
    expect(parsed!.salt, salt);
    expect(parsed.vaultBytes, enc);
    expect(VaultCipher.decrypt(parsed.vaultBytes, key), plain);
  });

  test('兼容旧版无盐 RZV1 文件并拒绝非法格式', () {
    final enc = VaultCipher.encrypt(plain, key);
    final parsed = VaultCipher.unwrapSync(enc);
    expect(parsed, isNotNull);
    expect(parsed!.hasSalt, isFalse);
    expect(VaultCipher.decrypt(parsed.vaultBytes, key), plain);
    expect(VaultCipher.unwrapSync([1, 2, 3, 4]), isNull);
  });

  test('盐随文件走：不同设备用主密码加文件里的盐可派生同一密钥', () {
    final salt = Uint8List.fromList(List<int>.generate(16, (i) => i * 7 + 3));
    const masterPassword = 'My-Str0ng-Pass!';
    final remoteKey = KeyDerivation.deriveBase64(masterPassword, salt);
    final enc = VaultCipher.encrypt(plain, remoteKey);
    final wrapped = VaultCipher.wrapForSync(enc, salt);

    final parsed = VaultCipher.unwrapSync(wrapped)!;
    final derived = KeyDerivation.deriveBase64(masterPassword, parsed.salt!);
    expect(VaultCipher.decrypt(parsed.vaultBytes, derived), plain);
    expect(
      () => VaultCipher.decrypt(
        parsed.vaultBytes,
        KeyDerivation.deriveBase64('wrong-password', parsed.salt!),
      ),
      throwsA(anything),
    );
  });
}
