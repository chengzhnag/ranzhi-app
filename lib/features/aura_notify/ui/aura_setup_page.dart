import 'package:flutter/material.dart';

import '../../../shared/widgets/rz_ui.dart';
import '../data/aura_api.dart';
import '../data/aura_store.dart';
import 'aura_widgets.dart';

/// 首次进入模块：介绍开源项目 + 只填服务地址，与「云端瞬间」保持一致。
/// 连接成功后由 AuraHomePage 切到独立的 AuraLoginPage。
class AuraSetupPage extends StatefulWidget {
  final AuraStore store;
  final VoidCallback onDone;

  const AuraSetupPage({
    Key? key,
    required this.store,
    required this.onDone,
  }) : super(key: key);

  @override
  State<AuraSetupPage> createState() => _AuraSetupPageState();
}

class _AuraSetupPageState extends State<AuraSetupPage> {
  final TextEditingController _domainCtrl = TextEditingController();
  bool _testing = false;
  bool _busy = false;
  String? _error;
  String? _ok;

  @override
  void initState() {
    super.initState();
    if (widget.store.domain != null) _domainCtrl.text = widget.store.domain!;
  }

  @override
  void dispose() {
    _domainCtrl.dispose();
    super.dispose();
  }

  /// 只探测不保存，方便用户确认部署地址是否正确。
  Future<void> _test() async {
    final text = _domainCtrl.text.trim();
    if (text.isEmpty) {
      setState(() => _error = '请先填写你部署的 Aura Notify 服务地址');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _testing = true;
      _error = null;
      _ok = null;
    });
    AuraApi? api;
    try {
      final normalized = AuraApi.normalizeBaseUrl(text);
      api = AuraStore.apiFactory != null
          ? AuraStore.apiFactory!(normalized, '')
          : AuraApi(baseUrl: normalized);
      await api.probe();
      if (mounted) setState(() => _ok = '连接成功，点「连接并继续」进入登录');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      api?.close();
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _connect() async {
    final text = _domainCtrl.text.trim();
    if (text.isEmpty) {
      setState(() => _error = '请先填写你部署的 Aura Notify 服务地址');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _ok = null;
    });
    try {
      await widget.store.configure(text);
      if (mounted) widget.onDone();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      title: 'Aura Notify',
      eyebrow: 'AURA NOTIFY',
      caption: '连接你自己部署的通知中心',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          const AuraProjectInfoCard(),
          const SizedBox(height: 18),
          AuraTextField(
            controller: _domainCtrl,
            label: '你的服务域名',
            hint: 'https://aura.example.com',
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _connect(),
          ),
          const SizedBox(height: 10),
          const RzInfoNote(
            text: '只填域名即可，不用带 /api 结尾。首次部署请先访问服务上的 '
                '/api/init 初始化数据库表。所有任务与渠道数据都只存在你自己的服务里。',
            tone: RzNoteTone.accent,
          ),
          if (_ok != null) ...[
            const SizedBox(height: 10),
            RzInfoNote(text: _ok!, tone: RzNoteTone.success),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            RzInfoNote(text: _error!, tone: RzNoteTone.warn),
          ],
          const SizedBox(height: 16),
          AuraPrimaryButton(
            label: '连接并继续',
            icon: Icons.arrow_forward_rounded,
            loading: _busy,
            onPressed: _busy || _testing ? null : _connect,
          ),
          const SizedBox(height: 10),
          AuraSecondaryButton(
            label: '测试连接',
            icon: Icons.wifi_tethering_rounded,
            fullWidth: true,
            loading: _testing,
            onPressed: _busy || _testing ? null : _test,
          ),
        ],
      ),
    );
  }
}
