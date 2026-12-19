import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/moment_models.dart';
import '../data/moments_store.dart';
import 'moments_widgets.dart';

/// 双图对比：较早的记录 vs 较晚的记录。
/// 支持「并排」与「滑动」两种方式：滑动模式拖动中间分隔线，
/// 左边露出较早的照片，右边露出较晚的照片。
class MomentsComparePage extends StatefulWidget {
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
  State<MomentsComparePage> createState() => _MomentsComparePageState();
}

class _MomentsComparePageState extends State<MomentsComparePage> {
  bool _slider = false;
  double _fraction = 0.5;

  /// 左右两边各自正在对比的照片下标（多图记录可翻看）。
  int _earlierIndex = 0;
  int _laterIndex = 0;

  List<String> _photoIdsOf(MomentEntry e) {
    final ids = MomentsStore.instance.existingPhotoIds(e);
    return ids.isEmpty ? <String>[e.coverPhotoId] : ids;
  }

  void _changePhoto({
    required bool earlier,
    required int delta,
    required int count,
  }) {
    if (count <= 1) return;
    setState(() {
      if (earlier) {
        final cur = _earlierIndex.clamp(0, count - 1).toInt();
        _earlierIndex = (cur + delta + count) % count;
      } else {
        final cur = _laterIndex.clamp(0, count - 1).toInt();
        _laterIndex = (cur + delta + count) % count;
      }
    });
  }

  String _multiHint(int eCount, int lCount) {
    if (eCount <= 1 && lCount <= 1) return '';
    return '；多图记录可点照片上的箭头换一张对比';
  }

  @override
  Widget build(BuildContext context) {
    final store = MomentsStore.instance;
    final earlierIds = _photoIdsOf(widget.earlier);
    final laterIds = _photoIdsOf(widget.later);
    final ei = _earlierIndex.clamp(0, earlierIds.length - 1).toInt();
    final li = _laterIndex.clamp(0, laterIds.length - 1).toInt();
    final gap = daysBetweenYmd(widget.earlier.date, widget.later.date);
    final caption = gap == 0
        ? '${widget.themeName} · 同一天的两条记录'
        : '${widget.themeName} · 相隔 $gap 天';
    return RzScaffold(
      eyebrow: '时光记 · 对比',
      title: _slider ? '滑动看变化' : '并排看变化',
      caption: caption,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RzReveal(
              delayMs: 0,
              child: _ModeSwitch(
                slider: _slider,
                onChanged: (v) => setState(() => _slider = v),
              ),
            ),
            const SizedBox(height: 12),
            if (_slider)
              _buildSlider(
                store,
                earlierPhotoId: earlierIds[ei],
                laterPhotoId: laterIds[li],
                earlierIndex: ei,
                earlierCount: earlierIds.length,
                laterIndex: li,
                laterCount: laterIds.length,
              )
            else
              _buildSideBySide(
                store,
                earlierPhotoId: earlierIds[ei],
                laterPhotoId: laterIds[li],
                earlierIndex: ei,
                earlierCount: earlierIds.length,
                laterIndex: li,
                laterCount: laterIds.length,
              ),
            const SizedBox(height: 14),
            RzReveal(
              delayMs: 60,
              child: RzInfoNote(
                tone: RzNoteTone.neutral,
                text: gap == 0
                    ? '两条记录是同一天拍的，可以对比不同时刻的样子${_multiHint(earlierIds.length, laterIds.length)}。'
                    : (_slider
                        ? '左右拖动分隔线：左边是较早的「${dotDate(widget.earlier.date)}」，右边是较晚的「${dotDate(widget.later.date)}」${_multiHint(earlierIds.length, laterIds.length)}。'
                        : '从「${dotDate(widget.earlier.date)}」到「${dotDate(widget.later.date)}」，这段时间里的变化都在这两张照片里${_multiHint(earlierIds.length, laterIds.length)}。'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSideBySide(
    MomentsStore store, {
    required String earlierPhotoId,
    required String laterPhotoId,
    required int earlierIndex,
    required int earlierCount,
    required int laterIndex,
    required int laterCount,
  }) {
    return RzReveal(
      delayMs: 30,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _ComparePane(
              entry: widget.earlier,
              label: '较早',
              labelColor: AppTheme.primary,
              photoId: earlierPhotoId,
              photoPath: store.photoPathOfId(widget.earlier.themeId, earlierPhotoId),
              photoIndex: earlierIndex,
              photoCount: earlierCount,
              onPrev: earlierCount > 1
                  ? () => _changePhoto(
                        earlier: true,
                        delta: -1,
                        count: earlierCount,
                      )
                  : null,
              onNext: earlierCount > 1
                  ? () => _changePhoto(
                        earlier: true,
                        delta: 1,
                        count: earlierCount,
                      )
                  : null,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _ComparePane(
              entry: widget.later,
              label: '较晚',
              labelColor: AppTheme.success,
              photoId: laterPhotoId,
              photoPath: store.photoPathOfId(widget.later.themeId, laterPhotoId),
              photoIndex: laterIndex,
              photoCount: laterCount,
              onPrev: laterCount > 1
                  ? () => _changePhoto(
                        earlier: false,
                        delta: -1,
                        count: laterCount,
                      )
                  : null,
              onNext: laterCount > 1
                  ? () => _changePhoto(
                        earlier: false,
                        delta: 1,
                        count: laterCount,
                      )
                  : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSlider(
    MomentsStore store, {
    required String earlierPhotoId,
    required String laterPhotoId,
    required int earlierIndex,
    required int earlierCount,
    required int laterIndex,
    required int laterCount,
  }) {
    final earlierPath = store.photoPathOfId(widget.earlier.themeId, earlierPhotoId);
    final laterPath = store.photoPathOfId(widget.later.themeId, laterPhotoId);
    return RzReveal(
      delayMs: 30,
      child: RzSheet(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                final frac = _fraction.clamp(0.05, 0.95);
                void update(Offset local) {
                  if (w <= 0) return;
                  setState(() {
                    _fraction = (local.dx / w).clamp(0.05, 0.95);
                  });
                }

                return ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: AspectRatio(
                    aspectRatio: 3 / 4,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        MomentsPhoto(
                          photoId: laterPhotoId,
                          photoPath: laterPath,
                          fit: BoxFit.cover,
                          fallbackCacheWidth: 900,
                        ),
                        ClipRect(
                          clipper: _LeftClipper(frac),
                          child: MomentsPhoto(
                            photoId: earlierPhotoId,
                            photoPath: earlierPath,
                            fit: BoxFit.cover,
                            fallbackCacheWidth: 900,
                          ),
                        ),
                        Positioned(
                          left: 8,
                          top: 8,
                          child: IgnorePointer(
                            child: _Pill(text: '较早 ${dotDate(widget.earlier.date)}'),
                          ),
                        ),
                        Positioned(
                          right: 8,
                          top: 8,
                          child: IgnorePointer(
                            child: _Pill(text: '较晚 ${dotDate(widget.later.date)}'),
                          ),
                        ),
                        Positioned(
                          left: w * frac - 1,
                          top: 0,
                          bottom: 0,
                          child: IgnorePointer(
                            child: Container(
                              width: 2,
                              color: Colors.white.withOpacity(0.92),
                            ),
                          ),
                        ),
                        Positioned(
                          left: (w * frac - 17).clamp(0.0, (w - 34).clamp(0.0, double.infinity)),
                          top: 0,
                          bottom: 0,
                          child: IgnorePointer(
                            child: Center(
                              child: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.94),
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.22),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                alignment: Alignment.center,
                                child: const Icon(
                                  Icons.code_rounded,
                                  size: 18,
                                  color: Color(0xFF0F766E),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapDown: (d) => update(d.localPosition),
                            onHorizontalDragUpdate: (d) => update(d.localPosition),
                            onHorizontalDragStart: (d) => update(d.localPosition),
                          ),
                        ),
                        if (earlierCount > 1)
                          Positioned(
                            left: 8,
                            bottom: 8,
                            child: _PhotoPager(
                              index: earlierIndex,
                              count: earlierCount,
                              onPrev: () => _changePhoto(
                                earlier: true,
                                delta: -1,
                                count: earlierCount,
                              ),
                              onNext: () => _changePhoto(
                                earlier: true,
                                delta: 1,
                                count: earlierCount,
                              ),
                            ),
                          ),
                        if (laterCount > 1)
                          Positioned(
                            right: 8,
                            bottom: 8,
                            child: _PhotoPager(
                              index: laterIndex,
                              count: laterCount,
                              onPrev: () => _changePhoto(
                                earlier: false,
                                delta: -1,
                                count: laterCount,
                              ),
                              onNext: () => _changePhoto(
                                earlier: false,
                                delta: 1,
                                count: laterCount,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 10, 6, 4),
              child: Row(
                children: [
                  Icon(Icons.swipe_rounded, size: 15, color: AppTheme.muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '左右拖动分隔线，对比两个日期的样子',
                      style: TextStyle(fontSize: 11.5, color: AppTheme.muted, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 照片切换小控件：上一张 / 当前第几张 / 下一张（多图记录对比时使用）。
class _PhotoPager extends StatelessWidget {
  final int index;
  final int count;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  const _PhotoPager({
    Key? key,
    required this.index,
    required this.count,
    required this.onPrev,
    required this.onNext,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.55),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PagerArrow(icon: Icons.chevron_left_rounded, onTap: onPrev),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '${index + 1}/$count',
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: Colors.white,
                height: 1.2,
                fontFeatures: AppTheme.tabular,
              ),
            ),
          ),
          _PagerArrow(icon: Icons.chevron_right_rounded, onTap: onNext),
        ],
      ),
    );
  }
}

class _PagerArrow extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;

  const _PagerArrow({Key? key, required this.icon, required this.onTap}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 24,
        height: 24,
        child: Icon(icon, size: 20, color: Colors.white),
      ),
    );
  }
}

class _LeftClipper extends CustomClipper<Rect> {
  final double fraction;

  const _LeftClipper(this.fraction);

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * fraction, size.height);

  @override
  bool shouldReclip(covariant _LeftClipper oldClipper) => oldClipper.fraction != fraction;
}

class _Pill extends StatelessWidget {
  final String text;

  const _Pill({Key? key, required this.text}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: Colors.white,
          height: 1.25,
          fontFeatures: AppTheme.tabular,
        ),
      ),
    );
  }
}

class _ModeSwitch extends StatelessWidget {
  final bool slider;
  final ValueChanged<bool> onChanged;

  const _ModeSwitch({Key? key, required this.slider, required this.onChanged}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt.withOpacity(0.8),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Row(
        children: [
          Expanded(
            child: _SwitchItem(
              icon: Icons.view_column_outlined,
              label: '并排看',
              active: !slider,
              onTap: () => onChanged(false),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _SwitchItem(
              icon: Icons.compare_rounded,
              label: '滑动看',
              active: slider,
              onTap: () => onChanged(true),
            ),
          ),
        ],
      ),
    );
  }
}

class _SwitchItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _SwitchItem({
    Key? key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? AppTheme.surface : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: active ? AppTheme.primary : AppTheme.muted),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? AppTheme.primary : AppTheme.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ComparePane extends StatelessWidget {
  final MomentEntry entry;
  final String label;
  final Color labelColor;
  final String photoId;
  final String photoPath;
  final int photoIndex;
  final int photoCount;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  const _ComparePane({
    Key? key,
    required this.entry,
    required this.label,
    required this.labelColor,
    required this.photoId,
    required this.photoPath,
    required this.photoIndex,
    required this.photoCount,
    required this.onPrev,
    required this.onNext,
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
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MomentsPhoto(
                    photoId: photoId,
                    photoPath: photoPath,
                    fit: BoxFit.cover,
                    fallbackCacheWidth: 760,
                  ),
                  if (photoCount > 1)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 6,
                      child: Center(
                        child: _PhotoPager(
                          index: photoIndex,
                          count: photoCount,
                          onPrev: onPrev,
                          onNext: onNext,
                        ),
                      ),
                    ),
                ],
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
