import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../../sync/data/webdav_account.dart';
import '../../sync/ui/webdav_edit_page.dart';
import '../data/loan_store.dart';
import '../data/loan_sync.dart';
import 'loan_widgets.dart';

/// 借还账本 · WebDAV 备份页（与时光记同款模式）。
///
/// 复用外层「设置 → WebDAV 服务器」里自己配置的账号，可在多个服务里选择；
/// 两个单向动作：立即备份到云端 / 从云端恢复（补齐缺失），不做冲突选边。
class LoanSyncPage extends StatefulWidget {
  final LoanStore store;

  const LoanSyncPage({Key? key, required this.store}) : super(key: key);

  @override
  State<LoanSyncPage> createState() => _LoanSyncPageState();
}

class _LoanSyncPageState extends State<LoanSyncPage> {
  List<WebDavAccount> _accounts = [];
  String? _selectedId;
  LoanSyncInfo _info = const LoanSyncInfo();
  bool _ready = false;
  String? _busy; // 'backup' | 'restore'
  String? _result;
  bool _resultOk = true;
  int _progressDone = 0;
  int _progressTotal = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool keepResult = false}) async {
    try {
      final accounts = await SecureStore.readWebDavAccounts();
      final valid = accounts.where((a) => a.isValid).toList();
      final info = await LoanSyncService.loadInfo(widget.store);
      if (!mounted) return;
      setState(() {
        _accounts = valid;
        _selectedId = info.account?.id;
        _info = info;
        _ready = true;
        if (!keepResult) _result = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ready = true;
        _result = '读取同步配置失败：${LoanSyncService.describeError(e)}';
        _resultOk = false;
      });
    }
  }

  String _fmtTime(int ms) {
    if (ms <= 0) return '尚未备份';
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}:${two(t.minute)}';
  }

  /// 选择某个全局服务（仅记住偏好；账号都在外层添加）。
  Future<void> _onSelectService(String? id) async {
    if (id == null || _busy != null) return;
    await SecureStore.saveModuleWebDavAccountId(
      LoanSyncService.moduleKey,
      id,
    );
    await _load(keepResult: true);
  }

  Future<void> _setAutoBackup(bool enabled) async {
    if (_busy != null) return;
    await widget.store.setAutoBackup(enabled);
    if (!mounted) return;
    if (enabled) {
      _showResult('已开启自动备份：连着 Wi-Fi 时，账本有改动会自动备份一次', true);
      LoanSyncService.autoBackupIfEnabled();
    } else {
      _showResult('已关闭自动备份，仍可随时手动备份', true);
    }
  }

  void _showResult(String text, bool ok) {
    if (!mounted) return;
    setState(() {
      _result = text;
      _resultOk = ok;
    });
  }

  Future<void> _backup() async {
    if (_busy != null || _info.account == null) return;
    setState(() {
      _busy = 'backup';
      _result = null;
      _progressDone = 0;
      _progressTotal = 0;
    });
    final service = LoanSyncService(
      store: widget.store,
      account: _info.account!,
    );
    try {
      final r = await service.backup(
        onProgress: (done, total) {
          if (!mounted || _busy != 'backup') return;
          setState(() {
            _progressDone = done;
            _progressTotal = total;
          });
        },
      );
      if (!mounted) return;
      _showResult(r.message, r.success);
      await _load(keepResult: true);
    } finally {
      service.close();
      if (mounted) {
        setState(() {
          _busy = null;
          _progressDone = 0;
          _progressTotal = 0;
        });
      }
    }
  }

  Future<void> _restore() async {
    if (_busy != null || _info.account == null) return;
    setState(() {
      _busy = 'restore';
      _result = null;
    });
    final service = LoanSyncService(
      store: widget.store,
      account: _info.account!,
    );
    try {
      final r = await service.restore();
      if (!mounted) return;
      _showResult(r.message, r.success);
      await _load(keepResult: true);
    } finally {
      service.close();
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _openAddWebDav() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const WebDavEditPage()),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final account = _info.account;
    return RzScaffold(
      eyebrow: '借还账本 · WebDAV',
      title: '云端备份',
      caption: '把账本和凭证备份到外层设置里的 WebDAV 服务器',
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: RzHeaderButton(
            icon: Icons.refresh_rounded,
            tooltip: '刷新服务器配置',
            onTap: _busy == null ? () => _load() : null,
          ),
        ),
      ],
      body: !_ready
          ? const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                const RzSectionTitle(
                  title: 'WebDAV 服务器',
                  subtitle: '复用外层「设置 → WebDAV 服务器」里自己配置的账号，默认用第一个，可切换',
                ),
                if (account == null)
                  RzSheet(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const RzIconBadge(
                              icon: Icons.cloud_off_outlined,
                              size: 36,
                              color: AppTheme.warn,
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '还没有可用的 WebDAV 服务器',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '请回到首页底部「设置」→ WebDAV 服务器 添加账号，完成后点右上角刷新或下方按钮重新检测。',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      height: 1.5,
                                      color: AppTheme.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        LoanSecondaryButton(
                          icon: Icons.add_rounded,
                          label: '添加 WebDAV 服务器',
                          onPressed: _busy == null ? _openAddWebDav : null,
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: _busy == null ? () => _load() : null,
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: const Text('重新检测'),
                        ),
                      ],
                    ),
                  )
                else
                  RzSheet(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const RzIconBadge(
                              icon: Icons.cloud_done_outlined,
                              size: 36,
                              color: AppTheme.success,
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    account.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    account.serverUrl,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: AppTheme.muted,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '远端目录：${_info.remoteDir}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: AppTheme.faint,
                                      fontFamily: AppTheme.mono,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (_accounts.length > 1) ...[
                          const SizedBox(height: 12),
                          RzSelectField<String>(
                            value: _selectedId,
                            options: _accounts
                                .map((a) => RzSelectOption<String>(
                                    a.id, a.displayName))
                                .toList(),
                            onChanged: _busy == null ? _onSelectService : null,
                            label: '选择 WebDAV 服务',
                            icon: Icons.dns_outlined,
                          ),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 18),
                const RzSectionTitle(
                  title: '当前数据',
                  subtitle: '本机保存账本，云端用于备份与换机恢复',
                ),
                RzSheet(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      _StatRow(
                        icon: Icons.person_outline_rounded,
                        label: '本机往来人',
                        value: '${widget.store.persons.length} 位',
                      ),
                      const Divider(height: 1, indent: 52),
                      _StatRow(
                        icon: Icons.receipt_long_outlined,
                        label: '本机记录',
                        value: '${widget.store.records.length} 笔',
                      ),
                      const Divider(height: 1, indent: 52),
                      _StatRow(
                        icon: Icons.cloud_done_outlined,
                        label: '云端已备份',
                        value: '${_info.uploadedFiles} 个凭证',
                      ),
                      const Divider(height: 1, indent: 52),
                      _StatRow(
                        icon: Icons.history_rounded,
                        label: '上次备份',
                        value: _fmtTime(_info.lastTime),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                const RzSectionTitle(
                  title: '自动备份',
                  subtitle: '只在本机连着 Wi-Fi 时执行，不消耗移动数据',
                ),
                RzSheet(
                  padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                  child: Row(
                    children: [
                      RzIconBadge(
                        icon: Icons.wifi_rounded,
                        size: 36,
                        color: AppTheme.primary,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Wi-Fi 下自动备份',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '每次新增、修改或删除记录后，自动增量备份一次；失败不影响本机使用',
                              style: TextStyle(
                                fontSize: 11,
                                height: 1.45,
                                color: AppTheme.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: widget.store.autoBackup,
                        onChanged: (_busy == null && account != null)
                            ? _setAutoBackup
                            : null,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                const RzSectionTitle(
                  title: '备份与恢复',
                  subtitle: '凭证较多时上传会慢一些，请保持网络畅通',
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: (_busy != null || account == null) ? null : _backup,
                  icon: _busy == 'backup'
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        )
                      : const Icon(Icons.cloud_upload_outlined, size: 19),
                  label: Text(
                    _busy == 'backup'
                        ? (_progressTotal > 0
                            ? '正在备份 $_progressDone / $_progressTotal'
                            : '正在连接云端…')
                        : (_busy == 'restore' ? '请稍候…' : '立即备份到云端'),
                  ),
                ),
                if (_busy == 'backup' && _progressTotal > 0) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      minHeight: 6,
                      value: (_progressDone / _progressTotal).clamp(0.0, 1.0),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed:
                      (_busy != null || account == null) ? null : _restore,
                  icon: _busy == 'restore'
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              AppTheme.primary,
                            ),
                          ),
                        )
                      : const Icon(Icons.cloud_download_outlined, size: 19),
                  label: Text(
                    _busy == 'restore'
                        ? '正在从云端恢复…'
                        : '从云端恢复（补齐缺失）',
                  ),
                ),
                if (_result != null) ...[
                  const SizedBox(height: 14),
                  RzInfoNote(
                    tone: _resultOk ? RzNoteTone.success : RzNoteTone.warn,
                    text: _result!,
                  ),
                ],
                const SizedBox(height: 16),
                const RzInfoNote(
                  tone: RzNoteTone.neutral,
                  text: '备份：把本机账本和凭证上传到云端，凭证只传新增的，云端清单以本机为准；换机或第二台设备请先点「从云端恢复」再备份。\n恢复：只补齐云端有、本机没有的人、记录和凭证，不删除本机已有内容；同一条记录以更新时间较新的为准。',
                ),
                const SizedBox(height: 10),
                const RzInfoNote(
                  tone: RzNoteTone.warn,
                  text: '凭证以原始文件形式上传到你的 WebDAV，不加密；请使用 HTTPS，并确保服务器账号只有你自己可用。',
                ),
              ],
            ),
    );
  }
}

class _StatRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _StatRow({
    Key? key,
    required this.icon,
    required this.label,
    required this.value,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      child: Row(
        children: [
          Icon(icon, size: 17, color: AppTheme.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 12.5, color: AppTheme.inkSoft),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppTheme.ink,
              fontFeatures: AppTheme.tabular,
            ),
          ),
        ],
      ),
    );
  }
}
