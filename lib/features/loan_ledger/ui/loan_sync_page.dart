import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../../sync/data/webdav_account.dart';
import '../../sync/ui/sync_settings_page.dart';
import '../data/loan_store.dart';
import '../data/loan_sync.dart';
import 'loan_widgets.dart';

/// 同步冲突时让用户三选一：以本地为准 / 以远端为准 / 取消。
Future<LoanSyncChoice> showLoanSyncConflict(BuildContext context) async {
  final picked = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      title: Text(
        '同步冲突',
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: AppTheme.ink,
        ),
      ),
      content: Text(
        '本地和 WebDAV 远端都有改动，无法自动合并。请选择以哪边为准（另一边会被覆盖）：',
        style: TextStyle(fontSize: 13, height: 1.5, color: AppTheme.inkSoft),
      ),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop('cancel'),
          child:
              Text('取消', style: TextStyle(fontSize: 13, color: AppTheme.muted)),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop('remote'),
          child: const Text('用远端',
              style: TextStyle(fontSize: 13, color: AppTheme.warn)),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop('local'),
          child: Text(
            '用本地',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppTheme.primary,
            ),
          ),
        ),
      ],
    ),
  );
  switch (picked) {
    case 'local':
      return LoanSyncChoice.local;
    case 'remote':
      return LoanSyncChoice.remote;
    default:
      return LoanSyncChoice.cancel;
  }
}

/// 同步设置页：复用全局 WebDAV 账号，手动同步并记录上次同步时间。
class LoanSyncPage extends StatefulWidget {
  final LoanStore store;

  const LoanSyncPage({Key? key, required this.store}) : super(key: key);

  @override
  State<LoanSyncPage> createState() => _LoanSyncPageState();
}

class _LoanSyncPageState extends State<LoanSyncPage> {
  List<WebDavAccount> _accounts = [];
  String? _selectedId;
  bool _loading = true;
  bool _busy = false;
  String? _status;
  String? _lastSyncLabel;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final accounts = await SecureStore.readWebDavAccounts();
    final valid = accounts.where((a) => a.isValid).toList();
    String? selected;
    if (valid.isNotEmpty) {
      selected = valid.first.id;
      final service = LoanSyncService(
        store: widget.store,
        account: valid.first,
      );
      final state = await service.readState();
      service.close();
      if (state.lastSyncAt > 0) {
        _lastSyncLabel = _formatTime(state.lastSyncAt);
      }
    }
    if (mounted) {
      setState(() {
        _accounts = valid;
        _selectedId = selected;
        _loading = false;
      });
    }
  }

  WebDavAccount? get _selectedAccount {
    for (final a in _accounts) {
      if (a.id == _selectedId) return a;
    }
    return null;
  }

  String _formatTime(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-'
        '${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:'
        '${dt.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _test() async {
    final account = _selectedAccount;
    if (account == null || _busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    final service = LoanSyncService(store: widget.store, account: account);
    try {
      final res = await service.testConnection();
      if (mounted) setState(() => _status = res.message);
    } finally {
      service.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sync() async {
    final account = _selectedAccount;
    if (account == null || _busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    final service = LoanSyncService(store: widget.store, account: account);
    try {
      final res = await service.sync(
        onConflict: () => showLoanSyncConflict(context),
      );
      if (mounted) {
        setState(() {
          _status = res.message;
          if (res.success) {
            _lastSyncLabel = _formatTime(DateTime.now().millisecondsSinceEpoch);
          }
        });
      }
    } finally {
      service.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openWebDavSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const VaultSyncSettingsPage()),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final account = _selectedAccount;
    return RzScaffold(
      title: 'WebDAV 同步',
      eyebrow: 'LOAN LEDGER',
      caption: '复用 App 的 WebDAV 账号，数据只存在你自己的网盘',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
        children: [
          if (_status != null) ...[
            RzInfoNote(
              text: _status!,
              tone: _status!.contains('失败') || _status!.contains('取消')
                  ? RzNoteTone.warn
                  : RzNoteTone.accent,
            ),
            const SizedBox(height: 12),
          ],
          RzSheet(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.cloud_queue_rounded,
                        size: 18, color: AppTheme.primary),
                    const SizedBox(width: 8),
                    Text(
                      '同步账号',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: _openWebDavSettings,
                      child: Text(
                        '管理账号',
                        style:
                            TextStyle(fontSize: 11.5, color: AppTheme.primary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else if (account == null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '还没有可用的 WebDAV 账号',
                          style:
                              TextStyle(fontSize: 13, color: AppTheme.inkSoft),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '先在「设置 → WebDAV 同步」里添加一个账号，回来就能一键同步账本。',
                          style:
                              TextStyle(fontSize: 11.5, color: AppTheme.muted),
                        ),
                        const SizedBox(height: 12),
                        LoanSecondaryButton(
                          icon: Icons.settings_outlined,
                          label: '去配置 WebDAV',
                          onPressed: _openWebDavSettings,
                        ),
                      ],
                    ),
                  )
                else ...[
                  RzSelectField<String>(
                    value: _selectedId,
                    options: _accounts
                        .map((a) => RzSelectOption<String>(a.id, a.displayName))
                        .toList(),
                    onChanged: (v) => setState(() => _selectedId = v),
                    label: '选择服务器',
                    icon: Icons.dns_outlined,
                  ),
                  const SizedBox(height: 10),
                  _InfoLine('服务器', account.serverUrl),
                  _InfoLine('账号', account.username),
                  _InfoLine('远程目录',
                      '${account.basePath.isEmpty ? '' : '${account.basePath}/'}ranzhi/loan_ledger'),
                  if (_lastSyncLabel != null) ...[
                    const SizedBox(height: 8),
                    _InfoLine('上次同步', _lastSyncLabel!),
                  ],
                ],
              ],
            ),
          ),
          if (account != null) ...[
            const SizedBox(height: 14),
            LoanPrimaryButton(
              label: _busy ? '同步中…' : '立即同步',
              loading: _busy,
              onPressed: _busy ? null : _sync,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: LoanSecondaryButton(
                    icon: Icons.cloud_sync_outlined,
                    label: '测试连接',
                    loading: _busy,
                    onPressed: _busy ? null : _test,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          const RzInfoNote(
            text: '同步采用「清单 + 附件」整体传输：先上传凭证文件再上传账本清单，'
                '每次记录上次同步的版本号；若另一台设备也改过，会弹出冲突提示让你选边，'
                '不会自动覆盖任何一边。',
            tone: RzNoteTone.neutral,
          ),
        ],
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  final String label;
  final String value;

  const _InfoLine(this.label, this.value, {Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 66,
            child: Text(
              label,
              style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: AppTheme.inkSoft,
                fontFamily: AppTheme.mono,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
