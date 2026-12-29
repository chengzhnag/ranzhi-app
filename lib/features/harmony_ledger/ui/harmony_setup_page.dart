import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/harmony_store.dart';
import 'harmony_widgets.dart';

/// 连接与登录页（首次进入 / 退出登录后 / 点设置重新配置）。
/// 服务地址 + 健康检查 + 邮箱密码登录/注册在同一页完成，
/// 与「滴答日记」的接入体验保持一致。
class HarmonySetupPage extends StatefulWidget {
  final HarmonyStore store;
  final VoidCallback onDone;

  const HarmonySetupPage({
    Key? key,
    required this.store,
    required this.onDone,
  }) : super(key: key);

  @override
  State<HarmonySetupPage> createState() => _HarmonySetupPageState();
}

class _HarmonySetupPageState extends State<HarmonySetupPage> {
  final TextEditingController _domainCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();

  bool _registerMode = false;
  bool _probing = false;
  bool _submitting = false;
  String? _probeNote;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.store.domain != null) _domainCtrl.text = widget.store.domain!;
  }

  @override
  void dispose() {
    _domainCtrl.dispose();
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _probe() async {
    final text = _domainCtrl.text.trim();
    if (text.isEmpty) {
      setState(() => _error = '请先填写礼尚服务地址');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _probing = true;
      _error = null;
      _probeNote = null;
    });
    try {
      await widget.store.configure(text);
      if (mounted) {
        setState(() => _probeNote = '连接成功，服务在线');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _probing = false);
    }
  }

  Future<void> _submit() async {
    final domain = _domainCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    if (domain.isEmpty) {
      setState(() => _error = '请先填写礼尚服务地址');
      return;
    }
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
      // 若地址有改动或尚未通过健康检查，先探测并保存；否则沿用已保存地址。
      if (!widget.store.configured || widget.store.domain != domain) {
        await widget.store.configure(domain);
      }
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

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      title: '礼尚账本',
      eyebrow: 'HARMONY LEDGER',
      caption: '连接你自己部署的礼尚服务，记下每一份人情',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          const HarmonyProjectInfoCard(),
          const SizedBox(height: 18),
          const RzSectionTitle(
            title: '连接服务',
            subtitle: '只填域名即可，不用带 /api 结尾',
          ),
          const SizedBox(height: 8),
          HarmonyTextField(
            controller: _domainCtrl,
            label: '服务地址',
            hint: 'https://ledge.example.com',
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _probe(),
          ),
          const SizedBox(height: 10),
          HarmonySecondaryButton(
            label: '测试连接',
            icon: Icons.wifi_tethering_rounded,
            loading: _probing,
            onPressed: _submitting ? null : _probe,
          ),
          if (_probeNote != null) ...[
            const SizedBox(height: 10),
            RzInfoNote(text: _probeNote!, tone: RzNoteTone.success),
          ],
          const SizedBox(height: 18),
          RzSectionTitle(
            title: _registerMode ? '注册新账号' : '登录账号',
            subtitle: _registerMode
                ? '注册后会自动创建一个默认家庭'
                : '使用部署时注册的邮箱与密码',
          ),
          const SizedBox(height: 8),
          if (_registerMode) ...[
            HarmonyTextField(
              controller: _nameCtrl,
              label: '姓名',
              hint: '如：张三',
              maxLength: 30,
            ),
            const SizedBox(height: 12),
          ],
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
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            RzInfoNote(text: _error!, tone: RzNoteTone.warn),
          ],
          const SizedBox(height: 16),
          HarmonyPrimaryButton(
            label: _registerMode ? '注册并进入' : '登录',
            icon: _registerMode ? Icons.person_add_alt_1_rounded : Icons.login_rounded,
            loading: _submitting,
            onPressed: _submit,
          ),
          const SizedBox(height: 10),
          Center(
            child: TextButton(
              onPressed: () => setState(() {
                _registerMode = !_registerMode;
                _error = null;
              }),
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
          const SizedBox(height: 14),
          const RzInfoNote(
            text: '数据保存在你自己部署的礼尚服务上；服务地址与登录凭据只存本机安全存储，'
                '不会上传到第三方。',
            tone: RzNoteTone.accent,
          ),
        ],
      ),
    );
  }
}
