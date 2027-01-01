import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/storage/secure_store.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../../sync/data/webdav_account.dart';
import '../data/guide_sync.dart';
import '../data/guide_store.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 行迹攻略 · 云同步与备份页：
/// 复用外层「设置 → WebDAV 服务器」的账号（远端目录 ranzhi/guides），
/// 支持手动备份/恢复、Wi-Fi 自动备份，以及本地 .rzguide 备份文件导出/导入。
class GuideSyncPage extends StatefulWidget {
  const GuideSyncPage({Key? key}) : super(key: key);

  @override
  State<GuideSyncPage> createState() => _GuideSyncPageState();
}

class _GuideSyncPageState extends State<GuideSyncPage> {
  final TravelGuideStore _store = TravelGuideStore.instance;
  List<WebDavAccount> _accounts = [];
  bool _ready = false;
  String? _busy; // backup | restore | export | import
  GuideSyncInfo? _info;
  String? _result;
  bool _resultOk = true;

  @override
  void initState() {
    super.initState();
    GuideSyncService.infoRevision.addListener(_onInfoChanged);
    _loadInfo();
  }

  @override
  void dispose() {
    GuideSyncService.infoRevision.removeListener(_onInfoChanged);
    super.dispose();
  }

  void _onInfoChanged() {
    if (!mounted) return;
    _loadInfo(keepResult: true);
  }

  Future<void> _loadInfo({bool keepResult = false}) async {
    try {
      final info =
          await GuideSyncService.loadInfo().timeout(const Duration(seconds: 5));
      final accounts = (await SecureStore.readWebDavAccounts())
          .where((a) => a.isValid)
          .toList();
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _info = info;
        _ready = true;
        if (!keepResult) _result = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _ready = true);
    }
  }

  String _fmtTime(int ms) {
    if (ms <= 0) return '尚未备份';
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    final now = DateTime.now();
    final hm = '${two(t.hour)}:${two(t.minute)}';
    if (now.year == t.year && now.month == t.month && now.day == t.day) {
      return '今天 $hm';
    }
    if (now.year == t.year) return '${t.month}-${t.day} $hm';
    return '${t.year}-${t.month}-${t.day} $hm';
  }

  Future<void> _onSelectService(String? id) async {
    if (id == null || _busy != null) return;
    await SecureStore.saveModuleWebDavAccountId(
      GuideSyncService.moduleKey,
      id,
    );
    await _loadInfo(keepResult: true);
  }

  void _showResult(String msg, bool ok) {
    if (!mounted) return;
    setState(() {
      _result = msg;
      _resultOk = ok;
    });
    // 操作按钮在页面中下部，结果提示可能在屏幕外，额外用提示条即时反馈。
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
      );
  }

  Future<void> _backup() async {
    if (_busy != null) return;
    setState(() {
      _busy = 'backup';
      _result = null;
    });
    try {
      final r = await GuideSyncService.backup();
      _showResult('备份完成：${r.guideCount} 份攻略已上传到云端', true);
    } catch (e) {
      _showResult('备份失败：${GuideSyncService.describeError(e)}', false);
    } finally {
      if (mounted) setState(() => _busy = null);
      await _loadInfo(keepResult: true);
    }
  }

  Future<void> _restore() async {
    if (_busy != null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: const Text('从云端恢复？'),
        content: const Text(
          '会把云端备份里的攻略合并进本机：本机没有的会补上，同一份攻略以修改时间较新的为准，不会删除本机已有攻略。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('开始恢复'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = 'restore';
      _result = null;
    });
    try {
      final r = await GuideSyncService.restore();
      final msg = (r.added == 0 && r.updated == 0)
          ? '恢复完成：本机已经包含云端的全部攻略，没有需要补齐的内容'
          : '恢复完成：新增 ${r.added} 份、更新 ${r.updated} 份，本机共 ${r.total} 份攻略';
      _showResult(msg, true);
    } catch (e) {
      _showResult('恢复失败：${GuideSyncService.describeError(e)}', false);
    } finally {
      if (mounted) setState(() => _busy = null);
      await _loadInfo(keepResult: true);
    }
  }

  Future<void> _setAutoBackup(bool v) async {
    await _store.setAutoBackup(v);
    if (!mounted) return;
    if (v) {
      _showResult('已开启自动备份：连着 Wi-Fi 时会自动备份', true);
      GuideSyncService.autoBackupIfEnabled();
    } else {
      _showResult('已关闭自动备份，仍可随时手动备份', true);
    }
  }

  Future<void> _exportLocal() async {
    if (_busy != null) return;
    setState(() {
      _busy = 'export';
      _result = null;
    });
    try {
      final saved = await GuideSyncService.exportLocalBackup();
      if (!mounted) return;
      if (!saved) {
        setState(() => _busy = null);
        return;
      }
      _showResult('备份文件已导出，妥善保管即可；换机时用「从文件恢复」导入', true);
    } on MissingPluginException {
      _showResult('当前版本不支持系统文件保存（请升级 App）', false);
    } on PlatformException catch (e) {
      _showResult('导出失败：${e.message ?? e.code}', false);
    } catch (e) {
      _showResult('导出失败：${GuideSyncService.describeError(e)}', false);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _importLocal() async {
    if (_busy != null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: const Text('从备份文件恢复？'),
        content: const Text(
          '选择之前导出的 .rzguide 备份文件。备份里的攻略会合并进本机：本机没有的会补上，同一份攻略以修改时间较新的为准，不会删除本机已有攻略。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('选择文件'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = 'import';
      _result = null;
    });
    try {
      final r = await GuideSyncService.importLocalBackup();
      if (!mounted) return;
      if (r == null) {
        setState(() => _busy = null);
        return;
      }
      final msg = (r.added == 0 && r.updated == 0)
          ? '恢复完成：本机已经包含备份里的全部攻略，没有需要补齐的内容'
          : '恢复完成：新增 ${r.added} 份、更新 ${r.updated} 份，本机共 ${r.total} 份攻略';
      _showResult(msg, true);
    } on MissingPluginException {
      _showResult('当前版本不支持系统文件选择（请升级 App）', false);
    } on PlatformException catch (e) {
      _showResult('读取备份文件失败：${e.message ?? e.code}', false);
    } catch (e) {
      _showResult('恢复失败：${GuideSyncService.describeError(e)}', false);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final account = info?.account;
    return RzScaffold(
      eyebrow: '行迹攻略 · WebDAV',
      title: '云备份与恢复',
      caption: '把攻略备份到外层设置里的 WebDAV 服务器，也可导出本地备份文件',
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
                          ],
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
                  subtitle: '本机保存攻略，云端用于备份与换机恢复',
                ),
                RzSheet(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      _StatRow(
                        icon: Icons.map_outlined,
                        label: '本机攻略',
                        value: '${_store.guides.length} 份',
                      ),
                      const Divider(height: 1, indent: 52),
                      _StatRow(
                        icon: Icons.format_list_numbered_rounded,
                        label: '本机节数',
                        value: '${_store.totalSections()} 节',
                      ),
                      const Divider(height: 1, indent: 52),
                      _StatRow(
                        icon: Icons.cloud_done_outlined,
                        label: '云端已备份',
                        value: '${info?.guideCount ?? 0} 份',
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
                              account == null
                                  ? '请先配置 WebDAV 服务器，配置完成后才能开启自动备份'
                                  : '每次保存、修改或删除攻略后，自动备份一次；失败不影响本机使用',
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
                        onChanged: (_busy == null && account != null)
                            ? _setAutoBackup
                            : null,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                const RzSectionTitle(
                  title: '云端备份与恢复',
                  subtitle: '云端以本机为准覆盖备份；恢复只补齐不覆盖',
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed:
                      (_busy != null || account == null) ? null : _backup,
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
                        ? '正在备份到云端…'
                        : (_busy == 'restore' ? '请稍候…' : '立即备份到云端'),
                  ),
                ),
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
                    _busy == 'restore' ? '正在从云端恢复…' : '从云端恢复（补齐缺失）',
                  ),
                ),
                const SizedBox(height: 18),
                const RzSectionTitle(
                  title: '本地备份文件',
                  subtitle: '导出 .rzguide 文件存到手机任意位置或网盘，换机时再导入',
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _busy == null ? _exportLocal : null,
                  icon: _busy == 'export'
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
                      : const Icon(Icons.save_alt_rounded, size: 19),
                  label: Text(
                    _busy == 'export' ? '正在导出备份文件…' : '导出备份文件',
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _busy == null ? _importLocal : null,
                  icon: _busy == 'import'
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
                      : const Icon(Icons.file_open_outlined, size: 19),
                  label: Text(
                    _busy == 'import' ? '正在读取备份文件…' : '从文件恢复',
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
                  text:
                      '备份：把本机全部攻略上传覆盖云端文件；换机或第二台设备请先点「从云端恢复」再修改。\n恢复：只补齐云端有、本机没有的攻略，同一份攻略以修改时间较新的为准，不删除本机已有内容。',
                ),
                const SizedBox(height: 10),
                const RzInfoNote(
                  tone: RzNoteTone.warn,
                  text:
                      '攻略内容、云端备份和本地 .rzguide 文件均为明文 JSON，没有加密；请妥善保管备份文件，并使用 HTTPS 的 WebDAV 账号。',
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
