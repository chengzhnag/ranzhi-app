import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ranzhi_app/core/crypto/key_derivation.dart';
import 'package:ranzhi_app/features/password_vault/data/password_generator.dart';

/// 单元测试：验证纯逻辑（密钥派生、密码生成器），不依赖插件。
void main() {
  group('KeyDerivation 密钥派生', () {
    test('相同密码 + 相同盐 → 输出一致', () {
      final salt = Uint8List.fromList(utf8.encode('1234567890abcdef'));
      final k1 = KeyDerivation.deriveBase64('mymaster123', salt);
      final k2 = KeyDerivation.deriveBase64('mymaster123', salt);
      expect(k1, equals(k2));
      expect(base64Decode(k1).length, equals(32));
    });

    test('不同密码 → 输出不同', () {
      final salt = Uint8List.fromList(utf8.encode('1234567890abcdef'));
      final k1 = KeyDerivation.deriveBase64('passwordA', salt);
      final k2 = KeyDerivation.deriveBase64('passwordB', salt);
      expect(k1, isNot(equals(k2)));
    });

    test('校验值可用于识别主密码是否正确', () {
      final salt = Uint8List.fromList(utf8.encode('1234567890abcdef'));
      final key = KeyDerivation.deriveBase64('mymaster123', salt);
      final verifier = KeyDerivation.buildVerifier(key);
      final wrongKey = KeyDerivation.deriveBase64('wrong-pass', salt);
      expect(KeyDerivation.buildVerifier(wrongKey), isNot(equals(verifier)));
    });
  });

  group('PasswordGenerator 强密码生成', () {
    test('长度符合配置', () {
      final pwd = PasswordGenerator.generate(
        const PasswordOptions(length: 20),
      );
      expect(pwd.length, equals(20));
    });

    test('勾选的字符类型都会出现', () {
      // 多生成几次降低随机巧合概率
      for (var i = 0; i < 20; i++) {
        final pwd = PasswordGenerator.generate(
          const PasswordOptions(length: 16),
        );
        expect(RegExp(r'[A-Z]').hasMatch(pwd), isTrue);
        expect(RegExp(r'[a-z]').hasMatch(pwd), isTrue);
        expect(RegExp(r'[0-9]').hasMatch(pwd), isTrue);
        expect(RegExp(r'[^A-Za-z0-9]').hasMatch(pwd), isTrue);
      }
    });

    test('只选数字时只包含数字', () {
      final pwd = PasswordGenerator.generate(
        const PasswordOptions(
          length: 12,
          useUppercase: false,
          useLowercase: false,
          useDigits: true,
          useSymbols: false,
        ),
      );
      expect(RegExp(r'^[0-9]+$').hasMatch(pwd), isTrue);
    });
  });
}
