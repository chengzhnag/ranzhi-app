import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/dida_diary_store.dart';
import 'dida_diary_widgets.dart';

/// 管理锁登录页：输入部署时配置的 ADMIN_PASS，换取 7 天有效的 JWT。
class DidaDiaryLoginPage extends StatefulWidget {
  final VoidCallback onDone;

  const DidaDiaryLoginPage({Key? key, required this.onDone}) : super(key: key);

  @override
  State<DidaDiaryLoginPage> createState() => _DidaDiaryLoginPageState();
}

class _DidaDiaryLoginPageState extends State<DidaDiaryLoginPage> {
  final TextEditingController _password = TextEditingController();
  final FocusNode _focus = FocusNode();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_password.text.isEmpty) {
      setState(() => _error = '请输入管理密码');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    _focus.unfocus();
    try {
      await DidaDiaryStore.instance.login(_password.text);
      if (mounted) widget.onDone();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = DidaDiaryStore.instance;
    return RzScaffold(
      title: '管理锁',
      eyebrow: 'DIDA DIARY',
      caption: store.domain ?? '',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const RzInfoNote(
                  text: '管理密码是部署时配置的环境变量 ADMIN_PASS，用来保护整个日记服务。'
                      '登录后还需要输入时光锁密码才能查看日记。',
                  tone: RzNoteTone.accent,
                ),
                const SizedBox(height: 16),
                DidaTextField(
                  controller: _password,
                  focusNode: _focus,
                  label: '管理密码',
                  hint: '请输入管理密码',
                  obscure: true,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  RzInfoNote(text: _error!, tone: RzNoteTone.warn),
                ],
                const SizedBox(height: 18),
                DidaPrimaryButton(
                  label: '开启滴答之旅',
                  loading: _busy,
                  onPressed: _submit,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: TextButton.icon(
              onPressed: () => didaOpenExternalUrl(
                'https://github.com/chengzhnag/dida-diary',
              ),
              icon: Icon(Icons.menu_book_rounded,
                  size: 15, color: AppTheme.primary),
              label: Text(
                '忘记密码？查看部署说明',
                style: TextStyle(fontSize: 12, color: AppTheme.primary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
