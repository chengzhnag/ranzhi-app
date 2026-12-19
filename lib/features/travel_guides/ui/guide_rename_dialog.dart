import 'package:flutter/material.dart';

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

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialTitle);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final val = _controller.text.trim();
    if (val.isEmpty) return;
    Navigator.of(context).pop(val);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('重命名攻略'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 40,
        decoration: const InputDecoration(
          hintText: '攻略名称',
          counterText: '',
        ),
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
    );
  }
}
