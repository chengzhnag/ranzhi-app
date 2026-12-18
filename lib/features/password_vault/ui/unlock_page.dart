import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

import '../../../core/storage/secure_store.dart';
import '../../../core/storage/session.dart';
import '../../../core/storage/vault_database.dart';
import '../../../core/utils/screen_guard.dart';
import '../../../shared/theme.dart';
import '../../toolbox_home/ui/toolbox_home_page.dart';
import '../data/vault_repository.dart';

/// 解锁页：首次进入 = 设置主密码；之后进入 = 主密码 / 指纹面容解锁。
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
  final LocalAuthentication _auth = LocalAuthentication();

  bool _obscure = true;
  bool _busy = false;
  String? _error;
  bool _biometricAvailable = false;
  bool _biometricOn = false;

  @override
  void initState() {
    super.initState();
    ScreenGuard.enable(); // 解锁页防截屏
    _init();
  }

  Future<void> _init() async {
    final on = await SecureStore.isBiometricOn();
    bool available = false;
    try {
      available = await _auth.canCheckBiometrics &&
          await _auth.isDeviceSupported();
    } on PlatformException catch (_) {
      available = false;
    }
    if (mounted) {
      setState(() {
        _biometricOn = on;
        _biometricAvailable = available;
      });
    }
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

      // 若开启过生物识别，刷新一下 Keystore 里的密钥（防止密码改过之后不同步）。
      if (_biometricOn) {
        await SecureStore.saveDbKeyForBiometric(dbKey);
      }
      _goToVault();
    } catch (e) {
      setState(() {
        _busy = false;
        _error = '解锁失败：$e';
      });
    }
  }

  /// 指纹/面容解锁：先系统验证，通过后才从 Keystore 读密钥。
  Future<void> _unlockWithBiometric() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ok = await _auth.authenticate(
        localizedReason: '验证身份以解锁密码库',
        options: const AuthenticationOptions(
          biometricOnly: false, // 允许用设备密码兜底
          stickyAuth: true,
        ),
      );
      if (!ok) {
        setState(() {
          _busy = false;
          _error = '身份验证未通过';
        });
        return;
      }
      final dbKey = await SecureStore.readDbKey();
      if (dbKey == null) {
        setState(() {
          _busy = false;
          _error = '未找到解锁密钥，请用主密码解锁';
        });
        return;
      }
      Session.dbKey = dbKey;
      await vaultDatabase.open(dbKey);
      if (!mounted) return;
      _goToVault();
    } on PlatformException catch (e) {
      setState(() {
        _busy = false;
        _error = '生物识别出错：$e';
      });
    }
  }

  /// 解锁/设置成功后进入工具箱首页。
  void _goToVault() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ToolboxHomePage(
          repository: VaultRepository(vaultDatabase),
        ),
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
                      : '请输入主密码，或使用指纹 / 面容解锁。',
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
                if (!isSetup && _biometricOn && _biometricAvailable) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _unlockWithBiometric,
                    icon: const Icon(Icons.fingerprint),
                    label: const Text('使用指纹 / 面容解锁'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
