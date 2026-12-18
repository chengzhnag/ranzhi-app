import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/secure_clipboard.dart';
import '../../../core/utils/screen_guard.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/password_generator.dart';

/// 强密码生成器页：长度可调、字符类型可选、一键生成、复制或回填。
/// 视觉：墨色「出炉口」展示密码（宋体大字），下方是刻度化的长度与字符集。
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
        ? AppTheme.cinnabar
        : (strength == 3 ? AppTheme.ochre : AppTheme.jade);
    return RzScaffold(
      eyebrow: '密码库 · 工具',
      title: '强密码生成器',
      actions: [
        if (widget.canReturn && Navigator.of(context).canPop())
          TextButton(
            onPressed: () => Navigator.of(context).pop(_password),
            child: const Text('使用'),
          ),
      ],
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 32),
          children: [
            // 墨色结果面板
            RzReveal(
              delayMs: 0,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x2E1C1A17),
                      offset: Offset(0, 4),
                      blurRadius: 0,
                    ),
                  ],
                ),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(18, 14, 10, 18),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF27231D), Color(0xFF161411)],
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(width: 18, height: 2, color: AppTheme.cinnabar),
                          const SizedBox(width: 8),
                          Text(
                            '本次生成 / GENERATED',
                            style: TextStyle(
                              fontSize: 10,
                              letterSpacing: 1.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.surface.withOpacity(0.66),
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            tooltip: '再生成一个',
                            icon: const Icon(Icons.refresh_rounded, size: 20),
                            color: AppTheme.surface.withOpacity(0.8),
                            onPressed: _generate,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 64),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            child: SelectableText(
                              _password,
                              key: ValueKey(_password),
                              style: AppTheme.serifText(
                                23,
                                color: AppTheme.surface,
                                letterSpacing: 1.2,
                                height: 1.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            // 强度刻度
            Row(
              children: [
                ...List.generate(5, (i) {
                  final active = i < strength;
                  return Container(
                    width: 26,
                    height: 4,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: active ? strengthColor : AppTheme.hairline,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  );
                }),
                const Spacer(),
                Text(
                  '强度 · $strengthLabel',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: strengthColor,
                    letterSpacing: 0.4,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            // 长度：宋体大数字 + 滑杆
            RzReveal(
              delayMs: 70,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '长度 / LENGTH',
                    style: TextStyle(
                      fontSize: 10,
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.muted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${_options.length}',
                        style: AppTheme.serifText(30, letterSpacing: 0, height: 1.0),
                      ),
                      const Padding(
                        padding: EdgeInsets.only(left: 5, bottom: 3),
                        child: Text(
                          '位',
                          style: TextStyle(fontSize: 12, color: AppTheme.muted),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '8 — 32',
                        style: AppTheme.serifText(
                          12,
                          color: AppTheme.muted,
                          letterSpacing: 1.0,
                          weight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      thumbShape:
                          const RoundSliderThumbShape(enabledThumbRadius: 8),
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
                ],
              ),
            ),
            const SizedBox(height: 18),
            RzReveal(
              delayMs: 130,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '字符集 / CHARSET',
                    style: TextStyle(
                      fontSize: 10,
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.muted,
                    ),
                  ),
                  const SizedBox(height: 10),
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
                ],
              ),
            ),
            const SizedBox(height: 28),
            RzReveal(
              delayMs: 180,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ElevatedButton.icon(
                    onPressed: _generate,
                    icon: const Icon(Icons.refresh_rounded, size: 20),
                    label: const Text('重新生成'),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _copy,
                    icon: const Icon(Icons.content_copy_rounded, size: 19),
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
      selectedColor: AppTheme.ink,
      labelStyle: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.3,
        color: selected ? AppTheme.surface : AppTheme.ink,
      ),
      side: BorderSide(color: selected ? AppTheme.ink : AppTheme.hairline),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );
  }
}
