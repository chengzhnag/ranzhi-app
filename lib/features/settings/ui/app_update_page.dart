import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/app_update_service.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 外层设置 · App 更新：检查 GitHub 最新发布，展示更新点，并可下载安装覆盖更新。
class AppUpdatePage extends StatefulWidget {
  /// 启动弹窗已拿到的最新版本信息：传入后直接展示，省去再次等待网络；
  /// 仍可点「重新检查」重新拉取。
  final AppRelease? initialRelease;
  const AppUpdatePage({Key? key, this.initialRelease}) : super(key: key);

  @override
  State<AppUpdatePage> createState() => _AppUpdatePageState();
}

class _AppUpdatePageState extends State<AppUpdatePage> {
  StreamSubscription<double>? _progressSub;
  bool _checking = true;
  bool _downloading = false;
  bool _installing = false;
  double _progress = 0;
  String _currentVersion = '';
  AppRelease? _latest;
  bool _upToDate = false;
  String? _error;
  String? _apkPath;

  @override
  void initState() {
    super.initState();
    AppUpdateService.installHandler();
    _progressSub = AppUpdateService.downloadProgress.listen((p) {
      if (!mounted || !_downloading) return;
      setState(() => _progress = p);
    });
    final preset = widget.initialRelease;
    if (preset != null) {
      _latest = preset;
      _upToDate = false;
      _checking = false;
      _loadCurrentVersion();
    } else {
      _check();
    }
  }

  Future<void> _loadCurrentVersion() async {
    final current = await AppUpdateService.currentVersion();
    if (!mounted) return;
    setState(() => _currentVersion = current.versionName);
  }

  @override
  void dispose() {
    _progressSub?.cancel();
    super.dispose();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
      );
  }

  Future<void> _check() async {
    if (_checking && _latest != null) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final current = await AppUpdateService.currentVersion();
      final latest = await AppUpdateService.fetchLatest();
      if (!mounted) return;
      setState(() {
        _currentVersion = current.versionName;
        _latest = latest;
        _upToDate =
            !AppUpdateService.isNewer(latest.version, current.versionName);
        _checking = false;
      });
    } on AppUpdateException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _checking = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '检查更新失败：$e';
        _checking = false;
      });
    }
  }

  Future<void> _downloadAndInstall() async {
    if (_downloading || _installing) return;
    final release = _latest;
    final url = release?.apkUrl;
    if (release == null || url == null || url.isEmpty) {
      _toast('这个版本暂时没有提供安装包');
      return;
    }
    setState(() {
      _downloading = true;
      _progress = 0;
      _apkPath = null;
    });
    try {
      final path = await AppUpdateService.downloadApk(
        url: url,
        fileName: 'ranzhi-${release.version}-arm64-v8a.apk',
      );
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _progress = 1;
        _apkPath = path;
      });
      await _install(path);
    } on AppUpdateException catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _progress = 0;
      });
      // 用户主动点「取消下载」时静默恢复，不弹错误提示。
      if (e.code != 'CANCELLED') _toast(e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _progress = 0;
      });
      _toast('下载更新失败：$e');
    }
  }

  /// 取消正在进行的下载：原生层会断开连接并清理临时文件，
  /// 上面的 await 会以 CANCELLED 结束，界面随之恢复可再次下载。
  Future<void> _cancelDownload() async {
    if (!_downloading) return;
    await AppUpdateService.cancelDownload();
  }

  Future<void> _install(String path) async {
    if (_installing) return;
    setState(() => _installing = true);
    try {
      await AppUpdateService.installApk(path);
    } on AppUpdateException catch (e) {
      if (!mounted) return;
      if (e.code == 'NEED_INSTALL_PERMISSION') {
        final go = await showDialog<bool>(
          context: context,
          builder: (ctx) => RzDialog(
            title: const Text('需要安装权限'),
            content: const Text(
              '请在接下来打开的系统设置里允许「然之」安装未知应用，返回后点击「继续安装」即可。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('去设置'),
              ),
            ],
          ),
        );
        if (go == true) await AppUpdateService.openInstallPermissionSettings();
      } else {
        _toast(e.message);
      }
    } finally {
      if (mounted) setState(() => _installing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '设置 · 更新',
      title: 'App 更新',
      caption: '检查 GitHub 上的最新版本，查看每次更新了什么',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          RzReveal(delayMs: 0, child: _buildVersionCard()),
          const SizedBox(height: 18),
          if (_checking)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 36),
              child: Column(
                children: [
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '正在检查更新…',
                    style: TextStyle(fontSize: 12, color: AppTheme.muted),
                  ),
                ],
              ),
            )
          else if (_error != null)
            RzReveal(
              delayMs: 40,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  RzInfoNote(tone: RzNoteTone.warn, text: _error!),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      primary: AppTheme.primary,
                      side: BorderSide(color: AppTheme.hairlineStrong),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('重试'),
                    onPressed: _check,
                  ),
                ],
              ),
            )
          else if (_latest != null)
            RzReveal(delayMs: 40, child: _buildResult(_latest!)),
        ],
      ),
    );
  }

  Widget _buildVersionCard() {
    return RzSheet(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          const RzIconBadge(icon: Icons.system_update_rounded, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '然之',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.ink,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _currentVersion.isEmpty
                      ? '当前版本读取中…'
                      : '当前版本 ${AppUpdateService.formatVersion(_currentVersion)}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.muted,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          if (_latest != null && !_checking && _error == null)
            RzTag(
              _upToDate ? '已是最新' : '有新版本',
              color: _upToDate ? AppTheme.success : AppTheme.primary,
            ),
        ],
      ),
    );
  }

  Widget _buildResult(AppRelease release) {
    final hasUpdate = !_upToDate;
    final hasApk = release.apkUrl != null && release.apkUrl!.isNotEmpty;
    final date = release.publishedAt.length >= 10
        ? release.publishedAt.substring(0, 10)
        : release.publishedAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RzSectionTitle(
          title: hasUpdate ? '发现新版本' : '已是最新版本',
          subtitle: hasUpdate
              ? '最新版本 ${AppUpdateService.formatVersion(release.version)}${date.isEmpty ? '' : ' · $date 发布'}'
              : '你正在使用最新版本 ${AppUpdateService.formatVersion(_currentVersion)}',
        ),
        const SizedBox(height: 6),
        RzSheet(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.notes_rounded, size: 16, color: AppTheme.primary),
                  const SizedBox(width: 6),
                  Text(
                    hasUpdate ? '更新内容' : '本次版本更新内容',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.ink,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (release.notes.isEmpty)
                Text(
                  '这次发布没有填写详细更新点，可到 GitHub Release 页面查看。',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.muted,
                    height: 1.55,
                  ),
                )
              else
                for (int i = 0; i < release.notes.length; i++)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: i == release.notes.length - 1 ? 0 : 8,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 5,
                          height: 5,
                          margin: const EdgeInsets.only(top: 6.5, right: 8),
                          decoration: BoxDecoration(
                            color: AppTheme.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            release.notes[i],
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.inkSoft,
                              height: 1.55,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (hasUpdate) ...[
          if (hasApk) ...[
            if (_downloading) ...[
              RzSheet(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: _progress > 0 ? _progress : null,
                        minHeight: 6,
                        backgroundColor: AppTheme.hairline,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          AppTheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _progress > 0
                                ? '正在下载 ${(_progress * 100).clamp(0, 100).toStringAsFixed(0)}%'
                                : '正在连接下载服务器…',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.muted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: _cancelDownload,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 30),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            primary: AppTheme.inkSoft,
                            textStyle: const TextStyle(fontSize: 12),
                          ),
                          child: const Text('取消下载'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: (_downloading || _installing)
                  ? null
                  : (_apkPath != null
                      ? () => _install(_apkPath!)
                      : _downloadAndInstall),
              icon: (_downloading || _installing)
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor:
                            AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    )
                  : Icon(
                      _apkPath != null
                          ? Icons.install_mobile_rounded
                          : Icons.download_rounded,
                      size: 18,
                    ),
              label: Text(
                _downloading
                    ? '下载中…'
                    : _installing
                        ? '正在打开安装器…'
                        : _apkPath != null
                            ? '继续安装'
                            : '下载并安装更新',
              ),
            ),
          ] else
            const RzInfoNote(
              tone: RzNoteTone.warn,
              text: '这个版本还没有可用的安装包，请稍后再试。',
            ),
          const SizedBox(height: 12),
        ],
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(44),
            primary: AppTheme.primary,
            side: BorderSide(color: AppTheme.hairlineStrong),
          ),
          onPressed: (_checking || _downloading || _installing) ? null : _check,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('重新检查'),
        ),
        const SizedBox(height: 14),
        const RzInfoNote(
          tone: RzNoteTone.neutral,
          text: '更新包来自 GitHub Releases（仅 ARM64）。覆盖安装会保留全部本地数据；首次安装新版本时系统会询问是否允许安装。',
        ),
      ],
    );
  }
}
