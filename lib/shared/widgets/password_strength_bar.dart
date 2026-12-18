import 'package:flutter/material.dart';

import '../../core/utils/password_strength.dart';
import '../theme.dart';

/// 主密码强度条：4 格分段 + 文字说明，设置/修改主密码时实时显示。
class PasswordStrengthBar extends StatelessWidget {
  final String password;
  const PasswordStrengthBar({Key? key, required this.password})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    final s = PasswordStrength.evaluate(password);
    final color = _colorFor(s.score);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: List.generate(4, (i) {
            final active = i < s.score;
            return Expanded(
              child: Container(
                height: 5,
                margin: EdgeInsets.only(right: i == 3 ? 0 : 5),
                decoration: BoxDecoration(
                  color: active ? color : Colors.grey.shade200,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 4),
        Text(
          s.label.isEmpty ? ' ' : '密码强度：${s.label}',
          style: TextStyle(fontSize: 11, color: color),
        ),
      ],
    );
  }

  Color _colorFor(int score) {
    if (score <= 1) return AppTheme.error;
    if (score == 2) return Colors.orange.shade700;
    if (score == 3) return Colors.blue.shade600;
    return Colors.green.shade600;
  }
}
