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
      eyebrow: '全局 · GLOBAL',
      title: '设置',
      caption: '只放全 App 共用的服务器配置；模块自己的设置在各模块内。',
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              // 底部留白，避免最后一项被悬浮 Tab 挡住。
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 112),
              children: [
                const RzReveal(
                  delayMs: 0,
                  child: RzSectionTitle(
                    index: '01',
                    title: 'WebDAV 服务器',
                    subtitle: '全局账号，可添加多个；各模块在模块内设置里自行选用并指定目录',
                  ),
                ),
                RzReveal(
                  delayMs: 70,
                  child: _accounts.isEmpty
                      ? const RzInfoNote(
                          text: '还没有 WebDAV 服务器，点击下方按钮添加。',
                        )
                      : RzSheet(
                          child: Column(
                            children: [
                              for (int i = 0; i < _accounts.length; i++) ...[
                                if (i > 0)
                                  const Divider(height: 1, indent: 64),
                                _accountRow(_accounts[i], i + 1),
                              ],
                            ],
                          ),
                        ),
                ),
                const SizedBox(height: 16),
                RzReveal(
                  delayMs: 140,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.add, size: 20),
                    label: const Text('添加 WebDAV 服务器'),
                    onPressed: () => _editAccount(),
                  ),
                ),
                const SizedBox(height: 26),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Padding(
                      padding: EdgeInsets.only(top: 3),
                      child: Icon(Icons.info_outline, size: 14, color: AppTheme.muted),
                    ),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '模块自己的配置（同步目录、自动锁定、主密码、备份等）请进入对应模块，点右上角设置图标。',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.muted,
                          height: 1.6,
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
        padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppTheme.paperDeep,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: AppTheme.hairline),
              ),
              child: const Icon(Icons.cloud_outlined, size: 20, color: AppTheme.ink),
            ),
            const SizedBox(width: 12),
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
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.ink,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        index.toString().padLeft(2, '0'),
                        style: AppTheme.serifText(
                          11,
                          color: AppTheme.muted,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    base.isEmpty
                        ? account.serverUrl
                        : '${account.serverUrl} · 根目录 $base',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.muted,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.chevron_right_rounded,
              size: 19,
              color: AppTheme.muted,
            ),
          ],
        ),
      ),
    );
  }
}
