import 'package:flutter/material.dart';

import '../data/qr_code.dart';

/// 把文本画成二维码（白底黑块 + 四周留白），保证扫码识别稳定。
class QrCodeView extends StatelessWidget {
  final String data;
  final double size;

  const QrCodeView({
    Key? key,
    required this.data,
    this.size = 160,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    QrCode? qr;
    try {
      qr = QrCode.encodeText(data);
    } catch (_) {
      qr = null;
    }
    if (qr == null) {
      return SizedBox(
        width: size,
        height: size,
        child: const Center(
          child: Text(
            '二维码生成失败',
            style: TextStyle(fontSize: 11, color: Colors.black54),
          ),
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      color: Colors.white,
      child: CustomPaint(
        painter: _QrPainter(qr),
        size: Size.square(size),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  final QrCode qr;

  const _QrPainter(this.qr);

  @override
  void paint(Canvas canvas, Size size) {
    const quietZone = 4;
    final total = qr.size + quietZone * 2;
    final module = size.width / total;
    final paint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill
      ..isAntiAlias = false;
    for (var y = 0; y < qr.size; y++) {
      for (var x = 0; x < qr.size; x++) {
        if (!qr.isDark(x, y)) continue;
        canvas.drawRect(
          Rect.fromLTWH(
            (x + quietZone) * module,
            (y + quietZone) * module,
            module + 0.05,
            module + 0.05,
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) {
    return oldDelegate.qr.size != qr.size ||
        oldDelegate.qr.version != qr.version ||
        oldDelegate.qr.modules != qr.modules;
  }
}
