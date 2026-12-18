import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/secure_clipboard.dart';
import '../../../core/utils/screen_guard.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/password_generator.dart';

/// 强密码生成器页：长度可调、字符类型可选、一键生成、复制或回填。
/// 视觉：深色结果面板 + 白卡里的长度与字符集控件。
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
    final strengthLabel = ['很弱', '弱', '一般', '较强', '很强', '极强'][strength];
    final strengthColor = strength <= 2
        ? AppTheme.error
        : (strength == 3 ? AppTheme.warn : AppTheme.success);
    return RzScaffold(
      eyebrow: '密码库 · 工具',
      title: '强密码生成器',
      actions: [
        if (widget.canReturn && Navigator.of(context).canPop())
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(_password),
              child: const Text('使用'),
            ),
          ),
      ],
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            // 深色结果面板
            RzReveal(
              delayMs: 0,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF20242F), Color(0xFF12141A)],
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x2612141A),
                      offset: Offset(0, 6),
                      blurRadius: 18,
                    ),
                  ],
                ),
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: Color(0xFF5B7CFF),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '本次生成',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.4,
                            color: Colors.white.withOpacity(0.62),
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: '再生成一个',
                          constraints:
                              const BoxConstraints(minWidth: 34, minHeight: 34),
                          padding: EdgeInsets.zero,
                          icon: Icon(
                            Icons.refresh_rounded,
                            size: 19,
                            color: Colors.white.withOpacity(0.78),
                          ),
                          onPressed: _generate,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 46),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 150),
                          child: SelectableText(
                            _password,
                            key: ValueKey(_password),
                            style: const TextStyle(
                              fontFamily: AppTheme.mono,
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                              letterSpacing: 0.4,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            // 强度刻度
            Row(
              children: [
                ...List.generate(5, (i) {
                  final active = i < strength;
                  return Container(
                    width: 22,
                    height: 3,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: active ? strengthColor : AppTheme.hairlineStrong,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  );
                }),
                const Spacer(),
                Text(
                  '强度 · $strengthLabel',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: strengthColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // 长度 + 字符集放在同一张白卡
            RzReveal(
              delayMs: 50,
              child: RzSheet(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Text(
                          '长度',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.inkSoft,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Padding(
                          padding: EdgeInsets.only(bottom: 1),
                          child: Text(
                            '8 — 32 位',
                            style: TextStyle(fontSize: 10.5, color: AppTheme.faint),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${_options.length}',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primary,
                            height: 1.0,
                            fontFeatures: AppTheme.tabular,
                          ),
                        ),
                        const Padding(
                          padding: EdgeInsets.only(left: 3, bottom: 1),
                          child: Text(
                            '位',
                            style: TextStyle(fontSize: 11, color: AppTheme.muted),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 4,
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 14,
                        ),
                      ),
                      child: Slider(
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
                    ),
                    const SizedBox(height: 6),
                    const Divider(height: 1),
                    const SizedBox(height: 12),
                    const Text(
                      '字符集',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.inkSoft,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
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
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            RzReveal(
              delayMs: 100,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ElevatedButton.icon(
                    onPressed: _generate,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('重新生成'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _copy,
                    icon: const Icon(Icons.content_copy_rounded, size: 17),
                    label: const Text('复制到剪贴板'),
                  ),
                ],
              ),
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
      showCheckmark: false,
      backgroundColor: AppTheme.surface,
      selectedColor: AppTheme.primary,
      labelStyle: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: selected ? Colors.white : AppTheme.inkSoft,
      ),
      side: BorderSide(
        color: selected ? AppTheme.primary : AppTheme.hairlineStrong,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
    );
  }
}
