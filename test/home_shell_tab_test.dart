import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranzhi_app/features/home_shell/ui/home_shell_page.dart';
import 'package:ranzhi_app/shared/theme.dart';

/// 首页底部胶囊 Tab 切换时不应出现灰色：
/// 1) InkWell 禁用默认灰色按压高亮与涟漪；
/// 2) 选中/未选中只改变同一主题色的 alpha，插值不会经过黑色导致发灰。
void main() {
  testWidgets('底部 Tab 切换的高亮与颜色过渡不发灰', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const HomeShellPage(),
      ),
    );
    // 首页含持续微动画，使用定点推进避免 pumpAndSettle 等待永不停止的帧。
    await tester.pump(const Duration(milliseconds: 300));

    final inkwells = tester
        .widgetList<InkWell>(find.byType(InkWell))
        .where((w) => w.splashFactory == NoSplash.splashFactory)
        .toList();
    expect(inkwells.length, 2);
    for (final w in inkwells) {
      expect(w.highlightColor, Colors.transparent);
      expect(w.hoverColor, Colors.transparent);
    }

    BoxDecoration decorationOf(int index) {
      final c = tester.widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
          .where((e) => e.decoration is BoxDecoration)
          .toList()[index];
      return c.decoration as BoxDecoration;
    }

    final wash = AppTheme.primaryWash;
    Color tabColor(int i) => decorationOf(i).color!;

    // 初始：首页选中，设置未选中；两者 RGB 完全一致，只有 alpha 不同。
    expect(tabColor(0).alpha, 255);
    expect(tabColor(1).alpha, 0);
    for (final c in [tabColor(0), tabColor(1)]) {
      expect(c.red, wash.red);
      expect(c.green, wash.green);
      expect(c.blue, wash.blue);
    }

    // 点「设置」，切到动画中点：过渡色依然保持同一 RGB，不会插值成灰色。
    await tester.tap(find.text('设置').last);
    await tester.pump(const Duration(milliseconds: 90));
    for (final c in [tabColor(0), tabColor(1)]) {
      expect(c.red, wash.red);
      expect(c.green, wash.green);
      expect(c.blue, wash.blue);
    }
    // 首页含持续微动画，使用定点推进避免 pumpAndSettle 等待永不停止的帧。
    await tester.pump(const Duration(milliseconds: 300));
    expect(tabColor(0).alpha, 0);
    expect(tabColor(1).alpha, 255);
    expect(tester.takeException(), isNull);
  });
}
