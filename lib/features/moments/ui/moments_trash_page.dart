import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/moment_models.dart';
import '../data/moments_native.dart';
import '../data/moments_store.dart';
import 'moments_widgets.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 回收站：删除的主题/记录保留 30 天，可恢复或彻底删除，过期自动清理。
class MomentsTrashPage extends StatefulWidget {
  const MomentsTrashPage({Key? key}) : super(key: key);

  @override
  State<MomentsTrashPage> createState() => _MomentsTrashPageState();
}

class _MomentsTrashPageState extends State<MomentsTrashPage> {
  final MomentsStore _store = MomentsStore.instance;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _store.ensureLoaded();
    if (!mounted) return;
    setState(() => _ready = true);
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
  }

  String _deletedHint(int? deletedAt) {
    if (deletedAt == null) return '';
    final t = DateTime.fromMillisecondsSinceEpoch(deletedAt);
    final expire = t.add(const Duration(days: MomentsStore.trashRetentionDays));
    final leftDays = expire.difference(DateTime.now()).inDays;
    String two(int n) => n.toString().padLeft(2, '0');
    final date = '${t.month}月${t.day}日 ${two(t.hour)}:${two(t.minute)} 删除';
    if (leftDays <= 0) return '$date · 即将清理';
    return '$date · 还剩 $leftDays 天';
  }

  Future<void> _confirmPurge({required String title, required String content, required Future<void> Function() action}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(primary: AppTheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('彻底删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await action();
      _toast('已彻底删除');
    } catch (e) {
      _toast('操作失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '时光记 · 回收站',
      title: '回收站',
      caption: '删除的主题和记录保留 ${MomentsStore.trashRetentionDays} 天，过期自动清理',
      body: !_ready
          ? const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : AnimatedBuilder(
              animation: _store,
              builder: (context, _) => _buildBody(),
            ),
    );
  }

  Widget _buildBody() {
    final themes = _store.trashedThemes;
    final entries = _store.trashedEntries;
    if (themes.isEmpty && entries.isEmpty) {
      return const Center(
        child: RzEmptyState(
          icon: Icons.delete_outline_rounded,
          title: '回收站是空的',
          hint: '删除的主题和记录会先放到这里，\n30 天内随时可以恢复。',
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        if (themes.isNotEmpty) ...[
          RzSectionTitle(
            title: '主题（${themes.length}）',
            subtitle: '恢复主题会把它里面的记录一起恢复',
          ),
          for (final t in themes) _buildThemeCard(t),
          if (entries.isNotEmpty) const SizedBox(height: 14),
        ],
        if (entries.isNotEmpty) ...[
          RzSectionTitle(
            title: '记录（${entries.length}）',
            subtitle: '只恢复了单条记录，原图仍在私有目录里',
          ),
          for (final e in entries) _buildEntryCard(e),
        ],
        const SizedBox(height: 10),
        const RzInfoNote(
          tone: RzNoteTone.neutral,
          text: '回收站里的内容不会导出，也不会备份到云端；彻底删除后照片文件将无法找回。',
        ),
      ],
    );
  }

  Widget _buildThemeCard(MomentTheme theme) {
    final count = _store.trashedEntryCountOf(theme.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: RzSheet(
        padding: const EdgeInsets.fromLTRB(12, 11, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                RzIconBadge(
                  icon: Icons.collections_bookmark_outlined,
                  size: 36,
                  color: AppTheme.primary,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        theme.name,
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
                        '$count 条记录 · ${_deletedHint(theme.deletedAt)}',
                        style: TextStyle(fontSize: 11, color: AppTheme.muted, height: 1.4),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  style: TextButton.styleFrom(
                    primary: AppTheme.primary,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () async {
                    try {
                      await _store.restoreTheme(theme.id);
                      final restored = _store.themeById(theme.id);
                      if (restored != null && restored.reminder != null) {
                        try {
                          await MomentsNative.applyThemeReminder(restored);
                        } catch (_) {
                          // 提醒重排失败不影响主题恢复，下次保存提醒会重新设置。
                        }
                      }
                      _toast('已恢复「${theme.name}」');
                    } catch (e) {
                      _toast('恢复失败：$e');
                    }
                  },
                  icon: const Icon(Icons.restore_rounded, size: 16),
                  label: const Text('恢复'),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    primary: AppTheme.error,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _confirmPurge(
                    title: '彻底删除「${theme.name}」？',
                    content: '这个主题和其中的 $count 条记录、所有照片都会被永久删除，无法恢复。',
                    action: () async {
                      await _store.purgeTheme(theme.id);
                      await MomentsNative.cancelReminder(theme.id);
                    },
                  ),
                  icon: const Icon(Icons.delete_forever_outlined, size: 16),
                  label: const Text('彻底删除'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEntryCard(MomentEntry entry) {
    final theme = _store.themeById(entry.themeId);
    final note = entry.note.trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: RzSheet(
        padding: const EdgeInsets.fromLTRB(10, 10, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: SizedBox(
                    width: 52,
                    height: 52,
                    child: MomentsPhoto(
                      photoId: entry.coverPhotoId,
                      photoPath: _store.photoPathOf(entry),
                      fit: BoxFit.cover,
                      fallbackCacheWidth: 160,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            dotDate(entry.date),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.ink,
                              fontFeatures: AppTheme.tabular,
                            ),
                          ),
                          if (entry.photoCount > 1) ...[
                            const SizedBox(width: 6),
                            Text(
                              '${entry.photoCount} 张',
                              style: TextStyle(fontSize: 10.5, color: AppTheme.muted),
                            ),
                          ],
                        ],
                      ),
                      if (note.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            note,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.inkSoft,
                              height: 1.4,
                            ),
                          ),
                        ),
                      const SizedBox(height: 2),
                      Text(
                        '${theme?.name ?? '原主题已删除'} · ${_deletedHint(entry.deletedAt)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10.5, color: AppTheme.faint),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  style: TextButton.styleFrom(
                    primary: AppTheme.primary,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () async {
                    await _store.restoreEntry(entry.id);
                    _toast('已恢复这条记录');
                  },
                  icon: const Icon(Icons.restore_rounded, size: 16),
                  label: const Text('恢复'),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    primary: AppTheme.error,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _confirmPurge(
                    title: '彻底删除这条记录？',
                    content: '这条记录的 ${entry.photoCount} 张照片和备注会被永久删除，无法恢复。',
                    action: () => _store.purgeEntry(entry.id),
                  ),
                  icon: const Icon(Icons.delete_forever_outlined, size: 16),
                  label: const Text('彻底删除'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
