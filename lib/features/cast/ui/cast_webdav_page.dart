import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../../sync/data/webdav_account.dart';
import '../../sync/data/webdav_client.dart';
import '../data/cast_models.dart';
import '../data/cast_native.dart';
import '../data/cast_store.dart';
import '../data/cast_webdav.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 从 WebDAV 下载广告到内部广告库：列出云端目录里的视频，勾选下载到手机，
/// 下载后进入「广告库」，再到「选择广告」里勾选使用。
class CastWebDavPage extends StatefulWidget {
  const CastWebDavPage({Key? key}) : super(key: key);

  @override
  State<CastWebDavPage> createState() => _CastWebDavPageState();
}

class _CastWebDavPageState extends State<CastWebDavPage> {
  final CastStore _store = CastStore.instance;
  final TextEditingController _dirCtrl = TextEditingController();

  WebDavAccount? _account;
  bool _loadingAccount = true;
  List<WebDavEntry> _entries = <WebDavEntry>[];
  bool _loadingList = false;
  String? _listError;
  final Set<String> _selected = <String>{};

  bool _downloading = false;
  int _dlIndex = 0;
  int _dlTotal = 0;
  String _dlName = '';
  int _dlReceived = 0;
  int _dlBytes = 0;

  String? _status;
  bool _statusOk = true;

  @override
  void initState() {
    super.initState();
    _dirCtrl.text = _store.adDir;
    _store.ensureLoaded().then((_) {
      if (mounted) _dirCtrl.text = _store.adDir;
    });
    _loadAccount();
  }

  @override
  void dispose() {
    _dirCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
      );
  }

  String _friendly(Object e) {
    if (e is WebDavException) return e.message;
    if (e is CastNativeException) return e.message;
    return '网络异常，请检查连接后重试';
  }

  Future<void> _loadAccount() async {
    WebDavAccount? acc;
    try {
      acc = await CastWebDav.pickAccount()
          .timeout(const Duration(seconds: 4), onTimeout: () => null);
    } catch (_) {
      acc = null;
    }
    if (!mounted) return;
    setState(() {
      _account = acc;
      _loadingAccount = false;
    });
    if (acc != null) {
      await _refresh();
    }
  }

  bool _needsDownload(WebDavEntry entry) {
    return CastWebDav.needsDownload(
      entry,
      _store.libraryByRemotePath(entry.path),
    );
  }

  bool _hasUpdate(WebDavEntry entry) {
    final local = _store.libraryByRemotePath(entry.path);
    if (local == null) return false;
    return CastWebDav.needsDownload(entry, local);
  }

  Future<void> _refresh() async {
    final acc = _account;
    if (acc == null || _loadingList || _downloading) return;
    final dir =
        _dirCtrl.text.trim().isEmpty ? _store.adDir : _dirCtrl.text.trim();
    FocusScope.of(context).unfocus();
    setState(() {
      _loadingList = true;
      _listError = null;
      _status = null;
    });
    try {
      final entries = await CastWebDav.listAdVideos(acc, dir);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loadingList = false;
        _selected.removeWhere(
          (path) => !entries.any((e) => e.path == path && _needsDownload(e)),
        );
      });
      await _store.setAdDir(dir);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _entries = <WebDavEntry>[];
        _listError = _friendly(e);
        _loadingList = false;
      });
    }
  }

  void _toggleAll() {
    final pending = _entries.where(_needsDownload).toList();
    setState(() {
      if (_selected.length >= pending.length && pending.isNotEmpty) {
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll(pending.map((e) => e.path));
      }
    });
  }

  String _extOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return '';
    final ext = name.substring(dot + 1).toLowerCase();
    return RegExp(r'^[a-z0-9]{1,5}$').hasMatch(ext) ? ext : '';
  }

  String _titleOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0) return name;
    return name.substring(0, dot);
  }

  Future<void> _downloadSelected() async {
    final acc = _account;
    if (acc == null || _downloading) return;
    final targets = _entries
        .where((e) => _selected.contains(e.path) && _needsDownload(e))
        .toList();
    if (targets.isEmpty) {
      _toast('先勾选要下载的视频');
      return;
    }
    await _store.ensureLoaded();
    final libDir = _store.libraryDir;
    if (libDir.isEmpty) {
      _toast('存储目录不可用，无法下载');
      return;
    }
    try {
      final dirObj = Directory(libDir);
      if (!await dirObj.exists()) await dirObj.create(recursive: true);
    } catch (_) {
      _toast('无法创建素材库目录');
      return;
    }
    if (!mounted) return;
    setState(() {
      _downloading = true;
      _dlTotal = targets.length;
      _dlIndex = 0;
      _dlReceived = 0;
      _dlBytes = 0;
      _dlName = '';
      _status = null;
    });
    var okCount = 0;
    final failures = <String>[];
    for (var i = 0; i < targets.length; i++) {
      if (!mounted) return;
      final entry = targets[i];
      setState(() {
        _dlIndex = i;
        _dlName = entry.name;
        _dlReceived = 0;
        _dlBytes = entry.size;
      });
      try {
        final existing = _store.libraryByRemotePath(entry.path);
        final id = existing?.id ?? newCastId('lib');
        final ext = _extOf(entry.name);
        final fileName =
            existing?.fileName ?? '$id${ext.isEmpty ? '.mp4' : '.$ext'}';
        final localPath = p.join(libDir, fileName);
        await CastWebDav.downloadVideo(
          account: acc,
          entry: entry,
          localPath: localPath,
          onProgress: (received, total) {
            if (!mounted) return;
            setState(() {
              _dlReceived = received;
              if (total > 0) _dlBytes = total;
            });
          },
        );
        final dur = await CastNative.probeVideoMs(localPath);
        var size = entry.size;
        if (size <= 0) {
          try {
            size = await File(localPath).length();
          } catch (_) {
            size = 0;
          }
        }
        await _store.upsertLibraryItem(
          CastLibraryItem(
            id: id,
            title: _titleOf(entry.name),
            fileName: fileName,
            path: localPath,
            remotePath: entry.path,
            sizeBytes: size,
            durationMs: dur,
            remoteModifiedMs: entry.modifiedMs,
          ),
        );
        okCount++;
      } catch (e) {
        failures.add('${entry.name}：${_friendly(e)}');
      }
    }
    if (!mounted) return;
    setState(() {
      _downloading = false;
      _selected.clear();
      _statusOk = failures.isEmpty;
      _status = failures.isEmpty
          ? '已下载 $okCount 条到广告库，到「选择广告」里勾选即可使用'
          : '已下载 $okCount 个；失败 ${failures.length} 个（${failures.first}）';
    });
    _toast(_status ?? '下载完成');
  }

  Future<void> _deleteLocal(CastLibraryItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: const Text('从广告库移除？'),
        content: Text(
          '会从广告库移除「${item.title}」并删除手机里下载的副本，同时取消它在广告列表里的勾选。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(primary: AppTheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _store.removeLibraryItem(item.id);
    if (!mounted) return;
    setState(() {
      _selected.remove(item.remotePath);
    });
    _toast('已从广告库移除「${item.title}」');
  }

  String _fmtDate(int ms) {
    if (ms <= 0) return '';
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '投屏排播 · 广告库',
      title: 'WebDAV 下载广告',
      caption: '把 WebDAV 目录里的广告视频下载到内部广告库，再到「选择广告」里勾选',
      bottomNavigationBar:
          _downloading ? _buildProgressBar() : _buildBottomBar(),
      body: AnimatedBuilder(
        animation: _store,
        builder: (context, _) => _buildBody(),
      ),
    );
  }

  Widget _buildBottomBar() {
    final pending = _entries.where(_needsDownload).toList();
    final canUse = _account != null && pending.isNotEmpty && !_loadingList;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: Row(
        children: [
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: canUse ? _toggleAll : null,
            child: Text(
              (canUse && _selected.length >= pending.length) ? '取消全选' : '全选',
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: (_account != null && _selected.isNotEmpty)
                  ? _downloadSelected
                  : null,
              icon: const Icon(Icons.download_rounded, size: 18),
              label: Text('下载所选（${_selected.length}）'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressBar() {
    final ratio =
        _dlBytes > 0 ? (_dlReceived / _dlBytes).clamp(0.0, 1.0) : null;
    String two(int n) => n.toString().padLeft(2, '0');
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: ratio, minHeight: 6),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  '正在下载 ${_dlIndex + 1}/$_dlTotal'
                  '${_dlName.isEmpty ? '' : ' · $_dlName'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.inkSoft,
                  ),
                ),
              ),
              Text(
                '${_dlBytes > 0 ? '${formatCastSize(_dlReceived)} / ' : ''}'
                '${formatCastSize(_dlBytes)}',
                style: TextStyle(
                  fontSize: 11,
                  color: AppTheme.muted,
                  fontFeatures: AppTheme.tabular,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '下载中请保持 App 在前台，完成后进入广告库，再到「选择广告」里勾选（${two(_dlIndex + 1)}/${two(_dlTotal)}）',
            style: TextStyle(fontSize: 10.5, color: AppTheme.muted),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _buildAccountCard(),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _dirCtrl,
                enabled: _account != null && !_downloading,
                decoration: const InputDecoration(
                  labelText: '广告目录（WebDAV 上的路径）',
                  hintText: 'ranzhi/ads',
                  isDense: true,
                ),
                onSubmitted: (_) => _refresh(),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 46),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: (_account == null || _loadingList || _downloading)
                  ? null
                  : _refresh,
              child: Text(_loadingList ? '读取中…' : '刷新列表'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_status != null) ...[
          RzInfoNote(
            tone: _statusOk ? RzNoteTone.success : RzNoteTone.warn,
            text: _status!,
          ),
          const SizedBox(height: 12),
        ],
        if (_loadingAccount) ...[
          const SizedBox(height: 18),
          Center(
            child: Column(
              children: [
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(height: 10),
                Text(
                  '正在读取 WebDAV 账号…',
                  style: TextStyle(fontSize: 12, color: AppTheme.muted),
                ),
              ],
            ),
          ),
        ] else if (_account == null) ...[
          const RzInfoNote(
            tone: RzNoteTone.warn,
            text:
                '还没有配置 WebDAV 服务器。请先到外层「设置 → WebDAV 服务器」添加账号（和时光记、攻略备份共用同一个账号），再回来同步广告素材。',
          ),
        ] else if (_loadingList) ...[
          const SizedBox(height: 18),
          Center(
            child: Column(
              children: [
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(height: 10),
                Text(
                  '正在读取云端目录…',
                  style: TextStyle(fontSize: 12, color: AppTheme.muted),
                ),
              ],
            ),
          ),
        ] else if (_listError != null) ...[
          RzInfoNote(tone: RzNoteTone.warn, text: _listError!),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('重新读取目录'),
          ),
        ] else if (_entries.isEmpty) ...[
          const RzInfoNote(
            tone: RzNoteTone.neutral,
            text: '这个目录里没有视频文件。支持 mp4、m4v、mov、mkv、webm、avi、3gp、ts，'
                '把广告视频放进该目录后点「刷新列表」。',
          ),
        ] else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
            child: Text(
              '目录里有 ${_entries.length} 个视频 · 广告库共 ${_store.library.length} 条',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.inkSoft,
              ),
            ),
          ),
          for (final entry in _entries) ...[
            _buildEntryTile(entry),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 6),
          const RzInfoNote(
            tone: RzNoteTone.neutral,
            text: '只读取并下载云端文件，不会删除或修改 WebDAV 上的内容；下载会消耗流量，建议在 Wi-Fi 下进行。',
          ),
        ],
      ],
    );
  }

  Widget _buildAccountCard() {
    if (_loadingAccount) return const SizedBox.shrink();
    final acc = _account;
    if (acc == null) return const SizedBox.shrink();
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      child: Row(
        children: [
          const RzIconBadge(
            icon: Icons.cloud_done_outlined,
            size: 36,
            color: AppTheme.success,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '已连接 WebDAV：${acc.displayName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.ink,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  acc.serverUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: AppTheme.muted,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEntryTile(WebDavEntry entry) {
    final local = _store.libraryByRemotePath(entry.path);
    final needs = _needsDownload(entry);
    final updated = _hasUpdate(entry);
    final selected = _selected.contains(entry.path);
    final subtitleParts = <String>[
      if (entry.size > 0) formatCastSize(entry.size),
      if (entry.modifiedMs > 0) _fmtDate(entry.modifiedMs),
    ];
    return RzSheet(
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: (_downloading || !needs)
              ? null
              : () {
                  setState(() {
                    if (selected) {
                      _selected.remove(entry.path);
                    } else {
                      _selected.add(entry.path);
                    }
                  });
                },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 6, 8),
            child: Row(
              children: [
                if (needs)
                  Checkbox(
                    value: selected,
                    onChanged: _downloading
                        ? null
                        : (v) {
                            setState(() {
                              if (v == true) {
                                _selected.add(entry.path);
                              } else {
                                _selected.remove(entry.path);
                              }
                            });
                          },
                  )
                else
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Icon(
                      Icons.check_circle_rounded,
                      size: 20,
                      color: AppTheme.success,
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.ink,
                          height: 1.3,
                        ),
                      ),
                      if (subtitleParts.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitleParts.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: AppTheme.muted,
                            fontFeatures: AppTheme.tabular,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                if (updated)
                  const RzTag('有更新', color: AppTheme.warn)
                else if (local != null)
                  const RzTag('已入库', color: AppTheme.success)
                else
                  RzTag('未下载', color: AppTheme.muted),
                if (local != null && !_downloading)
                  IconButton(
                    tooltip: '从广告库移除',
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 34, minHeight: 34),
                    onPressed: () => _deleteLocal(local),
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: AppTheme.faint,
                    ),
                  )
                else
                  const SizedBox(width: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
