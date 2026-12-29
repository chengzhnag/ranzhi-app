import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/harmony_models.dart';
import '../data/harmony_store.dart';
import 'harmony_families_page.dart';
import 'harmony_widgets.dart';

/// 连接与账号设置页：查看当前服务与家庭，刷新远端数据，退出登录或重新配置。
class HarmonySettingsPage extends StatefulWidget {
  final HarmonyStore store;

  const HarmonySettingsPage({Key? key, required this.store}) : super(key: key);

  @override
  State<HarmonySettingsPage> createState() => _HarmonySettingsPageState();
}

class _HarmonySettingsPageState extends State<HarmonySettingsPage> {
  bool _refreshing = false;
  String? _note;

  Future<void> _refresh() async {
    setState(() {
      _refreshing = true;
      _note = null;
    });
    await widget.store.refresh();
    if (mounted) {
      setState(() {
        _refreshing = false;
        _note = widget.store.lastError ?? '已从礼尚服务拉取最新数据';
      });
    }
  }

  Future<void> _logout() async {
    final ok = await showHarmonyConfirm(
      context,
      title: '退出登录',
      message: '退出后本机不再保存登录凭证，下次进入需重新输入邮箱和密码；'
          '服务端数据不受影响。',
      confirmLabel: '退出登录',
      danger: false,
    );
    if (!ok || !mounted) return;
    await widget.store.logout();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _reconfigure() async {
    final ok = await showHarmonyConfirm(
      context,
      title: '重新配置服务',
      message: '会清除本机保存的服务地址与登录状态，需要重新填写礼尚服务地址。',
      confirmLabel: '重新配置',
    );
    if (!ok || !mounted) return;
    await widget.store.clearConfig();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.store,
      builder: (_, __) {
        final session = widget.store.session;
        final synced = widget.store.lastSyncedAt;
        return RzScaffold(
          title: '连接与账号',
          eyebrow: 'HARMONY SETTINGS',
          caption: '数据保存在你自己部署的礼尚服务上',
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              const RzSectionTitle(title: '当前连接'),
              const SizedBox(height: 8),
              RzSheet(
                padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
                child: Column(
                  children: [
                    _row(Icons.dns_outlined, '服务地址', widget.store.domain ?? '—'),
                    const SizedBox(height: 10),
                    _row(Icons.person_outline_rounded, '登录用户',
                        session?.name ?? '—'),
                    const SizedBox(height: 10),
                    _row(Icons.alternate_email_rounded, '邮箱',
                        session?.email ?? '—'),
                    const SizedBox(height: 10),
                    _row(Icons.family_restroom_outlined, '当前家庭',
                        widget.store.familyName.isEmpty
                            ? '—'
                            : widget.store.familyName),
                    const SizedBox(height: 10),
                    _row(
                      Icons.sync_rounded,
                      '上次刷新',
                      synced == null
                          ? '尚未同步'
                          : formatHarmonyDateTime(synced),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              HarmonySecondaryButton(
                label: '刷新服务端数据',
                icon: Icons.refresh_rounded,
                fullWidth: true,
                loading: _refreshing,
                onPressed: _refresh,
              ),
              if (_note != null) ...[
                const SizedBox(height: 10),
                RzInfoNote(
                  text: _note!,
                  tone: widget.store.lastError == null
                      ? RzNoteTone.success
                      : RzNoteTone.warn,
                ),
              ],
              const SizedBox(height: 20),
              const RzSectionTitle(title: '家庭协作'),
              const SizedBox(height: 8),
              RzSheet(
                padding: EdgeInsets.zero,
                child: RzMenuRow(
                  icon: Icons.family_restroom_outlined,
                  title: '家庭与邀请码',
                  subtitle: '查看邀请码、切换家庭或凭邀请码加入',
                  onTap: () async {
                    final changed = await Navigator.of(context).push<bool>(
                      MaterialPageRoute<bool>(
                        builder: (_) =>
                            HarmonyFamiliesPage(store: widget.store),
                      ),
                    );
                    if (changed == true && mounted) Navigator.of(context).pop();
                  },
                ),
              ),
              const SizedBox(height: 20),
              const RzSectionTitle(title: '账号操作'),
              const SizedBox(height: 8),
              RzSheet(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    RzMenuRow(
                      icon: Icons.logout_rounded,
                      title: '退出登录',
                      subtitle: '清除本机登录凭证，回到登录页',
                      onTap: _logout,
                    ),
                    Divider(height: 1, color: AppTheme.hairline),
                    RzMenuRow(
                      icon: Icons.settings_ethernet_rounded,
                      title: '重新配置服务',
                      subtitle: '更换礼尚服务地址',
                      onTap: _reconfigure,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const RzInfoNote(
                text: '礼尚账本不做 WebDAV 备份：数据本就保存在你自己的礼尚服务端，'
                    '账号密码与令牌仅存本机安全存储。',
                tone: RzNoteTone.accent,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _row(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: AppTheme.primary),
        const SizedBox(width: 8),
        SizedBox(
          width: 66,
          child: Text(
            label,
            style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
          ),
        ),
        Expanded(
          child: Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppTheme.ink,
            ),
          ),
        ),
      ],
    );
  }
}
