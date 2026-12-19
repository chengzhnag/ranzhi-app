import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/moment_models.dart';
import '../data/moments_store.dart';
import 'moments_widgets.dart';

/// 双图并排对比：左边是较早的记录，右边是较晚的记录。
class MomentsComparePage extends StatelessWidget {
  final String themeName;
  final MomentEntry earlier;
  final MomentEntry later;

  const MomentsComparePage({
    Key? key,
    required this.themeName,
    required this.earlier,
    required this.later,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final store = MomentsStore.instance;
    final gap = daysBetweenYmd(earlier.date, later.date);
    final caption = gap == 0
        ? '$themeName · 同一天的两条记录'
        : '$themeName · 相隔 $gap 天';
    return RzScaffold(
      eyebrow: '时光记 · 对比',
      title: '并排看变化',
      caption: caption,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RzReveal(
              delayMs: 0,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _ComparePane(
                      entry: earlier,
                      label: '较早',
                      labelColor: AppTheme.primary,
                      photoPath: store.photoPathOf(earlier),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ComparePane(
                      entry: later,
                      label: '较晚',
                      labelColor: AppTheme.success,
                      photoPath: store.photoPathOf(later),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            RzReveal(
              delayMs: 60,
              child: RzInfoNote(
                tone: RzNoteTone.neutral,
                text: gap == 0
                    ? '两条记录是同一天拍的，可以对比不同时刻的样子。'
                    : '从「${dotDate(earlier.date)}」到「${dotDate(later.date)}」，这段时间里的变化都在这两张照片里。',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ComparePane extends StatelessWidget {
  final MomentEntry entry;
  final String label;
  final Color labelColor;
  final String photoPath;

  const _ComparePane({
    Key? key,
    required this.entry,
    required this.label,
    required this.labelColor,
    required this.photoPath,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final note = entry.note.trim();
    return RzSheet(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: AspectRatio(
              aspectRatio: 3 / 4,
              child: MomentsPhoto(
                entry: entry,
                photoPath: photoPath,
                fit: BoxFit.cover,
                fallbackCacheWidth: 760,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 9, 4, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RzTag(label, color: labelColor),
                const SizedBox(height: 6),
                Text(
                  dotDate(entry.date),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                    color: AppTheme.ink,
                    letterSpacing: 0.1,
                    fontFeatures: AppTheme.tabular,
                  ),
                ),
                if (note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      note,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: AppTheme.inkSoft,
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '未写备注',
                      style: TextStyle(fontSize: 11.5, color: AppTheme.faint),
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
