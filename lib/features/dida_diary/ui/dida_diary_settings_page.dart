import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/dida_diary_store.dart';
import 'dida_diary_setup_page.dart';
import 'dida_diary_widgets.dart';

/// 设置页：查看当前站点与登录状态、重新配置域名、退出登录。
class DidaDiarySettingsPage extends StatefulWidget {
  final VoidCallback onSessionChanged;

  const DidaDiarySettingsPage({
    Key? key,
    required this.onSessionChanged,
  }) : super(key: key);

  @override
  State<DidaDiarySettingsPage> createState() => _DidaDiarySettingsPageState();
}

class _DidaDiarySettingsPageState extends State<DidaDiarySettingsPage> {
  DidaDiaryStore get _store => DidaDiaryStore.instance;

  Future<void> _logout() async {
    await _store.logout();
    if (mounted) Navigator.of(context).pop();
    widget.onSessionChanged();
  }

  Future<void> _reconfigure() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DidaDiarySetupPage(
          onDone: () {
            Navigator.of(context).pop();
            widget.onSessionChanged();
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      title: '设置',
      eyebrow: 'DIDA DIARY',
      caption: '当前连接的站点与状态',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.hairline),
            ),
            child: Column(
              children: [
                _row(
                  icon: Icons.dns_outlined,
                  label: '服务域名',
                  value: _store.domain ?? '未配置',
                ),
                const SizedBox(height: 14),
                Divider(height: 1, color: AppTheme.hairline),
                const SizedBox(height: 14),
                _row(
                  icon: Icons.lock_outline_rounded,
                  label: '管理锁',
                  value: _store.loggedIn ? '已登录（7 天有效）' : '未登录',
                ),
                const SizedBox(height: 14),
                _row(
                  icon: Icons.lock_clock_outlined,
                  label: '时光锁',
                  value: _store.unlocked ? '本次会话已解锁' : '已锁定',
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          RzMenuRow(
            icon: Icons.edit_rounded,
            title: '重新配置域名',
            subtitle: '切换到另一个自己部署的滴答日记服务',
            onTap: _reconfigure,
          ),
          const SizedBox(height: 8),
          RzMenuRow(
            icon: Icons.logout_rounded,
            title: '退出登录',
            subtitle: '保留域名，下次重新输入管理密码与时光锁密码',
            onTap: _logout,
          ),
          const SizedBox(height: 18),
          const DidaProjectInfoCard(),
        ],
      ),
    );
  }

  Widget _row({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 17, color: AppTheme.muted),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 11, color: AppTheme.faint),
              ),
              const SizedBox(height: 3),
              Text(
                value,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: AppTheme.ink,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
