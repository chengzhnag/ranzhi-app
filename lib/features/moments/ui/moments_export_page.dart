import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/moment_models.dart';
import '../data/moments_exporter.dart';
import '../data/moments_store.dart';

/// 导出页：选范围（该主题 / 全部主题），打包 ZIP（原图 + 离线时间轴网页），
/// 通过系统文件保存界面让用户自选保存位置。
class MomentsExportPage extends StatefulWidget {
  /// 从主题页进入时带上主题 id；从首页或为空时默认导出全部。
  final String? initialThemeId;

  const MomentsExportPage({Key? key, this.initialThemeId}) : super(key: key);

  @override
  State<MomentsExportPage> createState() => _MomentsExportPageState();
}

class _MomentsExportPageState extends State<MomentsExportPage> {
  final MomentsStore _store = MomentsStore.instance;
  bool _ready = false;
  bool _busy = false;

  /// 当前选择的主题；null 表示导出全部主题。
  String? _selectedThemeId;

  /// 打包进度。
  int _progressDone = 0;
  int _progressTotal = 0;

  @override
  void initState() {
    super.initState();
    _selectedThemeId = widget.initialThemeId;
    _init();
  }

  Future<void> _init() async {
    await _store.ensureLoaded();
    if (!mounted) return;
    if (_selectedThemeId != null && _store.themeById(_selectedThemeId!) == null) {
      _selectedThemeId = null;
    }
    setState(() => _ready = true);
  }

  Future<void> _export() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _progressDone = 0;
      _progressTotal = 0;
    });
    try {
      final outcome = await MomentsExporter.export(
        allThemes: _selectedThemeId == null,
        onlyThemeId: _selectedThemeId,
        onProgress: (done, total) {
          if (!mounted || !_busy) return;
          setState(() {
            _progressDone = done;
            _progressTotal = total;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progressDone = 0;
        _progressTotal = 0;
      });
      if (!outcome.saved) return; // 用户在系统界面取消
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '已导出 ${outcome.entryCount} 条记录（${outcome.themeCount} 个主题）',
            ),
            duration: const Duration(seconds: 3),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progressDone = 0;
        _progressTotal = 0;
      });
      final s = e.toString();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('导出失败：${s.startsWith('Exception: ') ? s.substring(11) : s}'),
            duration: const Duration(seconds: 4),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const RzScaffold(
        eyebrow: '时光记 · 导出',
        title: '导出相册',
        body: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    final onlyTheme = _selectedThemeId == null
        ? null
        : _store.themeById(_selectedThemeId!);
    final allThemes = _store.themes;
    final selectedThemes =
        onlyTheme == null ? allThemes : <MomentTheme>[onlyTheme];

    // 与导出器保持同一统计口径：只要记录里还有任意一张照片文件就算可导出。
    final entryCounts = <String, int>{};
    for (final t in allThemes) {
      entryCounts[t.id] = _store
          .entriesOf(t.id)
          .where((e) => _store.existingPhotoIds(e).isNotEmpty)
          .length;
    }
    var allCount = 0;
    for (final t in allThemes) {
      allCount += entryCounts[t.id] ?? 0;
    }
    final onlyCount = onlyTheme == null ? 0 : (entryCounts[onlyTheme.id] ?? 0);
    final totalThemes =
        selectedThemes.where((t) => (entryCounts[t.id] ?? 0) > 0).length;
    final totalEntries = onlyTheme == null ? allCount : onlyCount;

    final canExport = totalEntries > 0 && !_busy;

    return RzScaffold(
      eyebrow: '时光记 · 导出',
      title: '导出相册',
      caption: '原图与时间轴网页打包成 ZIP，保存位置由你在系统界面里选',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          const RzSectionTitle(
            title: '导出范围',
            subtitle: '只导出带照片的记录，可选全部或某一个主题',
          ),
          _ScopeTile(
            selected: onlyTheme == null,
            title: '导出全部主题',
            subtitle: '${allThemes.length} 个主题 · 共 $allCount 条带照片的记录',
            onTap: (_busy || onlyTheme == null)
                ? null
                : () => setState(() => _selectedThemeId = null),
          ),
          const SizedBox(height: 10),
          ...allThemes.map((t) {
            final n = entryCounts[t.id] ?? 0;
            final desc = t.description.trim();
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ScopeTile(
                selected: onlyTheme?.id == t.id,
                title: t.name,
                subtitle: n == 0
                    ? '还没有带照片的记录'
                    : (desc.isEmpty
                        ? '$n 条带照片的记录 · 只生成这个主题的时间轴'
                        : '$n 条带照片的记录 · $desc'),
                onTap: (_busy || n == 0)
                    ? null
                    : () => setState(() => _selectedThemeId = t.id),
              ),
            );
          }),
          const SizedBox(height: 20),
          const RzSectionTitle(
            title: 'ZIP 里有什么',
            subtitle: '解压后双击 index.html，用浏览器离线就能看',
          ),
          RzSheet(
            child: Column(
              children: const [
                _InfoRow(
                  icon: Icons.photo_outlined,
                  title: '原图照片',
                  subtitle: '按主题分文件夹保存，不压缩画质',
                ),
                Divider(height: 1, indent: 56),
                _InfoRow(
                  icon: Icons.language_rounded,
                  title: 'index.html 时间轴',
                  subtitle: '每个主题一节，日期与备注按时间顺序展示',
                ),
                Divider(height: 1, indent: 56),
                _InfoRow(
                  icon: Icons.photo_library_outlined,
                  title: '导出的照片不经过图库',
                  subtitle: '直接保存成 ZIP 文件，你选存到文件/网盘/U 盘都行',
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const RzInfoNote(
            tone: RzNoteTone.neutral,
            text: '如果只想把照片留在然之里，可以不导出；需要备份到自己的云盘，用首页右上角的 WebDAV 备份即可。',
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: canExport ? _export : null,
            icon: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  )
                : const Icon(Icons.file_download_outlined, size: 19),
            label: Text(
              _busy
                  ? (_progressTotal > 0
                      ? (_progressDone >= _progressTotal
                          ? '请选择保存位置并保存…'
                          : '正在打包 $_progressDone / $_progressTotal…')
                      : '正在准备…')
                  : (totalEntries == 0
                      ? '没有可导出的照片'
                      : '选择保存位置并导出（$totalThemes 个主题 / $totalEntries 条）'),
            ),
          ),
          if (_busy && _progressTotal > 0) ...[
            const SizedBox(height: 10),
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
                '已处理 $_progressDone / 共 $_progressTotal 项',
                style: TextStyle(fontSize: 11, color: AppTheme.muted),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ScopeTile extends StatelessWidget {
  final bool selected;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  const _ScopeTile({
    Key? key,
    required this.selected,
    required this.title,
    required this.subtitle,
    this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          decoration: BoxDecoration(
            color: selected ? AppTheme.primaryWash.withOpacity(0.55) : AppTheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? AppTheme.primary : AppTheme.hairline,
              width: 1.4,
            ),
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? AppTheme.primary : Colors.transparent,
                  border: Border.all(
                    color: selected ? AppTheme.primary : AppTheme.hairlineStrong,
                    width: 1.5,
                  ),
                ),
                child: selected
                    ? const Icon(Icons.check_rounded, size: 13, color: Colors.white)
                    : null,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: disabled ? AppTheme.muted : AppTheme.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.muted,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _InfoRow({
    Key? key,
    required this.icon,
    required this.title,
    required this.subtitle,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      child: Row(
        children: [
          RzIconBadge(icon: icon, size: 34, color: AppTheme.primary),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.ink,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.muted,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
