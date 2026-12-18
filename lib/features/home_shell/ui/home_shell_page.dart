import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../settings/ui/settings_page.dart';
import '../../toolbox_home/ui/toolbox_home_page.dart';

/// 底部悬浮 Tab 外壳：首页（全部模块） + 设置（WebDAV 等全局配置）。
/// 视觉是一条墨色「镇纸」压在纸面底部，选中项用朱砂方点标记。
class HomeShellPage extends StatefulWidget {
  const HomeShellPage({Key? key}) : super(key: key);

  @override
  State<HomeShellPage> createState() => _HomeShellPageState();
}

class _HomeShellPageState extends State<HomeShellPage> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.paper,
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
          padding: const EdgeInsets.fromLTRB(72, 0, 72, 12),
          child: Container(
            height: 58,
            decoration: BoxDecoration(
              color: AppTheme.ink,
              borderRadius: BorderRadius.circular(8),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x331C1A17),
                  offset: Offset(0, 8),
                  blurRadius: 22,
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Row(
              children: [
                Expanded(
                  child: _NavTab(
                    icon: Icons.grid_view_rounded,
                    label: '首页',
                    selected: _index == 0,
                    onTap: () => setState(() => _index = 0),
                  ),
                ),
                Container(
                  width: 1,
                  height: 22,
                  color: AppTheme.surface.withOpacity(0.14),
                ),
                Expanded(
                  child: _NavTab(
                    icon: Icons.tune_rounded,
                    label: '设置',
                    selected: _index == 1,
                    onTap: () => setState(() => _index = 1),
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
    final fg = selected
        ? AppTheme.surface
        : AppTheme.surface.withOpacity(0.55);
    return InkWell(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedOpacity(
                duration: const Duration(milliseconds: 180),
                opacity: selected ? 1 : 0,
                child: Container(
                  width: 5,
                  height: 5,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    color: AppTheme.cinnabar,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
              Icon(icon, size: 19, color: fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: fg,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
