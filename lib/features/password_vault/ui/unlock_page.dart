import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

import '../../../core/storage/secure_store.dart';
import '../../../core/storage/session.dart';
import '../../../core/storage/vault_database.dart';
import '../../../core/utils/password_strength.dart';
import '../../../core/utils/screen_guard.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/password_strength_bar.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/vault_repository.dart';
import 'vault_list_page.dart';

/// 解锁页：首次进入 = 设置主密码；之后进入 = 主密码或指纹/面容解锁。
/// 打开 App 先到工具箱首页，只有点「密码库」时才进入本页做身份验证。
///
/// 视觉：整页像一张待钤印的信笺 —— 中央一枚线框「密」印，
/// 下方是宋体大标题与唯一的朱砂主按钮。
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
  final FocusNode _confirmFocus = FocusNode();
  final LocalAuthentication _auth = LocalAuthentication();

  bool _obscure = true;
  bool _busy = false;
  String? _error;
  bool _biometricAvailable = false;
  bool _biometricOn = false;

  // 连续输错冷却
  DateTime? _lockUntil;
  Timer? _cooldownTicker;

  @override
  void initState() {
    super.initState();
    ScreenGuard.enable(); // 解锁页防截屏
    // 输入框焦点变化时重建：只在键盘真正要用时调整布局避让。
    _focus.addListener(_onFocusChanged);
    _confirmFocus.addListener(_onFocusChanged);
    _pwdController.addListener(_onPwdChanged);
    _initBiometric();
    _loadCooldown();
  }

  void _onPwdChanged() {
    // 设置主密码时实时刷新强度条
    if (widget.firstSetup && mounted) setState(() {});
  }

  /// 读取上次留下的输错记录与冷却截止时间（杀进程重开也依然生效）。
  Future<void> _loadCooldown() async {
    try {
      final until = await SecureStore.readLockUntil();
      if (!mounted) return;
      setState(() => _lockUntil = until);
      if (until != null) _startCooldownTicker();
    } catch (_) {
      // 读取失败按无冷却处理，不影响正常解锁。
    }
  }

  void _startCooldownTicker() {
    _cooldownTicker?.cancel();
    _cooldownTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final until = _lockUntil;
      if (until == null || !until.isAfter(DateTime.now())) {
        _cooldownTicker?.cancel();
        _cooldownTicker = null;
        setState(() => _lockUntil = null);
      } else {
        setState(() {}); // 刷新剩余秒数
      }
    });
  }

  bool get _inCooldown {
    final until = _lockUntil;
    return until != null && until.isAfter(DateTime.now());
  }

  int get _cooldownSecondsLeft {
    final until = _lockUntil;
    if (until == null) return 0;
    final ms = until.difference(DateTime.now()).inMilliseconds;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
  }

  /// 查询设备是否支持指纹/面容，以及用户之前是否开启过。
  Future<void> _initBiometric() async {
    bool on = false;
    bool available = false;
    try {
      on = await SecureStore.isBiometricOn();
      available = await _auth.canCheckBiometrics && await _auth.isDeviceSupported();
    } on PlatformException {
      available = false;
    }
    if (!mounted) return;
    setState(() {
      _biometricOn = on;
      _biometricAvailable = available;
    });
    // 已开启指纹且设备支持：进入本页自动弹出系统验证框，也可直接用主密码。
    if (!widget.firstSetup && on && available) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_busy) _unlockWithBiometric(auto: true);
      });
    }
  }

  @override
  void dispose() {
    _cooldownTicker?.cancel();
    _pwdController.removeListener(_onPwdChanged);
    _pwdController.dispose();
    _confirmController.dispose();
    _focus.removeListener(_onFocusChanged);
    _confirmFocus.removeListener(_onFocusChanged);
    _focus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  /// 首次设置主密码，成功后引导是否开启指纹/面容快捷解锁。
  Future<void> _setup() async {
    final pwd = _pwdController.text;
    final confirm = _confirmController.text;
    final strengthError = PasswordStrength.validate(pwd);
    if (strengthError != null) {
      setState(() => _error = strengthError);
      return;
    }
    if (pwd != confirm) {
      setState(() => _error = '两次输入不一致');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await SecureStore.setupMaster(pwd);
      await SecureStore.resetFailedAttempts();
      final dbKey = await SecureStore.verifyMaster(pwd);
      if (dbKey == null) throw StateError('派生密钥失败');
      Session.dbKey = dbKey;
      await vaultDatabase.open(dbKey);
      if (!mounted) return;

      // 设备支持指纹/面容时，询问是否开启快捷解锁。
      if (_biometricAvailable && !_biometricOn) {
        await _offerEnableBiometric(dbKey);
      }
      if (!mounted) return;
      _goToVault();
    } catch (e) {
      setState(() {
        _busy = false;
        _error = '设置失败：$e';
      });
    }
  }

  /// 首次设置完主密码后，询问是否启用指纹/面容快捷解锁。
  Future<void> _offerEnableBiometric(String dbKey) async {
    final enable = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('开启指纹 / 面容解锁？'),
        content: const Text(
          '开启后，进入密码库时可用指纹或面容解锁，也可随时输入主密码。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('暂不开启'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('开启'),
          ),
        ],
      ),
    );
    if (enable != true) return;
    try {
      final ok = await _auth.authenticate(
        localizedReason: '验证身份以开启指纹/面容解锁',
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
        ),
      );
      if (!ok) return;
      await SecureStore.saveDbKeyForBiometric(dbKey);
      if (mounted) setState(() => _biometricOn = true);
    } on PlatformException catch (e) {
      _toast('开启失败：${e.message ?? e.code}');
    }
  }

  /// 主密码解锁。
  Future<void> _unlockWithPassword() async {
    if (_inCooldown) {
      setState(() => _error = '输错次数过多，请 $_cooldownSecondsLeft 秒后再试');
      return;
    }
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
        // 记录一次失败；达到阈值后进入冷却，时间随次数翻倍（30 秒起，最长 5 分钟）。
        final until = await SecureStore.registerFailedAttempt();
        final attempts = await SecureStore.readFailedAttempts();
        if (!mounted) return;
        if (until != null) {
          setState(() {
            _busy = false;
            _lockUntil = until;
            _error = '主密码错误次数过多，请 $_cooldownSecondsLeft 秒后再试';
          });
          _startCooldownTicker();
        } else {
          final left = SecureStore.freeAttempts - attempts;
          setState(() {
            _busy = false;
            _error = left > 0
                ? '主密码错误，请重试（再错 $left 次需等待一段时间）'
                : '主密码错误，请重试';
          });
        }
        return;
      }
      await SecureStore.resetFailedAttempts();
      _cooldownTicker?.cancel();
      _lockUntil = null;
      Session.dbKey = dbKey;
      await vaultDatabase.open(dbKey);
      // 若开启过指纹，用主密码解锁后顺带刷新 Keystore 里保存的密钥。
      if (_biometricOn) {
        await SecureStore.saveDbKeyForBiometric(dbKey);
      }
      if (!mounted) return;
      _goToVault();
    } catch (e) {
      setState(() {
        _busy = false;
        _error = '解锁失败：$e';
      });
    }
  }

  /// 指纹/面容解锁：先通过系统身份验证，再读出保存的密钥解密密码库。
  /// [auto] 为 true 表示进入页面时自动弹出，用户取消不算错误。
  Future<void> _unlockWithBiometric({bool auto = false}) async {
    // 弹出系统验证前先收起键盘，避免键盘与指纹框叠加。
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ok = await _auth.authenticate(
        localizedReason: '验证身份以解锁密码库',
        options: const AuthenticationOptions(
          biometricOnly: false, // 允许用设备锁屏密码兜底
          stickyAuth: true,
        ),
      );
      if (!ok) {
        setState(() {
          _busy = false;
          if (!auto) _error = '身份验证未通过，可输入主密码解锁';
        });
        return;
      }
      final dbKey = await SecureStore.readDbKey();
      if (dbKey == null) {
        setState(() {
          _busy = false;
          _error = '未找到指纹解锁密钥，请用主密码解锁';
        });
        return;
      }
      // 指纹验证通过也算解锁成功，清掉输错冷却。
      await SecureStore.resetFailedAttempts();
      _cooldownTicker?.cancel();
      _lockUntil = null;
      Session.dbKey = dbKey;
      await vaultDatabase.open(dbKey);
      if (!mounted) return;
      _goToVault();
    } on PlatformException catch (e) {
      setState(() {
        _busy = false;
        if (!auto) _error = '生物识别出错：${e.message ?? e.code}';
      });
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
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
    final showBiometric = !isSetup && _biometricOn && _biometricAvailable;

    // 关键：屏下指纹的系统验证框会让系统上报底部占用（与键盘同一个 inset），
    // 且验证框关闭后部分机型不会复位，导致页面被顶起后卡住。
    // 这里只在输入框真正获得焦点（用户要打字、键盘将出现）时才让底部避让生效，
    // 其余时刻（包括弹出指纹框）一律按 0 处理，页面始终稳定居中。
    final keyboardVisible = _focus.hasFocus || _confirmFocus.hasFocus;
    final bottomInset =
        keyboardVisible ? MediaQuery.of(context).viewInsets.bottom : 0.0;

    return RzScaffold(
      header: false,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final minHeight = (constraints.maxHeight - bottomInset)
                .clamp(0.0, constraints.maxHeight)
                .toDouble();
            return SingleChildScrollView(
              padding: EdgeInsets.only(bottom: bottomInset),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: minHeight),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 品牌角标：朱砂「然」印 + 小字
                        RzReveal(
                          delayMs: 0,
                          child: Row(
                            children: [
                              const SealMark(text: '然', size: 34),
                              const SizedBox(width: 10),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '然之',
                                    style: AppTheme.serifText(
                                      16,
                                      letterSpacing: 2.4,
                                      height: 1.2,
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  const Text(
                                    '密码库 · PRIVATE VAULT',
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      letterSpacing: 1.4,
                                      color: AppTheme.muted,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 30),
                        // 中央线框「密」印：像信笺上盖了一半的印
                        RzReveal(
                          delayMs: 60,
                          child: Center(
                            child: Transform.rotate(
                              angle: -0.035,
                              child: Container(
                                width: 92,
                                height: 92,
                                decoration: BoxDecoration(
                                  color: AppTheme.surface,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: AppTheme.hairline,
                                    width: 1,
                                  ),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x121C1A17),
                                      offset: Offset(0, 3),
                                      blurRadius: 0,
                                    ),
                                  ],
                                ),
                                padding: const EdgeInsets.all(8),
                                child: Container(
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(3),
                                    border: Border.all(
                                      color: AppTheme.cinnabar,
                                      width: 1.4,
                                    ),
                                    color: AppTheme.cinnabarWash.withOpacity(0.5),
                                  ),
                                  child: Text(
                                    '密',
                                    style: AppTheme.serifText(
                                      40,
                                      color: AppTheme.cinnabar,
                                      letterSpacing: 0,
                                      height: 1.0,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 26),
                        RzReveal(
                          delayMs: 110,
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const SealDot(),
                                  const SizedBox(width: 6),
                                  Text(
                                    isSetup ? '首次使用 · 建立私钥' : '身份验证 · VERIFY',
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      letterSpacing: 1.7,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.muted,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                isSetup ? '设置主密码' : '解锁密码库',
                                textAlign: TextAlign.center,
                                style: AppTheme.serifText(
                                  30,
                                  letterSpacing: 2.2,
                                  height: 1.25,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                isSetup
                                    ? '主密码用于加密你的全部数据，忘记后无法找回。'
                                    : '请输入主密码，或使用指纹 / 面容解锁。',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppTheme.muted,
                                  height: 1.65,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 26),
                        RzReveal(
                          delayMs: 160,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (showBiometric) ...[
                                OutlinedButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _unlockWithBiometric(),
                                  icon: const Icon(Icons.fingerprint, size: 21),
                                  label: const Text('使用指纹 / 面容解锁'),
                                ),
                                const SizedBox(height: 18),
                                Row(
                                  children: [
                                    const Expanded(
                                      child: Divider(color: AppTheme.hairline),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10),
                                      child: Text(
                                        '或输入主密码',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          letterSpacing: 0.6,
                                          color: Colors.grey.shade600,
                                        ),
                                      ),
                                    ),
                                    const Expanded(
                                      child: Divider(color: AppTheme.hairline),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 18),
                              ],
                              TextField(
                                controller: _pwdController,
                                focusNode: _focus,
                                obscureText: _obscure,
                                enabled: !_inCooldown,
                                autofocus: !isSetup && !showBiometric,
                                keyboardType: TextInputType.visiblePassword,
                                decoration: InputDecoration(
                                  labelText:
                                      isSetup ? '设置主密码（至少 8 位）' : '主密码',
                                  prefixIcon: const Icon(Icons.lock_outline, size: 20),
                                  suffixIcon: IconButton(
                                    tooltip: _obscure ? '显示密码' : '隐藏密码',
                                    icon: Icon(
                                      _obscure
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                      size: 20,
                                    ),
                                    onPressed: () =>
                                        setState(() => _obscure = !_obscure),
                                  ),
                                ),
                                onSubmitted: (_) =>
                                    isSetup ? null : _unlockWithPassword(),
                              ),
                              if (isSetup) ...[
                                if (_pwdController.text.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  PasswordStrengthBar(
                                      password: _pwdController.text),
                                  const SizedBox(height: 4),
                                  const Text(
                                    '建议混合字母、数字和符号，长度 12 位以上更安全',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AppTheme.muted,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 16),
                                TextField(
                                  controller: _confirmController,
                                  focusNode: _confirmFocus,
                                  obscureText: _obscure,
                                  decoration: const InputDecoration(
                                    labelText: '再次确认主密码',
                                    prefixIcon: Icon(Icons.lock_outline, size: 20),
                                  ),
                                ),
                              ],
                              if (_error != null) ...[
                                const SizedBox(height: 14),
                                _errorBox(_error!),
                              ],
                              const SizedBox(height: 22),
                              _busy
                                  ? const Padding(
                                      padding: EdgeInsets.symmetric(vertical: 14),
                                      child: Center(
                                        child: SizedBox(
                                          width: 24,
                                          height: 24,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.2,
                                          ),
                                        ),
                                      ),
                                    )
                                  : ElevatedButton.icon(
                                      onPressed: (isSetup || !_inCooldown)
                                          ? (isSetup ? _setup : _unlockWithPassword)
                                          : null,
                                      icon: Icon(
                                        isSetup
                                            ? Icons.check_rounded
                                            : (_inCooldown
                                                ? Icons.timer_outlined
                                                : Icons.lock_open_rounded),
                                        size: 20,
                                      ),
                                      label: Text(
                                        isSetup
                                            ? '完成设置'
                                            : (_inCooldown
                                                ? '请等待 $_cooldownSecondsLeft 秒'
                                                : '解锁'),
                                      ),
                                    ),
                              if (isSetup) ...[
                                const SizedBox(height: 14),
                                const Text(
                                  '主密码只用于本机加解密与云端密文，不会上传到任何服务器。',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppTheme.muted,
                                    height: 1.5,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// 错误提示条：朱砂淡染底 + 深朱砂文字，比一行红字更醒目也更有秩序。
  Widget _errorBox(String message) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: AppTheme.cinnabarWash,
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: AppTheme.cinnabar.withOpacity(0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(Icons.error_outline_rounded,
                size: 16, color: AppTheme.cinnabarDeep),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: AppTheme.cinnabarDeep,
                fontSize: 12.5,
                height: 1.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
