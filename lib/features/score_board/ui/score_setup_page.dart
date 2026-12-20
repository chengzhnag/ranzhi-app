import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/theme.dart';
import '../data/score_models.dart';
import '../data/score_native.dart';
import 'score_waiting_page.dart';

/// 开启新对局的配置页：人数、房主是否参与、结算方式、房主昵称。
class ScoreSetupPage extends StatefulWidget {
  const ScoreSetupPage({Key? key}) : super(key: key);

  @override
  State<ScoreSetupPage> createState() => _ScoreSetupPageState();
}

class _ScoreSetupPageState extends State<ScoreSetupPage> {
  int _playerCount = 4;
  bool _hostIsPlayer = true;
  SettleTemplate _settle = SettleTemplate.rank;
  final _nameController = TextEditingController(text: '房主');
  bool _starting = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_starting) return;
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      // 先请求通知权限再开启前台服务：Android 13+ 若未授权，计分常驻通知不显示，
      // 服务会退化成普通后台服务，切到其它 App 后被系统杀掉，玩家就无法访问。
      await ScoreNative.requestNotificationPermission();
      final session = await ScoreNative.startServer(
        playerCount: _playerCount,
        hostIsPlayer: _hostIsPlayer,
        hostName: _hostIsPlayer ? _nameController.text.trim() : '',
        settleTemplate: _settle,
      );
      if (!mounted) return;
      final started = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          settings: const RouteSettings(name: 'score/waiting'),
          builder: (_) => ScoreWaitingPage(session: session),
        ),
      );
      if (started == true && mounted) {
        Navigator.of(context).pop(true); // 通知首页可能已开新局
      }
    } on ScoreException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '开启失败，请确认已连接 Wi-Fi 后重试');
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _checkWifi() async {
    final status = await ScoreNative.getLanStatus();
    if (!status.wifiEnabled && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('检测到 Wi-Fi 未开启，请先连接 Wi-Fi')),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _checkWifi();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('开启新对局'),
        backgroundColor: AppTheme.surface,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
        children: [
          _sectionTitle('基本设置'),
          const SizedBox(height: 10),
          _countCard(),
          const SizedBox(height: 12),
          _hostCard(),
          const SizedBox(height: 12),
          _templateCard(),
          const SizedBox(height: 12),
          _nameCard(),
          const SizedBox(height: 20),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _error!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 13),
              ),
            ),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _starting ? null : _start,
              icon: _starting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.wifi_tethering_rounded),
              label: Text(_starting ? '正在开启服务…' : '开启计分服务'),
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
          Text(
            '服务仅在同一 Wi-Fi 局域网内运行，不经过互联网。请只在信任的网络（家里、牌桌）使用。',
            style: TextStyle(fontSize: 11.5, color: AppTheme.muted, height: 1.5),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: AppTheme.primary,
        letterSpacing: 0.5,
      ),
    );
  }

  Widget _countCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '参与人数',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.ink),
          ),
          const SizedBox(height: 4),
          Text(
            '含房主（若房主参与），最多 12 人',
            style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _countButton(Icons.remove_rounded, () {
                if (_playerCount > ( _hostIsPlayer ? 2 : 1)) {
                  setState(() => _playerCount--);
                }
              }),
              const SizedBox(width: 16),
              Text(
                '$_playerCount',
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.primary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 16),
              _countButton(Icons.add_rounded, () {
                if (_playerCount < 12) setState(() => _playerCount++);
              }),
            ],
          ),
        ],
      ),
    );
  }

  Widget _countButton(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: AppTheme.primaryWash,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: AppTheme.primary, size: 22),
      ),
    );
  }

  Widget _hostCard() {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: SwitchListTile(
        value: _hostIsPlayer,
        onChanged: (v) {
          setState(() {
            _hostIsPlayer = v;
            if (v && _playerCount < 2) _playerCount = 2;
          });
        },
        title: Text(
          '房主也作为玩家参与',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.ink),
        ),
        subtitle: Text(
          '关闭则房主只负责开房，不占分数席位',
          style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
        ),
        activeColor: AppTheme.primary,
      ),
    );
  }

  Widget _templateCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '结算方式',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.ink),
          ),
          const SizedBox(height: 4),
          Text(
            '决定结束页与导出图片的呈现方式',
            style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: SettleTemplate.values.map((t) {
              final selected = _settle == t;
              return ChoiceChip(
                label: Text(t.label, style: const TextStyle(fontSize: 12.5)),
                selected: selected,
                onSelected: (_) => setState(() => _settle = t),
                selectedColor: AppTheme.primaryWash,
                labelStyle: TextStyle(
                  color: selected ? AppTheme.primary : AppTheme.inkSoft,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _nameCard() {
    if (!_hostIsPlayer) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '房主昵称',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.ink),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _nameController,
            inputFormatters: [LengthLimitingTextInputFormatter(16)],
            decoration: InputDecoration(
              hintText: '房主',
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: AppTheme.hairline),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: AppTheme.hairline),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
