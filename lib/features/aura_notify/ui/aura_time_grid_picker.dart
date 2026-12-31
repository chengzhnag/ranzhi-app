import 'package:flutter/material.dart';

import '../../../shared/theme.dart';

/// 24 小时时间点多选可视化（V2）：整点网格 + 常用半小时快选 + 已选胶囊。
/// 相比纯手输，能一眼看出一天中哪些时段会触发；精确时间仍可在下方手动添加。
class AuraTimeGridPicker extends StatelessWidget {
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  final bool compact;

  static const List<String> commonHalfHours = <String>[
    '08:30',
    '12:30',
    '18:30',
    '21:30',
  ];

  const AuraTimeGridPicker({
    Key? key,
    required this.selected,
    required this.onChanged,
    this.compact = false,
  }) : super(key: key);

  void _toggle(String time) {
    final next = Set<String>.from(selected);
    if (!next.remove(time)) next.add(time);
    final sorted = next.toList()..sort();
    onChanged(sorted.toSet());
  }

  @override
  Widget build(BuildContext context) {
    final sorted = selected.toList()..sort();
    // 非整点时间（如 09:15）无法直接落到整点格上，
    // 用小时角标提示「这一小时有触发」，保证全天分布一眼可读。
    final partialHours = sorted
        .where((t) => !t.endsWith(':00') && t.contains(':'))
        .map((t) => t.split(':').first)
        .toSet();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '执行时间点 *（点选小时或手动添加）',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.muted,
                ),
              ),
            ),
            Text(
              '已选 ${sorted.length} 个',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppTheme.primary,
                fontFeatures: AppTheme.tabular,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 6,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            childAspectRatio: 1.55,
          ),
          itemCount: 24,
          itemBuilder: (_, index) {
            final hour = index.toString().padLeft(2, '0');
            final time = '$hour:00';
            final on = selected.contains(time);
            final hasPartial = !on && partialHours.contains(hour);
            final hourTimes =
                sorted.where((t) => t.startsWith('$hour:')).join('、');
            return Tooltip(
              message: hourTimes.isEmpty ? time : '$hour 点：$hourTimes',
              child: Material(
                color: on ? AppTheme.primary : AppTheme.surfaceAlt,
                borderRadius: BorderRadius.circular(9),
                child: InkWell(
                  borderRadius: BorderRadius.circular(9),
                  onTap: () => _toggle(time),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: on ? AppTheme.primary : AppTheme.hairline,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            hour,
                            style: TextStyle(
                              fontSize: compact ? 11 : 11.5,
                              fontWeight:
                                  on ? FontWeight.w800 : FontWeight.w600,
                              color: on ? Colors.white : AppTheme.inkSoft,
                              fontFeatures: AppTheme.tabular,
                            ),
                          ),
                          if (on) ...[
                            const SizedBox(width: 2),
                            const Icon(Icons.check_rounded,
                                size: 10, color: Colors.white),
                          ] else if (hasPartial) ...[
                            const SizedBox(width: 2),
                            Container(
                              width: 4,
                              height: 4,
                              decoration: BoxDecoration(
                                color: AppTheme.primary,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: commonHalfHours.map((time) {
            final on = selected.contains(time);
            return Material(
              color: on ? AppTheme.primaryWash : AppTheme.surfaceAlt,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _toggle(time),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: on ? AppTheme.primary : AppTheme.hairline,
                    ),
                  ),
                  child: Text(
                    time,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                      color: on ? AppTheme.primary : AppTheme.muted,
                      fontFeatures: AppTheme.tabular,
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        if (sorted.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: sorted.map((time) {
              return InputChip(
                key: ValueKey<String>('aura_time_chip_$time'),
                label: Text(
                  time,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primary,
                    fontFeatures: AppTheme.tabular,
                  ),
                ),
                backgroundColor: AppTheme.primaryWash,
                deleteIconColor: AppTheme.primary,
                visualDensity: VisualDensity.compact,
                onDeleted: () => _toggle(time),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}
