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
      '1. 设置人数、房主是否参与、结算方式',
      '2. 开启服务，让别人扫二维码加入网页',
      '3. 大家改好名字，房主点「开始计分」',
      '4. 实时同步分数，每人只能改自己',
      '5. 结束可存档、导出分享结算图片',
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
          Text(
            '怎么用',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppTheme.ink,
            ),
          ),
          const SizedBox(height: 10),
          ...steps.map(
            (s) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                s,
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.inkSoft,
                  height: 1.4,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '提示：所有人需连同一个 Wi-Fi。服务仅在本地局域网运行，不经过互联网。',
            style: TextStyle(fontSize: 11.5, color: AppTheme.muted, height: 1.5),
          ),
        ],
      ),
    );
  }
}
