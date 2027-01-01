import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

void main() {
  testWidgets('RzHeaderButton 视觉紧凑但触控热区达到 44', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: RzHeaderButton(
            icon: Icons.settings_outlined,
            tooltip: '设置',
            onTap: () => taps++,
          ),
        ),
      ),
    ));
    final hitBox = tester.widget<SizedBox>(
      find.descendant(
        of: find.byType(InkWell),
        matching: find.byType(SizedBox),
      ).first,
    );
    expect(hitBox.width, 44);
    expect(hitBox.height, 44);
    await tester.tap(find.byType(RzHeaderButton));
    expect(taps, 1);
  });

  testWidgets('RzDialog 统一收紧标题、内容与按钮区间距', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => const RzDialog(
                title: Text('标题'),
                content: Text('内容'),
                actions: [Text('按钮')],
              ),
            ),
            child: const Text('打开'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final dialog = tester.widget<RzDialog>(find.byType(RzDialog));
    expect(dialog.titlePadding, const EdgeInsets.fromLTRB(20, 16, 20, 8));
    expect(dialog.contentPadding, const EdgeInsets.fromLTRB(20, 0, 20, 14));
    expect(dialog.actionsPadding, const EdgeInsets.fromLTRB(12, 0, 12, 8));
    expect(dialog.buttonPadding, const EdgeInsets.symmetric(horizontal: 4));
  });
}
