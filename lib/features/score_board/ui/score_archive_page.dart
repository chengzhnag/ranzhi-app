import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../data/score_models.dart';
import '../data/score_store.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 对局存档页：历史对局列表 + 详情。
class ScoreArchivePage extends StatefulWidget {
  const ScoreArchivePage({Key? key}) : super(key: key);

  @override
  State<ScoreArchivePage> createState() => _ScoreArchivePageState();
}

class _ScoreArchivePageState extends State<ScoreArchivePage> {
  final _store = ScoreStore.instance;

  @override
  void initState() {
    super.initState();
    _store.addListener(_onChanged);
  }

  @override
  void dispose() {
    _store.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _openDetail(ScoreArchive archive) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ScoreArchiveDetailPage(archive: archive),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = _store.archives;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('对局存档'),
        backgroundColor: AppTheme.surface,
        elevation: 0,
        actions: [
          if (list.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.delete_sweep_outlined),
              tooltip: '清空存档',
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => RzDialog(
                    title: const Text('清空全部存档？'),
                    content: const Text('此操作不可恢复。'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        child: const Text('取消'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        child: const Text('清空', style: TextStyle(color: Colors.redAccent)),
                      ),
                    ],
                  ),
                );
                if (ok == true) await _store.clear();
              },
            ),
        ],
      ),
      body: list.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.history_rounded, size: 48, color: AppTheme.hairlineStrong),
                  const SizedBox(height: 12),
                  Text(
                    '还没有对局存档',
                    style: TextStyle(fontSize: 14, color: AppTheme.muted),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '结束一局后会自动存入这里',
                    style: TextStyle(fontSize: 12, color: AppTheme.faint),
                  ),
                ],
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final a = list[i];
                final date = DateTime.fromMillisecondsSinceEpoch(a.createdAt);
                final dateText =
                    '${date.month}月${date.day}日 ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
                return Dismissible(
                  key: ValueKey(a.id),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 20),
                    decoration: BoxDecoration(
                      color: Colors.redAccent,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.delete_rounded, color: Colors.white),
                  ),
                  confirmDismiss: (_) async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => RzDialog(
                        title: const Text('删除这条存档？'),
                        content: const Text('删除后无法恢复。'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(false),
                            child: const Text('取消'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(true),
                            child: const Text(
                              '删除',
                              style: TextStyle(color: Colors.redAccent),
                            ),
                          ),
                        ],
                      ),
                    );
                    return ok ?? false;
                  },
                  onDismissed: (_) => _store.remove(a.id),
                  child: InkWell(
                    onTap: () => _openDetail(a),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppTheme.hairline),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: AppTheme.primaryWash,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(Icons.scoreboard_rounded, color: AppTheme.primary, size: 21),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  a.title,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.ink,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '$dateText · ${a.room.playerCount}人 · ${a.room.settleTemplate.label} · ${a.room.records.length}次变更',
                                  style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded, size: 20),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// 存档详情：最终排名 + 全部变更记录。
class ScoreArchiveDetailPage extends StatelessWidget {
  final ScoreArchive archive;

  const ScoreArchiveDetailPage({Key? key, required this.archive}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final ranked = archive.room.settledPlayers();
    final records = archive.room.records.reversed.toList();
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('对局详情'),
        backgroundColor: AppTheme.surface,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          _section('最终排名'),
          const SizedBox(height: 8),
          ...ranked.asMap().entries.map((e) => _rankRow(e.key + 1, e.value)),
          const SizedBox(height: 20),
          _section('变更记录'),
          const SizedBox(height: 8),
          if (records.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: Text('无', style: TextStyle(color: Colors.grey))),
            )
          else
            ...records.map(_recordRow),
        ],
      ),
    );
  }

  Widget _section(String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: AppTheme.primary,
      ),
    );
  }

  Widget _rankRow(int rank, ScorePlayer p) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Row(
        children: [
          Text('$rank', style: TextStyle(fontSize: 13, color: AppTheme.muted)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              p.name,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.ink),
            ),
          ),
          Text(
            '${p.score > 0 ? '+' : ''}${p.score}',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
                  color: p.score > 0
                      ? AppTheme.error
                      : (p.score < 0 ? AppTheme.success : AppTheme.ink),
            ),
          ),
        ],
      ),
    );
  }

  Widget _recordRow(ScoreRecord r) {
    final time = DateTime.fromMillisecondsSinceEpoch(r.at);
    final hhmm = '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}:'
        '${time.second.toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 58,
            child: Text(
              hhmm,
              style: TextStyle(
                fontSize: 11,
                color: AppTheme.muted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Expanded(
            child: Text(
              '${r.actorName} ${r.actorId == 'host' ? '调整' : '给'} ${r.targetName} ${r.delta > 0 ? '+' : ''}${r.delta} → ${r.score}',
              style: TextStyle(fontSize: 12.5, color: AppTheme.inkSoft),
            ),
          ),
        ],
      ),
    );
  }
}
