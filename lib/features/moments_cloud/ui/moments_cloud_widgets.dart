import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/moments_cloud_download.dart';
import '../data/moments_cloud_models.dart';
import '../../../shared/theme.dart';
import 'moments_cloud_fullscreen.dart';

/// 开源项目信息卡：让第一次打开模块的用户明白"这个模块要连什么、域名从哪来"。
class MomentsProjectInfoCard extends StatefulWidget {
  const MomentsProjectInfoCard({Key? key}) : super(key: key);

  @override
  State<MomentsProjectInfoCard> createState() => _MomentsProjectInfoCardState();
}

class _MomentsProjectInfoCardState extends State<MomentsProjectInfoCard> {
  // 默认展开：第一次打开模块的用户要能直接看到"怎么用"，而不是面对一个折叠的标题。
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [AppTheme.brandStart, AppTheme.brandEnd],
                    ),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: const Icon(Icons.auto_awesome_rounded,
                      size: 19, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'moments-workers',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '免费开源的瞬间记录与分享项目',
                        style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: Icon(
                    _expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                    size: 20,
                    color: AppTheme.muted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '它部署在你自己的 Cloudflare 账号里，数据由你掌控；这个模块只是它的手机客户端，'
              '所以需要你先填好自己部署的地址才能使用。',
              style: TextStyle(
                fontSize: 12,
                height: 1.6,
                color: AppTheme.inkSoft,
              ),
            ),
            if (_expanded) ...[
              const SizedBox(height: 12),
              _bullet('支持注册登录、管理员与普通用户权限'),
              _bullet('图文视频记录、点赞评论、分页浏览'),
              _bullet('Cloudflare KV + D1 免费存储，可备份到 Telegram'),
              const SizedBox(height: 10),
              Text(
                '怎么开始用',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.ink,
                ),
              ),
              const SizedBox(height: 6),
              _bullet('① 克隆项目仓库（不要 fork，配置里有密钥）', indent: true),
              _bullet('② 在 Cloudflare 建 KV 和 D1，按 README 建表并填好配置', indent: true),
              _bullet('③ 部署 Worker，拿到形如 https://xxx.workers.dev 的域名', indent: true),
              _bullet('④ 在下面填入这个域名，首次使用可初始化管理员账号', indent: true),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _linkButton(
                    icon: Icons.code_rounded,
                    label: 'GitHub 项目',
                    url: 'https://github.com/chengzhnag/moments-workers',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _linkButton(
                    icon: Icons.public_rounded,
                    label: '在线演示',
                    url: 'https://m.952737.xyz',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _bullet(String text, {bool indent = false}) {
    return Padding(
      padding: EdgeInsets.only(left: indent ? 10 : 0, top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(
                color: AppTheme.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 11.5, height: 1.5, color: AppTheme.inkSoft),
            ),
          ),
        ],
      ),
    );
  }

  Widget _linkButton({
    required IconData icon,
    required String label,
    required String url,
  }) {
    return OutlinedButton.icon(
      onPressed: () => openExternalUrl(url),
      icon: Icon(icon, size: 15),
      label: Text(
        label,
        style: const TextStyle(fontSize: 11.5),
        overflow: TextOverflow.ellipsis,
      ),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        side: BorderSide(color: AppTheme.hairlineStrong),
        primary: AppTheme.inkSoft,
      ),
    );
  }
}

/// 用系统浏览器打开外链（开源项目主页 / 在线演示 / 视频文件）。
Future<void> openExternalUrl(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    // 打不开就静默：页面不会因此崩溃，用户可手动复制地址。
  }
}

/// 统一的主按钮样式（品牌渐变底 + 白字）。
class MomentsPrimaryButton extends StatelessWidget {
  final String label;
  final bool loading;
  final VoidCallback? onPressed;

  /// 紧凑模式：用于弹窗底部等窄区域，宽度按内容自适应。
  final bool compact;

  const MomentsPrimaryButton({
    Key? key,
    required this.label,
    this.loading = false,
    this.onPressed,
    this.compact = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: compact ? null : double.infinity,
      height: compact ? 40 : 44,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [AppTheme.brandStart, AppTheme.brandEnd],
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: loading ? null : onPressed,
            child: Padding(
              padding: compact
                  ? const EdgeInsets.symmetric(horizontal: 18)
                  : EdgeInsets.zero,
              child: Center(
              child: loading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      label,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 统一的输入框样式。
class MomentsTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final bool obscure;
  final TextInputType keyboardType;
  final TextInputAction? textInputAction;
  final int? minLines;
  final int? maxLines;
  final int? maxLength;
  final EdgeInsetsGeometry? contentPadding;

  const MomentsTextField({
    Key? key,
    required this.controller,
    required this.label,
    required this.hint,
    this.obscure = false,
    this.keyboardType = TextInputType.text,
    this.textInputAction,
    this.minLines,
    this.maxLines = 1,
    this.maxLength,
    this.contentPadding,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppTheme.inkSoft,
            ),
          ),
        ),
        TextField(
          controller: controller,
          obscureText: obscure,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          minLines: minLines,
          maxLines: maxLines,
          maxLength: maxLength,
          // 有外部字数显示时隐藏系统自带计数器，避免重复。
          buildCounter: maxLength == null
              ? null
              : (context,
                  {required currentLength, maxLength, required isFocused}) =>
                  null,
          style: TextStyle(fontSize: 13, color: AppTheme.ink),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(fontSize: 12.5, color: AppTheme.faint),
            filled: true,
            fillColor: AppTheme.surface,
            contentPadding: contentPadding ??
                const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppTheme.hairlineStrong),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppTheme.hairlineStrong),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppTheme.primary, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }
}

/// 把服务端可能返回的相对文件地址拼成完整 URL。
String momentsMediaUrl(String baseUrl, String url) {
  if (url.startsWith('http://') || url.startsWith('https://')) return url;
  if (url.isEmpty) return '';
  return '$baseUrl${url.startsWith('/') ? '' : '/'}$url';
}

/// 通用头像：有可用地址就加载真实图片，加载中/失败都静默回退到文字首字母。
///
/// 用 CachedNetworkImage 做磁盘缓存，滚动列表复用时不会反复请求；
/// 限制缓存宽度到头像显示尺寸，避免把大图整张解码进内存。
class MomentsAvatar extends StatelessWidget {
  final String? url;
  final String name;
  final double size;
  final double radius;

  const MomentsAvatar({
    Key? key,
    this.url,
    required this.name,
    this.size = 34,
    this.radius = 12,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final fallback = _InitialAvatar(name: name, size: size, radius: radius);
    final value = url;
    if (value == null || value.isEmpty) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: CachedNetworkImage(
        imageUrl: value,
        width: size,
        height: size,
        fit: BoxFit.cover,
        // 按屏幕物理像素密度解码，避免高分屏（2x/3x）头像发糊；
        // 磁盘缓存仍是原图，滚动复用时不再重复走网络。
        memCacheWidth: (size * MediaQuery.of(context).devicePixelRatio).round(),
        fadeInDuration: const Duration(milliseconds: 160),
        placeholder: (_, __) => fallback,
        errorWidget: (_, __, ___) => fallback,
      ),
    );
  }
}

/// 头像的文字兜底：品牌浅底 + 首字。
class _InitialAvatar extends StatelessWidget {
  final String name;
  final double size;
  final double radius;

  const _InitialAvatar({
    Key? key,
    required this.name,
    required this.size,
    required this.radius,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final initial = name.isEmpty ? '?' : name.substring(0, 1).toUpperCase();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppTheme.primaryWash,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            fontSize: size * 0.38,
            fontWeight: FontWeight.w700,
            color: AppTheme.primaryDeep,
          ),
        ),
      ),
    );
  }
}

/// 列表里的媒体缩略图：磁盘缓存 + 按屏幕像素密度解码，加载失败静默留白（不提示）。
///
/// 之所以要去提示：碎图图标在大面积网格里很扎眼，体验上宁可留一块干净的浅底。
/// [cacheWidth] 传的是逻辑显示宽度，内部会乘以 devicePixelRatio 得到物理像素，
/// 否则高分屏上解码宽度只有所需的一半甚至三分之一，缩略图会明显发糊。
class MomentsThumb extends StatelessWidget {
  final String url;
  final double cacheWidth;
  final BoxFit fit;

  const MomentsThumb({
    Key? key,
    required this.url,
    required this.cacheWidth,
    this.fit = BoxFit.cover,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) {
      return Container(color: AppTheme.surfaceAlt);
    }
    final width = (cacheWidth * MediaQuery.of(context).devicePixelRatio).round();
    return CachedNetworkImage(
      imageUrl: url,
      width: double.infinity,
      height: double.infinity,
      fit: fit,
      memCacheWidth: width,
      fadeInDuration: const Duration(milliseconds: 160),
      placeholder: (_, __) => Container(color: AppTheme.surfaceAlt),
      // 加载失败：只留干净的浅底，不显示碎图图标、不弹提示。
      errorWidget: (_, __, ___) => Container(color: AppTheme.surfaceAlt),
    );
  }
}

/// 一条瞬间的展示卡：正文是唯一视觉重点，头像/图片/操作区依次退到次层级。
///
/// 抽成独立组件后，记录流页面只负责数据与分页，卡片样式在一处维护，
/// 预览与测试也能直接构造它。
class MomentsRecordCard extends StatelessWidget {
  final MomentRecord record;
  final MomentUser? user;
  final String domain;
  final VoidCallback onLike;
  final VoidCallback onComment;
  final ValueChanged<String> onOpenVideo;

  /// 仅管理员传入：显示右上角删除按钮。
  final VoidCallback? onDelete;

  const MomentsRecordCard({
    Key? key,
    required this.record,
    required this.user,
    required this.domain,
    required this.onLike,
    required this.onComment,
    required this.onOpenVideo,
    this.onDelete,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final liked = user != null && record.likedBy(user!.id);
    final creatorAvatar = momentsMediaUrl(domain, record.creatorAvatar ?? '');
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                MomentsAvatar(
                  url: creatorAvatar,
                  name: record.creatorName,
                  size: 34,
                  radius: 12,
                ),
                const SizedBox(width: 10),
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
                        style: TextStyle(fontSize: 11.5, color: AppTheme.faint),
                      ),
                    ],
                  ),
                ),
                if (onDelete != null)
                  InkWell(
                    onTap: onDelete,
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.all(9),
                      child: Icon(
                        Icons.delete_outline_rounded,
                        size: 18,
                        color: AppTheme.faint,
                      ),
                    ),
                  ),
              ],
            ),
            if (record.contentText.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                record.contentText,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.6,
                  color: AppTheme.ink,
                ),
              ),
            ],
            if (record.medias.isNotEmpty) ...[
              const SizedBox(height: 12),
              _MediaGrid(
                medias: record.medias,
                domain: domain,
                onVideo: (url) => onOpenVideo(url),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                _action(
                  icon: liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  label: '${record.likes.length}',
                  active: liked,
                  onTap: onLike,
                ),
                const SizedBox(width: 20),
                _action(
                  icon: Icons.chat_bubble_outline_rounded,
                  label: '${record.comments.length}',
                  active: false,
                  onTap: onComment,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _action({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    final color = active ? AppTheme.error : AppTheme.muted;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        // 加大触控区，满足约 44px 的最小点击高度。
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 17, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(fontSize: 11.5, color: color),
            ),
          ],
        ),
      ),
    );
  }

  static String _shortTime(String value) {
    // 把 ISO 时间 2026-12-20T15:30:00 显示成更清爽的 12-20 15:30，
    // 直接 substring 会留下一个难看的 "T"。
    if (value.length >= 16) {
      final date = value.substring(5, 10); // 12-20
      final time = value.substring(11, 16); // 15:30
      return '$date $time';
    }
    return value;
  }
}

class _MediaGrid extends StatelessWidget {
  final List<MomentMedia> medias;
  final String domain;
  final ValueChanged<String> onVideo;

  const _MediaGrid({
    Key? key,
    required this.medias,
    required this.domain,
    required this.onVideo,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final single = medias.length == 1;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = single ? constraints.maxWidth : (constraints.maxWidth - 16) / 3;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: medias.map((media) {
            final url = momentsMediaUrl(domain, media.url);
            return GestureDetector(
              onTap: () {
                if (media.isVideo) {
                  onVideo(url);
                } else if (url.isNotEmpty) {
                  openMomentsImagePreview(context, url);
                }
              },
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: size,
                  height: single ? size * 0.72 : size,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      MomentsThumb(
                        url: media.isVideo && media.thumbnailUrl != null
                            ? momentsMediaUrl(domain, media.thumbnailUrl!)
                            : url,
                        // 按实际显示宽度 × 屏幕像素密度解码，兼顾清晰度与内存。
                        cacheWidth: size,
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
}

/// 打开真正全屏的图片预览：隐藏系统状态栏、不预留顶部安全区，支持下载到相册。
Future<void> openMomentsImagePreview(BuildContext context, String url) {
  MomentsFullscreen.enter();
  return Navigator.of(context).push<void>(
    MomentsFullscreen.fadeRoute<void>(MomentsImagePreview(url: url)),
  ).whenComplete(MomentsFullscreen.leave);
}

/// 图片全屏预览（双指缩放 + 下载到相册）。
class MomentsImagePreview extends StatefulWidget {
  final String url;

  const MomentsImagePreview({Key? key, required this.url}) : super(key: key);

  @override
  State<MomentsImagePreview> createState() => _MomentsImagePreviewState();
}

class _MomentsImagePreviewState extends State<MomentsImagePreview> {
  bool _downloading = false;

  Future<void> _download() async {
    if (_downloading) return;
    setState(() => _downloading = true);
    try {
      await MomentsCloudDownload.saveToGallery(widget.url, isVideo: false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已保存到相册')),
        );
      }
    } on MomentsCloudDownloadException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black,
      child: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              child: CachedNetworkImage(
                imageUrl: widget.url,
                fit: BoxFit.contain,
                fadeInDuration: const Duration(milliseconds: 160),
                placeholder: (_, __) => const Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                ),
                // 全屏预览失败也静默留黑，不弹提示。
                errorWidget: (_, __, ___) => const SizedBox.expand(),
              ),
            ),
          ),
          Positioned(
            top: 12,
            right: 12,
            child: Row(
              children: [
                _roundButton(
                  // 状态栏已隐藏，按钮直接贴顶部，不再预留安全区。
                  child: _downloading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.download_rounded,
                          color: Colors.white, size: 22),
                  onTap: _downloading ? null : _download,
                ),
                const SizedBox(width: 8),
                _roundButton(
                  child: const Icon(Icons.close_rounded,
                      color: Colors.white, size: 24),
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _roundButton({required Widget child, VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        width: 44,
        height: 44,
        decoration: const BoxDecoration(
          color: Colors.black45,
          shape: BoxShape.circle,
        ),
        child: Center(child: child),
      ),
    );
  }
}

/// 发布评论时的骨架占位：等待服务端返回期间先占住位置，列表不会突然跳动。
class MomentsCommentSkeleton extends StatefulWidget {
  const MomentsCommentSkeleton({Key? key}) : super(key: key);

  @override
  State<MomentsCommentSkeleton> createState() => _MomentsCommentSkeletonState();
}

class _MomentsCommentSkeletonState extends State<MomentsCommentSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, __) => Opacity(
        opacity: 0.45 + 0.55 * _controller.value,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: AppTheme.hairlineStrong,
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 62,
                      height: 10,
                      decoration: BoxDecoration(
                        color: AppTheme.hairlineStrong,
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      height: 12,
                      decoration: BoxDecoration(
                        color: AppTheme.hairlineStrong,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      width: 130,
                      height: 12,
                      decoration: BoxDecoration(
                        color: AppTheme.hairlineStrong,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
