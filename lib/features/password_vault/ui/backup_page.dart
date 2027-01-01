import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/storage/backup_format.dart';
import '../../../core/storage/secure_store.dart';
import '../../../core/storage/session.dart';
import '../../../core/storage/vault_database.dart';
import '../../../core/utils/app_lock_watcher.dart';
import '../../../core/utils/backup_io.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 加密备份页：把密码库密文导出为 .rzbak 文件，或从备份文件恢复。
/// 备份本身用主密码加密，文件落在哪都只是密文，没有主密码打不开。
class BackupPage extends StatefulWidget {
  const BackupPage({Key? key}) : super(key: key);

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  bool _busy = false;
  String? _status;

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
      );
  }

  String _stamp() {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}';
  }

  /// 导出：读取本地密文文件 → 让用户选择保存位置 → 写入。
  Future<void> _export() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final raw = await vaultDatabase.readRawBytes();
      if (raw == null || raw.isEmpty) {
        _toast('密码库还没有数据，先添加一条记录再导出');
        return;
      }
      final salt = await SecureStore.readSalt();
      if (salt == null) {
        _toast('读取主密码配置失败，无法导出');
        return;
      }
      final payload = BackupFile.build(salt: salt, cipher: raw);
      final fileName = 'ranzhi-backup-${_stamp()}.rzbak';
      final saved = await BackupIo.exportBackup(payload, fileName);
      if (!saved) {
        _toast('已取消导出');
        return;
      }
      setState(() => _status = '最近一次导出成功：$fileName');
      _toast('备份已导出，妥善保管');
    } on MissingPluginException {
      _toast('当前版本不支持系统文件保存（请升级 App）');
    } on PlatformException catch (e) {
      _toast(e.message ?? '导出失败：${e.code}');
    } catch (e) {
      _toast('导出失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 恢复：先确认风险 → 输入主密码 → 选择备份文件 → 校验并替换。
  Future<void> _import() async {
    if (_busy) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: const Text('从备份恢复？'),
        content: const Text(
          '恢复会用备份文件里的内容「整体覆盖」当前密码库，'
          '当前设备上现有的条目会被替换，且无法撤销。\n\n'
          '备份必须是同一个主密码导出的。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(primary: AppTheme.error),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('继续'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final input = await _askPasswords();
    if (input == null) return;

    if (!mounted) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final deviceKey = await SecureStore.verifyMaster(input.currentPwd);
      if (deviceKey == null) {
        _toast('当前主密码不正确，无法恢复');
        return;
      }
      final bytes = await BackupIo.importBackup();
      if (bytes == null) {
        _toast('已取消选择备份文件');
        return;
      }
      final count = await vaultDatabase.restoreFromBackup(
        backupBytes: bytes,
        backupPassword: input.backupPwd,
        deviceKey: deviceKey,
      );
      // 恢复后彻底锁定会话并退回首页：避免页面栈还停在设置/列表上
      // 看到旧数据，也避免返回后还能点开旧条目查看密码。
      await Session.lockVault();
      final messenger = appScaffoldMessengerKey.currentState;
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('已恢复 $count 条记录，请重新进入密码库解锁'),
            duration: const Duration(seconds: 3),
          ),
        );
      appNavigatorKey.currentState?.popUntil((route) => route.isFirst);
    } on MissingPluginException {
      _toast('当前版本不支持系统文件选择（请升级 App）');
    } on PlatformException catch (e) {
      _toast(e.message ?? '读取备份失败：${e.code}');
    } on FormatException catch (e) {
      _toast(e.message);
    } catch (e) {
      _toast('恢复失败：备份文件可能已损坏，或备份主密码不正确');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 弹出恢复对话框：当前主密码 + 备份文件的主密码。
  Future<_RestoreInput?> _askPasswords() async {
    final result = await showDialog<_RestoreInput>(
      context: context,
      builder: (_) => const _RestorePasswordDialog(),
    );
    if (result == null) return null;
    if (result.currentPwd.isEmpty || result.backupPwd.isEmpty) return null;
    return result;
  }

  void _showHelp() {
    showDialog<void>(
      context: context,
      builder: (ctx) => RzDialog(
        title: const Text('备份说明'),
        content: const SingleChildScrollView(
          child: Text(
            '• 导出：把密码库的加密数据存成一个 .rzbak 文件，你可以放到网盘、发给自己或拷到电脑；\n'
            '• 安全：文件本身是密文，没有主密码任何人都打不开；\n'
            '• 恢复：选择一个备份文件，输入「本机当前主密码」和「导出备份时的主密码」，校验通过后整体覆盖本机密码库，无法撤销；\n'
            '• 换机：新手机先设一个自己的主密码，再到这里点「从备份恢复」，分别输入两个主密码即可全部还原。',
            style: TextStyle(fontSize: 12.5, height: 1.6),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '模块 01 · 安全',
      title: '加密备份',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          RzReveal(
            delayMs: 0,
            child: RzInfoNote(
              text: '备份文件（.rzbak）是加密数据，没有主密码打不开。',
              trailing: IconButton(
                tooltip: '备份说明',
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.help_outline_rounded, size: 17),
                color: AppTheme.muted,
                onPressed: _showHelp,
              ),
            ),
          ),
          const SizedBox(height: 14),
          RzReveal(
            delayMs: 40,
            child: RzSheet(
              child: Column(
                children: [
                  RzMenuRow(
                    icon: Icons.upload_file_rounded,
                    title: '导出加密备份',
                    subtitle: '生成 .rzbak 文件，自选保存位置',
                    onTap: _busy ? null : _export,
                  ),
                  const Divider(height: 1, indent: 56),
                  RzMenuRow(
                    icon: Icons.settings_backup_restore_rounded,
                    title: '从备份恢复',
                    subtitle: '选择 .rzbak 文件，覆盖当前密码库',
                    accent: true,
                    onTap: _busy ? null : _import,
                  ),
                ],
              ),
            ),
          ),
          if (_busy) ...[
            const SizedBox(height: 18),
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
            RzInfoNote(text: _status!, tone: RzNoteTone.success),
          ],
          const SizedBox(height: 14),
          Text(
            '换机时：新手机设好主密码后，点「从备份恢复」并输入备份时的主密码即可还原。',
            style: TextStyle(
              fontSize: 11,
              color: AppTheme.muted,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _RestoreInput {
  final String currentPwd;
  final String backupPwd;
  const _RestoreInput(this.currentPwd, this.backupPwd);
}


/// 恢复备份的密码输入弹窗：自己持有输入控制器并在 dispose 里释放，
/// 避免弹窗退出动画期间还在重建输入框时触发 used after disposed。
class _RestorePasswordDialog extends StatefulWidget {
  const _RestorePasswordDialog({Key? key}) : super(key: key);

  @override
  State<_RestorePasswordDialog> createState() => _RestorePasswordDialogState();
}

class _RestorePasswordDialogState extends State<_RestorePasswordDialog> {
  final TextEditingController _curCtrl = TextEditingController();
  final TextEditingController _bakCtrl = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _curCtrl.dispose();
    _bakCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RzDialog(
      title: const Text('验证身份'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '先验证本机当前主密码，再输入导出那份备份时用的主密码（同一台设备、没改过密码的话两者相同）。',
              style: TextStyle(fontSize: 12.5, height: 1.55),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _curCtrl,
              obscureText: _obscure,
              autofocus: true,
              decoration: InputDecoration(
                labelText: '本机当前主密码',
                prefixIcon: const Icon(Icons.lock_outline, size: 18),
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
            TextField(
              controller: _bakCtrl,
              obscureText: _obscure,
              decoration: const InputDecoration(
                labelText: '备份文件的主密码',
                prefixIcon: Icon(Icons.history_rounded, size: 18),
              ),
              onSubmitted: (_) => Navigator.of(context).pop(
                _RestoreInput(_curCtrl.text, _bakCtrl.text),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(
            _RestoreInput(_curCtrl.text, _bakCtrl.text),
          ),
          child: const Text('确定'),
        ),
      ],
    );
  }
}
