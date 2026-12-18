import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ranzhi_app/core/storage/backup_format.dart';
import 'package:ranzhi_app/core/utils/password_strength.dart';

void main() {
  group('主密码强度校验', () {
    test('少于 8 位被拦截', () {
      expect(PasswordStrength.validate('abc123'), isNotNull);
      expect(PasswordStrength.validate(''), isNotNull);
    });

    test('重复字符、常见弱口令、纯数字短密码被拦截', () {
      expect(PasswordStrength.validate('11111111'), isNotNull);
      expect(PasswordStrength.validate('password123'), isNotNull);
      expect(PasswordStrength.validate('12345678'), isNotNull);
      expect(PasswordStrength.validate('aaaaaaaa'), isNotNull);
    });

    test('足够强的组合密码通过', () {
      expect(PasswordStrength.validate('Ranzhi@2026'), isNull);
      expect(PasswordStrength.validate('my-dog-name-9527'), isNull);
    });

    test('评分随复杂度提升', () {
      final weak = PasswordStrength.evaluate('abcdefgh');
      final strong = PasswordStrength.evaluate('Ranzhi@2026!X');
      expect(strong.score, greaterThan(weak.score));
    });
  });

  group('备份文件格式', () {
    test('组装后再解析能还原盐与密文', () {
      final salt = Uint8List.fromList(List.generate(16, (i) => i));
      final cipher = Uint8List.fromList([1, 2, 3, 4, 5]);
      final bytes = BackupFile.build(salt: salt, cipher: cipher);
      final parsed = BackupFile.parse(bytes);
      expect(parsed, isNotNull);
      expect(parsed!.salt, salt);
      expect(parsed.cipher, cipher);
    });

    test('非备份文件返回 null', () {
      expect(BackupFile.parse([1, 2, 3]), isNull);
      expect(BackupFile.parse(Uint8List(100)), isNull);
    });
  });
}
