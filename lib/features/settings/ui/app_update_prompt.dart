import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/utils/app_lock_watcher.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets/rz_ui.dart';
import '../data/app_update_service.dart';
import 'app_update_page.dart';
import 'package:ranzhi_app/shared/widgets/rz_ui.dart';

/// 启动时自动检查更新：
/// App 每次启动后静默请求 GitHub 最新 Release，有比当前更新的版本就弹窗展示
/// 新版本信息和更新点；用户点「立即更新」跳到「App 更新」页下载安装，
/// 点「暂不更新」或点空白处关闭则本次启动不再打扰。
/// 检查失败（断网等）静默跳过，不影响正常使用，可到「设置 → App 更新」手动检查。
class AppUpdatePrompt {
  AppUpdatePrompt._();

  /// 每次启动只自动检查一次（热重载/页面重建不会重复弹窗）。
  static bool _checked = false;

  static Future<void> checkOnLaunch() async {
    if (_checked) return;
    _checked = true;
    try {
      final current = await AppUpdateService.currentVersion();
      final latest = await AppUpdateService.fetchLatest();
      if (!AppUpdateService.isNewer(latest.version, current.versionName)) return;
      // 稍等首页入场动画结束，避免弹窗和页面转场同时出现。
      await Future<void>.delayed(const Duration(milliseconds: 900));
      final nav = appNavigatorKey.currentState;
      final overlayCtx = nav?.overlay?.context;
      if (nav == null || overlayCtx == null || !nav.mounted) return;
      final go = await showDialog<bool>(
        context: overlayCtx,
        builder: (_) => AppUpdateDialog(
          currentVersion: current.versionName,
          release: latest,
        ),
      );
      if (go == true && nav.mounted) {
        nav.push(
          MaterialPageRoute(
            settings: const RouteSettings(name: 'settings/update'),
            builder: (_) => AppUpdatePage(initialRelease: latest),
          ),
        );
      }
    } catch (_) {
      // 启动自动检查失败时静默：不打扰用户，也不影响启动流程。
    }
  }
}

/// 新版本提示弹窗：图标 + 版本号 + 更新点列表 + 「暂不更新 / 立即更新」。
class AppUpdateDialog extends StatelessWidget {
  final String currentVersion;
  final AppRelease release;

  const AppUpdateDialog({
    Key? key,
    required this.currentVersion,
    required this.release,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final date = release.publishedAt.length >= 10
        ? release.publishedAt.substring(0, 10)
        : release.publishedAt;
    return RzDialog(
      // 弹窗整体收窄、左右留白更多，视觉上更聚焦，不占满整屏宽度。
      insetPadding: const EdgeInsets.symmetric(horizontal: 36, vertical: 24),
      titlePadding: const EdgeInsets.fromLTRB(16, 15, 16, 0),
      contentPadding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      actionsPadding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      title: Row(
        children: [
          const RzIconBadge(icon: Icons.system_update_rounded, size: 34),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '发现新版本',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.ink,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${AppUpdateService.formatVersion(release.version)}'
                  '${date.isEmpty ? '' : ' · $date 发布'}'
                  ' · 当前 ${AppUpdateService.formatVersion(currentVersion)}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.muted,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      // 限制内容宽度，平板等大屏下弹窗也不会被撑得过宽。
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 268),
        child: SizedBox(
          width: double.maxFinite,
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              constraints: const BoxConstraints(maxHeight: 260),
              decoration: BoxDecoration(
                color: AppTheme.surfaceAlt,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.hairline),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.notes_rounded,
                            size: 15, color: AppTheme.primary),
                        const SizedBox(width: 6),
                        Text(
                          '本次更新内容',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.ink,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    if (release.notes.isEmpty)
                      Text(
                        '这次发布没有填写详细更新点，可进入更新页查看并下载。',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.muted,
                          height: 1.55,
                        ),
                      )
                    else
                      for (int i = 0; i < release.notes.length; i++)
                        Padding(
                          padding: EdgeInsets.only(
                            bottom: i == release.notes.length - 1 ? 0 : 7,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 5,
                                height: 5,
                                margin:
                                    const EdgeInsets.only(top: 6.5, right: 8),
                                decoration: BoxDecoration(
                                  color: AppTheme.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  release.notes[i],
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: AppTheme.inkSoft,
                                    height: 1.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 9),
            Text(
              '点击「立即更新」进入更新页，可下载并覆盖安装新版本（会保留全部本地数据）。',
              style: TextStyle(
                fontSize: 11,
                color: AppTheme.muted,
                height: 1.5,
              ),
            ),
          ],
        ),
        ),
      ),
      actions: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('暂不更新'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('立即更新'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
