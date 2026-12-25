import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/theme.dart';
import '../data/dida_diary_models.dart';

/// 开源项目信息卡：让第一次打开模块的用户明白「这个模块连什么、怎么用」。
/// 默认展开，和云端瞬间保持一致的引导体验。
class DidaProjectInfoCard extends StatefulWidget {
  const DidaProjectInfoCard({Key? key}) : super(key: key);

  @override
  State<DidaProjectInfoCard> createState() => _DidaProjectInfoCardState();
}

class _DidaProjectInfoCardState extends State<DidaProjectInfoCard> {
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
                  child: const Icon(Icons.menu_book_rounded,
                      size: 19, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '滴答日记 · dida-diary',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '记录你的心跳，私人的日记本',
                        style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: Icon(
                    _expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 20,
                    color: AppTheme.muted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '它部署在你自己的 Cloudflare 账号里，日记存在 D1 数据库，数据由你掌控；'
              '这个模块只是它的手机客户端，需要先填好自己部署的地址才能使用。',
              style:
                  TextStyle(fontSize: 12, height: 1.6, color: AppTheme.inkSoft),
            ),
            if (_expanded) ...[
              const SizedBox(height: 12),
              _bullet('支持 Markdown 写作与实时预览、AI 润色、分类与标签、按日期回看与搜索'),
              _bullet('双重密码：管理密码登录 + 时光锁查看日记，两道保护'),
              _bullet('可一键导出 JSON 备份，支持从备份恢复'),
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
              _bullet('① Fork 项目并按 README 在 Cloudflare 建 D1 数据库', indent: true),
              _bullet('② 配置 ADMIN_PASS（管理密码）、DIARY_PASS（时光锁密码）等变量',
                  indent: true),
              _bullet('③ 部署 Worker，拿到形如 https://xxx.workers.dev 的域名',
                  indent: true),
              _bullet('④ 在下面填入域名，再依次输入两道密码即可开始记录', indent: true),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _linkButton(
                    icon: Icons.code_rounded,
                    label: 'GitHub 项目',
                    url: 'https://github.com/chengzhnag/dida-diary',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _linkButton(
                    icon: Icons.public_rounded,
                    label: '在线演示',
                    url: 'https://d.241125.xyz/',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Center(
              child: Text(
                '演示站：管理密码 admin · 时光锁密码 1234',
                style: TextStyle(fontSize: 10.5, color: AppTheme.faint),
              ),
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
              style: TextStyle(
                  fontSize: 11.5, height: 1.5, color: AppTheme.inkSoft),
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
      onPressed: () => didaOpenExternalUrl(url),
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

/// 用系统浏览器打开外链（开源项目主页 / 在线演示）。
Future<void> didaOpenExternalUrl(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    // 打不开就静默：页面不会因此崩溃，用户可手动复制地址。
  }
}

/// 统一的主按钮样式（品牌渐变底 + 白字）。
class DidaPrimaryButton extends StatelessWidget {
  final String label;
  final bool loading;
  final VoidCallback? onPressed;

  const DidaPrimaryButton({
    Key? key,
    required this.label,
    this.loading = false,
    this.onPressed,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 44,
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
    );
  }
}

/// 统一的输入框样式。
class DidaTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final bool obscure;
  final TextInputType keyboardType;
  final TextInputAction? textInputAction;
  final int? minLines;
  final int? maxLines;
  final int? maxLength;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  const DidaTextField({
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
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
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
          focusNode: focusNode,
          obscureText: obscure,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          minLines: minLines,
          maxLines: maxLines,
          maxLength: maxLength,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          buildCounter: maxLength == null
              ? null
              : (context,
                      {required currentLength,
                      maxLength,
                      required isFocused}) =>
                  null,
          style: TextStyle(fontSize: 13, color: AppTheme.ink),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(fontSize: 12.5, color: AppTheme.faint),
            filled: true,
            fillColor: AppTheme.surface,
            contentPadding:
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

/// 年份分组头：与网页「时光长廊」一致，用细线 + 年份胶囊分隔不同年份。
class DidaYearHeader extends StatelessWidget {
  final String year;

  const DidaYearHeader({Key? key, required this.year}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 12),
      child: Row(
        children: [
          Expanded(child: Divider(height: 1, color: AppTheme.hairlineStrong)),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
            decoration: BoxDecoration(
              color: AppTheme.primaryWash,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              year,
              style: TextStyle(
                fontFamily: AppTheme.mono,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppTheme.primaryDeep,
              ),
            ),
          ),
          Expanded(child: Divider(height: 1, color: AppTheme.hairlineStrong)),
        ],
      ),
    );
  }
}

/// 日记列表卡片：左侧圆形日号徽章 + 月/星期（对齐网页时光长廊），
/// 右侧标题、保留换行的正文预览（最多 4 行，卡片有高度上限）、分类标签与记录时间。
class DidaDiaryCard extends StatelessWidget {
  final DiaryEntry entry;
  final VoidCallback onTap;

  const DidaDiaryCard({
    Key? key,
    required this.entry,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final parts = entry.date.split('-');
    final day = parts.length >= 3 ? parts[2] : '--';
    final month = parts.length >= 2 && parts[1].isNotEmpty
        ? '${int.tryParse(parts[1]) ?? parts[1]}月'
        : '';
    final weekday = _weekday(entry.date);
    final preview = entry.previewText;
    final hasPreview = preview != '（无正文）';
    final created = entry.createdLabel;
    return ConstrainedBox(
      // 卡片高度上限，避免长日记或大量标签把列表撑得过高。
      constraints: const BoxConstraints(maxHeight: 240),
      child: Material(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(13, 14, 14, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.hairline),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 日期锚点：主色圆形日号 + 月份 + 星期，跨日期回看一眼可辨。
                SizedBox(
                  width: 44,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              AppTheme.brandStart,
                              AppTheme.brandEnd,
                            ],
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          day,
                          style: const TextStyle(
                            fontFamily: AppTheme.mono,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            height: 1.1,
                          ),
                        ),
                      ),
                      if (month.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Text(
                          month,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.primaryDeep,
                          ),
                        ),
                      ],
                      if (weekday != null) ...[
                        const SizedBox(height: 1),
                        Text(
                          weekday,
                          style: TextStyle(fontSize: 9.5, color: AppTheme.muted),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              entry.displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                height: 1.35,
                                color: AppTheme.ink,
                              ),
                            ),
                          ),
                          if (entry.isMarkdown) ...[
                            const SizedBox(width: 6),
                            _chip('MD'),
                          ],
                          const SizedBox(width: 4),
                          Icon(Icons.chevron_right_rounded,
                              size: 16, color: AppTheme.faint),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        preview,
                        // 保留换行，最多 4 行，避免超长日记把卡片撑爆。
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.55,
                          color: hasPreview ? AppTheme.inkSoft : AppTheme.faint,
                        ),
                      ),
                      if (entry.categories.isNotEmpty ||
                          entry.tags.isNotEmpty) ...[
                        const SizedBox(height: 9),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 24),
                          child: ClipRect(
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 5,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                ...entry.categories.map(
                                  (c) => _chip('分类 · $c', filled: true),
                                ),
                                ...entry.tags.map((t) => _chip('#$t')),
                              ],
                            ),
                          ),
                        ),
                      ],
                      if (created.isNotEmpty) ...[
                        const SizedBox(height: 9),
                        Container(
                          height: 1,
                          color: AppTheme.hairline,
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Icon(Icons.schedule_outlined,
                                size: 11, color: AppTheme.faint),
                            const SizedBox(width: 4),
                            Text(
                              created,
                              style: TextStyle(
                                fontFamily: AppTheme.mono,
                                fontSize: 10,
                                color: AppTheme.faint,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String? _weekday(String date) {
    final parsed = DateTime.tryParse(date);
    if (parsed == null) return null;
    const names = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    return names[parsed.weekday - 1];
  }

  Widget _chip(String text, {bool filled = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: filled ? AppTheme.primaryWash : AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          color: filled ? AppTheme.primary : AppTheme.muted,
        ),
      ),
    );
  }
}

/// 列表首屏加载骨架：与 DidaDiaryCard 同尺寸节奏，避免加载完成时页面跳动。
class DidaDiaryCardSkeleton extends StatelessWidget {
  const DidaDiaryCardSkeleton({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 14, 14, 12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              _block(width: 36, height: 36, radius: 12),
              const SizedBox(height: 5),
              _block(width: 26, height: 9, radius: 4),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _block(width: 150, height: 14, radius: 5),
                const SizedBox(height: 10),
                _block(width: double.infinity, height: 11, radius: 5),
                const SizedBox(height: 6),
                _block(width: 190, height: 11, radius: 5),
                const SizedBox(height: 10),
                _block(width: 74, height: 18, radius: 6),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _block({
    required double width,
    required double height,
    required double radius,
  }) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppTheme.surfaceSunken,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}
