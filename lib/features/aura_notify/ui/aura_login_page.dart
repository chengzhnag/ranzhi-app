import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/aura_store.dart';
import 'aura_widgets.dart';

/// 独立管理员密码登录页：服务地址配置完成后进入。
/// 管理员密码不落盘；登录成功后 7 天 JWT 存系统保险箱，失效后回到这里重新输入。
class AuraLoginPage extends StatefulWidget {
  final AuraStore store;
  final VoidCallback onDone;

  const AuraLoginPage({
    Key? key,
    required this.store,
    required this.onDone,
  }) : super(key: key);

  @override
  State<AuraLoginPage> createState() => _AuraLoginPageState();
}

class _AuraLoginPageState extends State<AuraLoginPage> {
  final TextEditingController _passwordCtrl = TextEditingController();
  final FocusNode _passwordFocus = FocusNode();
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _passwordFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _passwordCtrl.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final password = _passwordCtrl.text;
    if (password.isEmpty) {
      setState(() => _error = '请输入管理员密码');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.store.login(password: password);
      if (mounted) widget.onDone();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final expired = widget.store.lastError?.contains('登录已过期') == true;
    return RzScaffold(
      title: '登录 Aura Notify',
      eyebrow: 'AURA NOTIFY',
      caption: widget.store.domain ?? '',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          RzSheet(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (expired) ...[
                  const RzInfoNote(
                    text: '登录态已失效，请输入管理员密码重新登录',
                    tone: RzNoteTone.warn,
                  ),
                  const SizedBox(height: 14),
                ],
                AuraTextField(
                  controller: _passwordCtrl,
                  label: '管理员密码',
                  hint: '部署时设置的 PASSWORD',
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
                AuraPrimaryButton(
                  label: '登录',
                  icon: Icons.login_rounded,
                  loading: _submitting,
                  onPressed: _submit,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: TextButton(
              onPressed: () async {
                await widget.store.clearDomain();
                if (mounted) widget.onDone();
              },
              child: Text(
                '换一个服务地址',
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
            text: '登录令牌只存本机系统保险箱，有效期 7 天；密码本身不会保存，'
                '所有操作只与你自己的 Aura Notify 服务交互。',
            tone: RzNoteTone.accent,
          ),
        ],
      ),
    );
  }
}
