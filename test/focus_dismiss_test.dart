import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 统一「点非输入区域自动收起键盘」手势的回归测试。
/// 重点验证：空白区域能失焦、输入框与按钮自身点击不被抢走、多行换行不受影响。
void main() {
  testWidgets('RzTapToUnfocus 点空白收起键盘，点输入框保持焦点', (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: RzTapToUnfocus(
          child: Scaffold(
            body: Column(
              children: [
                TextField(focusNode: focus),
                Container(key: const Key('blank'), height: 300, color: Colors.transparent),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);

    await tester.tap(find.byKey(const Key('blank')));
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isFalse);
  });

  testWidgets('RzScaffold 页头与内容区空白都能收键盘，点输入框不收', (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: RzScaffold(
          title: '测试页',
          body: Column(
            children: [
              TextField(focusNode: focus),
              Container(key: const Key('blank'), height: 300, color: Colors.transparent),
            ],
          ),
        ),
      ),
    );

    // 内容区空白失焦。
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    await tester.tap(find.byKey(const Key('blank')));
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isFalse);

    // 页头空白同样失焦。
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    await tester.tap(find.text('测试页'));
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isFalse);

    // 点击输入框本身不会被外层手势抢焦点。
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
  });

  testWidgets('按钮点击优先响应自身 onTap，不被透明失焦手势吞掉', (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: RzTapToUnfocus(
          child: Scaffold(
            body: Column(
              children: [
                TextField(focusNode: focus),
                ElevatedButton(
                  key: const Key('action'),
                  onPressed: () => taps++,
                  child: const Text('保存'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);

    await tester.tap(find.byKey(const Key('action')));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('多行输入框换行内容保留，点空白可收键盘', (tester) async {
    final controller = TextEditingController(text: '第一行\n第二行');
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: RzTapToUnfocus(
          child: Scaffold(
            body: Column(
              children: [
                TextField(
                  controller: controller,
                  focusNode: focus,
                  maxLines: null,
                  keyboardType: TextInputType.multiline,
                ),
                Container(key: const Key('blank'), height: 300, color: Colors.transparent),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    expect(controller.text, '第一行\n第二行');

    await tester.tap(find.byKey(const Key('blank')));
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isFalse);
    expect(controller.text, '第一行\n第二行');
  });

  testWidgets('弹窗内点空白收键盘，弹窗按钮仍正常响应', (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    var closed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => RzTapToUnfocus(
                  child: AlertDialog(
                    title: const Text('重命名'),
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextField(focusNode: focus),
                        Container(key: const Key('blank'), height: 120, color: Colors.transparent),
                      ],
                    ),
                    actions: [
                      TextButton(
                        onPressed: () {
                          closed = true;
                          Navigator.of(context).pop();
                        },
                        child: const Text('保存'),
                      ),
                    ],
                  ),
                ),
              ),
              child: const Text('打开弹窗'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开弹窗'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);

    await tester.tap(find.byKey(const Key('blank')));
    await tester.pump();
    expect(focus.hasFocus, isFalse);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
  });
}
