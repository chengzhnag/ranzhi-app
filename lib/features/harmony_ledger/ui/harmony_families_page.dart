import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/harmony_api.dart';
import '../data/harmony_models.dart';
import '../data/harmony_store.dart';
import 'harmony_widgets.dart';

/// 家庭管理页（V2）：查看当前家庭邀请码、切换家庭、凭邀请码加入、离开家庭。
/// 家庭数据来自服务端，切换后由 [HarmonyStore] 清空缓存并重新拉取。
class HarmonyFamiliesPage extends StatefulWidget {
  final HarmonyStore store;

  const HarmonyFamiliesPage({Key? key, required this.store}) : super(key: key);

  @override
  State<HarmonyFamiliesPage> createState() => _HarmonyFamiliesPageState();
}

class _HarmonyFamiliesPageState extends State<HarmonyFamiliesPage> {
  final TextEditingController _inviteCtrl = TextEditingController();
  String? _switchingId;
  String? _leavingId;
  bool _joining = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.store.refresh(silent: true);
  }

  @override
  void dispose() {
    _inviteCtrl.dispose();
    super.dispose();
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _copyInvite() async {
    final code = widget.store.familyInfo?.inviteCode ?? '';
    if (code.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: code));
    _toast('邀请码已复制：$code');
  }

  Future<void> _switch(String familyId) async {
    if (_switchingId != null || _leavingId != null) return;
    setState(() {
      _switchingId = familyId;
      _error = null;
    });
    try {
      await widget.store.switchFamily(familyId);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = _describe(e));
    } finally {
      if (mounted) setState(() => _switchingId = null);
    }
  }

  Future<void> _join() async {
    final code = _inviteCtrl.text.trim();
    if (code.isEmpty) {
      setState(() => _error = '请输入邀请码');
      return;
    }
    if (_joining || _switchingId != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _joining = true;
      _error = null;
    });
    try {
      final name = await widget.store.joinFamily(code);
      _toast(name.isNotEmpty ? '已加入「$name」' : '已加入家庭');
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = _describe(e));
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  Future<void> _leave(HarmonyFamilySummary family) async {
    if (_leavingId != null || _switchingId != null) return;
    final ok = await showHarmonyConfirm(
      context,
      title: '离开家庭',
      message: '离开「${family.name}」后，将看不到该家庭的礼簿与往来记录；'
          '服务端数据不会删除，凭邀请码可重新加入。',
      confirmLabel: '离开家庭',
    );
    if (!ok || !mounted) return;
    setState(() {
      _leavingId = family.id;
      _error = null;
    });
    try {
      await widget.store.leaveFamily(family.id);
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) setState(() => _error = _describe(e));
    } finally {
      if (mounted) setState(() => _leavingId = null);
    }
  }

  String _describe(Object error) =>
      error is HarmonyApiException ? error.message : '操作失败，请稍后重试';

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.store,
      builder: (_, __) {
        final info = widget.store.familyInfo;
        final active = widget.store.familyId;
        final families = widget.store.families;
        final displayNames = families.isEmpty && active.isNotEmpty
            ? <HarmonyFamilySummary>[
                HarmonyFamilySummary(id: active, name: widget.store.familyName),
              ]
            : families;
        return RzScaffold(
          title: '家庭与协作',
          eyebrow: 'FAMILIES',
          caption: '和家人一起记礼金，凭邀请码加入同一个家庭',
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              _CurrentFamilyCard(
                name: (info?.name.isNotEmpty == true
                        ? info!.name
                        : widget.store.familyName)
                    .isEmpty
                    ? '默认家庭'
                    : (info?.name.isNotEmpty == true
                        ? info!.name
                        : widget.store.familyName),
                inviteCode: info?.inviteCode ?? '',
                onCopy: info?.inviteCode.isNotEmpty == true ? _copyInvite : null,
              ),
              const SizedBox(height: 18),
              const RzSectionTitle(title: '我的家庭', subtitle: '点「切换」查看其它家庭'),
              const SizedBox(height: 8),
              RzSheet(
                padding: EdgeInsets.zero,
                child: displayNames.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 22),
                        child: Center(child: Text('暂时没读到家庭列表')),
                      )
                    : Column(
                        children: displayNames.asMap().entries.map((entry) {
                          final f = entry.value;
                          final isActive = f.id == active;
                          final canLeave = displayNames.length > 1;
                          return Column(
                            children: [
                              if (entry.key > 0)
                                Divider(height: 1, color: AppTheme.hairline),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                    14, 11, 12, 11),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 30,
                                      height: 30,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: isActive
                                            ? HarmonyTone.giveWash
                                            : AppTheme.surfaceAlt,
                                        borderRadius:
                                            BorderRadius.circular(9),
                                      ),
                                      child: Icon(
                                        Icons.family_restroom_outlined,
                                        size: 15,
                                        color: isActive
                                            ? HarmonyTone.give
                                            : AppTheme.muted,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            f.name.isEmpty ? '未命名家庭' : f.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: AppTheme.ink,
                                            ),
                                          ),
                                          if (isActive) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              '当前使用中',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                color: HarmonyTone.give,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    if (isActive)
                                      Icon(Icons.check_circle_rounded,
                                          size: 18, color: HarmonyTone.give)
                                    else
                                      HarmonySecondaryButton(
                                        label: '切换',
                                        height: 32,
                                        loading: _switchingId == f.id,
                                        onPressed: _switchingId != null ||
                                                _leavingId != null
                                            ? null
                                            : () => _switch(f.id),
                                      ),
                                    if (canLeave) ...[
                                      const SizedBox(width: 6),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        icon: _leavingId == f.id
                                            ? const SizedBox(
                                                width: 14,
                                                height: 14,
                                                child:
                                                    CircularProgressIndicator(
                                                  strokeWidth: 1.8,
                                                ),
                                              )
                                            : Icon(
                                                Icons.exit_to_app_rounded,
                                                size: 16,
                                                color: AppTheme.muted,
                                              ),
                                        tooltip: '离开家庭',
                                        onPressed: _switchingId != null ||
                                                _leavingId != null
                                            ? null
                                            : () => _leave(f),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          );
                        }).toList(),
                      ),
              ),
              const SizedBox(height: 18),
              const RzSectionTitle(
                title: '加入其它家庭',
                subtitle: '向家人索要邀请码',
              ),
              const SizedBox(height: 8),
              RzSheet(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    HarmonyTextField(
                      controller: _inviteCtrl,
                      label: '邀请码',
                      hint: '输入家人分享的邀请码',
                      maxLength: 40,
                      onSubmitted: (_) => _join(),
                    ),
                    const SizedBox(height: 12),
                    HarmonyPrimaryButton(
                      label: '加入家庭',
                      icon: Icons.group_add_rounded,
                      loading: _joining,
                      onPressed: _joining || _switchingId != null
                          ? null
                          : _join,
                    ),
                  ],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                RzInfoNote(text: _error!, tone: RzNoteTone.warn),
              ],
              const SizedBox(height: 16),
              const RzInfoNote(
                text: '切换或加入家庭后，概览、礼簿、往来和统计会整体切换到对应家庭；'
                    '每个家庭的礼金数据彼此独立。',
                tone: RzNoteTone.accent,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CurrentFamilyCard extends StatelessWidget {
  final String name;
  final String inviteCode;
  final VoidCallback? onCopy;

  const _CurrentFamilyCard({
    Key? key,
    required this.name,
    required this.inviteCode,
    this.onCopy,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [AppTheme.brandStart, AppTheme.brandEnd],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
          ),
          Positioned(
            right: -42,
            top: -56,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    Colors.white.withOpacity(0.18),
                    Colors.white.withOpacity(0),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.family_restroom_rounded,
                        size: 15, color: AppTheme.onDarkAccent),
                    const SizedBox(width: 6),
                    Text(
                      '当前家庭',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.onDarkAccent.withOpacity(0.9),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 12),
                Container(height: 1, color: Colors.white.withOpacity(0.18)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      '邀请码',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppTheme.onDarkAccent.withOpacity(0.8),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        inviteCode.isEmpty ? '—' : inviteCode,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: AppTheme.mono,
                          fontFeatures: AppTheme.tabular,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    if (onCopy != null)
                      Material(
                        color: Colors.white.withOpacity(0.16),
                        borderRadius: BorderRadius.circular(8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: onCopy,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.copy_all_rounded,
                                    size: 13, color: AppTheme.onDarkAccent),
                                const SizedBox(width: 4),
                                Text(
                                  '复制',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.onDarkAccent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
