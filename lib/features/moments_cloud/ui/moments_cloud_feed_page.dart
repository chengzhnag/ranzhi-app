import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/moments_cloud_api.dart';
import '../data/moments_cloud_models.dart';
import '../data/moments_cloud_store.dart';
import 'moments_cloud_compose_page.dart';
import 'moments_cloud_settings_page.dart';
import 'moments_cloud_widgets.dart';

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
      return const Center(child: CircularProgressIndicator());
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
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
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
    final user = _user;
    final liked = user != null && record.likedBy(user.id);
    final initial = record.creatorName.isEmpty
        ? '?'
        : record.creatorName.substring(0, 1).toUpperCase();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(13, 13, 13, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppTheme.primaryWash,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Center(
                    child: Text(
                      initial,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primaryDeep,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        record.creatorName.isEmpty ? '用户' : record.creatorName,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _shortTime(record.createdAt),
                        style: TextStyle(fontSize: 10.5, color: AppTheme.faint),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (record.contentText.isNotEmpty) ...[
              const SizedBox(height: 11),
              Text(
                record.contentText,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.6,
                  color: AppTheme.ink,
                ),
              ),
            ],
            if (record.medias.isNotEmpty) ...[
              const SizedBox(height: 10),
              _buildMediaGrid(record.medias),
            ],
            const SizedBox(height: 6),
            Row(
              children: [
                _actionButton(
                  icon: liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  label: '${record.likes.length}',
                  active: liked,
                  onTap: () => _toggleLike(record),
                ),
                const SizedBox(width: 16),
                _actionButton(
                  icon: Icons.chat_bubble_outline_rounded,
                  label: '${record.comments.length}',
                  active: false,
                  onTap: () => _openComments(record),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _actionButton({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(
          children: [
            Icon(
              icon,
              size: 17,
              color: active ? Colors.red.shade500 : AppTheme.muted,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                color: active ? Colors.red.shade500 : AppTheme.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMediaGrid(List<MomentMedia> medias) {
    final base = _store.domain ?? '';
    return LayoutBuilder(
      builder: (context, constraints) {
        final single = medias.length == 1;
        final size = single
            ? constraints.maxWidth
            : (constraints.maxWidth - 16) / 3;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: medias.map((media) {
            final url = momentsMediaUrl(base, media.url);
            return GestureDetector(
              onTap: () {
                if (media.isVideo) {
                  openExternalUrl(url);
                } else if (url.isNotEmpty) {
                  showDialog(
                    context: context,
                    builder: (_) => MomentsImagePreview(url: url),
                  );
                }
              },
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: size,
                  height: single ? size * 0.72 : size,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.network(
                        media.isVideo && media.thumbnailUrl != null
                            ? momentsMediaUrl(base, media.thumbnailUrl!)
                            : url,
                        fit: BoxFit.cover,
                        loadingBuilder: (context, child, progress) {
                          if (progress == null) return child;
                          return Container(
                            color: AppTheme.surfaceAlt,
                            child: Center(
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                value: progress.expectedTotalBytes == null
                                    ? null
                                    : progress.cumulativeBytesLoaded /
                                        progress.expectedTotalBytes!,
                              ),
                            ),
                          );
                        },
                        errorBuilder: (_, __, ___) => Container(
                          color: AppTheme.surfaceAlt,
                          child: Icon(
                            Icons.broken_image_outlined,
                            size: 22,
                            color: AppTheme.faint,
                          ),
                        ),
                      ),
                      if (media.isVideo)
                        Center(
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(17),
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  void _openComments(MomentRecord record) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) => MomentsCommentsSheet(
        record: record,
        onUpdated: (updated) => _replaceRecord(record.id, updated),
      ),
    );
  }

  static String _shortTime(String value) {
    if (value.length >= 16) return value.substring(5, 16);
    return value;
  }
}

/// 图片全屏预览（双指缩放）。
class MomentsImagePreview extends StatelessWidget {
  final String url;

  const MomentsImagePreview({Key? key, required this.url}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.black,
      insetPadding: EdgeInsets.zero,
      child: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              child: Image.network(url, fit: BoxFit.contain),
            ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            right: 12,
            child: IconButton(
              icon: const Icon(Icons.close_rounded, color: Colors.white),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
    );
  }
}

/// 评论弹窗：查看、发表、删除自己的评论（管理员可删任意评论）。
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
  bool _busy = false;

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

  Future<void> _save(Map<String, dynamic> extra) async {
    final api = _store.api;
    if (api == null) return;
    setState(() => _busy = true);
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
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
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
    await _save(extra);
  }

  Future<void> _delete(MomentComment comment) async {
    final user = _store.user;
    if (user == null) return;
    if (comment.userId != user.id && !user.isAdmin) return;
    final extra = Map<String, dynamic>.from(_record.extraData);
    final comments = _record.comments
        .where((c) => c.id != comment.id)
        .map((c) => c.toJson())
        .toList();
    extra['comments'] = comments;
    await _save(extra);
  }

  @override
  Widget build(BuildContext context) {
    final comments = _record.comments;
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.68,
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
              child: comments.isEmpty
                  ? const RzEmptyState(
                      icon: Icons.chat_bubble_outline_rounded,
                      title: '还没有评论',
                      hint: '来说第一句吧',
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: comments.length,
                      itemBuilder: (context, index) {
                        final c = comments[index];
                        final user = _store.user;
                        final canDelete = user != null &&
                            (c.userId == user.id || user.isAdmin);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: AppTheme.primaryWash,
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: Center(
                                  child: Text(
                                    c.userName.isEmpty
                                        ? '?'
                                        : c.userName.substring(0, 1),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.primaryDeep,
                                    ),
                                  ),
                                ),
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
                                IconButton(
                                  icon: Icon(Icons.delete_outline_rounded,
                                      size: 17, color: AppTheme.faint),
                                  onPressed: _busy ? null : () => _delete(c),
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
                          borderRadius: BorderRadius.circular(18),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  MomentsPrimaryButton(
                    label: '发送',
                    loading: _busy,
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
