import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../settings/ui/settings_page.dart';
import '../../toolbox_home/ui/toolbox_home_page.dart';

/// 底部悬浮胶囊 Tab 外壳：首页（全部模块） + 设置（全局 WebDAV 等配置）。
/// 白色胶囊浮在浅色背景上，选中项用主题淡色胶囊 + 主题色图标文字标记。
class HomeShellPage extends StatefulWidget {
  const HomeShellPage({Key? key}) : super(key: key);

  @override
  State<HomeShellPage> createState() => _HomeShellPageState();
}

class _HomeShellPageState extends State<HomeShellPage> {
  /// 记住当前 Tab：切换主题会重建整棵树，靠这个静态值留在原来的「设置」页。
  static int _lastIndex = 0;

  int get _index => _lastIndex;

  void _selectTab(int i) {
    if (_lastIndex == i) return;
    // 切到设置 Tab 时刷新一次，保证模块内改过的 WebDAV 配置能立刻看到。
    if (i == 1) SettingsPage.refreshTick.value++;
    setState(() => _lastIndex = i);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      // 让页面内容延伸到悬浮 Tab 下方，Tab 才显得"漂浮"在内容之上。
      extendBody: true,
      body: IndexedStack(
        index: _index,
        children: const [
          ToolboxHomePage(),
          SettingsPage(),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 10),
          child: Container(
            height: 54,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppTheme.hairline),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x1A101828),
                  offset: Offset(0, 6),
                  blurRadius: 20,
                ),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _NavTab(
                    icon: Icons.grid_view_rounded,
                    label: '首页',
                    selected: _index == 0,
                    onTap: () => _selectTab(0),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: _NavTab(
                    icon: Icons.tune_rounded,
                    label: '设置',
                    selected: _index == 1,
                    onTap: () => _selectTab(1),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavTab extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _NavTab({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppTheme.primary : AppTheme.muted;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        // 底部胶囊只用选中淡色表达状态，去掉系统默认灰色按压高亮与涟漪，
        // 避免切 Tab 瞬间「刚点中的」和「正在淡出的」两个 Tab 同时泛灰。
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            // 非选中态必须保持与 primaryWash 相同的 RGB、仅 alpha 为 0；
            // 若用 Colors.transparent(0x00000000)，颜色插值会向黑色靠近，
            // 过渡帧就会发灰。这样切换是纯粹的同色淡入淡出。
            color: selected
                ? AppTheme.primaryWash
                : AppTheme.primaryWash.withOpacity(0),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.max,
            children: [
              Icon(icon, size: 18, color: fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: fg,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
