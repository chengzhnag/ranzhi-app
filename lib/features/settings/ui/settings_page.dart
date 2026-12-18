import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../../sync/data/webdav_account.dart';
import '../../sync/ui/webdav_edit_page.dart';

/// 外层「设置」Tab：只放全局配置（WebDAV 服务器账号）。
/// 各模块自己的设置（密码库的自动锁定、主密码、备份、同步目录等）
/// 放在模块内部的设置页里，入口在模块页面右上角。
class SettingsPage extends StatefulWidget {
  const SettingsPage({Key? key}) : super(key: key);

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  List<WebDavAccount> _accounts = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final accounts = await SecureStore.readWebDavAccounts();
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _loading = false;
    });
  }

  Future<void> _editAccount([WebDavAccount? account]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => WebDavEditPage(account: account)),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '全局',
      title: '设置',
      caption: '全 App 共用的 WebDAV 服务器；各模块在模块内设置里自行选用',
      body: _loading
          ? const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : ListView(
              // 底部留白，避免最后一项被悬浮 Tab 挡住。
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 108),
              children: [
                const RzReveal(
                  delayMs: 0,
                  child: RzSectionTitle(
                    title: 'WebDAV 服务器',
                    subtitle: '可添加多个账号，供各模块绑定并指定自己的目录',
                  ),
                ),
                RzReveal(
                  delayMs: 50,
                  child: _accounts.isEmpty
                      ? const RzInfoNote(
                          text: '还没有 WebDAV 服务器，点击下方按钮添加。',
                        )
                      : RzSheet(
                          child: Column(
                            children: [
                              for (int i = 0; i < _accounts.length; i++) ...[
                                if (i > 0)
                                  const Divider(height: 1, indent: 58),
                                _accountRow(_accounts[i], i + 1),
                              ],
                            ],
                          ),
                        ),
                ),
                const SizedBox(height: 12),
                RzReveal(
                  delayMs: 100,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      primary: AppTheme.primary,
                      side: const BorderSide(color: AppTheme.hairlineStrong),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('添加 WebDAV 服务器'),
                    onPressed: () => _editAccount(),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Padding(
                      padding: EdgeInsets.only(top: 1.5),
                      child: Icon(Icons.info_outline_rounded,
                          size: 13, color: AppTheme.faint),
                    ),
                    SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        '同步目录、自动锁定、主密码、备份等属于模块配置，请进入对应模块点右上角设置图标。',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppTheme.muted,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _accountRow(WebDavAccount account, int index) {
    final base = account.basePath.trim();
    return InkWell(
      onTap: () => _editAccount(account),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(
          children: [
            const RzIconBadge(icon: Icons.cloud_outlined, size: 34),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          account.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        index.toString().padLeft(2, '0'),
                        style: const TextStyle(
                          fontSize: 10,
                          color: AppTheme.faint,
                          fontFeatures: AppTheme.tabular,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    base.isEmpty
                        ? account.serverUrl
                        : '${account.serverUrl} · 根目录 $base',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppTheme.muted,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 2),
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: AppTheme.faint,
            ),
          ],
        ),
      ),
    );
  }
}
