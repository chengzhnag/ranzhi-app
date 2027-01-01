import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../../sync/data/webdav_account.dart';
import '../../sync/data/webdav_client.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 新增/编辑一个全局 WebDAV 服务器配置。
class WebDavEditPage extends StatefulWidget {
  final WebDavAccount? account;
  const WebDavEditPage({Key? key, this.account}) : super(key: key);

  @override
  State<WebDavEditPage> createState() => _WebDavEditPageState();
}

class _WebDavEditPageState extends State<WebDavEditPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _serverCtrl;
  late final TextEditingController _userCtrl;
  late final TextEditingController _passwordCtrl;
  late final TextEditingController _baseCtrl;

  bool _busy = false;
  String? _status;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    final a = widget.account;
    _nameCtrl = TextEditingController(text: a?.name ?? '');
    _serverCtrl = TextEditingController(text: a?.serverUrl ?? '');
    _userCtrl = TextEditingController(text: a?.username ?? '');
    _passwordCtrl = TextEditingController(text: a?.password ?? '');
    _baseCtrl = TextEditingController(text: a?.basePath ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _serverCtrl.dispose();
    _userCtrl.dispose();
    _passwordCtrl.dispose();
    _baseCtrl.dispose();
    super.dispose();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  WebDavAccount _buildAccount() {
    final existing = widget.account;
    return WebDavAccount(
      id: existing?.id ?? 'wdav_${DateTime.now().millisecondsSinceEpoch}',
      name: _nameCtrl.text.trim(),
      serverUrl: _serverCtrl.text.trim(),
      username: _userCtrl.text.trim(),
      password: _passwordCtrl.text,
      basePath: _baseCtrl.text.trim(),
    );
  }

  Future<void> _test() async {
    if (_busy) return;
    final acc = _buildAccount();
    if (!acc.isValid) {
      _toast('请先填写服务器地址、账号和密码');
      return;
    }
    setState(() {
      _busy = true;
      _status = '正在测试连接…';
    });
    final client = WebDavClient(
      baseUrl: acc.serverUrl,
      username: acc.username,
      password: acc.password,
    );
    String message;
    try {
      await client.testConnection();
      message = '连接成功';
    } on WebDavException catch (e) {
      message = e.message;
    } on SocketException catch (e) {
      message = '网络连接失败（${e.osError?.message ?? e.message}）：请检查网络及服务器地址/端口';
    } on HandshakeException {
      message = 'HTTPS 证书握手失败：请检查地址协议（http/https）是否正确';
    } on FormatException {
      message = '服务器地址格式不正确，请填写完整地址（含 http:// 或 https://）';
    } catch (e) {
      message = '连接失败：$e';
    } finally {
      client.close();
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = message;
    });
    _toast(message);
  }

  Future<void> _save() async {
    if (_busy) return;
    final acc = _buildAccount();
    if (!acc.isValid) {
      _toast('请填写完整的服务器地址、账号和密码');
      return;
    }
    if (acc.serverUrl.toLowerCase().startsWith('http://') ||
        acc.serverUrl.toLowerCase().startsWith('https://')) {
      // 地址格式正确
    } else {
      _toast('服务器地址需以 http:// 或 https:// 开头');
      return;
    }
    setState(() => _busy = true);
    try {
      await SecureStore.upsertWebDavAccount(acc);
      if (!mounted) return;
      _toast('已保存');
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast('保存失败：$e');
    }
  }

  Future<void> _delete() async {
    if (_busy) return;
    final acc = widget.account;
    if (acc == null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: const Text('删除这个 WebDAV 配置？'),
        content: const Text('只删除本机保存的服务器和账号信息，不会删除云端文件。若密码库正在使用它，密码库同步会变为未配置。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(primary: AppTheme.error),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    setState(() => _busy = true);
    try {
      await SecureStore.deleteWebDavAccount(acc.id);
      if (!mounted) return;
      _toast('已删除');
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast('删除失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.account != null;
    return RzScaffold(
      eyebrow: '全局 · WEBDAV',
      title: isEdit ? '编辑 WebDAV' : '添加 WebDAV',
      actions: [
        if (isEdit)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: RzHeaderButton(
              tooltip: '删除',
              icon: Icons.delete_outline_rounded,
              color: _busy ? AppTheme.faint : AppTheme.error,
              onTap: _busy ? null : _delete,
            ),
          ),
      ],
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RzReveal(
              delayMs: 0,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      labelText: '名称（便于识别）',
                      hintText: '如：坚果云 / 家里 NAS',
                      prefixIcon: Icon(Icons.label_outline, size: 18),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _serverCtrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'WebDAV 服务器地址',
                      hintText: 'https://dav.jianguoyun.com/dav/',
                      prefixIcon: Icon(Icons.cloud_outlined, size: 18),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _baseCtrl,
                    decoration: const InputDecoration(
                      labelText: '全局根目录（可选）',
                      hintText: '如 mytools，留空则用服务器根目录',
                      prefixIcon: Icon(Icons.home_outlined, size: 18),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _userCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: '账号',
                      hintText: '邮箱或用户名',
                      prefixIcon: Icon(Icons.person_outline, size: 18),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _passwordCtrl,
                    obscureText: _obscure,
                    decoration: InputDecoration(
                      labelText: '密码 / 应用密码',
                      hintText: '坚果云等请填“应用密码”',
                      prefixIcon: const Icon(Icons.key_outlined, size: 18),
                      suffixIcon: IconButton(
                        tooltip: _obscure ? '显示密码' : '隐藏密码',
                        icon: Icon(
                          _obscure
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          size: 18,
                        ),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1.5),
                        child: Icon(Icons.lock_outline,
                            size: 12, color: AppTheme.faint),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          '密码只保存在本机系统保险箱，不会上传；各模块会在此基础上再追加自己的同步目录。',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppTheme.muted,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            RzReveal(
              delayMs: 50,
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.wifi_find, size: 17),
                      label: const Text('测试连接'),
                      onPressed: _busy ? null : _test,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: const Text('保存'),
                      onPressed: _busy ? null : _save,
                    ),
                  ),
                ],
              ),
            ),
            if (_busy) ...[
              const SizedBox(height: 16),
              const Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ],
            if (_status != null) ...[
              const SizedBox(height: 12),
              RzInfoNote(text: _status!),
            ],
          ],
        ),
      ),
    );
  }
}
