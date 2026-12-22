import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/moments_cloud_store.dart';
import 'moments_cloud_widgets.dart';

/// 登录页：账号密码登录；首次部署可初始化固定管理员 admin。
class MomentsCloudLoginPage extends StatefulWidget {
  final VoidCallback onDone;

  const MomentsCloudLoginPage({Key? key, required this.onDone})
      : super(key: key);

  @override
  State<MomentsCloudLoginPage> createState() => _MomentsCloudLoginPageState();
}

class _MomentsCloudLoginPageState extends State<MomentsCloudLoginPage> {
  final TextEditingController _account = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _initPassword = TextEditingController();
  final TextEditingController _initSecret = TextEditingController();
  bool _initMode = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _account.dispose();
    _password.dispose();
    _initPassword.dispose();
    _initSecret.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_initMode) {
      if (_initPassword.text.length < 6) {
        setState(() => _error = '管理员密码至少 6 位');
        return;
      }
      if (_initSecret.text.trim().isEmpty) {
        setState(() => _error = '请填写部署时设置的初始化密钥');
        return;
      }
    } else if (_account.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = '请输入账号和密码');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final store = MomentsCloudStore.instance;
      if (_initMode) {
        await store.initAdmin(_initPassword.text, _initSecret.text.trim());
      } else {
        await store.login(_account.text.trim(), _password.text);
      }
      if (mounted) widget.onDone();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = MomentsCloudStore.instance;
    return RzScaffold(
      title: _initMode ? '初始化管理员' : '登录你的瞬间',
      eyebrow: 'CLOUD MOMENTS',
      caption: store.domain ?? '',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!_initMode) ...[
                  MomentsTextField(
                    controller: _account,
                    label: '账号',
                    hint: '服务分配的账号',
                    keyboardType: TextInputType.text,
                  ),
                  const SizedBox(height: 14),
                  MomentsTextField(
                    controller: _password,
                    label: '密码',
                    hint: '输入密码',
                    obscure: true,
                  ),
                ] else ...[
                  const RzInfoNote(
                    text: '管理员账号固定为 admin，初始化密钥来自部署时配置的 ADMIN_INIT_SECRET。'
                        '只需初始化一次，之后正常登录即可。',
                    tone: RzNoteTone.accent,
                  ),
                  const SizedBox(height: 14),
                  MomentsTextField(
                    controller: _initPassword,
                    label: '管理员密码',
                    hint: '至少 6 位',
                    obscure: true,
                  ),
                  const SizedBox(height: 14),
                  MomentsTextField(
                    controller: _initSecret,
                    label: '初始化密钥',
                    hint: '部署时填写的 ADMIN_INIT_SECRET',
                    obscure: true,
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  RzInfoNote(text: _error!, tone: RzNoteTone.warn),
                ],
                const SizedBox(height: 18),
                MomentsPrimaryButton(
                  label: _initMode ? '初始化并登录' : '登录',
                  loading: _busy,
                  onPressed: _submit,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: TextButton(
              onPressed: () => setState(() {
                _initMode = !_initMode;
                _error = null;
              }),
              child: Text(
                _initMode ? '已有账号？返回登录' : '首次使用？初始化管理员',
                style: TextStyle(fontSize: 12.5, color: AppTheme.primary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
