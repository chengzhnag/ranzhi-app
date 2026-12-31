import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../data/aura_models.dart';

/// 执行时间点多选（30 分钟粒度）：上游 Worker 的 scheduled 触发器是
/// `*/30 * * * *`（每 30 分钟检查一次），因此只有整点与半点会真正生效。
/// 用 48 个半小时档位替代「24 小时整点 + 任意分钟手输」，点选选中、再点取消，
/// 避免用户设了 09:15 却永远不会触发。
class AuraTimeGridPicker extends StatelessWidget {
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  final bool compact;

  /// 编辑旧任务时若原始 frequency 含非半小时时间点，给出对齐说明。
  final bool showLegacyHint;

  static const List<String> quickPresets = <String>[
    '08:00',
    '09:00',
    '12:00',
    '18:00',
    '21:00',
  ];

  const AuraTimeGridPicker({
    Key? key,
    required this.selected,
    required this.onChanged,
    this.compact = false,
    this.showLegacyHint = false,
  }) : super(key: key);

  void _toggle(String time) {
    // 先规整旧任务的非半小时时间，保证点选/取消与界面显示一致。
    final next = selected
        .map(AuraConst.nearestHalfHour)
        .where(AuraConst.halfHourTimes.contains)
        .toSet();
    if (!next.remove(time)) next.add(time);
    final sorted = next.toList()..sort();
    onChanged(sorted.toSet());
  }

  @override
  Widget build(BuildContext context) {
    final sorted = selected.toList()..sort();
    // 兼容旧任务里 09:15 这类非半小时时间点：规整到最近档位展示与保存，
    // 否则后端 30 分钟一次的调度永远不会命中。
    final normalized = selected
        .map(AuraConst.nearestHalfHour)
        .where(AuraConst.halfHourTimes.contains)
        .toSet();
    final hasLegacy = showLegacyHint ||
        normalized.length != selected.length ||
        !normalized.containsAll(selected);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '执行时间点 *（点选即可选中 / 取消）',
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
        const SizedBox(height: 6),
        Text(
          '服务每 30 分钟检查一次，仅整点与半点会触发',
          style: TextStyle(fontSize: 10.5, color: AppTheme.faint),
        ),
        if (hasLegacy) ...[
          const SizedBox(height: 6),
          const Text(
            '旧任务中的非半小时时间点已自动对齐到最近的整点 / 半点',
            style: TextStyle(fontSize: 10.5, color: AppTheme.warn),
          ),
        ],
        const SizedBox(height: 8),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 6,
            mainAxisSpacing: 5,
            crossAxisSpacing: 5,
            childAspectRatio: 1.45,
          ),
          itemCount: AuraConst.halfHourTimes.length,
          itemBuilder: (_, index) {
            final time = AuraConst.halfHourTimes[index];
            final on = normalized.contains(time);
            return Material(
              key: ValueKey<String>('aura_time_cell_$time'),
              color: on ? AppTheme.primary : AppTheme.surfaceAlt,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _toggle(time),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: on ? AppTheme.primary : AppTheme.hairline,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      time,
                      style: TextStyle(
                        fontSize: compact ? 10 : 10.5,
                        fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                        color: on ? Colors.white : AppTheme.inkSoft,
                        fontFeatures: AppTheme.tabular,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                '常用时间点',
                style: TextStyle(fontSize: 10.5, color: AppTheme.faint),
              ),
            ),
            TextButton(
              onPressed: () => onChanged(AuraConst.halfHourTimes.toSet()),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              child: Text(
                '全选',
                style: TextStyle(fontSize: 11, color: AppTheme.primary),
              ),
            ),
            TextButton(
              onPressed: () => onChanged(<String>{}),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              child: Text(
                '清空',
                style: TextStyle(fontSize: 11, color: AppTheme.muted),
              ),
            ),
          ],
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: quickPresets.map((time) {
            final on = normalized.contains(time);
            return Material(
              color: on ? AppTheme.primaryWash : AppTheme.surfaceAlt,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _toggle(time),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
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
              final normalizedTime = AuraConst.nearestHalfHour(time);
              final effective = AuraConst.halfHourTimes.contains(normalizedTime)
                  ? normalizedTime
                  : time;
              return InputChip(
                key: ValueKey<String>('aura_time_chip_$time'),
                label: Text(
                  effective,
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
                onDeleted: () => _toggle(effective),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}
