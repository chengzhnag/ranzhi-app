import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/dida_diary_api.dart';
import '../data/dida_diary_store.dart';
import 'dida_diary_widgets.dart';

/// 时光锁页：输入部署时配置的 DIARY_PASS 解锁日记列表。
/// 解锁状态只在本次会话有效，退出登录或重开 App 后需重新验证。
class DidaDiaryVerifyPage extends StatefulWidget {
  final VoidCallback onDone;
  final VoidCallback onLogout;

  const DidaDiaryVerifyPage({
    Key? key,
    required this.onDone,
    required this.onLogout,
  }) : super(key: key);

  @override
  State<DidaDiaryVerifyPage> createState() => _DidaDiaryVerifyPageState();
}

class _DidaDiaryVerifyPageState extends State<DidaDiaryVerifyPage> {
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
      setState(() => _error = '请输入时光锁密码');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    _focus.unfocus();
    try {
      await DidaDiaryStore.instance.verifyList(_password.text);
      if (mounted) widget.onDone();
    } on DidaDiaryApiException catch (e) {
      if (e.isUnauthorized) {
        widget.onLogout();
      } else if (mounted) {
        setState(() => _error = e.toString());
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      title: '时光锁',
      eyebrow: 'DIDA DIARY',
      caption: '这段记忆已被封存，请输入密码开启',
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
                  text: '时光锁密码是部署时配置的环境变量 DIARY_PASS，'
                      '与管理密码不同，专门用来保护日记内容。',
                  tone: RzNoteTone.accent,
                ),
                const SizedBox(height: 16),
                DidaTextField(
                  controller: _password,
                  focusNode: _focus,
                  label: '访问密码',
                  hint: '请输入时光锁密码',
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
                  label: '解锁时光',
                  loading: _busy,
                  onPressed: _submit,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: TextButton.icon(
              onPressed: widget.onLogout,
              icon: Icon(Icons.arrow_back_rounded,
                  size: 15, color: AppTheme.muted),
              label: Text(
                '退出管理锁，重新登录',
                style: TextStyle(fontSize: 12, color: AppTheme.muted),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
