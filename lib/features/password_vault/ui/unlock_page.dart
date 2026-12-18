import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../core/storage/session.dart';
import '../../../core/storage/vault_database.dart';
import '../../../core/utils/screen_guard.dart';
import '../../../shared/theme.dart';
import '../data/vault_repository.dart';
import 'vault_list_page.dart';

/// 解锁页：首次进入 = 设置主密码；之后进入 = 主密码解锁。
/// 【无指纹诊断版】本版本彻底移除指纹/面容相关调用，用于定位启动闪退问题。
class UnlockPage extends StatefulWidget {
  final bool firstSetup;
  const UnlockPage({Key? key, this.firstSetup = false}) : super(key: key);

  @override
  State<UnlockPage> createState() => _UnlockPageState();
}

class _UnlockPageState extends State<UnlockPage> {
  final TextEditingController _pwdController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();
  final FocusNode _focus = FocusNode();

  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    ScreenGuard.enable(); // 解锁页防截屏
  }

  @override
  void dispose() {
    _pwdController.dispose();
    _confirmController.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// 首次设置主密码。
  Future<void> _setup() async {
    final pwd = _pwdController.text;
    final confirm = _confirmController.text;
    if (pwd.trim().length < 6) {
      setState(() => _error = '主密码至少 6 位');
      return;
    }
    if (pwd != confirm) {
      setState(() => _error = '两次输入不一致');
      return;
    }
    setState(() => _busy = true);
    try {
      await SecureStore.setupMaster(pwd);
      final dbKey = await SecureStore.verifyMaster(pwd);
      if (dbKey == null) throw StateError('派生密钥失败');
      Session.dbKey = dbKey;
      await vaultDatabase.open(dbKey);
      if (!mounted) return;
      _goToVault();
    } catch (e) {
      setState(() {
        _busy = false;
        _error = '设置失败：$e';
      });
    }
  }

  /// 主密码解锁。
  Future<void> _unlockWithPassword() async {
    final pwd = _pwdController.text;
    if (pwd.isEmpty) {
      setState(() => _error = '请输入主密码');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final dbKey = await SecureStore.verifyMaster(pwd);
      if (dbKey == null) {
        setState(() {
          _busy = false;
          _error = '主密码错误，请重试';
        });
        return;
      }
      Session.dbKey = dbKey;
      await vaultDatabase.open(dbKey);
      if (!mounted) return;
      _goToVault();
    } catch (e) {
      setState(() {
        _busy = false;
        _error = '解锁失败：$e';
      });
    }
  }

  /// 解锁/设置成功后进入密码库列表（用户就是从"点密码库"进来的）。
  void _goToVault() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => VaultListPage(repository: VaultRepository(vaultDatabase)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isSetup = widget.firstSetup;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.lock_outline, size: 72, color: AppTheme.primary),
                const SizedBox(height: 16),
                Text(
                  isSetup ? '设置主密码' : '解锁密码库',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  isSetup
                      ? '主密码用于加密你的所有数据，忘记后无法找回，请务必牢记。'
                      : '请输入主密码解锁。',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                ),
                const SizedBox(height: 32),
                TextField(
                  controller: _pwdController,
                  focusNode: _focus,
                  obscureText: _obscure,
                  autofocus: !isSetup,
                  keyboardType: TextInputType.visiblePassword,
                  decoration: InputDecoration(
                    labelText: isSetup ? '设置主密码（至少 6 位）' : '主密码',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscure ? Icons.visibility_off : Icons.visibility,
                      ),
                      onPressed: () =>
                          setState(() => _obscure = !_obscure),
                    ),
                  ),
                  onSubmitted: (_) => isSetup ? null : _unlockWithPassword(),
                ),
                if (isSetup) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: _confirmController,
                    obscureText: _obscure,
                    decoration: const InputDecoration(
                      labelText: '再次确认主密码',
                      prefixIcon: Icon(Icons.lock_outline),
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    _error!,
                    style: const TextStyle(color: AppTheme.error, fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 24),
                _busy
                    ? const Center(child: CircularProgressIndicator())
                    : ElevatedButton.icon(
                        onPressed: isSetup ? _setup : _unlockWithPassword,
                        icon: Icon(isSetup ? Icons.check : Icons.lock_open),
                        label: Text(isSetup ? '完成设置' : '解锁'),
                      ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
