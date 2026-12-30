import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/harmony_store.dart';
import 'harmony_widgets.dart';

/// 首次进入模块：介绍开源项目 + 只填服务地址，与「云端瞬间」保持一致。
/// 连接成功后由 HarmonyHomePage 切到独立的 HarmonyLoginPage。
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
  final FocusNode _focus = FocusNode();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.store.domain != null) _domainCtrl.text = widget.store.domain!;
  }

  @override
  void dispose() {
    _domainCtrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final text = _domainCtrl.text.trim();
    if (text.isEmpty) {
      setState(() => _error = '请先填写你部署的礼尚服务地址');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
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
      title: '礼尚账本',
      eyebrow: 'HARMONY LEDGER',
      caption: '连接你自己部署的礼尚服务',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          const HarmonyProjectInfoCard(),
          const SizedBox(height: 18),
          HarmonyTextField(
            controller: _domainCtrl,
            label: '你的服务域名',
            hint: 'https://ledge.example.com',
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _connect(),
          ),
          const SizedBox(height: 10),
          const RzInfoNote(
            text: '只填域名即可，不用带 /api 结尾。模块不会把数据上传到第三方，'
                '所有内容都留在你自己的服务里。',
            tone: RzNoteTone.accent,
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            RzInfoNote(text: _error!, tone: RzNoteTone.warn),
          ],
          const SizedBox(height: 16),
          HarmonyPrimaryButton(
            label: '连接并继续',
            icon: Icons.arrow_forward_rounded,
            loading: _busy,
            onPressed: _connect,
          ),
          const SizedBox(height: 12),
          Center(
            child: TextButton.icon(
              onPressed: () => harmonyOpenUrl(
                'https://github.com/chengzhnag/harmony-ledger-workers',
              ),
              icon: Icon(Icons.menu_book_rounded,
                  size: 15, color: AppTheme.primary),
              label: Text(
                '还没有部署？查看完整部署教程',
                style: TextStyle(fontSize: 12, color: AppTheme.primary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
