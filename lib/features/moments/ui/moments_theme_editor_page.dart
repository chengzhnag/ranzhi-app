import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/moment_models.dart';
import '../data/moments_store.dart';
import 'moments_theme_page.dart';

/// 新建主题 / 重命名主题。
/// 新建成功后直接进入主题时间轴，并自动拉起相机拍第一张。
class MomentThemeEditorPage extends StatefulWidget {
  final MomentTheme? theme;

  const MomentThemeEditorPage({Key? key, this.theme}) : super(key: key);

  @override
  State<MomentThemeEditorPage> createState() => _MomentThemeEditorPageState();
}

class _MomentThemeEditorPageState extends State<MomentThemeEditorPage> {
  final MomentsStore _store = MomentsStore.instance;
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  bool _busy = false;

  bool get _isEdit => widget.theme != null;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.theme?.name ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    final name = _nameController.text.trim();
    setState(() => _busy = true);
    try {
      if (_isEdit) {
        await _store.renameTheme(widget.theme!.id, name);
        if (!mounted) return;
        Navigator.of(context).pop('saved');
      } else {
        final theme = await _store.createTheme(name);
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => MomentsThemePage(
              themeId: theme.id,
              openCameraOnStart: true,
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _showError('保存失败：$e');
    }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '时光记 · 主题',
      title: _isEdit ? '重命名主题' : '新建主题',
      caption: _isEdit
          ? '名称修改后立即生效，记录和照片不受影响'
          : '给这段长期记录起个名字，第一张照片会成为封面',
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
          children: [
            const RzReveal(
              delayMs: 0,
              child: RzSectionTitle(
                title: '主题名称',
                subtitle: '例如：阳台月季、豆豆、小院的无花果',
              ),
            ),
            RzReveal(
              delayMs: 40,
              child: TextFormField(
                controller: _nameController,
                autofocus: true,
                maxLength: 20,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                decoration: const InputDecoration(
                  labelText: '名称 *',
                  hintText: '想长期记录什么变化？',
                  prefixIcon: Icon(Icons.label_outline_rounded, size: 18),
                  counterText: '',
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return '请输入主题名称';
                  if (v.trim().length > 20) return '名称最多 20 个字';
                  return null;
                },
              ),
            ),
            const SizedBox(height: 18),
            if (!_isEdit)
              const RzReveal(
                delayMs: 80,
                child: RzInfoNote(
                  tone: RzNoteTone.accent,
                  text: '之后拍的照片只保存到然之的私有目录，不会进入手机图库，也不会出现在微信选图里。想留存时可以在主题内导出 ZIP 或备份到 WebDAV。',
                ),
              ),
            const SizedBox(height: 22),
            RzReveal(
              delayMs: 120,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _busy ? null : _submit,
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      )
                    : Icon(
                        _isEdit
                            ? Icons.check_rounded
                            : Icons.photo_camera_outlined,
                        size: 18,
                      ),
                label: Text(
                  _busy
                      ? '保存中…'
                      : (_isEdit ? '保存名称' : '创建并去拍第一张'),
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (!_isEdit)
              Center(
                child: Text(
                  '创建后会打开内置相机，也可以先返回首页',
                  style: TextStyle(fontSize: 11, color: AppTheme.faint),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
