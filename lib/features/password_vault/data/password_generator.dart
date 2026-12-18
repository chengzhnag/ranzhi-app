import 'dart:math';

/// 强密码生成器配置。
class PasswordOptions {
  final int length;
  final bool useUppercase;
  final bool useLowercase;
  final bool useDigits;
  final bool useSymbols;

  const PasswordOptions({
    this.length = 16,
    this.useUppercase = true,
    this.useLowercase = true,
    this.useDigits = true,
    this.useSymbols = true,
  });

  PasswordOptions copyWith({
    int? length,
    bool? useUppercase,
    bool? useLowercase,
    bool? useDigits,
    bool? useSymbols,
  }) {
    return PasswordOptions(
      length: length ?? this.length,
      useUppercase: useUppercase ?? this.useUppercase,
      useLowercase: useLowercase ?? this.useLowercase,
      useDigits: useDigits ?? this.useDigits,
      useSymbols: useSymbols ?? this.useSymbols,
    );
  }
}

/// 强密码生成器：必须用安全随机数，绝不能用 Random()。
class PasswordGenerator {
  static const String _upper = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  static const String _lower = 'abcdefghijklmnopqrstuvwxyz';
  static const String _digits = '0123456789';
  static const String _symbols = '!@#\$%^&*()-_=+[]{}<>?';

  /// 按配置生成密码。保证勾选的每类字符至少出现一个，再随机填充。
  static String generate(PasswordOptions options) {
    final random = Random.secure();
    final charset = StringBuffer();
    final required = <String>[];

    if (options.useUppercase) {
      charset.write(_upper);
      required.add(_upper[random.nextInt(_upper.length)]);
    }
    if (options.useLowercase) {
      charset.write(_lower);
      required.add(_lower[random.nextInt(_lower.length)]);
    }
    if (options.useDigits) {
      charset.write(_digits);
      required.add(_digits[random.nextInt(_digits.length)]);
    }
    if (options.useSymbols) {
      charset.write(_symbols);
      required.add(_symbols[random.nextInt(_symbols.length)]);
    }

    // 一个类型都没勾：兜底用小写字母，避免出现空字符集报错。
    if (charset.isEmpty) {
      charset.write(_lower);
    }

    final chars = charset.toString();
    // 先放入每类必选字符，再补足到目标长度。
    final result = List<String>.from(required);
    while (result.length < options.length) {
      result.add(chars[random.nextInt(chars.length)]);
    }

    // 洗牌：避免必选字符总出现在开头（用 Fisher-Yates 安全随机洗牌）。
    for (int i = result.length - 1; i > 0; i--) {
      final j = random.nextInt(i + 1);
      final tmp = result[i];
      result[i] = result[j];
      result[j] = tmp;
    }

    // 长度可能被"必选字符数"超过（比如长度 3 但勾了 4 类），截取到目标长度。
    return result.take(options.length).join();
  }

  /// 粗略估算密码强度（0~4），用于生成页展示。
  static int strength(String password) {
    if (password.isEmpty) return 0;
    int score = 0;
    if (password.length >= 12) score++;
    if (password.length >= 16) score++;
    if (RegExp(r'[A-Z]').hasMatch(password) &&
        RegExp(r'[a-z]').hasMatch(password)) {
      score++;
    }
    if (RegExp(r'[0-9]').hasMatch(password)) score++;
    if (RegExp(r'[^A-Za-z0-9]').hasMatch(password)) score++;
    return score > 4 ? 4 : score;
  }
}
