import 'package:flutter/material.dart';

import '../../../core/utils/screen_guard.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/vault_entry.dart';
import '../data/vault_repository.dart';
import 'generator_page.dart';

/// 条目详情 / 编辑页：新增或修改一条密码记录。
class EntryEditorPage extends StatefulWidget {
  final VaultRepository repository;
  final VaultEntry? entry;

  const EntryEditorPage({
    Key? key,
    required this.repository,
    this.entry,
  }) : super(key: key);

  @override
  State<EntryEditorPage> createState() => _EntryEditorPageState();
}

class _EntryEditorPageState extends State<EntryEditorPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;
  late final TextEditingController _noteController;

  String _category = '其他';
  bool _showPassword = false;
  String? _passwordError;

  bool get _isEdit => widget.entry != null;

  /// 相比打开页面时是否有改动（返回时用来判断要不要弹"放弃修改"）。
  bool get _isDirty {
    final e = widget.entry;
    return _titleController.text != (e?.title ?? '') ||
        _usernameController.text != (e?.username ?? '') ||
        _passwordController.text != (e?.password ?? '') ||
        _noteController.text != (e?.note ?? '') ||
        _category != (e?.category ?? '其他');
  }

  Future<bool> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('放弃修改？'),
        content: const Text('当前填写的内容还没有保存，返回后将丢失。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('继续编辑'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              '放弃',
              style: TextStyle(color: AppTheme.cinnabarDeep),
            ),
          ),
        ],
      ),
    );
    return discard == true;
  }

  @override
  void initState() {
    super.initState();
    ScreenGuard.enable();
    final e = widget.entry;
    _titleController = TextEditingController(text: e?.title ?? '');
    _usernameController = TextEditingController(text: e?.username ?? '');
    _passwordController = TextEditingController(text: e?.password ?? '');
    _noteController = TextEditingController(text: e?.note ?? '');
    _category = e?.category ?? '其他';
  }

  @override
  void dispose() {
    _titleController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _openGenerator() async {
    final generated = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const GeneratorPage()),
    );
    if (generated != null && generated.isNotEmpty) {
      if (!mounted) return;
      setState(() {
        _passwordController.text = generated;
        _showPassword = true;
        _passwordError = null;
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('已填入生成的强密码')),
        );
    }
  }

  Future<void> _save() async {
    final valid = _formKey.currentState?.validate() ?? false;
    if (!valid) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    final entry = VaultEntry(
      id: widget.entry?.id,
      title: _titleController.text.trim(),
      username: _usernameController.text.trim(),
      password: _passwordController.text,
      category: _category,
      note: _noteController.text.trim(),
      createdAt: widget.entry?.createdAt ?? now,
      updatedAt: now,
    );

    if (_isEdit) {
      await widget.repository.update(entry);
    } else {
      await widget.repository.insert(entry);
    }
    if (!mounted) return;
    Navigator.of(context).pop('saved');
  }

  Future<void> _delete() async {
    final id = widget.entry?.id;
    if (id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除记录'),
        content: Text('确定删除「${widget.entry!.title}」吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              '删除',
              style: TextStyle(color: AppTheme.cinnabarDeep),
            ),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.repository.delete(id);
      if (!mounted) return;
      Navigator.of(context).pop('deleted');
    }
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      // 有未保存的改动时，返回前先确认，避免手滑丢失。
      onWillPop: () async {
        if (!_isDirty) return true;
        return _confirmDiscard();
      },
      child: RzScaffold(
        eyebrow: _isEdit ? '模块 01 · 编辑' : '模块 01 · 新增',
        title: _isEdit ? '编辑密码' : '新增密码',
        actions: [
          if (_isEdit)
            IconButton(
              tooltip: '删除',
              icon: const Icon(Icons.delete_outline),
              color: AppTheme.cinnabarDeep,
              onPressed: _delete,
            ),
        ],
        body: SafeArea(
          top: false,
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 32),
              children: [
                RzReveal(
                  delayMs: 0,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const RzSectionTitle(
                        index: '01',
                        title: '基本信息',
                        subtitle: '起一个一眼认得出的名字，并选择分类',
                      ),
                      TextFormField(
                        controller: _titleController,
                        decoration: const InputDecoration(
                          labelText: '标题 *',
                          hintText: '例如：微信、支付宝',
                          prefixIcon: Icon(Icons.title_rounded, size: 20),
                        ),
                        textInputAction: TextInputAction.next,
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? '请输入标题' : null,
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        value: _category,
                        decoration: const InputDecoration(
                          labelText: '分类',
                          prefixIcon: Icon(Icons.sell_outlined, size: 20),
                        ),
                        dropdownColor: AppTheme.surface,
                        icon: const Icon(Icons.expand_more_rounded),
                        items: kCategories
                            .map((c) => DropdownMenuItem(
                                  value: c,
                                  child: Text(
                                    c,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      color: AppTheme.ink,
                                    ),
                                  ),
                                ))
                            .toList(),
                        onChanged: (v) => setState(() => _category = v ?? '其他'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                RzReveal(
                  delayMs: 70,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const RzSectionTitle(
                        index: '02',
                        title: '凭据',
                        subtitle: '登录账号与密码；密码可用生成器随机生成',
                      ),
                      TextFormField(
                        controller: _usernameController,
                        decoration: const InputDecoration(
                          labelText: '账号',
                          hintText: '手机号 / 邮箱 / 用户名',
                          prefixIcon: Icon(Icons.person_outline, size: 20),
                        ),
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _passwordController,
                        obscureText: !_showPassword,
                        style: const TextStyle(
                          fontFamily: AppTheme.mono,
                          fontSize: 14.5,
                          letterSpacing: 0.6,
                          color: AppTheme.ink,
                        ),
                        decoration: InputDecoration(
                          labelText: '密码 *',
                          prefixIcon: const Icon(Icons.key_outlined, size: 20),
                          errorText: _passwordError,
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: _showPassword ? '隐藏密码' : '显示密码',
                                icon: Icon(
                                  _showPassword
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                  size: 20,
                                ),
                                onPressed: () => setState(
                                    () => _showPassword = !_showPassword),
                              ),
                              IconButton(
                                tooltip: '生成强密码',
                                icon: const Icon(Icons.casino_outlined, size: 20),
                                onPressed: _openGenerator,
                              ),
                            ],
                          ),
                        ),
                        validator: (v) =>
                            (v == null || v.isEmpty) ? '请输入密码' : null,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                RzReveal(
                  delayMs: 130,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const RzSectionTitle(
                        index: '03',
                        title: '备注',
                        subtitle: '安全问题、绑定信息等（可选）',
                      ),
                      TextFormField(
                        controller: _noteController,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: '备注',
                          hintText: '例如：密保邮箱、绑定的手机号…',
                          alignLabelWithHint: true,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 30),
                RzReveal(
                  delayMs: 180,
                  child: ElevatedButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.check_rounded, size: 20),
                    label: Text(_isEdit ? '保存修改' : '保存到密码库'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
