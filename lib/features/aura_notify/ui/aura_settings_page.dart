import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/aura_store.dart';
import 'aura_widgets.dart';

/// Aura Notify 设置页：查看服务地址、打开开源项目、退出登录。
class AuraSettingsPage extends StatefulWidget {
  final AuraStore store;

  const AuraSettingsPage({Key? key, required this.store}) : super(key: key);

  @override
  State<AuraSettingsPage> createState() => _AuraSettingsPageState();
}

class _AuraSettingsPageState extends State<AuraSettingsPage> {
  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return RzScaffold(
      title: 'Aura Notify 设置',
      eyebrow: 'SETTINGS',
      caption: '连接与账号',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          RzSheet(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _row('服务地址', store.domain ?? ''),
                const Divider(height: 20),
                _row('登录身份', store.session?.username ?? 'admin'),
                const Divider(height: 20),
                _row('凭据有效期', '7 天（存本机系统保险箱）'),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const RzInfoNote(
            text: '任务、渠道和执行日志都保存在你自己的 Aura Notify 服务中，'
                '本模块不做 WebDAV 备份；管理员密码不会留在手机上。',
            tone: RzNoteTone.accent,
          ),
          const SizedBox(height: 12),
          RzSheet(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
            child: Column(
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.code_rounded,
                      size: 18, color: AppTheme.primary),
                  title: Text(
                    '开源项目与部署教程',
                    style: TextStyle(fontSize: 13, color: AppTheme.ink),
                  ),
                  trailing: Icon(Icons.open_in_new_rounded,
                      size: 15, color: AppTheme.faint),
                  onTap: () => auraOpenUrl(
                    'https://github.com/chengzhnag/aura-notify-workers',
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.logout_rounded,
                      size: 18, color: AppTheme.error),
                  title: const Text(
                    '退出登录',
                    style: TextStyle(fontSize: 13, color: AppTheme.error),
                  ),
                  onTap: () async {
                    final ok = await showAuraConfirm(
                      context,
                      title: '退出登录',
                      message: '退出后需要重新输入管理员密码才能进入，确定吗？',
                      confirmLabel: '退出',
                    );
                    if (!ok) return;
                    await store.logout();
                    if (!mounted) return;
                    if (Navigator.of(context).canPop()) {
                      Navigator.of(context).pop();
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: AppTheme.muted)),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppTheme.ink,
          ),
        ),
      ],
    );
  }
}
