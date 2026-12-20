import 'package:flutter/material.dart';

import '../../../shared/theme.dart';
import '../data/score_store.dart';
import 'score_archive_page.dart';
import 'score_setup_page.dart';

/// 「多人计分」入口页：一句话介绍 + 开始新对局 + 历史存档。
class ScoreHomePage extends StatefulWidget {
  const ScoreHomePage({Key? key}) : super(key: key);

  @override
  State<ScoreHomePage> createState() => _ScoreHomePageState();
}

class _ScoreHomePageState extends State<ScoreHomePage> {
  Future<void> _start() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'score/setup'),
        builder: (_) => const ScoreSetupPage(),
      ),
    );
    if (created == true && mounted) setState(() {});
  }

  Future<void> _openArchives() async {
    await ScoreStore.instance.ensureLoaded();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'score/archives'),
        builder: (_) => const ScoreArchivePage(),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('多人计分'),
        backgroundColor: AppTheme.surface,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
        children: [
          _heroCard(),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _start,
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('开启新对局'),
              style: ElevatedButton.styleFrom(
                primary: AppTheme.primary,
                onPrimary: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            leading: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppTheme.primaryWash,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(Icons.history_rounded, color: AppTheme.primary, size: 21),
            ),
            title: const Text('对局存档', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            subtitle: const Text('查看过往对局的分数与结算', style: TextStyle(fontSize: 12)),
            trailing: const Icon(Icons.chevron_right_rounded, size: 20),
            onTap: _openArchives,
          ),
          const SizedBox(height: 20),
          _howItWorks(),
        ],
      ),
    );
  }

  Widget _heroCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppTheme.brandStart, AppTheme.brandEnd],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.scoreboard_rounded, color: AppTheme.onDarkAccent, size: 30),
          const SizedBox(height: 10),
          const Text(
            '一台手机开房，大家扫码进网页',
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '实时看分、各改各的、笔笔有据，适合棋牌桌游计分。',
            style: TextStyle(
              color: Colors.white.withOpacity(0.85),
              fontSize: 12.5,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _howItWorks() {
    final steps = [
      const _HowStep(Icons.tune_rounded, '设置牌局', '人数、房主是否参与、结算方式'),
      const _HowStep(Icons.qr_code_rounded, '扫码加入', '别人扫码进网页，改好自己的名字'),
      const _HowStep(Icons.play_circle_outline_rounded, '开始计分', '房主点开始，所有人分数归零'),
      const _HowStep(Icons.swap_vert_rounded, '实时同步', '一人改分，全员立刻看到'),
      const _HowStep(Icons.ios_share_rounded, '结算分享', '结束存档，导出结算图片'),
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 15, color: AppTheme.primary),
              const SizedBox(width: 6),
              Text(
                '怎么用',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...steps.asMap().entries.map((e) {
            final i = e.key;
            final step = e.value;
            final last = i == steps.length - 1;
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 时间轴：图标 + 连接线
                  SizedBox(
                    width: 30,
                    child: Column(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: AppTheme.primaryWash,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Icon(step.icon, size: 15, color: AppTheme.primary),
                        ),
                        if (!last)
                          Expanded(
                            child: Container(
                              width: 1.5,
                              color: AppTheme.hairline,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: last ? 0 : 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            step.title,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            step.desc,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.muted,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppTheme.surfaceAlt,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded, size: 14, color: AppTheme.muted),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '所有人需连同一个 Wi-Fi。服务仅在本地局域网运行，不经过互联网。',
                    style: TextStyle(fontSize: 11, color: AppTheme.muted, height: 1.5),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 「怎么用」步骤卡的数据项。
class _HowStep {
  final IconData icon;
  final String title;
  final String desc;
  const _HowStep(this.icon, this.title, this.desc);
}
