import 'dart:math';

import 'package:flutter/material.dart';

/// A vinyl record with a [color] label: a music track in the Store and
/// Settings.
class Record extends StatelessWidget {
  const Record({super.key, required this.color, this.size = 44});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(size: Size.square(size), painter: _RecordPainter(color)),
  );
}

class _RecordPainter extends CustomPainter {
  _RecordPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF15130F));
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(0.6, r * 0.015)
      ..color = const Color(0xFF34302A);
    for (final k in [0.86, 0.76, 0.66, 0.56]) {
      canvas.drawCircle(c, r * k, groove);
    }
    // A shine across the grooves.
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 0.74),
      -2.6,
      0.9,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = r * 0.09
        ..color = Colors.white.withValues(alpha: 0.12),
    );
    canvas.drawCircle(c, r * 0.38, Paint()..color = color);
    canvas.drawRect(
      Rect.fromCenter(center: c.translate(0, -r * 0.13), width: r * 0.4, height: max(1, r * 0.05)),
      Paint()..color = Colors.white.withValues(alpha: 0.65),
    );
    canvas.drawCircle(c, max(1.2, r * 0.05), Paint()..color = const Color(0xFF15130F));
  }

  @override
  bool shouldRepaint(_RecordPainter old) => old.color != color;
}
