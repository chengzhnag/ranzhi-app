import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/dida_diary_api.dart';
import '../data/dida_diary_backup.dart';
import '../data/dida_diary_store.dart';
import 'dida_diary_setup_page.dart';
import 'dida_diary_widgets.dart';

/// 设置页：查看当前站点与登录状态、JSON 备份导入导出、重新配置域名、退出登录。
class DidaDiarySettingsPage extends StatefulWidget {
  final VoidCallback onSessionChanged;
  final VoidCallback? onDataChanged;

  const DidaDiarySettingsPage({
    Key? key,
    required this.onSessionChanged,
    this.onDataChanged,
  }) : super(key: key);

  @override
  State<DidaDiarySettingsPage> createState() => _DidaDiarySettingsPageState();
}

class _DidaDiarySettingsPageState extends State<DidaDiarySettingsPage> {
  String? _busy;
  DidaDiaryStore get _store => DidaDiaryStore.instance;

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _export() async {
    final api = _store.api;
    if (api == null || _busy != null) return;
    setState(() => _busy = 'export');
    try {
      final count = await DidaDiaryBackup.export(api);
      if (count == 0) {
        _toast('暂无日记可备份');
      } else {
        _toast('已导出 $count 篇日记，可在分享面板保存');
      }
    } on DidaDiaryApiException catch (e) {
      if (e.isUnauthorized) {
        widget.onSessionChanged();
      } else {
        _toast(e.message);
      }
    } on DidaDiaryBackupException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('导出备份失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _import() async {
    final api = _store.api;
    if (api == null || _busy != null) return;
    setState(() => _busy = 'import');
    try {
      final count = await DidaDiaryBackup.import(api);
      if (count == null) return;
      _toast('成功恢复 $count 篇日记');
      widget.onDataChanged?.call();
    } on DidaDiaryApiException catch (e) {
      if (e.isUnauthorized) {
        widget.onSessionChanged();
      } else {
        _toast(e.message);
      }
    } on DidaDiaryBackupException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('导入失败，请检查备份文件格式');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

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
                  value: _store.unlocked ? '本次进入已解锁' : '已锁定',
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const RzSectionTitle(
            title: '数据备份',
            subtitle: '把日记存成 JSON 文件，或从备份找回',
          ),
          RzMenuRow(
            icon: Icons.download_rounded,
            title: '导出备份',
            subtitle:
                _busy == 'export' ? '正在导出全部日记…' : '把全部日记打包成 JSON 文件，通过分享面板保存',
            onTap: _busy == null ? _export : null,
          ),
          const SizedBox(height: 8),
          RzMenuRow(
            icon: Icons.upload_rounded,
            title: '导入恢复',
            subtitle:
                _busy == 'import' ? '正在恢复日记…' : '从本地 JSON 备份文件恢复日记（与网页版格式通用）',
            onTap: _busy == null ? _import : null,
          ),
          const SizedBox(height: 18),
          const RzSectionTitle(
            title: '站点与账号',
            subtitle: '切换服务或退出当前登录',
          ),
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
            danger: true,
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
