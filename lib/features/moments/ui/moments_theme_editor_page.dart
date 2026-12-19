import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/moment_models.dart';
import '../data/moments_native.dart';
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
  late final TextEditingController _descController;
  bool _busy = false;

  bool get _isEdit => widget.theme != null;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.theme?.name ?? '');
    _descController =
        TextEditingController(text: widget.theme?.description ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    final name = _nameController.text.trim();
    final description = _descController.text.trim();
    setState(() => _busy = true);
    try {
      if (_isEdit) {
        await _store.renameTheme(widget.theme!.id, name, description: description);
        final updated = _store.themeById(widget.theme!.id);
        if (updated != null && updated.reminder != null) {
          try {
            // 名称改了之后同步刷新已设提醒的标题与文案。
            await MomentsNative.applyThemeReminder(updated);
          } catch (_) {
            // 提醒刷新失败不影响主题保存，下次设置提醒时会更新。
          }
        }
        if (!mounted) return;
        Navigator.of(context).pop('saved');
      } else {
        final theme = await _store.createTheme(name, description: description);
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
      title: _isEdit ? '编辑主题' : '新建主题',
      caption: _isEdit
          ? '名称和描述修改后立即生效，记录和照片不受影响'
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
            const RzReveal(
              delayMs: 70,
              child: RzSectionTitle(
                title: '主题描述（可选）',
                subtitle: '写一句这个主题想记录什么，会显示在主题页顶部',
              ),
            ),
            RzReveal(
              delayMs: 90,
              child: TextFormField(
                controller: _descController,
                maxLength: 40,
                maxLines: 2,
                minLines: 1,
                textInputAction: TextInputAction.newline,
                decoration: const InputDecoration(
                  labelText: '描述（可不填）',
                  hintText: '例如：看看它每天有没有长大',
                  prefixIcon: Icon(Icons.notes_rounded, size: 18),
                  counterText: '',
                ),
                validator: (v) {
                  if (v != null && v.trim().length > 40) return '描述最多 40 个字';
                  return null;
                },
              ),
            ),
            const SizedBox(height: 18),
            if (!_isEdit)
              const RzReveal(
                delayMs: 110,
                child: RzInfoNote(
                  tone: RzNoteTone.accent,
                  text: '之后拍的照片只保存到然之的私有目录，不会进入手机图库，也不会出现在微信选图里。想留存时可以在主题内导出 ZIP 或备份到 WebDAV。',
                ),
              ),
            const SizedBox(height: 22),
            RzReveal(
              delayMs: 140,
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
                      : (_isEdit ? '保存修改' : '创建并去拍第一张'),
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
