import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/dida_diary_store.dart';
import 'dida_diary_widgets.dart';

/// 首次进入模块：填自己部署的域名 + 展示开源项目信息。
class DidaDiarySetupPage extends StatefulWidget {
  final VoidCallback onDone;

  const DidaDiarySetupPage({Key? key, required this.onDone}) : super(key: key);

  @override
  State<DidaDiarySetupPage> createState() => _DidaDiarySetupPageState();
}

class _DidaDiarySetupPageState extends State<DidaDiarySetupPage> {
  final TextEditingController _domainController = TextEditingController();
  final FocusNode _focus = FocusNode();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final domain = DidaDiaryStore.instance.domain;
    if (domain != null) _domainController.text = domain;
  }

  @override
  void dispose() {
    _domainController.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final text = _domainController.text.trim();
    if (text.isEmpty) {
      setState(() => _error = '请先填写你部署的域名');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    _focus.unfocus();
    try {
      await DidaDiaryStore.instance.configure(text);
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
      title: '滴答日记',
      eyebrow: 'DIDA DIARY',
      caption: '连接你自己部署的 dida-diary 服务',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          const DidaProjectInfoCard(),
          const SizedBox(height: 18),
          DidaTextField(
            controller: _domainController,
            focusNode: _focus,
            label: '你的服务域名',
            hint: 'https://your-worker.example.com',
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _connect(),
          ),
          const SizedBox(height: 10),
          const RzInfoNote(
            text: '只填 Cloudflare Worker 域名，不要带 /api 结尾。模块不会把数据上传到第三方，'
                '所有日记都留在你自己的服务里。',
            tone: RzNoteTone.accent,
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            RzInfoNote(text: _error!, tone: RzNoteTone.warn),
          ],
          const SizedBox(height: 16),
          DidaPrimaryButton(
            label: '连接并继续',
            loading: _busy,
            onPressed: _connect,
          ),
          const SizedBox(height: 12),
          Center(
            child: TextButton.icon(
              onPressed: () {
                didaOpenExternalUrl(
                  'https://github.com/chengzhnag/dida-diary#%F0%9F%9A%80-%E9%83%A8%E7%BD%B2%E6%8C%87%E5%8D%97',
                );
              },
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
