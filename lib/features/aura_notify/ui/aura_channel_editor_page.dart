import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/aura_models.dart';
import '../data/aura_store.dart';
import 'aura_widgets.dart';

/// 每个渠道类型的配置字段定义（键名与后端 worker/push/index.ts 完全一致）。
class _FieldDef {
  final String key;
  final String label;
  final String hint;
  final bool required;
  final bool obscure;

  const _FieldDef(
    this.key,
    this.label,
    this.hint, {
    this.required = true,
    this.obscure = false,
  });
}

const Map<String, List<_FieldDef>> _kChannelFields = <String, List<_FieldDef>>{
  'dingtalk': [
    _FieldDef('webhookUrl', 'Webhook URL',
        'https://oapi.dingtalk.com/robot/send?...'),
    _FieldDef('secret', '加签 Secret（选填）', '仅加签模式需要',
        required: false, obscure: true),
  ],
  'feishu': [
    _FieldDef('webhookUrl', 'Webhook URL',
        'https://open.feishu.cn/open-apis/bot/v2/hook/...'),
    _FieldDef('secret', '加签 Secret（选填）', '仅加签模式需要',
        required: false, obscure: true),
  ],
  'telegram': [
    _FieldDef('botToken', 'Bot Token', '123456789:ABCDefgh...', obscure: true),
    _FieldDef('chatId', 'Chat ID', '如：-100123456789'),
  ],
  'resend': [
    _FieldDef('apiKey', 'API Key', 're_123456...', obscure: true),
    _FieldDef('fromEmail', '发件人邮箱', 'notify@yourdomain.com'),
    _FieldDef('toEmail', '收件人邮箱', 'user@example.com（多个用逗号分隔）'),
  ],
  'wxpush': [
    _FieldDef('appid', '微信测试号 AppID', 'wx...'),
    _FieldDef('secret', '微信测试号 Secret', 'AppSecret', obscure: true),
    _FieldDef('userid', '接收用户 ID', '多个用逗号分隔'),
    _FieldDef('template_id', '模板消息 ID', '模板消息 ID'),
    _FieldDef('base_url', '详情链接（选填）', '留空使用服务端默认', required: false),
  ],
  'wxpusher': [
    _FieldDef('appToken', 'AppToken', 'WxPusher 的 AppToken', obscure: true),
    _FieldDef('uids', '用户 UID', '多个 UID 用逗号分隔'),
    _FieldDef('topicIds', '主题 ID（选填）', '多个用逗号分隔', required: false),
  ],
  'pushme': [
    _FieldDef('pushKey', 'PushKey', 'PushMe 的 PushKey', obscure: true),
    _FieldDef('tempKey', '临时 Key（选填）', '与 PushKey 二选一',
        required: false, obscure: true),
    _FieldDef('apiUrl', '自定义接口（选填）', '留空使用官方地址', required: false),
  ],
};

/// 新建 / 编辑推送渠道：按 7 种渠道类型动态显示配置字段。
class AuraChannelEditorPage extends StatefulWidget {
  final AuraStore store;
  final AuraChannel? channel;

  const AuraChannelEditorPage({
    Key? key,
    required this.store,
    this.channel,
  }) : super(key: key);

  @override
  State<AuraChannelEditorPage> createState() => _AuraChannelEditorPageState();
}

class _AuraChannelEditorPageState extends State<AuraChannelEditorPage> {
  final TextEditingController _nameCtrl = TextEditingController();
  final Map<String, TextEditingController> _fields =
      <String, TextEditingController>{};
  late String _type;
  late bool _active;
  bool _saving = false;
  bool _testing = false;
  String? _error;
  String? _testOk;

  @override
  void initState() {
    super.initState();
    final c = widget.channel;
    _nameCtrl.text = c?.name ?? '';
    _type = (c != null && AuraConst.channelTypes.containsKey(c.type))
        ? c.type
        : 'dingtalk';
    _active = c == null ? true : c.isActive;
    _syncFieldControllers();
  }

  /// 按当前类型建立控制器，编辑时把已有 config JSON 回填。
  void _syncFieldControllers() {
    final existing = widget.channel?.configMap() ?? const <String, dynamic>{};
    for (final ctrl in _fields.values) {
      ctrl.dispose();
    }
    _fields.clear();
    for (final def in _kChannelFields[_type] ?? const <_FieldDef>[]) {
      final initial = existing[def.key];
      _fields[def.key] = TextEditingController(
          text: initial == null ? '' : initial.toString());
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    for (final ctrl in _fields.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  String _buildConfig() {
    final map = <String, String>{};
    for (final entry in _fields.entries) {
      final v = entry.value.text.trim();
      if (v.isNotEmpty) map[entry.key] = v;
    }
    return jsonEncode(map);
  }

  String? _validate() {
    if (_nameCtrl.text.trim().isEmpty) return '请填写渠道名称';
    for (final def in _kChannelFields[_type] ?? const <_FieldDef>[]) {
      if (def.required && (_fields[def.key]?.text.trim().isEmpty ?? true)) {
        return '请填写${def.label}';
      }
    }
    return null;
  }

  Future<void> _test() async {
    final error = _validate();
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _testing = true;
      _error = null;
      _testOk = null;
    });
    try {
      await widget.store.testChannel(type: _type, config: _buildConfig());
      if (mounted) {
        setState(() => _testOk = '测试消息已发送，请到对应 App 查收');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _save() async {
    final error = _validate();
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.store.saveChannel(
        id: widget.channel?.id,
        name: _nameCtrl.text,
        type: _type,
        config: _buildConfig(),
        isActive: _active,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RzScaffold(
      title: widget.channel == null ? '新建推送渠道' : '编辑推送渠道',
      eyebrow: 'CHANNEL EDITOR',
      caption: '配置好后可以先发一条测试消息确认',
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              children: [
                RzSheet(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AuraTextField(
                        controller: _nameCtrl,
                        label: '渠道名称 *',
                        hint: '如：工作群 - 钉钉',
                        maxLength: 50,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '渠道类型 *',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.muted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: AuraConst.channelTypes.entries.map((entry) {
                          final selected = _type == entry.key;
                          return AuraChoiceChip(
                            label: entry.value,
                            selected: selected,
                            onSelected: (_) {
                              if (_type == entry.key) return;
                              setState(() {
                                _type = entry.key;
                                _syncFieldControllers();
                                _error = null;
                                _testOk = null;
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                RzSheet(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${AuraConst.channelLabel(_type)} 配置',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.ink,
                              ),
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () =>
                                auraOpenUrl(AuraConst.channelDocLink(_type)),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 6),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '配置说明',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.primary,
                                    ),
                                  ),
                                  const SizedBox(width: 3),
                                  Icon(Icons.open_in_new_rounded,
                                      size: 13, color: AppTheme.primary),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      ...(_kChannelFields[_type] ?? const <_FieldDef>[])
                          .map((def) => Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: AuraTextField(
                                  controller: _fields[def.key]!,
                                  label:
                                      '${def.label}${def.required ? ' *' : ''}',
                                  hint: def.hint,
                                  obscureText: def.obscure,
                                ),
                              ))
                          .toList(),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: _active,
                        activeColor: AppTheme.primary,
                        title: Text(
                          '启用这个渠道',
                          style: TextStyle(fontSize: 13, color: AppTheme.ink),
                        ),
                        onChanged: (v) => setState(() => _active = v),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          AuraStickyActionBar(
            error: _error,
            success: _testOk,
            label: widget.channel == null ? '保存渠道' : '保存修改',
            icon: Icons.check_rounded,
            loading: _saving,
            onPressed: _save,
            secondaryLabel: '发送测试消息',
            secondaryIcon: Icons.sensors_rounded,
            secondaryLoading: _testing,
            onSecondary: _test,
          ),
        ],
      ),
    );
  }
}
