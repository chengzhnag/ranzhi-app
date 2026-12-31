import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/aura_models.dart';
import '../data/aura_store.dart';
import 'aura_channel_editor_page.dart';
import 'aura_widgets.dart';

/// 推送渠道 Tab：列出已配置的 7 类渠道，支持启停、测试消息、编辑与删除。
class AuraChannelsTab extends StatefulWidget {
  final AuraStore store;
  final ValueListenable<int> dataVersion;

  const AuraChannelsTab({
    Key? key,
    required this.store,
    required this.dataVersion,
  }) : super(key: key);

  @override
  State<AuraChannelsTab> createState() => _AuraChannelsTabState();
}

class _AuraChannelsTabState extends State<AuraChannelsTab> {
  List<AuraChannel> _items = const [];
  bool _loading = true;
  String? _error;
  final Set<int> _busyIds = <int>{};

  @override
  void initState() {
    super.initState();
    widget.dataVersion.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.dataVersion.removeListener(_load);
    super.dispose();
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await widget.store.loadChannels();
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openEditor([AuraChannel? channel]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => AuraChannelEditorPage(
          store: widget.store,
          channel: channel,
        ),
      ),
    );
    if (saved == true && mounted) _load();
  }

  Future<void> _toggle(AuraChannel channel) async {
    if (_busyIds.contains(channel.id)) return;
    setState(() => _busyIds.add(channel.id));
    try {
      await widget.store.toggleChannel(channel.id);
      if (mounted) _toast(channel.isActive ? '渠道已停用' : '渠道已启用');
    } catch (e) {
      _toast(e.toString());
    } finally {
      if (mounted) setState(() => _busyIds.remove(channel.id));
    }
  }

  Future<void> _test(AuraChannel channel) async {
    if (_busyIds.contains(channel.id)) return;
    setState(() => _busyIds.add(channel.id));
    try {
      await widget.store.testChannel(
        type: channel.type,
        config: channel.config,
      );
      if (mounted) _toast('测试消息已发送，请到对应 App 查收');
    } catch (e) {
      _toast(e.toString());
    } finally {
      if (mounted) setState(() => _busyIds.remove(channel.id));
    }
  }

  Future<void> _delete(AuraChannel channel) async {
    final ok = await showAuraConfirm(
      context,
      title: '删除推送渠道',
      message: '确定删除「${channel.name}」吗？引用了它的任务将少一个推送目标。',
      confirmLabel: '删除',
    );
    if (!ok || !mounted) return;
    try {
      await widget.store.deleteChannel(channel.id);
      _toast('渠道已删除');
    } catch (e) {
      _toast(e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '共 ${_items.length} 个渠道',
                  style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                ),
              ),
              AuraSecondaryButton(
                label: '新建渠道',
                icon: Icons.add_rounded,
                height: 36,
                onPressed: () => _openEditor(),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const AuraInlineLoading(message: '正在拉取推送渠道…')
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                    children: [
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: RzInfoNote(
                              text: _error!, tone: RzNoteTone.warn),
                        ),
                      if (_items.isEmpty)
                        RzSheet(
                          padding: const EdgeInsets.all(20),
                          child: Center(
                            child: Text(
                              '还没有推送渠道，先添加一个钉钉或飞书机器人吧',
                              style: TextStyle(
                                  fontSize: 12, color: AppTheme.muted),
                            ),
                          ),
                        )
                      else
                        ..._items.map(
                          (channel) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _ChannelCard(
                              channel: channel,
                              busy: _busyIds.contains(channel.id),
                              onToggle: () => _toggle(channel),
                              onTest: () => _test(channel),
                              onEdit: () => _openEditor(channel),
                              onDelete: () => _delete(channel),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class _ChannelCard extends StatelessWidget {
  final AuraChannel channel;
  final bool busy;
  final VoidCallback onToggle;
  final VoidCallback onTest;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _ChannelCard({
    Key? key,
    required this.channel,
    required this.busy,
    required this.onToggle,
    required this.onTest,
    required this.onEdit,
    required this.onDelete,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final cfg = channel.configMap();
    final fieldCount = cfg.values.where((v) => v.toString().isNotEmpty).length;
    return RzSheet(
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  channel.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.ink,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Switch(
                value: channel.isActive,
                onChanged: busy ? null : (_) => onToggle(),
                activeColor: AppTheme.primary,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.primaryWash,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  channel.typeLabel,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: channel.isActive
                      ? AppTheme.successWash
                      : AppTheme.surfaceAlt,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  channel.isActive ? '已启用' : '已停用',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: channel.isActive
                        ? AppTheme.success
                        : AppTheme.muted,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceAlt,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  '$fieldCount 项配置',
                  style: TextStyle(fontSize: 10.5, color: AppTheme.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: busy ? null : onTest,
                icon: Icon(Icons.sensors_rounded,
                    size: 14, color: AppTheme.primary),
                label: Text('测试消息',
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primary)),
              ),
              TextButton.icon(
                onPressed: onEdit,
                icon: Icon(Icons.edit_outlined,
                    size: 14, color: AppTheme.muted),
                label: Text('编辑',
                    style: TextStyle(fontSize: 11.5, color: AppTheme.muted)),
              ),
              TextButton.icon(
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded,
                    size: 14, color: AppTheme.error),
                label: const Text('删除',
                    style: TextStyle(fontSize: 11.5, color: AppTheme.error)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
