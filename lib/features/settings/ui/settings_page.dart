import 'package:flutter/material.dart';

import '../../../core/storage/secure_store.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../../sync/data/webdav_account.dart';
import '../../sync/ui/webdav_edit_page.dart';
import 'app_update_page.dart';

/// 外层「设置」Tab：放全 App 共用配置（外观主题、WebDAV 服务器账号）。
/// 各模块自己的设置（密码库的自动锁定、主密码、备份、同步目录等）
/// 放在模块内部的设置页里，入口在模块页面右上角。
class SettingsPage extends StatefulWidget {
  const SettingsPage({Key? key}) : super(key: key);

  /// 外层切回「设置」Tab 时递增，通知本页重新读取账号列表
  /// （修复在模块同步设置里新增/修改 WebDAV 后切回设置仍看到旧数据）。
  static final ValueNotifier<int> refreshTick = ValueNotifier<int>(0);

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  // 主题切换会重建整棵树：用静态缓存保留上次读到的账号和滚动位置，
  // 重建后先按缓存直接展示（不闪加载态），再后台刷新，并恢复滚动位置。
  static List<WebDavAccount>? _cachedAccounts;
  static double _savedScrollOffset = 0;

  final ScrollController _scrollCtrl = ScrollController();
  List<WebDavAccount> _accounts = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    SettingsPage.refreshTick.addListener(_onRefresh);
    final cached = _cachedAccounts;
    if (cached != null) {
      _accounts = cached;
      _loading = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollCtrl.hasClients) return;
        final max = _scrollCtrl.position.maxScrollExtent;
        _scrollCtrl.jumpTo(_savedScrollOffset.clamp(0.0, max).toDouble());
      });
    }
    _load();
  }

  @override
  void dispose() {
    SettingsPage.refreshTick.removeListener(_onRefresh);
    if (_scrollCtrl.hasClients) _savedScrollOffset = _scrollCtrl.offset;
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onRefresh() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    try {
      final accounts = await SecureStore.readWebDavAccounts();
      _cachedAccounts = accounts;
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _loading = false;
      });
    } catch (_) {
      if (mounted && _loading) setState(() => _loading = false);
    }
  }

  Future<void> _editAccount([WebDavAccount? account]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => WebDavEditPage(account: account)),
    );
    _load();
  }

  /// 切换主题：立即生效（根节点重建），并写入本机保存，下次启动沿用。
  Future<void> _selectTheme(RzPalette p) async {
    if (AppTheme.palette.id == p.id) return;
    // 重建前先记下列表缓存与滚动位置，切换后原地恢复不闪、不跳顶。
    _cachedAccounts = _accounts;
    if (_scrollCtrl.hasClients) _savedScrollOffset = _scrollCtrl.offset;
    AppTheme.applyPalette(p.id);
    try {
      await SecureStore.saveThemeId(p.id);
    } catch (_) {
      // 保存失败仅本次生效，不影响当下切换。
    }
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      eyebrow: '全局',
      title: '设置',
      caption: '外观主题与全 App 共用的 WebDAV 服务器；各模块在模块内设置里自行选用',
      body: _loading
          ? const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : ListView(
              controller: _scrollCtrl,
              // 底部留白，避免最后一项被悬浮 Tab 挡住。
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 108),
              children: [
                const RzReveal(
                  delayMs: 0,
                  child: RzSectionTitle(
                    title: '外观主题',
                    subtitle: '4 套配色随时切换，只换色彩，版式与小字号保持不变',
                  ),
                ),
                RzReveal(
                  delayMs: 40,
                  child: _buildThemePicker(),
                ),
                const SizedBox(height: 20),
                const RzReveal(
                  delayMs: 90,
                  child: RzSectionTitle(
                    title: 'WebDAV 服务器',
                    subtitle: '可添加多个账号，供各模块绑定并指定自己的目录',
                  ),
                ),
                RzReveal(
                  delayMs: 120,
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
                      side: BorderSide(color: AppTheme.hairlineStrong),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('添加 WebDAV 服务器'),
                    onPressed: () => _editAccount(),
                  ),
                ),
                const SizedBox(height: 20),
                const RzReveal(
                  delayMs: 130,
                  child: RzSectionTitle(
                    title: 'App 更新',
                    subtitle: '从 GitHub 获取最新版本，查看每次更新了什么',
                  ),
                ),
                RzReveal(
                  delayMs: 150,
                  child: RzSheet(
                    child: RzMenuRow(
                      icon: Icons.system_update_rounded,
                      title: '检查更新',
                      subtitle: '查看最新版本与更新内容，可下载安装覆盖更新',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const AppUpdatePage(),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1.5),
                      child: Icon(Icons.info_outline_rounded,
                          size: 13, color: AppTheme.faint),
                    ),
                    const SizedBox(width: 5),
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

  /// 主题选择：2×2 色卡，每张卡用对应配色画一个迷你页面预览。
  Widget _buildThemePicker() {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 10.0;
        final tileWidth = (constraints.maxWidth - gap) / 2;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final p in RzPalettes.all)
              SizedBox(width: tileWidth, child: _themeCard(p)),
          ],
        );
      },
    );
  }

  Widget _themeCard(RzPalette p) {
    final selected = AppTheme.palette.id == p.id;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: () => _selectTheme(p),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(13),
            // 边框宽度固定，选中只换颜色，避免切换时内容出现 0.6px 位移。
            border: Border.all(
              color: selected ? p.primary : AppTheme.hairline,
              width: 1.6,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: p.primary.withOpacity(0.16),
                      offset: const Offset(0, 3),
                      blurRadius: 10,
                    ),
                  ]
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 迷你页面预览：底色 + 白卡 + 主题色图标块 + 主按钮
              Container(
                height: 46,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: p.background,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p.primaryWash,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Icon(Icons.key_rounded, size: 14, color: p.primary),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            height: 5,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: p.ink.withOpacity(0.78),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            height: 4,
                            width: 34,
                            decoration: BoxDecoration(
                              color: p.muted.withOpacity(0.5),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      width: 26,
                      height: 18,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p.primary,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Icon(Icons.check_rounded,
                          size: 11, color: Colors.white),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 7),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                        height: 1.3,
                      ),
                    ),
                  ),
                  if (selected)
                    Icon(Icons.check_circle_rounded,
                        size: 15, color: p.primary)
                  else
                    Container(
                      width: 13,
                      height: 13,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: AppTheme.hairlineStrong, width: 1.3),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: p.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    p.tagline,
                    style: TextStyle(
                      fontSize: 10,
                      color: AppTheme.muted,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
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
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        index.toString().padLeft(2, '0'),
                        style: TextStyle(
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
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppTheme.muted,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 2),
            Icon(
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
