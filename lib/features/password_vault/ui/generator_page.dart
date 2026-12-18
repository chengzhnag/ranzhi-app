import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/secure_clipboard.dart';
import '../../../core/utils/screen_guard.dart';
import '../../../shared/theme.dart';
import '../data/password_generator.dart';

/// 强密码生成器页：长度可调、字符类型可选、一键生成、复制或回填。
class GeneratorPage extends StatefulWidget {
  /// 是否显示右上角「使用」按钮（把生成的密码回填给上一页）。
  /// 从密码列表直接打开时没有可回填的地方，传 false 避免出现点了没反应的按钮。
  final bool canReturn;
  const GeneratorPage({Key? key, this.canReturn = true}) : super(key: key);

  @override
  State<GeneratorPage> createState() => _GeneratorPageState();
}

class _GeneratorPageState extends State<GeneratorPage> {
  PasswordOptions _options = const PasswordOptions();
  String _password = '';

  @override
  void initState() {
    super.initState();
    ScreenGuard.enable();
    _generate();
  }

  void _generate() {
    setState(() {
      _password = PasswordGenerator.generate(_options);
    });
  }

  Future<void> _copy() async {
    await SecureClipboard.copyWithAutoClear(_password);
    HapticFeedback.lightImpact();
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('已复制密码，30 秒后自动清空剪贴板'),
            duration: Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strength = PasswordGenerator.strength(_password);
    return Scaffold(
      appBar: AppBar(
        title: const Text('强密码生成器'),
        actions: [
          if (widget.canReturn && Navigator.of(context).canPop())
            TextButton(
              onPressed: () => Navigator.of(context).pop(_password),
              child: const Text('使用'),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            // 生成结果展示
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppTheme.primary.withOpacity(0.06),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.primary.withOpacity(0.2)),
              ),
              child: SelectableText(
                _password,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.5,
                  color: AppTheme.primaryDark,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(5, (i) {
                final active = i < strength;
                return Container(
                  width: 36,
                  height: 6,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: active
                        ? (strength >= 4
                            ? Colors.green
                            : strength >= 3
                                ? Colors.orange
                                : Colors.red)
                        : Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(3),
                  ),
                );
              }),
            ),
            const SizedBox(height: 6),
            Text(
              ['很弱', '弱', '一般', '较强', '很强', '极强'][strength],
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 20),
            // 长度滑块
            Row(
              children: [
                const Text('长度', style: TextStyle(fontWeight: FontWeight.bold)),
                const Spacer(),
                Text('${_options.length} 位',
                    style: const TextStyle(color: AppTheme.primary)),
              ],
            ),
            Slider(
              value: _options.length.toDouble(),
              min: 8,
              max: 32,
              divisions: 24,
              label: '${_options.length}',
              onChanged: (v) {
                _options = _options.copyWith(length: v.round());
                _generate();
              },
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _charChip('大写 A-Z', _options.useUppercase, (v) {
                  if (!_canDisable(v)) return;
                  _options = _options.copyWith(useUppercase: v);
                  _generate();
                }),
                _charChip('小写 a-z', _options.useLowercase, (v) {
                  if (!_canDisable(v)) return;
                  _options = _options.copyWith(useLowercase: v);
                  _generate();
                }),
                _charChip('数字 0-9', _options.useDigits, (v) {
                  if (!_canDisable(v)) return;
                  _options = _options.copyWith(useDigits: v);
                  _generate();
                }),
                _charChip('符号 !@#', _options.useSymbols, (v) {
                  if (!_canDisable(v)) return;
                  _options = _options.copyWith(useSymbols: v);
                  _generate();
                }),
              ],
            ),
            const SizedBox(height: 28),
            ElevatedButton.icon(
              onPressed: _generate,
              icon: const Icon(Icons.refresh),
              label: const Text('重新生成'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _copy,
              icon: const Icon(Icons.copy_all_outlined),
              label: const Text('复制到剪贴板'),
            ),
          ],
        ),
      ),
    );
  }

  /// 至少保留一种字符类型，避免把字符集清空。
  bool _canDisable(bool newValue) {
    if (newValue) return true;
    final enabledCount = [
      _options.useUppercase,
      _options.useLowercase,
      _options.useDigits,
      _options.useSymbols,
    ].where((e) => e).length;
    if (enabledCount <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('至少保留一种字符类型')),
      );
      return false;
    }
    return true;
  }

  Widget _charChip(String label, bool selected, ValueChanged<bool> onChanged) {
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: onChanged,
    );
  }
}
