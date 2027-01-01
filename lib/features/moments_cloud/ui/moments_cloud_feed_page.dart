import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/moments_cloud_api.dart';
import '../data/moments_cloud_models.dart';
import '../data/moments_cloud_store.dart';
import 'moments_cloud_compose_page.dart';
import 'moments_cloud_fullscreen.dart';
import 'moments_cloud_settings_page.dart';
import 'moments_cloud_video_page.dart';
import 'moments_cloud_widgets.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 记录流：分页浏览、点赞、评论、发布入口。
class MomentsCloudFeedPage extends StatefulWidget {
  final VoidCallback onSessionChanged;

  const MomentsCloudFeedPage({Key? key, required this.onSessionChanged})
      : super(key: key);

  @override
  State<MomentsCloudFeedPage> createState() => _MomentsCloudFeedPageState();
}

class _MomentsCloudFeedPageState extends State<MomentsCloudFeedPage> {
  final List<MomentRecord> _records = <MomentRecord>[];
  final ScrollController _scroll = ScrollController();
  int _page = 1;
  int _pages = 1;
  bool _loading = false;
  bool _moreLoading = false;
  String? _error;
  bool _loadedOnce = false;

  MomentsCloudStore get _store => MomentsCloudStore.instance;
  MomentUser? get _user => _store.user;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load(1);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    if (pos.pixels < pos.maxScrollExtent - 160) return;
    if (_loading || _moreLoading || _page >= _pages) return;
    _load(_page + 1);
  }

  Future<void> _load(int page) async {
    final api = _store.api;
    if (api == null) return;
    setState(() {
      if (page == 1) {
        _loading = true;
      } else {
        _moreLoading = true;
      }
      _error = null;
    });
    try {
      final result = await api.fetchRecords(page: page, limit: 10);
      if (!mounted) return;
      setState(() {
        if (page == 1) {
          _records
            ..clear()
            ..addAll(result.records);
        } else {
          _records.addAll(result.records);
        }
        _page = result.page;
        _pages = result.pages;
        _loadedOnce = true;
      });
    } on MomentsCloudApiException catch (e) {
      if (e.isUnauthorized) {
        _store.invalidateToken();
        if (mounted) widget.onSessionChanged();
        return;
      }
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _moreLoading = false;
        });
      }
    }
  }

  Future<void> _toggleLike(MomentRecord record) async {
    final api = _store.api;
    final user = _user;
    if (api == null || user == null) return;
    final extra = Map<String, dynamic>.from(record.extraData);
    final likes = record.likes;
    final index = likes.indexWhere((l) => l.userId == user.id);
    final next = <Map<String, dynamic>>[];
    for (final like in likes) {
      next.add(like.toJson());
    }
    if (index >= 0) {
      next.removeAt(index);
    } else {
      next.add(<String, dynamic>{
        'userId': user.id,
        'userName': user.name,
        'timestamp': DateTime.now().toIso8601String(),
      });
    }
    extra['likes'] = next;
    // 乐观更新：先改界面，失败再恢复。
    final oldExtra = record.extraData;
    _replaceRecord(record.id, record.copyWithExtra(extra));
    try {
      final updated = await api.updateExtraData(record.id, extra);
      if (mounted) _replaceRecord(record.id, updated);
    } on MomentsCloudApiException catch (e) {
      _replaceRecord(record.id, record.copyWithExtra(oldExtra));
      if (e.isUnauthorized) {
        _store.invalidateToken();
        if (mounted) widget.onSessionChanged();
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } catch (e) {
      _replaceRecord(record.id, record.copyWithExtra(oldExtra));
    }
  }

  void _replaceRecord(int id, MomentRecord record) {
    if (!mounted) return;
    setState(() {
      final index = _records.indexWhere((r) => r.id == id);
      if (index >= 0) _records[index] = record;
    });
  }

  Future<void> _openCompose() async {
    final published = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => MomentsCloudComposePage(
          creatorId: _user?.id ?? 0,
          creatorName: _user?.name ?? '',
        ),
      ),
    );
    if (published == true && mounted) _load(1);
  }

  @override
  Widget build(BuildContext context) {
    final domain = _store.domain ?? '';
    return RzScaffold(
      title: '云端瞬间',
      eyebrow: 'MOMENTS',
      caption: domain,
      actions: [
        RzHeaderButton(
          icon: Icons.settings_rounded,
          tooltip: '设置',
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => MomentsCloudSettingsPage(
                  onSessionChanged: widget.onSessionChanged,
                ),
              ),
            );
            if (mounted) setState(() {});
          },
        ),
      ],
      floatingActionButton: _user?.isAdmin == true
          ? FloatingActionButton(
              onPressed: _openCompose,
              backgroundColor: AppTheme.primary,
              child: const Icon(Icons.add_rounded, color: Colors.white),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: () => _load(1),
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && !_loadedOnce) {
      return Center(
        child: CircularProgressIndicator(color: AppTheme.primary, strokeWidth: 2),
      );
    }
    if (_error != null && _records.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RzInfoNote(text: _error!, tone: RzNoteTone.warn),
              const SizedBox(height: 14),
              MomentsPrimaryButton(label: '重试', onPressed: () => _load(1)),
            ],
          ),
        ),
      );
    }
    if (_records.isEmpty) {
      return const RzEmptyState(
        icon: Icons.auto_awesome_rounded,
        title: '还没有瞬间',
        hint: '管理员发布第一条记录后，这里就会显示',
      );
    }
    return ListView.builder(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 90),
      itemCount: _records.length + 1,
      itemBuilder: (context, index) {
        if (index == _records.length) {
          if (_moreLoading) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppTheme.primary,
                ),
              ),
            );
          }
          if (_page < _pages) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: TextButton(
                  onPressed: () => _load(_page + 1),
                  child: Text('加载更多', style: TextStyle(fontSize: 12.5, color: AppTheme.primary)),
                ),
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: Text(
                '—— 已经到底了 ——',
                style: TextStyle(fontSize: 11, color: AppTheme.faint),
              ),
            ),
          );
        }
        return _buildCard(_records[index]);
      },
    );
  }

  Widget _buildCard(MomentRecord record) {
    return MomentsRecordCard(
      record: record,
      user: _user,
      domain: _store.domain ?? '',
      onLike: () => _toggleLike(record),
      onComment: () => _openComments(record),
      onOpenVideo: (url) => Navigator.of(context).push(
        MomentsFullscreen.fadeRoute<void>(MomentsVideoPage(url: url)),
      ),
      onDelete: _user?.isAdmin == true ? () => _confirmDelete(record) : null,
    );
  }

  Future<void> _confirmDelete(MomentRecord record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => RzDialog(
        title: Text(
          '删除这条瞬间？',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.ink),
        ),
        content: Text(
          '删除后无法恢复，确定要继续吗？',
          style: TextStyle(fontSize: 13, color: AppTheme.inkSoft),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('取消', style: TextStyle(fontSize: 13, color: AppTheme.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              '删除',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppTheme.error,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final api = _store.api;
    if (api == null) return;
    try {
      await api.deleteRecord(record.id);
      if (!mounted) return;
      setState(() => _records.removeWhere((r) => r.id == record.id));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已删除')),
      );
    } on MomentsCloudApiException catch (e) {
      if (e.isUnauthorized) {
        _store.invalidateToken();
        widget.onSessionChanged();
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('删除失败：$e')),
        );
      }
    }
  }

  void _openComments(MomentRecord record) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => MomentsCommentsSheet(
        record: record,
        onUpdated: (updated) => _replaceRecord(record.id, updated),
      ),
    );
  }
}

class MomentsCommentsSheet extends StatefulWidget {
  final MomentRecord record;
  final ValueChanged<MomentRecord> onUpdated;

  const MomentsCommentsSheet({
    Key? key,
    required this.record,
    required this.onUpdated,
  }) : super(key: key);

  @override
  State<MomentsCommentsSheet> createState() => _MomentsCommentsSheetState();
}

class _MomentsCommentsSheetState extends State<MomentsCommentsSheet> {
  final TextEditingController _input = TextEditingController();
  late MomentRecord _record;
  // 发送与删除各自独立：发评论时显示骨架占位，删评论时只让对应那条的删除按钮转圈。
  bool _sending = false;
  dynamic _deletingId;

  MomentsCloudStore get _store => MomentsCloudStore.instance;

  @override
  void initState() {
    super.initState();
    _record = widget.record;
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _save(
    Map<String, dynamic> extra, {
    bool sending = false,
    dynamic deletingId,
  }) async {
    final api = _store.api;
    if (api == null) return;
    setState(() {
      if (sending) _sending = true;
      if (deletingId != null) _deletingId = deletingId;
    });
    try {
      final updated = await api.updateExtraData(_record.id, extra);
      if (mounted) {
        setState(() => _record = updated);
        widget.onUpdated(updated);
      }
    } on MomentsCloudApiException catch (e) {
      if (e.isUnauthorized) {
        _store.invalidateToken();
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          if (sending) _sending = false;
          if (deletingId != null && _deletingId == deletingId) {
            _deletingId = null;
          }
        });
      }
    }
  }

  Future<void> _send() async {
    if (_sending) return;
    final text = _input.text.trim();
    final user = _store.user;
    if (text.isEmpty || user == null) return;
    final extra = Map<String, dynamic>.from(_record.extraData);
    final comments = _record.comments.map((c) => c.toJson()).toList();
    comments.add(<String, dynamic>{
      'id': DateTime.now().millisecondsSinceEpoch,
      'userId': user.id,
      'userName': user.name,
      'content': text,
      'avatar': user.avatar,
      'timestamp': DateTime.now().toIso8601String(),
    });
    extra['comments'] = comments;
    _input.clear();
    await _save(extra, sending: true);
  }

  Future<void> _delete(MomentComment comment) async {
    if (_deletingId != null || _sending) return;
    final user = _store.user;
    if (user == null) return;
    if (comment.userId != user.id && !user.isAdmin) return;
    final extra = Map<String, dynamic>.from(_record.extraData);
    final comments = _record.comments
        .where((c) => c.id != comment.id)
        .map((c) => c.toJson())
        .toList();
    extra['comments'] = comments;
    await _save(extra, deletingId: comment.id);
  }

  @override
  Widget build(BuildContext context) {
    final comments = _record.comments;
    final mq = MediaQuery.of(context);
    final keyboard = mq.viewInsets.bottom;
    // 始终按「屏幕可见高度」用同一比例计算，配合 AnimatedContainer 过渡，
    // 键盘收起时高度平滑回落，不再因为比例切换而「跳一下」。
    final sheetHeight = (mq.size.height - keyboard) * 0.66;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        height: sheetHeight,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
              child: Row(
                children: [
                  Text(
                    '评论 ${comments.length}',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.ink,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: AppTheme.muted),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: comments.isEmpty && !_sending
                  ? const RzEmptyState(
                      icon: Icons.chat_bubble_outline_rounded,
                      title: '还没有评论',
                      hint: '来说第一句吧',
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: comments.length + (_sending ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == comments.length) {
                          return const MomentsCommentSkeleton();
                        }
                        final c = comments[index];
                        final user = _store.user;
                        final canDelete = user != null &&
                            (c.userId == user.id || user.isAdmin);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              MomentsAvatar(
                                url: momentsMediaUrl(
                                    _store.domain ?? '', c.avatar ?? ''),
                                name: c.userName,
                                size: 30,
                                radius: 9,
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      c.userName,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppTheme.inkSoft,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      c.content,
                                      style: TextStyle(
                                        fontSize: 13,
                                        height: 1.5,
                                        color: AppTheme.ink,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (canDelete)
                                _deletingId != null && _deletingId == c.id
                                    ? Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: SizedBox(
                                          width: 17,
                                          height: 17,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: AppTheme.faint,
                                          ),
                                        ),
                                      )
                                    : IconButton(
                                        icon: Icon(Icons.delete_outline_rounded,
                                            size: 17, color: AppTheme.faint),
                                        onPressed: _deletingId != null || _sending
                                            ? null
                                            : () => _delete(c),
                                      ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                color: AppTheme.surfaceAlt,
                border: Border(top: BorderSide(color: AppTheme.hairline)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      style: TextStyle(fontSize: 13, color: AppTheme.ink),
                      decoration: InputDecoration(
                        hintText: '说点什么…',
                        hintStyle:
                            TextStyle(fontSize: 12.5, color: AppTheme.faint),
                        filled: true,
                        fillColor: AppTheme.surface,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 9),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  MomentsPrimaryButton(
                    label: '发送',
                    compact: true,
                    loading: _sending,
                    onPressed: _send,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
