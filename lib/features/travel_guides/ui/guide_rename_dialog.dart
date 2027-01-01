import 'package:flutter/material.dart';

import '../../../shared/widgets/rz_ui.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 重命名攻略弹窗：返回新名称，取消返回 null。
Future<String?> showGuideRenameDialog(
  BuildContext context, {
  required String initialTitle,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _GuideRenameDialog(initialTitle: initialTitle),
  );
}

class _GuideRenameDialog extends StatefulWidget {
  final String initialTitle;

  const _GuideRenameDialog({Key? key, required this.initialTitle})
      : super(key: key);

  @override
  State<_GuideRenameDialog> createState() => _GuideRenameDialogState();
}

class _GuideRenameDialogState extends State<_GuideRenameDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialTitle);
    // 默认全选原名，直接输入就能替换，不用先手动清空。
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final val = _controller.text.trim();
    if (val.isEmpty) {
      setState(() => _error = '名称不能为空');
      return;
    }
    Navigator.of(context).pop(val);
  }

  @override
  Widget build(BuildContext context) {
    return RzTapToUnfocus(
      child: RzDialog(
        title: const Text('重命名攻略'),
        content: TextField(
          controller: _controller,
          autofocus: true,
          maxLength: 40,
          decoration: InputDecoration(
            hintText: '攻略名称',
            counterText: '',
            errorText: _error,
          ),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _submit(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: _submit,
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }
}
