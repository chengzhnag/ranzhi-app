import 'package:flutter/material.dart';

import '../../core/utils/password_strength.dart';
import '../theme.dart';

/// 主密码强度条：4 格分段 + 文字说明，设置/修改主密码时实时显示。
/// 配色：弱→红、中→琥珀、强→绿。
class PasswordStrengthBar extends StatelessWidget {
  final String password;
  const PasswordStrengthBar({Key? key, required this.password})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    final s = PasswordStrength.evaluate(password);
    final color = AppTheme.strengthColor(s.score);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: List.generate(4, (i) {
            final active = i < s.score;
            return Expanded(
              child: Container(
                height: 3,
                margin: EdgeInsets.only(right: i == 3 ? 0 : 4),
                decoration: BoxDecoration(
                  color: active ? color : AppTheme.surfaceSunken,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 4),
        Text(
          s.label.isEmpty ? ' ' : '密码强度 · ${s.label}',
          style: TextStyle(
            fontSize: 10.5,
            color: color,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
