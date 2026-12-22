// The icon family's drawing kit, and its design language on one page.
//
// THE IDEA. One hero: the game's own object, caught in the moment that is
// the game's twist, a joke you can say in a sentence ("the cup whistles and
// hides a die"). Never the cards you'd hold, never the table.
//
// CANVAS. 84 x 64. Fills stay 3 inside the edge. The hero sits in a centred
// 64 x 56 core and fills at least 70% of its height; a sparkle, a drop or
// a second prop may use the side margins. Ground line at y = 60.
// BUDGET. One hero, at most one prop, at most two small accents; about a
// dozen inked shapes. A card shows one pip or one number, a die three pips
// at most, a chip its six inserts. Letters only when the number is the
// game (21, 8), in Fredoka Bold.
// INK. Toon.inkLight, 2.4 round the outside of everything, 1.5 allowed
// inside a shape (a seam, a mouth, a ring); round caps and joins. Nothing
// thinner. No bare ink marks on the panel (the dark panel swallows them):
// anything floating is a cream shape with ink round it, or an ink line laid
// over a cream one.
// CORNERS. Nothing sharp but pips and the sparkle: cards 3 to 4, dice a
// quarter of a side.
// LIGHT. From the top left, always. Each mass: a flat fill, one crescent of
// shade bottom right (the colour 30% toward ink; the shape shifted by
// (-2.6, -2.1) cuts it; 1.6 on thin props), one cream highlight bean on the
// biggest mass's top left. No gradients, no blur.
// GROUND. (A) one flat contact shadow, ink at 24%, under the hero; smaller
// and apart when the hero floats. (B) instead: the die-cut cream edge and a
// hard drop shadow. (C) instead: the round stage.
// COLOUR. Cream, ink and one accent from Toon that stands off the tile's
// colour, with its shade. Card pips (Toon.red, ink) don't count. The
// hero's big mass is cream or the accent, never dark and never the tile's
// own colour: it has to read on the light panel, the dark panel (dark
// mode) and the bare tile colour (the small chips).
// CAMERA. (A, B) straight on, at eye level; a lean of up to 0.25 rad is the
// emotion. (C) from a little above, everything on the one stage.
// THE FAMILY'S MARKS. (A) the eyes on whatever is alive: two tall ink ovals
// with a cream glint, the Duel ghost's; lids, a glance and a small mouth do
// the acting; no brows, no limbs; one character an icon. And one four-point
// sparkle, top right. (B) the sticker edge. (C) the stage.
// CHECK. It reads at 31 x 24 ("Jump back in") by its outline and two
// colours.
// COST. One painter an icon on its own layer, shouldRepaint false, no
// saveLayer, no blur, nothing that moves; clipPath only to cut the shade.
import 'dart:math';

import 'package:duel/core/theme/toon.dart';
import 'package:flutter/material.dart';

const iconW = 84.0, iconH = 64.0;

/// The one ink weight (every outside edge), and the thinner line allowed
/// inside a shape (a seam, a mouth, a pip's ring).
const line = 2.4, thin = 1.5;

const inkColor = Toon.inkLight;
const cream = Toon.cardFace;

/// Cream in shade (a card's lower edge, a die's side).
const creamShade = Color(0xFFE4D8BF);

Paint ink([double width = line, Color color = inkColor]) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeJoin = StrokeJoin.round
  ..strokeCap = StrokeCap.round;

Paint fill(Color c) => Paint()..color = c;

/// A colour's one shade tone (the light is top left, so it falls bottom
/// right) and its one lit tone.
Color shadeOf(Color c) => c == cream ? creamShade : Color.lerp(c, inkColor, 0.3)!;
Color litOf(Color c) => Color.lerp(c, Colors.white, 0.4)!;

/// Flat fill and the ink round it.
void shape(Canvas canvas, Path p, Color color, [double width = line]) {
  canvas.drawPath(p, fill(color));
  canvas.drawPath(p, ink(width));
}

/// Fill, a crescent of shade on the side away from the light, the ink.
void cel(Canvas canvas, Path p, Color color, {double width = line, double depth = 2.6, Color? shade}) {
  canvas.drawPath(p, fill(shade ?? shadeOf(color)));
  canvas.save();
  canvas.clipPath(p);
  canvas.drawPath(p.shift(Offset(-depth, -depth * 0.8)), fill(color));
  canvas.restore();
  if (width > 0) canvas.drawPath(p, ink(width));
}

/// The one highlight: a short cream bean on the lit side.
void glint(Canvas canvas, Offset a, Offset b, [double width = 2]) =>
    canvas.drawLine(a, b, ink(width, cream.withValues(alpha: 0.8)));

/// The one grounding device: a flat contact shadow under the hero.
void ground(Canvas canvas, Offset c, double rx, [double ry = 3]) => canvas.drawOval(
  Rect.fromCenter(center: c, width: rx * 2, height: ry * 2),
  fill(inkColor.withValues(alpha: 0.24)),
);

/// Runs [draw] moved to [o] and turned by [angle].
void at(Canvas canvas, Offset o, double angle, VoidCallback draw, {double scaleX = 1, double scaleY = 1}) {
  canvas.save();
  canvas.translate(o.dx, o.dy);
  if (angle != 0) canvas.rotate(angle);
  if (scaleX != 1 || scaleY != 1) canvas.scale(scaleX, scaleY);
  draw();
  canvas.restore();
}

Path oval(Offset c, double rx, double ry) =>
    Path()..addOval(Rect.fromCenter(center: c, width: rx * 2, height: ry * 2));

Path rrect(Offset c, double w, double h, double r) => Path()
  ..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: w, height: h), Radius.circular(r)));

/// The family's eyes, on anything alive: two tall ink ovals with one
/// glint each, like Duel's ghost. [look] shifts them (a glance); [lid]
/// (0..1) lowers a flat lid.
void eyes(
  Canvas canvas,
  Offset c, {
  double gap = 9,
  double size = 1,
  Offset look = Offset.zero,
  double lid = 0,
}) {
  final w = 4.6 * size, h = 6.6 * size;
  for (final dx in [-gap / 2, gap / 2]) {
    eye(canvas, c + Offset(dx, 0) + look, w: w, h: h, lid: lid);
  }
}

void eye(Canvas canvas, Offset c, {double w = 4.6, double h = 6.6, double lid = 0}) {
  final r = Rect.fromCenter(center: c, width: w, height: h);
  canvas.save();
  if (lid > 0) canvas.clipRect(Rect.fromLTRB(r.left - 1, r.top + h * lid, r.right + 1, r.bottom + 1));
  canvas.drawOval(r, fill(inkColor));
  canvas.drawCircle(c + Offset(-w * 0.16, -h * 0.2 + h * lid * 0.5), w * 0.2, fill(cream));
  canvas.restore();
  if (lid > 0) {
    canvas.drawLine(Offset(r.left - 0.8, r.top + h * lid), Offset(r.right + 0.8, r.top + h * lid), ink(thin));
  }
}

/// The family's sparkle: a four-point star, cream, inked.
void sparkle(Canvas canvas, Offset c, double r) {
  final k = r * 0.16;
  final p = Path()
    ..moveTo(c.dx, c.dy - r)
    ..quadraticBezierTo(c.dx + k, c.dy - k, c.dx + r, c.dy)
    ..quadraticBezierTo(c.dx + k, c.dy + k, c.dx, c.dy + r)
    ..quadraticBezierTo(c.dx - k, c.dy + k, c.dx - r, c.dy)
    ..quadraticBezierTo(c.dx - k, c.dy - k, c.dx, c.dy - r)
    ..close();
  shape(canvas, p, cream, thin);
}

/// A drop (sweat, water): cream, inked, falling along [angle].
void drop(Canvas canvas, Offset c, double r, [double angle = 0, Color color = cream]) =>
    at(canvas, c, angle, () {
      final p = Path()
        ..moveTo(0, -r * 1.7)
        ..cubicTo(r * 0.3, -r * 0.8, r, -r * 0.3, r, r * 0.2)
        ..arcToPoint(Offset(-r, r * 0.2), radius: Radius.circular(r))
        ..cubicTo(-r, -r * 0.3, -r * 0.3, -r * 0.8, 0, -r * 1.7)
        ..close();
      shape(canvas, p, color, thin);
    });

// --- Card pips ---------------------------------------------------------------

Path heart(Offset c, double r) =>
    (Path()
          ..moveTo(0, r * 0.95)
          ..cubicTo(-r * 1.5, -r * 0.1, -r * 0.75, -r * 1.2, 0, -r * 0.4)
          ..cubicTo(r * 0.75, -r * 1.2, r * 1.5, -r * 0.1, 0, r * 0.95)
          ..close())
        .shift(c);

Path diamond(Offset c, double r) =>
    (Path()
          ..moveTo(0, -r)
          ..lineTo(r * 0.74, 0)
          ..lineTo(0, r)
          ..lineTo(-r * 0.74, 0)
          ..close())
        .shift(c);

Path spade(Offset c, double r) =>
    (Path()
          ..moveTo(0, -r)
          ..cubicTo(r * 0.3, -r * 0.5, r * 1.1, -r * 0.1, r * 0.95, r * 0.4)
          ..cubicTo(r * 0.85, r * 0.9, r * 0.2, r * 0.75, 0, r * 0.35)
          ..cubicTo(-r * 0.2, r * 0.75, -r * 0.85, r * 0.9, -r * 0.95, r * 0.4)
          ..cubicTo(-r * 1.1, -r * 0.1, -r * 0.3, -r * 0.5, 0, -r)
          ..close()
          ..moveTo(0, r * 0.2)
          ..lineTo(-r * 0.42, r * 1.05)
          ..lineTo(r * 0.42, r * 1.05)
          ..close())
        .shift(c);

/// A card's outline, centred on the origin.
Path cardPath(double w, double h, [double r = 3]) => rrect(Offset.zero, w, h, r);

/// A card face down, centred on the origin: a cream edge, a coloured back.
void cardBack(Canvas canvas, double w, double h, Color color, {double r = 3}) {
  cel(canvas, cardPath(w, h, r), cream, depth: 1.6);
  canvas.drawPath(rrect(Offset.zero, w - 5.2, h - 5.2, r * 0.5), fill(color));
  canvas.drawPath(diamond(Offset.zero, w * 0.2), fill(cream));
}

/// Fredoka, centred on [c]; with [outline] > 0 inked round first.
void word(
  Canvas canvas,
  String s,
  Offset c,
  double size,
  Color color, {
  double outline = 0,
  Color outlineColor = inkColor,
  Offset block = Offset.zero,
}) {
  TextPainter tp(TextStyle style) => TextPainter(
    text: TextSpan(text: s, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  final base = Toon.text(size, weight: FontWeight.w700);
  final face = tp(base.copyWith(color: color));
  final o = c - Offset(face.width / 2, face.height / 2);
  if (outline > 0) {
    final edge = tp(base.copyWith(foreground: ink(outline * 2, outlineColor)));
    if (block != Offset.zero) {
      // A chunky side: the outline again, down and right.
      for (var t = 0.25; t <= 1.0; t += 0.25) {
        edge.paint(canvas, o + block * t);
      }
    }
    edge.paint(canvas, o);
  }
  face.paint(canvas, o);
}

/// A die's pips for [n], on a face [size] wide centred on the origin.
List<Offset> pips(int n, double size) {
  final d = size * 0.27;
  return [
    if (n.isOdd) Offset.zero,
    if (n >= 2) ...[Offset(-d, -d), Offset(d, d)],
    if (n >= 4) ...[Offset(d, -d), Offset(-d, d)],
    if (n == 6) ...[Offset(-d, 0), Offset(d, 0)],
  ];
}

/// The icon's widget: one painter on its own layer.
Widget icon(void Function(Canvas canvas) draw) => RepaintBoundary(
  child: CustomPaint(size: const Size(iconW, iconH), painter: _Icon(draw)),
);

class _Icon extends CustomPainter {
  _Icon(this.draw);
  final void Function(Canvas canvas) draw;

  @override
  void paint(Canvas canvas, Size size) => draw(canvas);

  @override
  bool shouldRepaint(_Icon old) => false;
}

/// Degrees to radians.
double deg(double d) => d * pi / 180;

/// One piece of a die-cut silhouette: a closed shape, or an open line
/// [stroke] wide.
class Cut {
  const Cut(this.path, [this.stroke]);
  final Path path;
  final double? stroke;
}

/// Direction B's sticker: a cream border round the whole silhouette and a
/// hard drop shadow under it (Duel's buttons and panels do the same).
void dieCut(Canvas canvas, List<Cut> parts, {double halo = 2.4, double dropBy = 3}) {
  void pass(Color color, Offset by) {
    for (final p in parts) {
      final path = by == Offset.zero ? p.path : p.path.shift(by);
      if (p.stroke == null) canvas.drawPath(path, fill(color));
      canvas.drawPath(path, ink((p.stroke ?? line) + halo * 2, color));
    }
  }

  pass(inkColor, Offset(0, dropBy));
  pass(cream, Offset.zero);
}

/// [p] turned by [angle] and moved to [o] (for building a silhouette).
Path placed(Path p, Offset o, [double angle = 0]) {
  final m = Matrix4.identity()
    ..translateByDouble(o.dx, o.dy, 0, 1)
    ..rotateZ(angle);
  return p.transform(m.storage);
}
