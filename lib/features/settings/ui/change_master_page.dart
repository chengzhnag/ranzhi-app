import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../core/utils/password_strength.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/password_strength_bar.dart';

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
    return Scaffold(
      appBar: AppBar(title: const Text('修改主密码')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.amber.shade50,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.amber.shade200),
            ),
            child: Text(
              '修改后，所有数据会用新主密码重新加密。\n'
              '• 开启过指纹/面容解锁的，本机会自动更新，无需重新录入；\n'
              '• 云端旧文件仍由旧密码加密，下次同步时会自动用新密码覆盖上传；\n'
              '• 其他设备需要输入新主密码才能解开同步下来的数据。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.6,
                color: Colors.brown.shade800,
              ),
            ),
          ),
          const SizedBox(height: 22),
          TextField(
            controller: _oldCtrl,
            obscureText: _obscure,
            decoration: InputDecoration(
              labelText: '当前主密码',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _newCtrl,
            obscureText: _obscure,
            decoration: const InputDecoration(
              labelText: '新主密码（至少 8 位）',
              prefixIcon: Icon(Icons.lock_reset),
            ),
          ),
          if (_newCtrl.text.isNotEmpty) ...[
            const SizedBox(height: 10),
            PasswordStrengthBar(password: _newCtrl.text),
            const SizedBox(height: 4),
            Text(
              '建议混合字母、数字和符号，长度 12 位以上更安全',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _confirmCtrl,
            obscureText: _obscure,
            decoration: const InputDecoration(
              labelText: '再次输入新主密码',
              prefixIcon: Icon(Icons.check_circle_outline),
            ),
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(
              _error!,
              style: const TextStyle(color: AppTheme.error, fontSize: 13),
            ),
          ],
          const SizedBox(height: 26),
          _busy
              ? const Center(child: CircularProgressIndicator())
              : ElevatedButton.icon(
                  onPressed: _submit,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('确认修改'),
                ),
        ],
      ),
    );
  }
}
