import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../../sync/data/webdav_account.dart';
import '../data/moments_store.dart';
import '../data/moments_sync.dart';

/// 时光记 · WebDAV 备份页：复用外层设置的服务器，独立目录 ranzhi/moments。
/// 手动「立即备份」「从云端恢复」，不自动同步（V1）。
class MomentsSyncPage extends StatefulWidget {
  const MomentsSyncPage({Key? key}) : super(key: key);

  @override
  State<MomentsSyncPage> createState() => _MomentsSyncPageState();
}

class _MomentsSyncPageState extends State<MomentsSyncPage> {
  final MomentsStore _store = MomentsStore.instance;
  List<WebDavAccount> _accounts = [];
  bool _ready = false;
  String? _busy; // 'backup' | 'restore'
  MomentsSyncInfo? _info;

  /// 最近一次操作结果（成功/失败提示）。
  String? _result;
  bool _resultOk = true;

  /// 手动备份进度。
  int _progressDone = 0;
  int _progressTotal = 0;

  @override
  void initState() {
    super.initState();
    MomentsSyncService.infoRevision.addListener(_onSyncInfoChanged);
    _loadInfo();
  }

  @override
  void dispose() {
    MomentsSyncService.infoRevision.removeListener(_onSyncInfoChanged);
    super.dispose();
  }

  /// 自动备份在后台完成后，刷新「上次备份 / 云端已备份」。
  void _onSyncInfoChanged() {
    if (!mounted) return;
    _loadInfo(keepResult: true);
  }

  Future<void> _loadInfo({bool keepResult = false}) async {
    try {
      await _store.ensureLoaded();
      final info = await MomentsSyncService.loadInfo();
      final accounts = (await SecureStore.readWebDavAccounts())
          .where((a) => a.isValid)
          .toList();
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _info = info;
        _ready = true;
        if (!keepResult) {
          _result = null;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ready = true;
        _result = '读取同步配置失败：${MomentsSyncService.describeError(e)}';
        _resultOk = false;
      });
    }
  }

  String _fmtTime(int ms) {
    if (ms <= 0) return '尚未备份';
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }

  Future<void> _backup() async {
    if (_busy != null) return;
    setState(() {
      _busy = 'backup';
      _result = null;
      _progressDone = 0;
      _progressTotal = 0;
    });
    try {
      final r = await MomentsSyncService.backup(
        onProgress: (done, total) {
          if (!mounted || _busy != 'backup') return;
          setState(() {
            _progressDone = done;
            _progressTotal = total;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _busy = null;
        _progressDone = 0;
        _progressTotal = 0;
        _resultOk = true;
        _result = r.uploaded == 0
            ? '备份完成：云端已是最新（共 ${r.totalPhotos} 张照片）'
            : '备份完成：本次上传 ${r.uploaded} 张，共 ${r.totalPhotos} 张照片已在云端';
      });
      await _loadInfo(keepResult: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = null;
        _progressDone = 0;
        _progressTotal = 0;
        _resultOk = false;
        _result = '备份失败：${MomentsSyncService.describeError(e)}';
      });
    }
  }

  Future<void> _setAutoBackup(bool enabled) async {
    await _store.setAutoBackup(enabled);
    if (!mounted) return;
    if (enabled) {
      _showResult('已开启自动备份：连着 Wi-Fi 时，拍照或删除后会自动增量备份', true);
      // 开关刚打开时顺便尝试一次，不需要用户再手动点备份。
      MomentsSyncService.autoBackupIfEnabled();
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

  Future<void> _onSelectService(String? id) async {
    if (id == null || _busy != null) return;
    await SecureStore.saveModuleWebDavAccountId(
      MomentsSyncService.moduleKey,
      id,
    );
    await _loadInfo(keepResult: true);
  }

  Future<void> _restore() async {
    if (_busy != null) return;
    setState(() {
      _busy = 'restore';
      _result = null;
    });
    try {
      final r = await MomentsSyncService.restore();
      if (!mounted) return;
      final added = r.themesAdded + r.entriesAdded + r.downloaded;
      setState(() {
        _busy = null;
        _resultOk = true;
        _result = added == 0
            ? '恢复完成：本机已经包含云端的全部记录，没有需要补齐的内容'
            : '恢复完成：补齐 ${r.themesAdded} 个主题、${r.entriesAdded} 条记录，下载 ${r.downloaded} 张照片';
      });
      await _loadInfo(keepResult: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = null;
        _resultOk = false;
        _result = '恢复失败：${MomentsSyncService.describeError(e)}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final account = info?.account;
    var localPhotos = 0;
    for (final e in _store.allEntries) {
      localPhotos += e.photoCount;
    }

    return RzScaffold(
      eyebrow: '时光记 · WebDAV',
      title: '云端备份',
      caption: '把照片和时间轴备份到外层设置里的 WebDAV 服务器',
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: RzHeaderButton(
            icon: Icons.refresh_rounded,
            tooltip: '刷新服务器配置',
            onTap: _busy == null ? () => _loadInfo() : null,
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
                        OutlinedButton.icon(
                          onPressed: _busy == null ? () => _loadInfo() : null,
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: const Text('重新检测'),
                        ),
                      ],
                    ),
                  )
                else
                  RzSheet(
                    padding: const EdgeInsets.all(12),
                    child: Row(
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
                                '远端目录：${info?.remoteDir ?? ''}',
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
                        if (_accounts.length > 1) ...[
                          const SizedBox(height: 12),
                          RzSelectField<String>(
                            value: account.id,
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
                  subtitle: '本机保存记录，云端用于备份与换机恢复',
                ),
                RzSheet(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      _StatRow(
                        icon: Icons.collections_bookmark_outlined,
                        label: '本机主题',
                        value: '${_store.themes.length} 个',
                      ),
                      const Divider(height: 1, indent: 52),
                      _StatRow(
                        icon: Icons.photo_outlined,
                        label: '本机照片',
                        value: '$localPhotos 张',
                      ),
                      const Divider(height: 1, indent: 52),
                      _StatRow(
                        icon: Icons.cloud_done_outlined,
                        label: '云端已备份',
                        value: '${info?.uploadedPhotos ?? 0} 张',
                      ),
                      const Divider(height: 1, indent: 52),
                      _StatRow(
                        icon: Icons.history_rounded,
                        label: '上次备份',
                        value: _fmtTime(info?.lastTime ?? 0),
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
                              '每次拍照保存、修改或删除后，自动增量备份一次；失败不影响本机使用',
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
                        value: _store.autoBackup,
                        onChanged: (v) => _setAutoBackup(v),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                const RzSectionTitle(
                  title: '备份与恢复',
                  subtitle: '照片较多时上传会慢一些，请保持网络畅通',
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
                  const SizedBox(height: 6),
                  Center(
                    child: Text(
                      _progressDone >= _progressTotal
                          ? '正在写入云端索引…'
                          : '已处理 $_progressDone / 共 $_progressTotal 项（照片与索引）',
                      style: TextStyle(fontSize: 11, color: AppTheme.muted),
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
                  onPressed: (_busy != null || account == null) ? null : _restore,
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
                    _busy == 'restore' ? '正在从云端恢复…' : '从云端恢复（补齐缺失）',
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
                  text: '备份：把本机内容上传到云端，照片只传新增的，云端索引以本机为准；换机或第二台设备请先点「从云端恢复」再备份。\n恢复：只补齐云端有、本机没有的主题和记录，不会删除本机已有内容。\n回收站里的内容不会上传到云端。',
                ),
                const SizedBox(height: 10),
                const RzInfoNote(
                  tone: RzNoteTone.warn,
                  text: '照片以原始 JPG 上传到你的 WebDAV，不加密；请使用 HTTPS，并确保服务器账号只有你自己可用。',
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
