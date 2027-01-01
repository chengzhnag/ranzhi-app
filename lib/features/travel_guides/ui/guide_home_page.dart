import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/guide_models.dart';
import '../data/guide_store.dart';
import 'guide_detail_page.dart';
import 'guide_paste_page.dart';
import 'guide_rename_dialog.dart';
import 'guide_sync_page.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 行迹攻略 首页：攻略列表 + 新建入口 + 云备份入口。
class GuideHomePage extends StatefulWidget {
  const GuideHomePage({Key? key}) : super(key: key);

  @override
  State<GuideHomePage> createState() => _GuideHomePageState();
}

class _GuideHomePageState extends State<GuideHomePage> {
  final TravelGuideStore _store = TravelGuideStore.instance;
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

  String _fmtUpdated(int ms) {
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

  Future<void> _newGuide() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const GuidePastePage()),
    );
  }

  Future<void> _openGuide(TravelGuide guide) async {
    final deleted = await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => GuideDetailPage(guideId: guide.id)),
    );
    // 在详情页删除了这份攻略时，回到首页仍可撤销。
    if (deleted == true && mounted && _store.guideById(guide.id) == null) {
      _showDeletedUndo(guide);
    }
  }

  Future<void> _openSync() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const GuideSyncPage()),
    );
  }

  Future<void> _renameGuide(TravelGuide guide) async {
    final name = await showGuideRenameDialog(
      context,
      initialTitle: guide.title,
    );
    if (name == null || name.trim().isEmpty) return;
    await _store.renameGuide(guide.id, name);
  }

  Future<void> _deleteGuide(TravelGuide guide) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => RzDialog(
        title: const Text('删除这份攻略？'),
        content: Text(
          '「${guide.title}」和其中的 ${guide.sections.length} 节会被删除，删除后无法恢复；已经备份到云端的文件不会自动删除。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(primary: AppTheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _store.deleteGuide(guide.id);
    if (!mounted) return;
    _showDeletedUndo(guide);
  }

  /// 删除攻略后弹出带「撤销」的提示条，误删也能一键恢复。
  void _showDeletedUndo(TravelGuide guide) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已删除「${guide.title}」'),
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () {
              _store.restoreGuide(guide);
            },
          ),
        ),
      );
  }

  void _onCardAction(TravelGuide guide, String action) {
    if (action == 'rename') {
      _renameGuide(guide);
    } else if (action == 'delete') {
      _deleteGuide(guide);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '模块 03',
      title: '行迹攻略',
      caption: '把想去的地方，拼成自己的行程',
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: RzHeaderButton(
            icon: Icons.cloud_outlined,
            tooltip: '云同步与备份',
            onTap: _openSync,
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: RzHeaderButton(
            icon: Icons.add_rounded,
            tooltip: '新建攻略',
            onTap: _newGuide,
          ),
        ),
      ],
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 6, 16, 10),
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: _newGuide,
          icon: const Icon(Icons.content_paste_rounded, size: 18),
          label: const Text('新建攻略（粘贴文本）'),
        ),
      ),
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
    final guides = _store.guides;
    if (guides.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: const [
          SizedBox(height: 26),
          RzEmptyState(
            icon: Icons.map_outlined,
            title: '还没有攻略',
            hint: '把 AI 生成或网上的攻略整段粘贴进来，\n点选想去的地方，拼成自己的行程。',
          ),
          SizedBox(height: 18),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: RzInfoNote(
              tone: RzNoteTone.neutral,
              text: '攻略保存在本机；可以导出成图片分享，也可以备份到自己的 WebDAV 或导出备份文件，换手机不丢。',
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
          child: Row(
            children: [
              Text(
                '${guides.length} 份攻略',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.inkSoft,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Container(
                  width: 3,
                  height: 3,
                  decoration: BoxDecoration(
                    color: AppTheme.faint,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Text(
                '共 ${_store.totalSections()} 节',
                style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 24),
            itemCount: guides.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) => RzReveal(
              delayMs: index < 6 ? index * 45 : 0,
              child: _GuideCard(
                guide: guides[index],
                updatedText: _fmtUpdated(guides[index].updatedAt),
                onTap: () => _openGuide(guides[index]),
                onAction: (a) => _onCardAction(guides[index], a),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _GuideCard extends StatelessWidget {
  final TravelGuide guide;
  final String updatedText;
  final VoidCallback onTap;
  final ValueChanged<String> onAction;

  const _GuideCard({
    Key? key,
    required this.guide,
    required this.updatedText,
    required this.onTap,
    required this.onAction,
  }) : super(key: key);

  PopupMenuItem<String> _item(
    String value,
    IconData icon,
    String label,
    Color color,
  ) {
    return PopupMenuItem<String>(
      value: value,
      height: 40,
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 9),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final names = guide.sections.map((s) => s.name).toList();
    final preview = names.isEmpty
        ? ''
        : (names.length <= 3
            ? names.join(' · ')
            : '${names.take(3).join(' · ')} …');
    return RzSheet(
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 2, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RzIconBadge(
                  icon: Icons.route_outlined,
                  size: 40,
                  color: AppTheme.primary,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        guide.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.ink,
                          height: 1.3,
                          letterSpacing: -0.1,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '共 ${guide.sections.length} 节 · 修改于 $updatedText',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: AppTheme.muted,
                          height: 1.35,
                          fontFeatures: AppTheme.tabular,
                        ),
                      ),
                      if (preview.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppTheme.inkSoft,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: '更多',
                  padding: EdgeInsets.zero,
                  offset: const Offset(0, 38),
                  color: AppTheme.surface,
                  elevation: 8,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: AppTheme.hairline),
                  ),
                  onSelected: onAction,
                  itemBuilder: (ctx) => [
                    _item('rename', Icons.edit_outlined, '重命名', AppTheme.ink),
                    _item(
                      'delete',
                      Icons.delete_outline_rounded,
                      '删除',
                      AppTheme.error,
                    ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(
                      Icons.more_horiz_rounded,
                      size: 19,
                      color: AppTheme.faint,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
