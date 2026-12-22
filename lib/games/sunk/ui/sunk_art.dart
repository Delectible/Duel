import 'dart:math';

import 'package:duel_engine/sunk/sunk.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/toon.dart';
import 'sunk_controller.dart';

/// Sunk's colours: the sea from the shallows to the deep, sand, the wreck,
/// gold.
abstract final class Deep {
  static const shallow = Color(0xFF3AA6C9);
  static const mid = Color(0xFF1E6E96);
  static const deep = Color(0xFF12395E);
  static const abyss = Color(0xFF0B2442);
  static const sand = Color(0xFFE6C88E);
  static const sandDark = Color(0xFFC9A465);
  static const wreck = Color(0xFF8A5A33);
  static const wreckDark = Color(0xFF5E3B21);
  static const gold = Color(0xFFF7C948);
  static const goldDark = Color(0xFFC98E1E);
  static const foam = Color(0xFFE8F7FF);
  static const weed = Color(0xFF3FAE6B);
  static const weedDark = Color(0xFF2A8650);
  static const danger = Color(0xFFFF6B6B);
}

/// Each treasure's own colour (the token, the card, the tracker).
Color treasureColor(int v) => switch (v) {
  1 => const Color(0xFFFF9E8A),
  2 => const Color(0xFFC3CEDA),
  3 => const Color(0xFFF0A23B),
  4 => const Color(0xFFF3E6F0),
  5 => const Color(0xFF52CFC4),
  6 => const Color(0xFF34C17A),
  7 => const Color(0xFFEF5A5F),
  _ => const Color(0xFFFFD447),
};

String treasureName(int v) => switch (v) {
  1 => 'Shell',
  2 => 'Silver',
  3 => 'Gold coins',
  4 => 'Pearl',
  5 => 'Chalice',
  6 => 'Emerald',
  7 => 'Crown',
  _ => 'Idol',
};

String specialName(SunkKind k) => switch (k) {
  SunkKind.air => 'Spare Air',
  SunkKind.boo => 'Captain Boo',
  SunkKind.treasure => '',
};

Paint _inkPaint(double w) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = w
  ..strokeJoin = StrokeJoin.round
  ..strokeCap = StrokeCap.round
  ..color = Toon.inkLight;

/// Fills [path] with [color] and outlines it in ink.
void _inked(Canvas canvas, Path path, Color color, double stroke) {
  canvas.drawPath(path, Paint()..color = color);
  canvas.drawPath(path, _inkPaint(stroke));
}

// --- The sea -------------------------------------------------------------------

/// The sea: light from above, a far reef, a sandy floor, the wreck on its
/// side with a broken mast, weed swaying. [t] (0..1, looping) moves the
/// light and weed.
class SeaPainter extends CustomPainter {
  SeaPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final r = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(22));
    final line = max(2.0, min(w, h) * 0.006);
    canvas.save();
    canvas.clipRRect(r);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Deep.shallow, Deep.mid, Deep.deep],
          stops: [0, 0.5, 1],
        ).createShader(Offset.zero & size),
    );
    // Light from above, in three soft bands.
    for (var i = 0; i < 3; i++) {
      final x = w * (0.18 + i * 0.3) + sin((t + i * 0.33) * 2 * pi) * w * 0.03;
      final ray = Path()
        ..moveTo(x - w * 0.05, 0)
        ..lineTo(x + w * 0.06, 0)
        ..lineTo(x + w * 0.2, h * 0.8)
        ..lineTo(x - w * 0.0, h * 0.8)
        ..close();
      canvas.drawPath(
        ray,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: 0.10 + 0.03 * sin((t * 2 + i) * pi)),
              Colors.white.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromLTWH(0, 0, w, h * 0.8)),
      );
    }
    // The far reef: a darker ridge, no outline (it's far away).
    final reef = Path()..moveTo(0, h * 0.78);
    for (var i = 0; i <= 8; i++) {
      final x = w * i / 8;
      reef.quadraticBezierTo(
        x - w / 16,
        h * (0.7 + 0.05 * sin(i * 1.7)),
        x,
        h * (0.76 + 0.03 * cos(i * 2.3)),
      );
    }
    reef
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(reef, Paint()..color = Deep.abyss.withValues(alpha: 0.35));
    _wreck(canvas, w, h, line);
    // The sand.
    final floor = Path()
      ..moveTo(-4, h * 0.86)
      ..quadraticBezierTo(w * 0.22, h * 0.82, w * 0.48, h * 0.86)
      ..quadraticBezierTo(w * 0.76, h * 0.9, w + 4, h * 0.84)
      ..lineTo(w + 4, h + 4)
      ..lineTo(-4, h + 4)
      ..close();
    canvas.drawPath(floor, Paint()..color = Deep.sand);
    canvas.drawPath(
      Path()
        ..moveTo(-4, h * 0.93)
        ..quadraticBezierTo(w * 0.3, h * 0.9, w * 0.6, h * 0.94)
        ..quadraticBezierTo(w * 0.85, h * 0.97, w + 4, h * 0.93)
        ..lineTo(w + 4, h + 4)
        ..lineTo(-4, h + 4)
        ..close(),
      Paint()..color = Deep.sandDark.withValues(alpha: 0.55),
    );
    canvas.drawPath(floor, _inkPaint(line));
    // Pebbles.
    for (final (x, y, s) in [(0.2, 0.9, 0.012), (0.27, 0.92, 0.008), (0.55, 0.91, 0.01), (0.9, 0.9, 0.011)]) {
      final o = Rect.fromCenter(center: Offset(w * x, h * y), width: w * s * 2.2, height: w * s * 1.4);
      canvas.drawOval(o, Paint()..color = const Color(0xFF9AA4AE));
      canvas.drawOval(o, _inkPaint(line * 0.7));
    }
    // Weed, swaying.
    for (final (x, len, n) in [(0.05, 0.2, 3), (0.13, 0.13, 2), (0.36, 0.1, 2), (0.95, 0.22, 3)]) {
      for (var k = 0; k < n; k++) {
        _blade(
          canvas,
          Offset(w * x + k * w * 0.018, h * 0.87),
          h * len * (1 - k * 0.2),
          w * 0.022,
          sin((t + x * 3 + k * 0.3) * 2 * pi),
          k.isEven ? Deep.weed : Deep.weedDark,
          line,
        );
      }
    }
    canvas.restore();
    canvas.drawRRect(r, _inkPaint(Toon.outline)..color = Toon.ink);
  }

  /// The wreck: a hull on its side with portholes and a broken mast.
  void _wreck(Canvas canvas, double w, double h, double line) {
    final hx = w * 0.66, hy = h * 0.87;
    final hull = Path()
      ..moveTo(hx - w * 0.3, hy + h * 0.01)
      ..quadraticBezierTo(hx - w * 0.31, hy - h * 0.11, hx - w * 0.12, hy - h * 0.15)
      ..lineTo(hx + w * 0.2, hy - h * 0.12)
      ..quadraticBezierTo(hx + w * 0.3, hy - h * 0.08, hx + w * 0.28, hy + h * 0.01)
      ..close();
    // The mast first (behind), broken off.
    final mast = Path()
      ..moveTo(hx - w * 0.05, hy - h * 0.14)
      ..lineTo(hx - w * 0.13, hy - h * 0.3)
      ..lineTo(hx - w * 0.1, hy - h * 0.32)
      ..lineTo(hx - w * 0.11, hy - h * 0.29)
      ..lineTo(hx - w * 0.01, hy - h * 0.14)
      ..close();
    _inked(canvas, mast, Deep.wreckDark, line);
    // A torn flag.
    final wave = sin(t * 2 * pi) * h * 0.008;
    final flag = Path()
      ..moveTo(hx - w * 0.115, hy - h * 0.3)
      ..quadraticBezierTo(hx - w * 0.08, hy - h * 0.31 + wave, hx - w * 0.04, hy - h * 0.295 - wave)
      ..lineTo(hx - w * 0.055, hy - h * 0.27)
      ..lineTo(hx - w * 0.04, hy - h * 0.245 + wave)
      ..quadraticBezierTo(hx - w * 0.08, hy - h * 0.255, hx - w * 0.105, hy - h * 0.25)
      ..close();
    _inked(canvas, flag, const Color(0xFFEDE6D6), line * 0.8);
    _inked(canvas, hull, Deep.wreck, line);
    canvas.save();
    canvas.clipPath(hull);
    final plank = Paint()
      ..color = Deep.wreckDark.withValues(alpha: 0.6)
      ..strokeWidth = line * 0.8;
    for (var i = 1; i < 4; i++) {
      final y = hy - h * 0.035 * i;
      canvas.drawLine(Offset(hx - w * 0.32, y + h * 0.01), Offset(hx + w * 0.3, y - h * 0.01), plank);
    }
    // A hole in the hull.
    canvas.drawOval(
      Rect.fromCenter(center: Offset(hx + w * 0.15, hy - h * 0.04), width: w * 0.07, height: h * 0.045),
      Paint()..color = Deep.abyss,
    );
    canvas.restore();
    for (final dx in [-0.16, -0.06, 0.04]) {
      final c = Offset(hx + w * dx, hy - h * 0.08);
      final rad = min(w, h) * 0.022;
      canvas.drawCircle(c, rad, Paint()..color = Deep.gold);
      canvas.drawCircle(c, rad * 0.62, Paint()..color = Deep.abyss);
      canvas.drawCircle(c, rad, _inkPaint(line * 0.8));
    }
  }

  /// A blade of weed from [base], [len] tall, swaying by [sway] (-1..1).
  static void _blade(
    Canvas canvas,
    Offset base,
    double len,
    double width,
    double sway,
    Color color,
    double line,
  ) {
    final tip = base.translate(sway * len * 0.25, -len);
    final mid = base.translate(-sway * len * 0.1, -len * 0.5);
    final blade = Path()
      ..moveTo(base.dx - width / 2, base.dy)
      ..quadraticBezierTo(mid.dx - width * 0.7, mid.dy, tip.dx, tip.dy)
      ..quadraticBezierTo(mid.dx + width * 0.7, mid.dy, base.dx + width / 2, base.dy)
      ..close();
    _inked(canvas, blade, color, line * 0.8);
  }

  @override
  bool shouldRepaint(SeaPainter old) => old.t != t;
}

/// Bubbles rising through the sea.
class BubblesPainter extends CustomPainter {
  BubblesPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(7);
    for (var i = 0; i < 16; i++) {
      final x0 = rng.nextDouble(),
          speed = 0.5 + rng.nextDouble(),
          r = 2 + rng.nextDouble() * 4,
          phase = rng.nextDouble();
      final y = 1 - ((t * speed + phase) % 1);
      final x = x0 + sin((y * 6 + phase) * pi) * 0.012;
      final o = Offset(x * size.width, y * size.height * 0.9);
      canvas.drawCircle(
        o,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = Colors.white.withValues(alpha: 0.3 * (0.3 + y)),
      );
      canvas.drawCircle(
        o.translate(-r * 0.35, -r * 0.35),
        r * 0.25,
        Paint()..color = Colors.white.withValues(alpha: 0.4 * y),
      );
    }
  }

  @override
  bool shouldRepaint(BubblesPainter old) => old.t != t;
}

// --- Captain Boo ---------------------------------------------------------------

/// Captain Boo: Duel's ghost, keeper of the wreck, in his captain's hat.
/// He bobs, looks toward [lookX] (-1 left .. 1 right), and acts out his
/// [mood]: laughing (he shakes), spooking (he swells, eyes wide and dark),
/// sulking (he droops), cheering (he bounces).
class CaptainBoo extends StatelessWidget {
  const CaptainBoo({
    super.key,
    required this.size,
    required this.t,
    this.mood = GhostMood.idle,
    this.lookX = 0,
  });

  final double size;
  final double t;
  final GhostMood mood;
  final double lookX;

  @override
  Widget build(BuildContext context) {
    final bob = sin(t * 2 * pi) * size * 0.04;
    final shake = mood == GhostMood.laughing ? sin(t * 2 * pi * 9) * size * 0.03 : 0.0;
    final hop = mood == GhostMood.cheering ? -sin(t * 2 * pi * 3).abs() * size * 0.08 : 0.0;
    final scale = mood == GhostMood.spooking ? 1.2 : (mood == GhostMood.sulking ? 0.92 : 1.0);
    return Transform.translate(
      offset: Offset(shake, bob + hop),
      child: AnimatedScale(
        scale: scale,
        duration: Motion.of(const Duration(milliseconds: 260)),
        curve: Curves.easeOutBack,
        child: CustomPaint(size: Size.square(size), painter: _BooPainter(t, mood, lookX)),
      ),
    );
  }
}

class _BooPainter extends CustomPainter {
  _BooPainter(this.t, this.mood, this.lookX);
  final double t;
  final GhostMood mood;
  final double lookX;

  @override
  void paint(Canvas canvas, Size size) => paintBoo(canvas, size, t: t, mood: mood, lookX: lookX);

  @override
  bool shouldRepaint(_BooPainter old) => old.t != t || old.mood != mood || old.lookX != lookX;
}

/// Draws Captain Boo filling [size].
void paintBoo(
  Canvas canvas,
  Size size, {
  double t = 0,
  GhostMood mood = GhostMood.idle,
  double lookX = 0,
  bool glow = true,
}) {
  final w = size.width, h = size.height;
  final sulk = mood == GhostMood.sulking;
  if (glow) {
    canvas.drawCircle(
      Offset(w / 2, h * 0.55),
      w * 0.5,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: mood == GhostMood.spooking ? 0.35 : 0.16),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: Offset(w / 2, h * 0.55), radius: w * 0.5)),
    );
  }
  // The body: a dome and a wavy hem that ripples.
  final body = Path()
    ..moveTo(w * 0.2, h * 0.9)
    ..lineTo(w * 0.2, h * 0.5)
    ..arcToPoint(Offset(w * 0.8, h * 0.5), radius: Radius.circular(w * 0.3))
    ..lineTo(w * 0.8, h * 0.9);
  for (var i = 0; i < 4; i++) {
    final x0 = w * (0.8 - i * 0.15);
    final wob = sin((t * 2 + i * 0.5) * 2 * pi) * h * 0.02;
    body.quadraticBezierTo(x0 - w * 0.0375, h * 0.8 + wob, x0 - w * 0.075, h * 0.86 + wob);
    body.quadraticBezierTo(x0 - w * 0.1125, h * 0.94 - wob, x0 - w * 0.15, h * 0.9);
  }
  body.close();
  canvas.drawPath(body.shift(Offset(0, h * 0.03)), Paint()..color = Toon.inkLight.withValues(alpha: 0.35));
  canvas.drawPath(body, Paint()..color = const Color(0xFFF7FBFF));
  // A little shade down one side.
  canvas.save();
  canvas.clipPath(body);
  canvas.drawRect(
    Rect.fromLTWH(w * 0.62, 0, w * 0.4, h),
    Paint()..color = const Color(0xFFD6E6F2).withValues(alpha: 0.7),
  );
  canvas.restore();
  canvas.drawPath(body, _inkPaint(max(2, w * 0.03)));
  // Cheeks.
  for (final ex in [w * 0.33, w * 0.67]) {
    canvas.drawOval(
      Rect.fromCenter(center: Offset(ex, h * 0.6), width: w * 0.08, height: h * 0.04),
      Paint()..color = const Color(0xFFFFB3B3).withValues(alpha: 0.7),
    );
  }
  // Eyes: looking at whoever's turn it is; wide for a fright, half shut
  // in a sulk, squeezed shut laughing.
  final eyeY = h * 0.5;
  for (final ex in [w * 0.4, w * 0.6]) {
    final c = Offset(ex + lookX * w * 0.015, eyeY);
    if (mood == GhostMood.laughing) {
      final arc = Path()
        ..moveTo(c.dx - w * 0.05, c.dy + h * 0.01)
        ..quadraticBezierTo(c.dx, c.dy - h * 0.05, c.dx + w * 0.05, c.dy + h * 0.01);
      canvas.drawPath(arc, _inkPaint(w * 0.03));
      continue;
    }
    final big = mood == GhostMood.spooking ? 1.35 : 1.0;
    canvas.drawOval(
      Rect.fromCenter(center: c, width: w * 0.1 * big, height: h * (sulk ? 0.06 : 0.14) * big),
      Paint()..color = Toon.inkLight,
    );
    if (!sulk) {
      canvas.drawCircle(
        c.translate(lookX * w * 0.015 - w * 0.012, -h * 0.03),
        w * 0.018,
        Paint()..color = Colors.white,
      );
    }
  }
  // Mouth: an O for a Boo, a grin laughing, a wobble sulking.
  final mc = Offset(w / 2, h * 0.66);
  final ink = _inkPaint(w * 0.025);
  switch (mood) {
    case GhostMood.spooking:
      canvas.drawOval(
        Rect.fromCenter(center: mc.translate(0, h * 0.02), width: w * 0.12, height: h * 0.14),
        Paint()..color = Toon.inkLight,
      );
    case GhostMood.laughing || GhostMood.cheering:
      canvas.drawArc(
        Rect.fromCenter(center: mc, width: w * 0.18, height: h * 0.12),
        0,
        pi,
        true,
        Paint()..color = Toon.inkLight,
      );
    case GhostMood.sulking:
      canvas.drawPath(
        Path()
          ..moveTo(mc.dx - w * 0.06, mc.dy + h * 0.02)
          ..quadraticBezierTo(mc.dx, mc.dy - h * 0.03, mc.dx + w * 0.06, mc.dy + h * 0.02),
        ink,
      );
    default:
      canvas.drawArc(
        Rect.fromCenter(center: mc, width: w * 0.1, height: h * 0.06),
        0.2,
        pi - 0.4,
        false,
        ink,
      );
  }
  // The captain's hat, cocked: a peaked cap with a gold band and badge.
  canvas.save();
  canvas.translate(w * 0.52, h * 0.24);
  canvas.rotate(-0.16);
  final crown = Path()
    ..moveTo(-w * 0.2, h * 0.02)
    ..quadraticBezierTo(-w * 0.24, -h * 0.13, 0, -h * 0.15)
    ..quadraticBezierTo(w * 0.24, -h * 0.13, w * 0.2, h * 0.02)
    ..close();
  final edge = _inkPaint(max(1.5, w * 0.025));
  canvas.drawPath(crown, Paint()..color = const Color(0xFF2A3050));
  canvas.drawPath(crown, edge);
  final peak = Path()
    ..moveTo(-w * 0.22, h * 0.02)
    ..quadraticBezierTo(-w * 0.05, h * 0.09, w * 0.26, h * 0.03)
    ..quadraticBezierTo(w * 0.05, h * 0.0, -w * 0.22, h * 0.02)
    ..close();
  canvas.drawPath(peak, Paint()..color = const Color(0xFF181C30));
  canvas.drawPath(peak, edge);
  canvas.drawRect(Rect.fromLTRB(-w * 0.2, -h * 0.025, w * 0.2, h * 0.012), Paint()..color = Deep.gold);
  canvas.drawCircle(Offset(0, -h * 0.075), w * 0.045, Paint()..color = Deep.gold);
  canvas.drawCircle(Offset(0, -h * 0.075), w * 0.045, _inkPaint(max(1, w * 0.016)));
  canvas.restore();
}

// --- Cards -----------------------------------------------------------------------

/// A Sunk card: a treasure (its number big in the corner, its picture on a
/// panel of its colour, and a dot for every copy in the sea: one 1, two
/// 2s …), Spare Air or Captain Boo; or its back (a porthole on deep water).
/// [mark]: a coloured ring round it (green: you can keep it; red: you
/// can't).
class SunkCardView extends StatelessWidget {
  const SunkCardView({super.key, required this.card, this.width = 70, this.glow = false, this.mark});

  final SunkCard? card;
  final double width;
  final bool glow;
  final Color? mark;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Container(
      decoration: glow || mark != null
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(width * 0.16),
              boxShadow: [
                if (glow) BoxShadow(color: Deep.gold.withValues(alpha: 0.8), blurRadius: 16, spreadRadius: 2),
                if (mark != null) BoxShadow(color: mark!, spreadRadius: max(2.5, width * 0.05)),
              ],
            )
          : null,
      child: CustomPaint(size: Size(width, width * 1.4), painter: _CardPainter(card)),
    ),
  );
}

class _CardPainter extends CustomPainter {
  _CardPainter(this.card);
  final SunkCard? card;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final line = max(1.5, w * 0.032);
    final r = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(w * 0.13));
    final c = card;
    if (c == null) {
      // The back: deep water, a porthole with the ghost peeking.
      canvas.drawRRect(r, Paint()..color = Deep.deep);
      canvas.save();
      canvas.clipRRect(r);
      final wave = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(1, w * 0.02)
        ..color = Deep.mid;
      for (var i = 0; i < 7; i++) {
        final y = h * (0.08 + i * 0.14);
        final p = Path()..moveTo(-w * 0.1, y);
        for (var k = 0; k < 4; k++) {
          p.quadraticBezierTo(w * (k * 0.3 + 0.05), y - h * 0.03, w * (k * 0.3 + 0.2), y);
        }
        canvas.drawPath(p, wave);
      }
      canvas.restore();
      canvas.drawRRect(
        r.deflate(w * 0.07),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(1, w * 0.025)
          ..color = Deep.gold.withValues(alpha: 0.7),
      );
      final port = Offset(w / 2, h / 2);
      canvas.drawCircle(port, w * 0.3, Paint()..color = Deep.gold);
      canvas.drawCircle(port, w * 0.3, _inkPaint(line * 0.8));
      canvas.drawCircle(port, w * 0.22, Paint()..color = Deep.shallow);
      canvas.drawCircle(port, w * 0.22, _inkPaint(line * 0.7));
      canvas.save();
      canvas.clipPath(Path()..addOval(Rect.fromCircle(center: port, radius: w * 0.22)));
      canvas.translate(port.dx - w * 0.18, port.dy - w * 0.12);
      paintBoo(canvas, Size(w * 0.36, w * 0.36), glow: false);
      canvas.restore();
    } else {
      canvas.drawRRect(r, Paint()..color = Toon.cardFace);
      final color = c.isTreasure
          ? treasureColor(c.value)
          : (c.kind == SunkKind.air ? const Color(0xFF8FD3F4) : const Color(0xFF6C5BA7));
      final panel = RRect.fromRectAndRadius(
        Rect.fromLTRB(w * 0.09, w * 0.09, w * 0.91, h * 0.76),
        Radius.circular(w * 0.08),
      );
      canvas.drawRRect(panel, Paint()..color = Color.lerp(color, Colors.white, c.isTreasure ? 0.45 : 0.2)!);
      // Ripples on the panel.
      canvas.save();
      canvas.clipRRect(panel);
      final ripple = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(1, w * 0.018)
        ..color = Colors.white.withValues(alpha: 0.35);
      for (var i = 0; i < 3; i++) {
        final y = h * (0.6 + i * 0.07);
        canvas.drawPath(
          Path()
            ..moveTo(w * 0.05, y)
            ..quadraticBezierTo(w * 0.3, y - h * 0.03, w * 0.5, y)
            ..quadraticBezierTo(w * 0.7, y + h * 0.03, w * 0.95, y),
          ripple,
        );
      }
      canvas.restore();
      canvas.drawRRect(panel, _inkPaint(line * 0.7));
      final mid = Offset(w / 2, h * 0.45);
      if (c.isTreasure) {
        paintTreasure(canvas, mid, w * 0.62, c.value);
        // The number, big, top left.
        final badge = Offset(w * 0.24, w * 0.24);
        canvas.drawCircle(badge, w * 0.17, Paint()..color = Toon.cardFace);
        canvas.drawCircle(badge, w * 0.17, _inkPaint(line * 0.8));
        _label(canvas, '${c.value}', badge, w * 0.25, Toon.inkLight);
        // A dot for every one of these in the sea.
        final n = c.value;
        final dot = min(w * 0.045, w * 0.7 / (n * 2.2));
        final y = h * 0.875;
        for (var i = 0; i < n; i++) {
          final x = w / 2 + (i - (n - 1) / 2) * dot * 2.4;
          canvas.drawCircle(Offset(x, y), dot, Paint()..color = Toon.inkLight);
        }
      } else {
        if (c.kind == SunkKind.air) {
          _tank(canvas, mid, w * 0.62, line);
        } else {
          canvas.save();
          canvas.translate(mid.dx - w * 0.36, mid.dy - w * 0.38);
          paintBoo(canvas, Size(w * 0.72, w * 0.72), glow: false, mood: GhostMood.spooking);
          canvas.restore();
        }
        _label(
          canvas,
          c.kind == SunkKind.air ? 'Spare Air' : 'Boo!',
          Offset(w / 2, h * 0.875),
          w * (c.kind == SunkKind.air ? 0.15 : 0.19),
          Toon.inkLight,
        );
      }
    }
    canvas.drawRRect(r, _inkPaint(line)..color = Toon.inkLight);
  }

  static void _label(Canvas canvas, String s, Offset at, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: Toon.text(size, weight: FontWeight.w700, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
    tp.dispose();
  }

  static void _tank(Canvas canvas, Offset c, double s, double line) {
    final tank = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c.translate(0, s * 0.06), width: s * 0.42, height: s * 0.78),
      Radius.circular(s * 0.2),
    );
    canvas.drawRect(
      Rect.fromCenter(center: c.translate(0, -s * 0.38), width: s * 0.14, height: s * 0.12),
      Paint()..color = const Color(0xFF9AA4AE),
    );
    canvas.drawRect(
      Rect.fromCenter(center: c.translate(0, -s * 0.38), width: s * 0.14, height: s * 0.12),
      _inkPaint(line * 0.7),
    );
    canvas.drawRRect(tank, Paint()..color = Toon.orange);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(tank.left + s * 0.06, tank.top + s * 0.1, s * 0.07, s * 0.45),
        Radius.circular(s * 0.04),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.55),
    );
    canvas.drawLine(
      Offset(tank.left, c.dy - s * 0.04),
      Offset(tank.right, c.dy - s * 0.04),
      _inkPaint(line * 0.7),
    );
    canvas.drawRRect(tank, _inkPaint(line * 0.8));
    for (final (dx, dy, rr) in [(0.32, -0.3, 0.06), (0.4, -0.45, 0.04)]) {
      canvas.drawCircle(c.translate(s * dx, s * dy), s * rr, _inkPaint(line * 0.6)..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_CardPainter old) => old.card != card;
}

/// Treasure [v]'s picture, [s] across, centred on [c]: a shell, silver,
/// gold coins, a pearl, a chalice, an emerald, a crown, the golden idol.
void paintTreasure(Canvas canvas, Offset c, double s, int v) {
  final line = max(1.4, s * 0.045);
  final color = treasureColor(v);
  final dark = Color.lerp(color, Colors.black, 0.25)!;
  void coin(Offset o, double rad, Color fill) {
    canvas.drawCircle(o.translate(0, rad * 0.12), rad, Paint()..color = Color.lerp(fill, Colors.black, 0.3)!);
    canvas.drawCircle(o, rad, Paint()..color = fill);
    canvas.drawCircle(o, rad * 0.7, _inkPaint(line * 0.6)..color = Color.lerp(fill, Colors.black, 0.35)!);
    canvas.drawArc(
      Rect.fromCircle(center: o, radius: rad * 0.82),
      pi * 1.1,
      pi * 0.45,
      false,
      _inkPaint(line * 0.8)..color = Colors.white.withValues(alpha: 0.8),
    );
    canvas.drawCircle(o, rad, _inkPaint(line));
  }

  switch (v) {
    case 1:
      // A scallop shell.
      final base = c.translate(0, s * 0.34);
      final shell = Path()..moveTo(base.dx, base.dy);
      shell.lineTo(c.dx - s * 0.42, c.dy - s * 0.02);
      for (var i = 0; i < 5; i++) {
        final a0 = pi + i * pi / 5, a1 = pi + (i + 1) * pi / 5;
        final p1 = c.translate(cos(a1) * s * 0.42, sin(a1) * s * 0.4 - s * 0.02);
        final m = c.translate(cos((a0 + a1) / 2) * s * 0.5, sin((a0 + a1) / 2) * s * 0.48 - s * 0.02);
        shell.quadraticBezierTo(m.dx, m.dy, p1.dx, p1.dy);
      }
      shell.close();
      canvas.drawPath(shell, Paint()..color = color);
      for (var i = 1; i < 5; i++) {
        final a = pi + i * pi / 5;
        canvas.drawLine(
          base,
          c.translate(cos(a) * s * 0.4, sin(a) * s * 0.38 - s * 0.02),
          _inkPaint(line * 0.6)..color = dark,
        );
      }
      canvas.drawPath(shell, _inkPaint(line));
      final hinge = Path()
        ..moveTo(base.dx - s * 0.1, base.dy + s * 0.08)
        ..lineTo(base.dx + s * 0.1, base.dy + s * 0.08)
        ..lineTo(base.dx + s * 0.05, base.dy - s * 0.02)
        ..lineTo(base.dx - s * 0.05, base.dy - s * 0.02)
        ..close();
      _inked(canvas, hinge, dark, line * 0.8);
    case 2:
      coin(c, s * 0.34, color);
      // An anchor stamped on it.
      final a = _inkPaint(line * 0.9)..color = const Color(0xFF7D8A99);
      canvas.drawLine(c.translate(0, -s * 0.15), c.translate(0, s * 0.14), a);
      canvas.drawArc(
        Rect.fromCircle(center: c.translate(0, s * 0.02), radius: s * 0.13),
        0.2,
        pi - 0.4,
        false,
        a,
      );
      canvas.drawLine(c.translate(-s * 0.07, -s * 0.08), c.translate(s * 0.07, -s * 0.08), a);
    case 3:
      coin(c.translate(s * 0.12, -s * 0.12), s * 0.26, color);
      coin(c.translate(-s * 0.1, s * 0.1), s * 0.26, color);
    case 4:
      // A pearl in an open clam.
      final clam = Path()
        ..moveTo(c.dx - s * 0.44, c.dy + s * 0.08)
        ..quadraticBezierTo(c.dx, c.dy + s * 0.56, c.dx + s * 0.44, c.dy + s * 0.08)
        ..close();
      _inked(canvas, clam, const Color(0xFFE59AB6), line);
      final top = Path()
        ..moveTo(c.dx - s * 0.4, c.dy - s * 0.02)
        ..quadraticBezierTo(c.dx, c.dy - s * 0.5, c.dx + s * 0.4, c.dy - s * 0.02)
        ..close();
      _inked(canvas, top, const Color(0xFFF0B6CB), line);
      final p = c.translate(0, s * 0.06);
      canvas.drawCircle(
        p,
        s * 0.2,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-0.4, -0.5),
            colors: [Colors.white, Color(0xFFE7DDEA)],
          ).createShader(Rect.fromCircle(center: p, radius: s * 0.2)),
      );
      canvas.drawCircle(p, s * 0.2, _inkPaint(line));
    case 5:
      // A chalice: gold with a sea-green jewel.
      final cup = Path()
        ..moveTo(c.dx - s * 0.32, c.dy - s * 0.36)
        ..lineTo(c.dx + s * 0.32, c.dy - s * 0.36)
        ..quadraticBezierTo(c.dx + s * 0.3, c.dy + s * 0.06, c.dx, c.dy + s * 0.08)
        ..quadraticBezierTo(c.dx - s * 0.3, c.dy + s * 0.06, c.dx - s * 0.32, c.dy - s * 0.36)
        ..close();
      final stem = Path()
        ..addRect(Rect.fromCenter(center: c.translate(0, s * 0.2), width: s * 0.1, height: s * 0.26));
      final foot = Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: c.translate(0, s * 0.36), width: s * 0.44, height: s * 0.1),
            Radius.circular(s * 0.05),
          ),
        );
      _inked(canvas, stem, Deep.goldDark, line);
      _inked(canvas, foot, Deep.gold, line);
      _inked(canvas, cup, Deep.gold, line);
      canvas.drawLine(
        c.translate(-s * 0.3, -s * 0.26),
        c.translate(s * 0.3, -s * 0.26),
        _inkPaint(line * 0.7),
      );
      canvas.drawCircle(c.translate(0, -s * 0.1), s * 0.07, Paint()..color = color);
      canvas.drawCircle(c.translate(0, -s * 0.1), s * 0.07, _inkPaint(line * 0.7));
    case 6:
      // A cut emerald.
      final gem = Path()
        ..moveTo(c.dx - s * 0.22, c.dy - s * 0.36)
        ..lineTo(c.dx + s * 0.22, c.dy - s * 0.36)
        ..lineTo(c.dx + s * 0.36, c.dy - s * 0.14)
        ..lineTo(c.dx + s * 0.36, c.dy + s * 0.14)
        ..lineTo(c.dx + s * 0.22, c.dy + s * 0.36)
        ..lineTo(c.dx - s * 0.22, c.dy + s * 0.36)
        ..lineTo(c.dx - s * 0.36, c.dy + s * 0.14)
        ..lineTo(c.dx - s * 0.36, c.dy - s * 0.14)
        ..close();
      canvas.drawPath(gem, Paint()..color = color);
      final table = Rect.fromCenter(center: c, width: s * 0.36, height: s * 0.4);
      canvas.drawRect(table, Paint()..color = Color.lerp(color, Colors.white, 0.35)!);
      final facet = _inkPaint(line * 0.5)..color = dark;
      for (final (a, b) in [
        (table.topLeft, Offset(c.dx - s * 0.22, c.dy - s * 0.36)),
        (table.topRight, Offset(c.dx + s * 0.22, c.dy - s * 0.36)),
        (table.bottomLeft, Offset(c.dx - s * 0.22, c.dy + s * 0.36)),
        (table.bottomRight, Offset(c.dx + s * 0.22, c.dy + s * 0.36)),
      ]) {
        canvas.drawLine(a, b, facet);
      }
      canvas.drawRect(table, facet);
      canvas.drawLine(
        table.topLeft.translate(s * 0.05, s * 0.06),
        table.topLeft.translate(s * 0.12, s * 0.06),
        _inkPaint(line)..color = Colors.white.withValues(alpha: 0.9),
      );
      canvas.drawPath(gem, _inkPaint(line));
    case 7:
      // A crown with rubies.
      final crown = Path()
        ..moveTo(c.dx - s * 0.38, c.dy + s * 0.26)
        ..lineTo(c.dx - s * 0.42, c.dy - s * 0.24)
        ..lineTo(c.dx - s * 0.18, c.dy - s * 0.02)
        ..lineTo(c.dx, c.dy - s * 0.36)
        ..lineTo(c.dx + s * 0.18, c.dy - s * 0.02)
        ..lineTo(c.dx + s * 0.42, c.dy - s * 0.24)
        ..lineTo(c.dx + s * 0.38, c.dy + s * 0.26)
        ..close();
      _inked(canvas, crown, Deep.gold, line);
      final band = Rect.fromLTRB(c.dx - s * 0.39, c.dy + s * 0.12, c.dx + s * 0.39, c.dy + s * 0.3);
      canvas.drawRect(band, Paint()..color = Deep.goldDark);
      canvas.drawRect(band, _inkPaint(line * 0.8));
      for (final dx in [-0.2, 0.0, 0.2]) {
        canvas.drawCircle(c.translate(s * dx, s * 0.21), s * 0.055, Paint()..color = color);
        canvas.drawCircle(c.translate(s * dx, s * 0.21), s * 0.055, _inkPaint(line * 0.6));
      }
      for (final (dx, dy) in [(-0.42, -0.24), (0.0, -0.36), (0.42, -0.24)]) {
        canvas.drawCircle(c.translate(s * dx, s * dy), s * 0.06, Paint()..color = color);
        canvas.drawCircle(c.translate(s * dx, s * dy), s * 0.06, _inkPaint(line * 0.6));
      }
    default:
      // The idol: a golden Captain Boo on a plinth, glowing.
      canvas.drawCircle(
        c,
        s * 0.5,
        Paint()
          ..shader = RadialGradient(
            colors: [Colors.white.withValues(alpha: 0.7), Colors.white.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: c, radius: s * 0.5)),
      );
      final plinth = Path()
        ..addRect(Rect.fromCenter(center: c.translate(0, s * 0.36), width: s * 0.6, height: s * 0.12));
      _inked(canvas, plinth, Deep.goldDark, line);
      final body = Path()
        ..moveTo(c.dx - s * 0.26, c.dy + s * 0.3)
        ..lineTo(c.dx - s * 0.26, c.dy - s * 0.04)
        ..arcToPoint(Offset(c.dx + s * 0.26, c.dy - s * 0.04), radius: Radius.circular(s * 0.26))
        ..lineTo(c.dx + s * 0.26, c.dy + s * 0.3)
        ..close();
      _inked(canvas, body, Deep.gold, line);
      for (final ex in [-0.1, 0.1]) {
        canvas.drawOval(
          Rect.fromCenter(center: c.translate(ex * s, -s * 0.04), width: s * 0.08, height: s * 0.13),
          Paint()..color = Toon.inkLight,
        );
      }
      canvas.drawArc(
        Rect.fromCenter(center: c.translate(0, s * 0.1), width: s * 0.12, height: s * 0.07),
        0.2,
        pi - 0.4,
        false,
        _inkPaint(line * 0.8),
      );
      canvas.drawLine(
        c.translate(-s * 0.16, -s * 0.16),
        c.translate(-s * 0.08, -s * 0.24),
        _inkPaint(line)..color = Colors.white.withValues(alpha: 0.9),
      );
  }
}

/// A treasure in a bag, small: a chip of its colour with its number.
/// [empty]: the slot for it (dashed), not the treasure.
class TreasureToken extends StatelessWidget {
  const TreasureToken(this.value, {super.key, this.size = 26, this.lit = false, this.empty = false});

  final int value;
  final double size;
  final bool lit;
  final bool empty;

  @override
  Widget build(BuildContext context) {
    if (empty) {
      return SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _SlotPainter(),
          child: Center(
            child: Text(
              '$value',
              style: Toon.text(
                size * 0.46,
                weight: FontWeight.w700,
                color: Colors.white.withValues(alpha: 0.55),
              ),
            ),
          ),
        ),
      );
    }
    final c = treasureColor(value);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(-0.35, -0.45),
          colors: [Color.lerp(c, Colors.white, 0.5)!, c],
        ),
        border: Border.all(color: Toon.inkLight, width: max(1.4, size * 0.07)),
        boxShadow: [
          BoxShadow(color: Toon.inkLight, offset: Offset(0, max(1, size * 0.06))),
          if (lit) BoxShadow(color: Deep.gold.withValues(alpha: 0.9), blurRadius: 8, spreadRadius: 1),
        ],
      ),
      child: Text(
        '$value',
        style: Toon.text(size * 0.52, weight: FontWeight.w700, color: Toon.inkLight),
      ),
    );
  }
}

class _SlotPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 1.5;
    canvas.drawCircle(c, r, Paint()..color = Colors.black.withValues(alpha: 0.18));
    final dash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = Colors.white.withValues(alpha: 0.5);
    const n = 12;
    for (var i = 0; i < n; i++) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), i * 2 * pi / n, pi / n, false, dash);
    }
  }

  @override
  bool shouldRepaint(_SlotPainter old) => false;
}

/// The sea's pile: card backs, stacked, with how many are left.
class SeaPile extends StatelessWidget {
  const SeaPile({super.key, required this.count, required this.width});

  final int count;
  final double width;

  @override
  Widget build(BuildContext context) {
    final layers = count == 0 ? 0 : min(3, (count + 9) ~/ 10);
    return SizedBox(
      width: width + 6,
      height: width * 1.4 + 6,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (count == 0)
            Positioned(
              left: 0,
              top: 6,
              child: Container(
                width: width,
                height: width * 1.4,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(width * 0.13),
                  color: Colors.black.withValues(alpha: 0.2),
                  border: Border.all(color: Colors.white38, width: 1.5),
                ),
              ),
            ),
          for (var i = 0; i < layers; i++)
            Positioned(
              left: i * 3.0,
              top: 6 - i * 3.0,
              child: SunkCardView(card: null, width: width),
            ),
          Positioned(
            right: -6,
            bottom: -6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: Toon.box(Toon.cardFace, radius: 10, shadow: 2),
              child: Text(
                '$count',
                style: Toon.text(max(12, width * 0.2), weight: FontWeight.w700, color: Toon.inkLight),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
