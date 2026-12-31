import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../data/aura_models.dart';
import 'aura_widgets.dart';

/// 快速通知模板选择器（V2）：一键填入标题、内容与渠道类型，支持直接删除。
Future<AuraNoticeTemplate?> showAuraTemplatePicker(
  BuildContext context,
  List<AuraNoticeTemplate> templates, {
  Future<void> Function(String id)? onDelete,
}) async {
  return showDialog<AuraNoticeTemplate>(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final local = List<AuraNoticeTemplate>.from(templates);
        return auraDialog(
          title: Row(
            children: [
              Expanded(child: auraDialogTitle('通知模板')),
              Text(
                '${local.length} 条',
                style: TextStyle(fontSize: 11, color: AppTheme.faint),
              ),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: local.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: AuraEmptyState(
                      icon: Icons.bookmark_border_rounded,
                      title: '还没有模板',
                      hint: '填好一条通知后点「存为模板」，下次就能一键填入',
                    ),
                  )
                : ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 360),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: local.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, index) {
                        final tpl = local[index];
                        return Material(
                          color: AppTheme.surfaceAlt,
                          borderRadius: BorderRadius.circular(11),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(11),
                            onTap: () => Navigator.of(ctx).pop(tpl),
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(color: AppTheme.hairline),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      color: AppTheme.primaryWash,
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    child: Icon(
                                      Icons.bookmark_outline_rounded,
                                      size: 16,
                                      color: AppTheme.primary,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          tpl.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: AppTheme.ink,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          tpl.title.isNotEmpty
                                              ? tpl.title
                                              : '（无标题）',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: AppTheme.primary,
                                          ),
                                        ),
                                        if (tpl.content.isNotEmpty) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            tpl.content.replaceAll('\n', ' '),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: AppTheme.muted,
                                              height: 1.4,
                                            ),
                                          ),
                                        ],
                                        if (tpl.channels.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            '渠道：${tpl.channels.map(AuraConst.channelLabel).join('、')}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              color: AppTheme.faint,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  if (onDelete != null)
                                    Tooltip(
                                      message: '删除模板',
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(9),
                                        onTap: () async {
                                          final navigator = Navigator.of(ctx);
                                          final ok = await showAuraConfirm(
                                            ctx,
                                            title: '删除通知模板',
                                            message: '确定删除模板「${tpl.name}」吗？',
                                            confirmLabel: '删除',
                                          );
                                          if (!ok || !navigator.mounted) return;
                                          try {
                                            await onDelete(tpl.id);
                                            if (!navigator.mounted) return;
                                            setDialogState(() =>
                                                local.removeWhere(
                                                    (x) => x.id == tpl.id));
                                          } catch (e) {
                                            if (navigator.mounted) {
                                              ScaffoldMessenger.of(ctx)
                                                  .showSnackBar(
                                                SnackBar(
                                                    content:
                                                        Text(e.toString())),
                                              );
                                            }
                                          }
                                        },
                                        child: const Padding(
                                          padding: EdgeInsets.all(12),
                                          child: Icon(
                                            Icons.delete_outline_rounded,
                                            size: 17,
                                            color: AppTheme.error,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(
                '关闭',
                style: TextStyle(fontSize: 13, color: AppTheme.muted),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// 保存当前快速通知为模板：输入模板名。
/// 输入框 controller 由弹窗 State 持有，避免退出动画期间被提前 dispose。
Future<String?> showAuraTemplateSaveDialog(
  BuildContext context, {
  required String defaultName,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _AuraTemplateNameDialog(defaultName: defaultName),
  );
}

class _AuraTemplateNameDialog extends StatefulWidget {
  final String defaultName;

  const _AuraTemplateNameDialog({
    Key? key,
    required this.defaultName,
  }) : super(key: key);

  @override
  State<_AuraTemplateNameDialog> createState() =>
      _AuraTemplateNameDialogState();
}

class _AuraTemplateNameDialogState extends State<_AuraTemplateNameDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.defaultName);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return auraDialog(
      title: auraDialogTitle('存为通知模板'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '保存当前标题、内容与已选渠道，下次可一键填入',
            style: TextStyle(fontSize: 12, color: AppTheme.muted),
          ),
          const SizedBox(height: 10),
          AuraTextField(
            controller: _ctrl,
            label: '模板名称',
            hint: '如：磁盘告警',
            maxLength: 40,
            maxLines: 1,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            '取消',
            style: TextStyle(fontSize: 13, color: AppTheme.muted),
          ),
        ),
        TextButton(
          onPressed: () {
            final name = _ctrl.text.trim();
            if (name.isEmpty) return;
            Navigator.of(context).pop(name);
          },
          child: Text(
            '保存',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppTheme.primary,
            ),
          ),
        ),
      ],
    );
  }
}
