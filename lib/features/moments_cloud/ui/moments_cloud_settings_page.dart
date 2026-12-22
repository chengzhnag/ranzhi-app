import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/moments_cloud_store.dart';
import 'moments_cloud_setup_page.dart';
import 'moments_cloud_widgets.dart';

/// 设置页：查看当前站点与账号、退出登录、重新配置域名。
class MomentsCloudSettingsPage extends StatefulWidget {
  final VoidCallback onSessionChanged;

  const MomentsCloudSettingsPage({Key? key, required this.onSessionChanged})
      : super(key: key);

  @override
  State<MomentsCloudSettingsPage> createState() => _MomentsCloudSettingsPageState();
}

class _MomentsCloudSettingsPageState extends State<MomentsCloudSettingsPage> {
  MomentsCloudStore get _store => MomentsCloudStore.instance;

  Future<void> _logout() async {
    await _store.logout();
    if (mounted) Navigator.of(context).pop();
    widget.onSessionChanged();
  }

  Future<void> _reconfigure() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MomentsCloudSetupPage(
          onDone: () => Navigator.of(context).pop(),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final user = _store.user;
    return RzScaffold(
      title: '设置',
      eyebrow: 'CLOUD MOMENTS',
      caption: '当前连接的站点与账号',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.hairline),
            ),
            child: Column(
              children: [
                // 当前登录用户：真实头像 + 昵称 + 角色，头像失败自动回退首字母。
                if (user != null) ...[
                  Row(
                    children: [
                      MomentsAvatar(
                        url: momentsMediaUrl(
                            _store.domain ?? '', user.avatar ?? ''),
                        name: user.name,
                        size: 44,
                        radius: 14,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.name,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.ink,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${user.isAdmin ? '管理员' : '普通用户'} · @${user.account}',
                              style: TextStyle(
                                  fontSize: 11.5, color: AppTheme.muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Divider(height: 1, color: AppTheme.hairline),
                  const SizedBox(height: 14),
                ],
                _row(
                  icon: Icons.dns_outlined,
                  label: '服务域名',
                  value: _store.domain ?? '未配置',
                ),
                if (user == null) ...[
                  const SizedBox(height: 12),
                  _row(
                    icon: Icons.person_outline_rounded,
                    label: '当前账号',
                    value: '未登录',
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          RzMenuRow(
            icon: Icons.edit_rounded,
            title: '重新配置域名',
            subtitle: '切换到另一个自己部署的服务',
            onTap: _reconfigure,
          ),
          const SizedBox(height: 8),
          RzMenuRow(
            icon: Icons.logout_rounded,
            title: '退出登录',
            subtitle: '保留域名，下次重新输入账号密码',
            onTap: _logout,
          ),
          const SizedBox(height: 18),
          const MomentsProjectInfoCard(),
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

