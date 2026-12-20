import 'dart:math';

import 'package:duel_engine/mahjong/tiles.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/toon.dart';
import 'mahjong_glyphs.dart';

/// Mahjong tiles in Duel's look: chunky ivory faces on a jade back, the
/// ink outline every piece has, the traditional faces (dots, bamboo with
/// its bird, characters under 萬, winds and dragons, flowers and seasons)
/// and a Fredoka number in the corner to read them at a glance.
abstract final class MjColors {
  static const ivory = Color(0xFFFFF8E6);
  static const ivoryShade = Color(0xFFEADBB8);
  static const jade = Color(0xFF2FA37E);
  static const jadeLight = Color(0xFF45BD95);
  static const jadeDark = Color(0xFF1C7357);
  static const blue = Color(0xFF2D63D6);
  static const green = Color(0xFF23934F);
  static const red = Color(0xFFDD3B3B);
  static const navy = Color(0xFF1D2550);
  static const gold = Color(0xFFF2B33D);
  static const pink = Color(0xFFF07AA2);

  /// The table's felt (a deep jade cloth).
  static const felt = Color(0xFF1F7A62);
  static const feltEdge = Color(0xFF8A4B2A);
}

/// Height of a tile [width] wide: the face, then the jade back below it.
double tileHeight(double width) => width * 1.44;

/// A tile, face up (or down, [tile] null or [faceUp] false). [turns]:
/// quarter turns clockwise (1: lying on its side, its top to the right, as
/// a claimed tile in a meld or the left player's discards; -1 the other
/// way; 2 upside down). [glow]: picked out; [dim]: greyed.
class MjTileView extends StatelessWidget {
  const MjTileView({
    super.key,
    required this.tile,
    required this.width,
    this.faceUp = true,
    this.turns = 0,
    this.glow = false,
    this.dim = false,
  });

  final int? tile;
  final double width;
  final bool faceUp;
  final int turns;
  final bool glow;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final size = turns.isOdd ? Size(tileHeight(width), width) : Size(width, tileHeight(width));
    return RepaintBoundary(
      child: CustomPaint(
        size: size,
        painter: MjTilePainter(tile: faceUp ? tile : null, turns: turns, glow: glow, dim: dim, ink: Toon.ink),
      ),
    );
  }
}

class MjTilePainter extends CustomPainter {
  MjTilePainter({required this.tile, this.turns = 0, this.glow = false, this.dim = false, required this.ink});

  final int? tile;
  final int turns;
  final bool glow;
  final bool dim;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final q = turns % 4;
    if (q != 0) {
      // Turned: the same tile drawn rotated about the box's middle.
      final w = q.isOdd ? size.height : size.width;
      final h = tileHeight(w);
      canvas.save();
      canvas.translate(size.width / 2, size.height / 2);
      canvas.rotate(q * pi / 2);
      canvas.translate(-w / 2, -h / 2);
      paintTile(canvas, w, tile, glow: glow, dim: dim, ink: ink);
      canvas.restore();
      return;
    }
    paintTile(canvas, size.width, tile, glow: glow, dim: dim, ink: ink);
  }

  @override
  bool shouldRepaint(MjTilePainter old) =>
      old.tile != tile || old.glow != glow || old.dim != dim || old.ink != ink || old.turns != turns;
}

/// Draws a tile [w] wide at the origin (face up, or its back for null).
void paintTile(
  Canvas canvas,
  double w,
  int? tile, {
  bool glow = false,
  bool dim = false,
  Color ink = Toon.inkLight,
}) {
  final faceH = w * 1.3;
  final depth = w * 0.14;
  final r = Radius.circular(w * 0.17);
  final stroke = (w * 0.055).clamp(1.0, Toon.outline);
  final outline = Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = stroke
    ..strokeJoin = StrokeJoin.round;
  final body = RRect.fromRectAndRadius(Rect.fromLTWH(0, depth, w, faceH), r);
  final face = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, faceH), r);
  if (glow) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(-w * 0.09, -w * 0.09, w * 1.18, faceH + depth + w * 0.18),
        r * 1.4,
      ),
      Paint()..color = Toon.yellow,
    );
  }
  final down = tile == null;
  // The layer underneath: jade for a tile face up, ivory for one face down.
  canvas.drawRRect(body, Paint()..color = down ? MjColors.ivoryShade : MjColors.jade);
  canvas.drawRRect(body, outline);
  if (down) {
    canvas.drawRRect(face, Paint()..color = MjColors.jade);
    // A soft bevel and a little carved mark, as on real tile backs.
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTRB(w * 0.1, w * 0.08, w * 0.9, faceH - w * 0.12), r * 0.8),
      Paint()..color = MjColors.jadeLight,
    );
    if (w >= 18) {
      final c = Offset(w / 2, faceH * 0.46);
      final p = Paint()
        ..color = MjColors.jade
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(1, w * 0.05);
      canvas.drawCircle(c, w * 0.16, p);
      canvas.drawCircle(c, w * 0.05, Paint()..color = MjColors.jade);
    }
    canvas.drawRRect(face, outline);
    return;
  }
  canvas.drawRRect(face, Paint()..color = MjColors.ivoryShade);
  // The face's bevel: lighter in the middle, a darker lip at the bottom.
  canvas.drawRRect(
    RRect.fromRectAndRadius(Rect.fromLTRB(w * 0.05, w * 0.04, w * 0.95, faceH - w * 0.1), r * 0.85),
    Paint()..color = MjColors.ivory,
  );
  canvas.drawRRect(face, outline);
  _face(canvas, w, faceH, tile);
  if (dim) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, faceH + depth), r),
      Paint()..color = Toon.inkLight.withValues(alpha: 0.32),
    );
  }
}

/// Small tiles (rivers, other players' melds): the number reads bigger.
const _compact = 30.0;

void _face(Canvas canvas, double w, double faceH, int t) {
  final suit = suitOf(t);
  final small = w < _compact;
  final index = switch (suit) {
    MjSuit.dots || MjSuit.bamboo || MjSuit.characters => '${rankOf(t)}',
    MjSuit.wind => 'ESWN'[rankOf(t) - 1],
    MjSuit.flower || MjSuit.season => '${rankOf(t)}',
    MjSuit.dragon => null,
  };
  final indexColor = switch (suit) {
    MjSuit.dots => MjColors.blue,
    MjSuit.bamboo => MjColors.green,
    MjSuit.characters => MjColors.red,
    MjSuit.flower || MjSuit.season => MjColors.gold,
    _ => MjColors.navy,
  };
  // Room for the art: below and right of the corner number.
  final art = index == null
      ? Rect.fromLTRB(w * 0.13, w * 0.12, w * 0.87, faceH - w * 0.15)
      : small
      ? Rect.fromLTRB(w * 0.36, w * 0.2, w * 0.9, faceH - w * 0.16)
      : Rect.fromLTRB(w * 0.2, w * 0.17, w * 0.89, faceH - w * 0.14);
  switch (suit) {
    case MjSuit.dots:
      _dots(canvas, art, rankOf(t), small);
    case MjSuit.bamboo:
      _bamboo(canvas, art, rankOf(t), small);
    case MjSuit.characters:
      if (small) {
        _glyph(
          canvas,
          '萬',
          Rect.fromLTRB(art.left, art.top + art.height * 0.35, art.right, art.bottom),
          MjColors.red,
        );
      } else {
        final top = _part(art, 0.02, 0.4);
        _glyph(
          canvas,
          '一二三四五六七八九'[rankOf(t) - 1],
          Rect.fromLTRB(top.left + top.width * 0.14, top.top, top.right, top.bottom),
          MjColors.navy,
        );
        _glyph(canvas, '萬', _part(art, 0.46, 1), MjColors.red);
      }
    case MjSuit.wind:
      _glyph(canvas, '東南西北'[rankOf(t) - 1], art.deflate(art.width * 0.02), MjColors.navy);
    case MjSuit.dragon:
      switch (t) {
        case mjRed:
          _glyph(canvas, '中', art.deflate(art.width * 0.04), MjColors.red);
        case mjGreen:
          _glyph(canvas, '發', art.deflate(art.width * 0.02), MjColors.green);
        default:
          _whiteDragon(canvas, art);
      }
    case MjSuit.flower || MjSuit.season:
      _bonus(canvas, art, t, small);
  }
  if (index != null) {
    final size = small ? w * 0.5 : w * 0.3;
    final tp = TextPainter(
      text: TextSpan(
        text: index,
        style: TextStyle(
          fontFamily: Toon.font,
          fontSize: size,
          fontWeight: FontWeight.w700,
          color: indexColor,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(small ? w * 0.08 : w * 0.09, small ? w * 0.08 : w * 0.06));
    tp.dispose();
  }
}

/// The part of [r] from [top] to [bottom] (fractions of its height).
Rect _part(Rect r, double top, double bottom) =>
    Rect.fromLTRB(r.left, r.top + r.height * top, r.right, r.top + r.height * bottom);

// --- Dots -------------------------------------------------------------------

/// Where the dots go, in the art box (0..1), with each one's colour:
/// the traditional layouts.
const _b = MjColors.blue, _g = MjColors.green, _r = MjColors.red;
const _dotLayouts = <int, List<(double, double, Color)>>{
  2: [(0.5, 0.25, _g), (0.5, 0.75, _b)],
  3: [(0.2, 0.17, _b), (0.5, 0.5, _r), (0.8, 0.83, _g)],
  4: [(0.27, 0.25, _b), (0.73, 0.25, _g), (0.27, 0.75, _g), (0.73, 0.75, _b)],
  5: [(0.24, 0.2, _b), (0.76, 0.2, _g), (0.5, 0.5, _r), (0.24, 0.8, _g), (0.76, 0.8, _b)],
  6: [
    (0.27, 0.15, _g),
    (0.73, 0.15, _g),
    (0.27, 0.55, _r),
    (0.73, 0.55, _r),
    (0.27, 0.85, _r),
    (0.73, 0.85, _r),
  ],
  7: [
    (0.18, 0.1, _g),
    (0.5, 0.21, _g),
    (0.82, 0.32, _g),
    (0.27, 0.6, _r),
    (0.73, 0.6, _r),
    (0.27, 0.88, _r),
    (0.73, 0.88, _r),
  ],
  8: [
    (0.27, 0.12, _b),
    (0.73, 0.12, _b),
    (0.27, 0.38, _b),
    (0.73, 0.38, _b),
    (0.27, 0.63, _b),
    (0.73, 0.63, _b),
    (0.27, 0.88, _b),
    (0.73, 0.88, _b),
  ],
  9: [
    (0.18, 0.15, _b),
    (0.5, 0.15, _b),
    (0.82, 0.15, _b),
    (0.18, 0.5, _r),
    (0.5, 0.5, _r),
    (0.82, 0.5, _r),
    (0.18, 0.85, _g),
    (0.5, 0.85, _g),
    (0.82, 0.85, _g),
  ],
};

const _dotSize = {2: 0.3, 3: 0.23, 4: 0.25, 5: 0.22, 6: 0.2, 7: 0.17, 8: 0.165, 9: 0.17};

void _dots(Canvas canvas, Rect art, int n, bool small) {
  if (n == 1) {
    _bigDot(canvas, art.center, min(art.width, art.height) * 0.48, small);
    return;
  }
  final r = min(art.width, art.height * 0.72) * _dotSize[n]!;
  for (final (x, y, color) in _dotLayouts[n]!) {
    _dot(canvas, Offset(art.left + x * art.width, art.top + y * art.height), r, color, small);
  }
}

/// A coin-like dot: a coloured ring, ivory inside, a coloured centre.
void _dot(Canvas canvas, Offset c, double r, Color color, bool small) {
  canvas.drawCircle(c, r, Paint()..color = color);
  if (small && r < 3.2) return;
  canvas.drawCircle(c, r * 0.62, Paint()..color = MjColors.ivory);
  canvas.drawCircle(c, r * 0.32, Paint()..color = color);
}

/// The one of dots: a big ornate wheel.
void _bigDot(Canvas canvas, Offset c, double r, bool small) {
  canvas.drawCircle(c, r, Paint()..color = MjColors.green);
  canvas.drawCircle(c, r * 0.84, Paint()..color = MjColors.ivory);
  // A ring of petals.
  final petal = Paint()..color = MjColors.blue;
  const n = 8;
  if (!small) {
    for (var i = 0; i < n; i++) {
      final a = i * 2 * pi / n;
      canvas.drawCircle(c + Offset(cos(a), sin(a)) * r * 0.64, r * 0.13, petal);
    }
  }
  canvas.drawCircle(c, r * (small ? 0.55 : 0.42), Paint()..color = MjColors.red);
  canvas.drawCircle(c, r * (small ? 0.3 : 0.24), Paint()..color = MjColors.ivory);
  canvas.drawCircle(c, r * (small ? 0.15 : 0.12), Paint()..color = MjColors.red);
}

// --- Bamboo -------------------------------------------------------------------

/// Stick spots (x, y in the art box), angle, colour.
const _sticks = <int, List<(double, double, double, Color)>>{
  2: [(0.5, 0.25, 0, _g), (0.5, 0.75, 0, _b)],
  3: [(0.5, 0.25, 0, _g), (0.27, 0.75, 0, _b), (0.73, 0.75, 0, _b)],
  4: [(0.3, 0.25, 0, _g), (0.7, 0.25, 0, _b), (0.3, 0.75, 0, _b), (0.7, 0.75, 0, _g)],
  5: [(0.22, 0.25, 0, _g), (0.78, 0.25, 0, _b), (0.5, 0.5, 0, _r), (0.22, 0.75, 0, _b), (0.78, 0.75, 0, _g)],
  6: [
    (0.2, 0.25, 0, _g),
    (0.5, 0.25, 0, _g),
    (0.8, 0.25, 0, _g),
    (0.2, 0.75, 0, _b),
    (0.5, 0.75, 0, _b),
    (0.8, 0.75, 0, _b),
  ],
  7: [
    (0.5, 0.15, 0, _r),
    (0.2, 0.5, 0, _g),
    (0.5, 0.5, 0, _g),
    (0.8, 0.5, 0, _g),
    (0.2, 0.84, 0, _b),
    (0.5, 0.84, 0, _b),
    (0.8, 0.84, 0, _b),
  ],
  8: [
    (0.16, 0.25, 0, _g),
    (0.4, 0.25, 0.42, _g),
    (0.6, 0.25, -0.42, _g),
    (0.84, 0.25, 0, _g),
    (0.16, 0.75, 0, _b),
    (0.4, 0.75, -0.42, _b),
    (0.6, 0.75, 0.42, _b),
    (0.84, 0.75, 0, _b),
  ],
  9: [
    (0.2, 0.17, 0, _g),
    (0.5, 0.17, 0, _r),
    (0.8, 0.17, 0, _b),
    (0.2, 0.5, 0, _g),
    (0.5, 0.5, 0, _r),
    (0.8, 0.5, 0, _b),
    (0.2, 0.83, 0, _g),
    (0.5, 0.83, 0, _r),
    (0.8, 0.83, 0, _b),
  ],
};

void _bamboo(Canvas canvas, Rect art, int n, bool small) {
  if (n == 1) {
    _bird(canvas, art, small);
    return;
  }
  final rows = n >= 7 && n != 8 ? 3 : 2;
  final h = art.height / rows * 0.86;
  final wide = switch (n) {
    2 => 0.2,
    3 || 4 => 0.18,
    8 => 0.12,
    _ => 0.15,
  };
  final sw = art.width * wide;
  for (final (x, y, a, color) in _sticks[n]!) {
    final c = Offset(art.left + x * art.width, art.top + y * art.height);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(a);
    _stick(canvas, sw, a == 0 ? h : h * 1.05, color, small);
    canvas.restore();
  }
}

/// One bamboo stick centred on the origin: a rounded cane with knots.
void _stick(Canvas canvas, double w, double h, Color color, bool small) {
  final rect = Rect.fromCenter(center: Offset.zero, width: w, height: h);
  canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(w * 0.45)), Paint()..color = color);
  if (small && w < 3) return;
  final knot = Paint()..color = MjColors.ivory;
  final line = max(0.7, w * 0.18);
  // A knot in the middle and a light stripe down the cane.
  canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: w * 1.05, height: line), knot);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(-w * 0.12, -h / 2 + w * 0.35, w * 0.22, h / 2 - w * 0.55),
      Radius.circular(w * 0.1),
    ),
    Paint()..color = MjColors.ivory.withValues(alpha: 0.55),
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(-w * 0.12, w * 0.2, w * 0.22, h / 2 - w * 0.55),
      Radius.circular(w * 0.1),
    ),
    Paint()..color = MjColors.ivory.withValues(alpha: 0.55),
  );
}

/// The one of bamboo: a little bird (the traditional sparrow).
void _bird(Canvas canvas, Rect art, bool small) {
  Offset u(double x, double y) => Offset(art.left + x * art.width, art.top + y * art.height);
  final s = art.width;
  final ink = Paint()
    ..color = MjColors.navy
    ..style = PaintingStyle.stroke
    ..strokeWidth = max(0.8, s * 0.035)
    ..strokeCap = StrokeCap.round;
  // Tail feathers fanning up and back.
  for (final (a, color) in [(-0.35, MjColors.blue), (-0.05, MjColors.red), (0.25, MjColors.green)]) {
    canvas.save();
    final base = u(0.62, 0.58);
    canvas.translate(base.dx, base.dy);
    canvas.rotate(a + 0.55);
    final feather = Path()
      ..moveTo(0, 0)
      ..quadraticBezierTo(s * 0.16, -s * 0.28, s * 0.05, -s * 0.62)
      ..quadraticBezierTo(-s * 0.1, -s * 0.3, 0, 0)
      ..close();
    canvas.drawPath(feather, Paint()..color = color);
    if (!small) canvas.drawPath(feather, ink);
    canvas.restore();
  }
  // Body.
  final body = Path()
    ..moveTo(u(0.2, 0.42).dx, u(0.2, 0.42).dy)
    ..quadraticBezierTo(u(0.15, 0.78).dx, u(0.15, 0.78).dy, u(0.48, 0.78).dx, u(0.48, 0.78).dy)
    ..quadraticBezierTo(u(0.78, 0.74).dx, u(0.78, 0.74).dy, u(0.7, 0.56).dx, u(0.7, 0.56).dy)
    ..quadraticBezierTo(u(0.5, 0.48).dx, u(0.5, 0.48).dy, u(0.36, 0.36).dx, u(0.36, 0.36).dy)
    ..close();
  canvas.drawPath(body, Paint()..color = MjColors.green);
  // Wing.
  final wing = Path()
    ..moveTo(u(0.32, 0.56).dx, u(0.32, 0.56).dy)
    ..quadraticBezierTo(u(0.5, 0.5).dx, u(0.5, 0.5).dy, u(0.64, 0.62).dx, u(0.64, 0.62).dy)
    ..quadraticBezierTo(u(0.48, 0.74).dx, u(0.48, 0.74).dy, u(0.32, 0.56).dx, u(0.32, 0.56).dy)
    ..close();
  canvas.drawPath(wing, Paint()..color = MjColors.red);
  if (!small) {
    canvas.drawPath(body, ink);
    canvas.drawPath(wing, ink);
  }
  // Head, crest, beak, eye.
  final head = u(0.3, 0.3);
  final hr = s * 0.15;
  canvas.drawPath(
    Path()
      ..moveTo(head.dx - hr * 0.2, head.dy - hr * 0.8)
      ..quadraticBezierTo(head.dx + hr * 0.3, head.dy - hr * 2, head.dx + hr * 0.9, head.dy - hr * 1.5)
      ..quadraticBezierTo(head.dx + hr * 0.4, head.dy - hr * 1.1, head.dx + hr * 0.5, head.dy - hr * 0.6)
      ..close(),
    Paint()..color = MjColors.red,
  );
  canvas.drawPath(
    Path()
      ..moveTo(head.dx - hr * 0.8, head.dy - hr * 0.2)
      ..lineTo(head.dx - hr * 1.8, head.dy + hr * 0.15)
      ..lineTo(head.dx - hr * 0.75, head.dy + hr * 0.45)
      ..close(),
    Paint()..color = MjColors.gold,
  );
  canvas.drawCircle(head, hr, Paint()..color = MjColors.green);
  if (!small) canvas.drawCircle(head, hr, ink);
  canvas.drawCircle(head + Offset(-hr * 0.25, -hr * 0.1), hr * 0.42, Paint()..color = MjColors.ivory);
  canvas.drawCircle(head + Offset(-hr * 0.3, -hr * 0.1), hr * 0.22, Paint()..color = MjColors.navy);
  // Legs on a bamboo perch.
  final perch = Paint()
    ..color = MjColors.green
    ..strokeWidth = max(1, s * 0.07)
    ..strokeCap = StrokeCap.round;
  canvas.drawLine(u(0.08, 0.92), u(0.92, 0.92), perch);
  canvas.drawLine(u(0.42, 0.78), u(0.4, 0.9), ink);
  canvas.drawLine(u(0.52, 0.78), u(0.54, 0.9), ink);
}

// --- Honours and bonus tiles ------------------------------------------------------

final _glyphPaths = <String, Path>{};

/// A character's outline (cached), on its 250-unit em.
Path glyphPath(String ch) => _glyphPaths[ch] ??= _parse(mahjongGlyphs[ch]!.$3);

Path _parse(String s) {
  final path = Path();
  final re = RegExp(r'([MLQCZ])([^MLQCZ]*)');
  for (final m in re.allMatches(s)) {
    final n = [
      for (final x in m.group(2)!.trim().split(' '))
        if (x.isNotEmpty) double.parse(x),
    ];
    switch (m.group(1)) {
      case 'M':
        path.moveTo(n[0], n[1]);
      case 'L':
        path.lineTo(n[0], n[1]);
      case 'Q':
        path.quadraticBezierTo(n[0], n[1], n[2], n[3]);
      case 'C':
        path.cubicTo(n[0], n[1], n[2], n[3], n[4], n[5]);
      case 'Z':
        path.close();
    }
  }
  return path;
}

/// Draws character [ch] as large as fits in [box], centred.
void _glyph(Canvas canvas, String ch, Rect box, Color color) {
  final (gw, gh, _) = mahjongGlyphs[ch]!;
  final scale = min(box.width / gw, box.height / gh);
  canvas.save();
  canvas.translate(box.center.dx - gw * scale / 2, box.center.dy - gh * scale / 2);
  canvas.scale(scale);
  canvas.drawPath(glyphPath(ch), Paint()..color = color);
  canvas.restore();
}

/// The white dragon: a blue frame.
void _whiteDragon(Canvas canvas, Rect art) {
  final box = Rect.fromCenter(center: art.center, width: art.width * 0.82, height: art.height * 0.86);
  final paint = Paint()
    ..color = MjColors.blue
    ..style = PaintingStyle.stroke
    ..strokeWidth = max(1.2, art.width * 0.1);
  canvas.drawRRect(RRect.fromRectAndRadius(box, Radius.circular(art.width * 0.08)), paint);
  canvas.drawRRect(
    RRect.fromRectAndRadius(box.deflate(art.width * 0.17), Radius.circular(art.width * 0.04)),
    paint..strokeWidth = max(0.8, art.width * 0.04),
  );
}

/// Flowers (plum, orchid, chrysanthemum, bamboo) and seasons (spring,
/// summer, autumn, winter): a little emblem and the character.
void _bonus(Canvas canvas, Rect art, int t, bool small) {
  final i = rankOf(t) - 1;
  final flower = suitOf(t) == MjSuit.flower;
  final emblem = small ? art : _part(art, 0, 0.62);
  final c = emblem.center;
  final r = min(emblem.width, emblem.height) * 0.46;
  if (flower) {
    final colors = [MjColors.pink, const Color(0xFF9B6BFF), MjColors.gold, MjColors.green];
    final petals = [5, 3, 12, 4][i];
    final paint = Paint()..color = colors[i];
    for (var k = 0; k < petals; k++) {
      final a = k * 2 * pi / petals - pi / 2;
      if (i == 3) {
        // Bamboo leaves.
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(a + pi / 2);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(0, -r * 0.5), width: r * 0.42, height: r * 1.0),
          paint,
        );
        canvas.restore();
      } else {
        canvas.drawCircle(c + Offset(cos(a), sin(a)) * r * 0.5, r * (petals > 6 ? 0.26 : 0.46), paint);
      }
    }
    canvas.drawCircle(c, r * 0.28, Paint()..color = i == 2 ? MjColors.red : MjColors.gold);
  } else {
    switch (i) {
      case 0: // spring: a sprout
        final leaf = Paint()..color = MjColors.green;
        canvas.drawOval(
          Rect.fromCenter(center: c + Offset(-r * 0.35, -r * 0.1), width: r * 0.8, height: r * 0.45),
          leaf,
        );
        canvas.drawOval(
          Rect.fromCenter(center: c + Offset(r * 0.35, -r * 0.3), width: r * 0.8, height: r * 0.45),
          leaf,
        );
        canvas.drawRect(Rect.fromLTWH(c.dx - r * 0.07, c.dy - r * 0.2, r * 0.14, r * 1.0), leaf);
        canvas.drawCircle(c + Offset(0, -r * 0.55), r * 0.22, Paint()..color = MjColors.pink);
      case 1: // summer: the sun
        final sun = Paint()..color = MjColors.gold;
        for (var k = 0; k < 8; k++) {
          final a = k * pi / 4;
          canvas.drawCircle(c + Offset(cos(a), sin(a)) * r * 0.78, r * 0.16, sun);
        }
        canvas.drawCircle(c, r * 0.55, Paint()..color = const Color(0xFFFF8A3D));
      case 2: // autumn: a maple leaf
        final leaf = Path();
        for (var k = 0; k < 10; k++) {
          final a = k * pi / 5 - pi / 2;
          final rr = k.isEven ? r : r * 0.45;
          final p = c + Offset(cos(a), sin(a)) * rr;
          k == 0 ? leaf.moveTo(p.dx, p.dy) : leaf.lineTo(p.dx, p.dy);
        }
        leaf.close();
        canvas.drawPath(leaf, Paint()..color = const Color(0xFFE5612E));
      default: // winter: a snowflake
        final flake = Paint()
          ..color = MjColors.blue
          ..strokeWidth = max(1, r * 0.16)
          ..strokeCap = StrokeCap.round;
        for (var k = 0; k < 3; k++) {
          final a = k * pi / 3;
          canvas.drawLine(c + Offset(cos(a), sin(a)) * r, c - Offset(cos(a), sin(a)) * r, flake);
        }
    }
  }
  if (!small) _glyph(canvas, (flower ? '梅蘭菊竹' : '春夏秋冬')[i], _part(art, 0.66, 1), MjColors.navy);
}
