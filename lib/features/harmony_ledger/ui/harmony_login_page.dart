import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/harmony_store.dart';
import 'harmony_widgets.dart';

/// 独立登录页（与「云端瞬间」一致）：配置服务地址后进入。
/// 记住上次登录邮箱：登录态失效或主动退出后，重新登录只需输入密码。
class HarmonyLoginPage extends StatefulWidget {
  final HarmonyStore store;
  final VoidCallback onDone;

  const HarmonyLoginPage({
    Key? key,
    required this.store,
    required this.onDone,
  }) : super(key: key);

  @override
  State<HarmonyLoginPage> createState() => _HarmonyLoginPageState();
}

class _HarmonyLoginPageState extends State<HarmonyLoginPage> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  final FocusNode _passwordFocus = FocusNode();

  bool _registerMode = false;
  bool _useRemembered = false;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final remembered = widget.store.rememberedEmail;
    if (remembered != null && remembered.isNotEmpty) {
      _emailCtrl.text = remembered;
      _useRemembered = true;
      // 已记住账号时自动聚焦密码框，打开页面即可直接输入。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _passwordFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() => _error = '请填写邮箱和密码');
      return;
    }
    if (_registerMode && _nameCtrl.text.trim().isEmpty) {
      setState(() => _error = '请填写姓名');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      if (_registerMode) {
        await widget.store.register(
          name: _nameCtrl.text,
          email: email,
          password: password,
        );
      } else {
        await widget.store.login(email: email, password: password);
      }
      if (mounted) widget.onDone();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _switchMode() {
    setState(() {
      _registerMode = !_registerMode;
      _error = null;
      if (_registerMode) {
        // 注册新账号时允许填写新邮箱。
        _useRemembered = false;
      } else {
        final remembered = widget.store.rememberedEmail;
        if (remembered != null && remembered.isNotEmpty) {
          _emailCtrl.text = remembered;
          _useRemembered = true;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final expired = widget.store.lastError?.contains('登录已过期') == true;
    return RzScaffold(
      title: _registerMode ? '注册账号' : '登录礼尚账本',
      eyebrow: 'HARMONY LEDGER',
      caption: widget.store.domain ?? '',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          RzSheet(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (expired && !_registerMode) ...[
                  const RzInfoNote(
                    text: '登录态已失效，请输入密码重新登录',
                    tone: RzNoteTone.warn,
                  ),
                  const SizedBox(height: 14),
                ] else if (_useRemembered && !_registerMode) ...[
                  const RzInfoNote(
                    text: '已记住上次登录的账号，输入密码即可进入',
                    tone: RzNoteTone.accent,
                  ),
                  const SizedBox(height: 14),
                ],
                if (_registerMode) ...[
                  HarmonyTextField(
                    controller: _nameCtrl,
                    label: '姓名',
                    hint: '如：张三',
                    maxLength: 30,
                  ),
                  const SizedBox(height: 12),
                ],
                if (_useRemembered && !_registerMode)
                  _RememberedAccount(
                    email: _emailCtrl.text,
                    onChange: () => setState(() {
                      _useRemembered = false;
                      _emailCtrl.clear();
                    }),
                  )
                else
                  HarmonyTextField(
                    controller: _emailCtrl,
                    label: '邮箱',
                    hint: 'user@example.com',
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                  ),
                const SizedBox(height: 12),
                HarmonyTextField(
                  controller: _passwordCtrl,
                  label: '密码',
                  hint: '请输入密码',
                  obscureText: true,
                  focusNode: _passwordFocus,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  RzInfoNote(text: _error!, tone: RzNoteTone.warn),
                ],
                const SizedBox(height: 18),
                HarmonyPrimaryButton(
                  label: _registerMode ? '注册并进入' : '登录',
                  icon: _registerMode
                      ? Icons.person_add_alt_1_rounded
                      : Icons.login_rounded,
                  loading: _submitting,
                  onPressed: _submit,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: TextButton(
              onPressed: _switchMode,
              child: Text(
                _registerMode ? '已有账号？去登录' : '还没有账号？去注册',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.primary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          const RzInfoNote(
            text: '登录凭据只存本机系统保险箱，数据只与你自己部署的礼尚服务交互。',
            tone: RzNoteTone.accent,
          ),
        ],
      ),
    );
  }
}

/// 已记住账号的只读展示：右侧「换账号」可清掉并重新输入。
class _RememberedAccount extends StatelessWidget {
  final String email;
  final VoidCallback onChange;

  const _RememberedAccount({
    Key? key,
    required this.email,
    required this.onChange,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Row(
        children: [
          Icon(Icons.mail_outline_rounded, size: 16, color: AppTheme.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '账号',
                  style: TextStyle(fontSize: 10, color: AppTheme.faint),
                ),
                const SizedBox(height: 1),
                Text(
                  email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.ink,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: onChange,
            child: Text(
              '换账号',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
