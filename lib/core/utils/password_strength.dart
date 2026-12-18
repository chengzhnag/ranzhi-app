/// 主密码强度评估与校验。
///
/// 规则（面向普通用户，尽量简单但不至于太弱）：
///  - 至少 8 位；
///  - 不能是单一字符重复（如 11111111）；
///  - 综合评分太低（纯数字短密码、纯小写短密码等）时拦截。
class PasswordStrength {
  /// 0=很弱 1=弱 2=一般 3=较强 4=强
  final int score;
  final String label;

  const PasswordStrength(this.score, this.label);

  /// 颜色在 UI 层根据 score 决定，这里只给评分与文案。
  static PasswordStrength evaluate(String pwd) {
    if (pwd.isEmpty) return const PasswordStrength(0, '');
    int score = 0;
    // 长度分
    if (pwd.length >= 8) score++;
    if (pwd.length >= 12) score++;
    // 字符种类分
    final types = _charTypes(pwd);
    if (types >= 2) score++;
    if (types >= 3) score++;
    // 扣分：单一重复或常见弱口令
    if (_isRepeatedSingleChar(pwd) || _isCommonWeak(pwd)) {
      return const PasswordStrength(0, '太简单，容易被猜到');
    }
    // 纯数字不给高分
    if (_isAllDigits(pwd) && pwd.length < 12) {
      score = score > 1 ? 1 : score;
    }
    if (score > 4) score = 4;
    const labels = ['很弱', '弱', '一般', '较强', '强'];
    return PasswordStrength(score, labels[score]);
  }

  /// 校验能否作为主密码；通过返回 null，否则返回错误提示。
  static String? validate(String pwd) {
    if (pwd.trim().length < 8) return '主密码至少 8 位';
    if (_isRepeatedSingleChar(pwd)) return '主密码不能是重复的同一个字符';
    if (_isCommonWeak(pwd)) return '这个密码太常见，容易被猜到，请换一个';
    final s = evaluate(pwd);
    if (s.score <= 1) {
      return '密码太简单：请混合字母、数字或符号，或加长到 12 位以上';
    }
    return null;
  }

  static int _charTypes(String pwd) {
    bool lower = false, upper = false, digit = false, symbol = false;
    for (final r in pwd.runes) {
      if (r >= 0x30 && r <= 0x39) {
        digit = true;
      } else if (r >= 0x61 && r <= 0x7A) {
        lower = true;
      } else if (r >= 0x41 && r <= 0x5A) {
        upper = true;
      } else {
        symbol = true;
      }
    }
    return (lower ? 1 : 0) +
        (upper ? 1 : 0) +
        (digit ? 1 : 0) +
        (symbol ? 1 : 0);
  }

  static bool _isRepeatedSingleChar(String pwd) {
    if (pwd.length < 2) return true;
    final first = pwd[0];
    for (int i = 1; i < pwd.length; i++) {
      if (pwd[i] != first) return false;
    }
    return true;
  }

  static bool _isAllDigits(String pwd) {
    for (final r in pwd.runes) {
      if (r < 0x30 || r > 0x39) return false;
    }
    return true;
  }

  static const Set<String> _weakList = {
    '12345678',
    '123456789',
    '1234567890',
    '87654321',
    'password',
    'password1',
    'password123',
    'qwertyui',
    'qwertyuiop',
    'qwerty123',
    'abc12345',
    'abcd1234',
    'a1234567',
    '1qaz2wsx',
    'asdfghjk',
    'zxcvbnm1',
    'iloveyou',
    'woaini1314',
    'admin123',
  };

  static bool _isCommonWeak(String pwd) {
    final lower = pwd.toLowerCase();
    if (_weakList.contains(lower)) return true;
    // 连续顺子（如 abcdefgh、12345678 更长）直接判弱
    if (lower.length >= 8 && _isSequential(lower)) return true;
    return false;
  }

  static bool _isSequential(String s) {
    bool asc = true, desc = true;
    for (int i = 1; i < s.length; i++) {
      if (s.codeUnitAt(i) != s.codeUnitAt(i - 1) + 1) asc = false;
      if (s.codeUnitAt(i) != s.codeUnitAt(i - 1) - 1) desc = false;
    }
    return asc || desc;
  }
}
