import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../settings/ui/settings_page.dart';
import '../../toolbox_home/ui/toolbox_home_page.dart';

/// 底部悬浮 Tab 外壳：首页（全部模块） + 设置（WebDAV 等全局配置）。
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
          padding: const EdgeInsets.fromLTRB(56, 0, 56, 12),
          child: Material(
            elevation: 10,
            shadowColor: Colors.black38,
            borderRadius: BorderRadius.circular(32),
            color: Colors.white,
            child: Container(
              height: 60,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(32),
                border: Border.all(color: Colors.grey.shade200),
              ),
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
                  Expanded(
                    child: _NavTab(
                      icon: Icons.settings_outlined,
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
    final color = selected ? AppTheme.primary : Colors.grey.shade500;
    return InkWell(
      borderRadius: BorderRadius.circular(32),
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 22, color: color),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
