import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../core/utils/password_strength.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/password_strength_bar.dart';
import '../../../shared/widgets/rz_ui.dart';

/// 修改主密码页：验证旧密码 → 输入并确认新密码 → 重新加密密码库。
class ChangeMasterPage extends StatefulWidget {
  const ChangeMasterPage({Key? key}) : super(key: key);

  @override
  State<ChangeMasterPage> createState() => _ChangeMasterPageState();
}

class _ChangeMasterPageState extends State<ChangeMasterPage> {
  final TextEditingController _oldCtrl = TextEditingController();
  final TextEditingController _newCtrl = TextEditingController();
  final TextEditingController _confirmCtrl = TextEditingController();

  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _newCtrl.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _newCtrl.removeListener(_refresh);
    _oldCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final oldPwd = _oldCtrl.text;
    final newPwd = _newCtrl.text;
    final confirm = _confirmCtrl.text;

    if (oldPwd.isEmpty) {
      setState(() => _error = '请输入当前主密码');
      return;
    }
    final strengthError = PasswordStrength.validate(newPwd);
    if (strengthError != null) {
      setState(() => _error = '新$strengthError');
      return;
    }
    if (newPwd == oldPwd) {
      setState(() => _error = '新主密码不能和当前主密码相同');
      return;
    }
    if (newPwd != confirm) {
      setState(() => _error = '两次输入的新密码不一致');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await SecureStore.changeMaster(oldPwd, newPwd);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('主密码已修改，云端下次同步时也会换成新密码加密'),
          duration: Duration(seconds: 3),
        ),
      );
      Navigator.of(context).pop(true);
    } on StateError catch (e) {
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } catch (e) {
      setState(() {
        _busy = false;
        _error = '修改失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '模块 01 · 安全',
      title: '修改主密码',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          const RzReveal(
            delayMs: 0,
            child: RzInfoNote(
              tone: RzNoteTone.warn,
              text: '修改后全部数据会用新主密码重新加密：\n'
                  '· 本机指纹/面容解锁会自动更新，无需重录；\n'
                  '· 云端旧文件下次同步时用新密码覆盖；\n'
                  '· 其他设备需输入新主密码才能解密同步数据。',
            ),
          ),
          const SizedBox(height: 16),
          RzReveal(
            delayMs: 40,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _oldCtrl,
                  obscureText: _obscure,
                  decoration: InputDecoration(
                    labelText: '当前主密码',
                    prefixIcon: const Icon(Icons.lock_outline, size: 18),
                    suffixIcon: IconButton(
                      tooltip: _obscure ? '显示密码' : '隐藏密码',
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 18,
                      ),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _newCtrl,
                  obscureText: _obscure,
                  decoration: const InputDecoration(
                    labelText: '新主密码（至少 8 位）',
                    prefixIcon: Icon(Icons.lock_reset_rounded, size: 18),
                  ),
                ),
                if (_newCtrl.text.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  PasswordStrengthBar(password: _newCtrl.text),
                  const SizedBox(height: 2),
                  const Text(
                    '建议混合字母、数字和符号，长度 12 位以上更安全',
                    style: TextStyle(fontSize: 10.5, color: AppTheme.muted),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: _confirmCtrl,
                  obscureText: _obscure,
                  decoration: const InputDecoration(
                    labelText: '再次输入新主密码',
                    prefixIcon: Icon(Icons.check_circle_outline, size: 18),
                  ),
                  onSubmitted: (_) => _submit(),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                    decoration: BoxDecoration(
                      color: AppTheme.errorWash,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 1),
                          child: Icon(Icons.error_outline_rounded,
                              size: 14, color: AppTheme.error),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _error!,
                            style: const TextStyle(
                              color: AppTheme.errorDeep,
                              fontSize: 11.5,
                              height: 1.45,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                _busy
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Center(
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      )
                    : ElevatedButton.icon(
                        onPressed: _submit,
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: const Text('确认修改'),
                      ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
