import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/moment_models.dart';
import '../data/moments_native.dart';
import '../data/moments_store.dart';

/// 主题的拍照提醒设置：每 N 天 / 每周固定星期几，到点用本地通知提醒。
class MomentReminderPage extends StatefulWidget {
  final String themeId;

  const MomentReminderPage({Key? key, required this.themeId}) : super(key: key);

  @override
  State<MomentReminderPage> createState() => _MomentReminderPageState();
}

class _MomentReminderPageState extends State<MomentReminderPage> {
  final MomentsStore _store = MomentsStore.instance;
  late MomentReminder _reminder;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final theme = _store.themeById(widget.themeId);
    _reminder = theme?.reminder?.copyWith() ?? MomentReminder(enabled: true);
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 3)));
  }

  Future<void> _pickTime() async {
    if (_busy) return;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _reminder.hour, minute: _reminder.minute),
      helpText: '选择提醒时间',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked != null && mounted) {
      setState(() {
        _reminder = _reminder.copyWith(hour: picked.hour, minute: picked.minute);
      });
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    final theme = _store.themeById(widget.themeId);
    if (theme == null) return;
    setState(() => _busy = true);
    try {
      var granted = true;
      if (_reminder.enabled) {
        granted = await MomentsNative.requestNotificationPermission();
      }
      await _store.setThemeReminder(widget.themeId, _reminder.copyWith());
      await MomentsNative.applyThemeReminder(theme);
      if (!mounted) return;
      if (_reminder.enabled && !granted) {
        Navigator.of(context).pop('no_permission');
        return;
      }
      Navigator.of(context).pop('saved');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      final s = e is MomentsNativeException ? e.message : e.toString();
      _showError('保存提醒失败：$s');
    }
  }

  /// 提醒时间的说明文案，随频率变化（避免选每 N 天/每周时还写着“每天”）。
  String get _reminderTimeLabel {
    final t = _reminder.timeText;
    if (_reminder.mode == 1) return '每${weekdayName(_reminder.weekday)} $t';
    if (_reminder.everyDays <= 1) return '每天 $t';
    return '每 ${_reminder.everyDays} 天 $t';
  }

  @override
  Widget build(BuildContext context) {
    final theme = _store.themeById(widget.themeId);
    final name = theme?.name ?? '主题';
    return RzScaffold(
      eyebrow: '时光记 · 提醒',
      title: '拍照提醒',
      caption: '给「$name」设置一个固定提醒，到点通知你拍一张',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          RzReveal(
            delayMs: 0,
            child: RzSheet(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Row(
                children: [
                  RzIconBadge(
                    icon: Icons.notifications_active_outlined,
                    size: 36,
                    color: AppTheme.primary,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '开启拍照提醒',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _reminder.describe(),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppTheme.muted,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: _reminder.enabled,
                    onChanged: _busy
                        ? null
                        : (v) => setState(() => _reminder = _reminder.copyWith(enabled: v)),
                  ),
                ],
              ),
            ),
          ),
          if (_reminder.enabled) ...[
            const SizedBox(height: 18),
            const RzReveal(
              delayMs: 40,
              child: RzSectionTitle(
                title: '提醒频率',
                subtitle: '每 N 天一次，或每周固定一天',
              ),
            ),
            RzReveal(
              delayMs: 60,
              child: Row(
                children: [
                  Expanded(
                    child: _ModeTile(
                      label: '每 N 天',
                      icon: Icons.timelapse_rounded,
                      active: _reminder.mode == 0,
                      onTap: _busy
                          ? null
                          : () => setState(() => _reminder = _reminder.copyWith(mode: 0)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ModeTile(
                      label: '每周固定一天',
                      icon: Icons.date_range_outlined,
                      active: _reminder.mode == 1,
                      onTap: _busy
                          ? null
                          : () => setState(() => _reminder = _reminder.copyWith(mode: 1)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            RzReveal(
              delayMs: 80,
              child: _reminder.mode == 0 ? _buildEveryDays() : _buildWeekdays(),
            ),
            const SizedBox(height: 14),
            RzReveal(
              delayMs: 100,
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _busy ? null : _pickTime,
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: '提醒时间',
                      prefixIcon: const Icon(Icons.schedule_rounded, size: 18),
                      suffixIcon: Icon(
                        Icons.expand_more_rounded,
                        size: 20,
                        color: AppTheme.muted,
                      ),
                    ),
                    child: Text(
                      _reminderTimeLabel,
                      style: TextStyle(fontSize: 13.5, color: AppTheme.ink),
                    ),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 20),
          RzReveal(
            delayMs: 120,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _busy ? null : _save,
              icon: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    )
                  : const Icon(Icons.check_rounded, size: 18),
              label: Text(_busy ? '保存中…' : '保存提醒'),
            ),
          ),
          const SizedBox(height: 14),
          const RzReveal(
            delayMs: 140,
            child: RzInfoNote(
              tone: RzNoteTone.neutral,
              text: '提醒是本机通知，不需要联网；手机重启或 App 更新后会自动恢复。\nAndroid 13 及以上首次开启时系统会询问通知权限，请选择「允许」。',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEveryDays() {
    final n = _reminder.everyDays;
    return RzSheet(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '间隔天数',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  n == 1 ? '每天提醒一次' : '每 $n 天提醒一次（1–30 天）',
                  style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                ),
              ],
            ),
          ),
          _StepButton(
            icon: Icons.remove_rounded,
            enabled: n > 1 && !_busy,
            onTap: () => setState(
              () => _reminder = _reminder.copyWith(everyDays: (n - 1).clamp(1, 30)),
            ),
          ),
          SizedBox(
            width: 44,
            child: Text(
              '$n',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppTheme.ink,
                fontFeatures: AppTheme.tabular,
              ),
            ),
          ),
          _StepButton(
            icon: Icons.add_rounded,
            enabled: n < 30 && !_busy,
            onTap: () => setState(
              () => _reminder = _reminder.copyWith(everyDays: (n + 1).clamp(1, 30)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeekdays() {
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '每周哪一天',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppTheme.ink,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List.generate(7, (i) {
              final day = i + 1;
              final active = _reminder.weekday == day;
              return GestureDetector(
                onTap: _busy
                    ? null
                    : () => setState(() => _reminder = _reminder.copyWith(weekday: day)),
                child: Container(
                  width: 42,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: active ? AppTheme.primary : AppTheme.surfaceAlt.withOpacity(0.7),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: active ? AppTheme.primary : AppTheme.hairline,
                    ),
                  ),
                  child: Text(
                    weekdayName(day).replaceAll('周', ''),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: active ? Colors.white : AppTheme.inkSoft,
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 8),
          Text(
            '每${weekdayName(_reminder.weekday)}提醒一次',
            style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
          ),
        ],
      ),
    );
  }
}

class _ModeTile extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback? onTap;

  const _ModeTile({
    Key? key,
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? AppTheme.primaryWash : AppTheme.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: active ? AppTheme.primary : AppTheme.hairline,
              width: active ? 1.4 : 1,
            ),
          ),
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
                  color: active ? AppTheme.primary : AppTheme.inkSoft,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  const _StepButton({
    Key? key,
    required this.icon,
    required this.enabled,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.surfaceAlt.withOpacity(0.8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: BorderSide(color: AppTheme.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: SizedBox(
          width: 32,
          height: 32,
          child: Icon(
            icon,
            size: 17,
            color: enabled ? AppTheme.ink : AppTheme.faint,
          ),
        ),
      ),
    );
  }
}
