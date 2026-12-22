// The game icons' drawing kit, and their design language on one page.
// (The pictures themselves: `tile_art.dart`.)
//
// THE IDEA. One hero: the game's own object, alive, caught in the moment
// that is the game's twist; a joke you can say in a sentence ("the cup
// whistles and hides a die"). Never the cards you'd hold, never the table.
//
// CANVAS. 72 x 64 (home's panels are nearly square; the picture is fitted
// into them, so a squarer canvas shows bigger). Fills stay 2 inside the
// edge. The hero fills the height; a sparkle, a drop or one prop may sit
// beside it. Ground line at y = 60.
// BUDGET. One hero, at most one prop, at most two small accents; about a
// dozen inked shapes. A card shows one pip or one number, a die four pips
// at most, a chip its six inserts. Letters only when the number is the
// game (21, 8), in Fredoka Bold.
// INK. Toon.inkLight, [line] round the outside of everything, [thin]
// allowed inside a shape (a seam, a mouth, a ring); round caps and joins.
// Nothing thinner. Never scale a drawing with the canvas (the ink would
// scale too): build it at its size. No bare ink marks on the panel (the
// dark panel swallows them): anything floating is a cream shape with ink
// round it, or an ink line laid over a cream one ([keyed]).
// CORNERS. Nothing sharp but pips, flames and the sparkle: cards 3 to 4,
// dice a quarter of a side.
// LIGHT. From the top left, always. Each mass: a flat fill, one crescent of
// shade bottom right ([cel]: the colour 30% toward ink, cut by shifting the
// shape up and left), one cream highlight bean on the biggest mass's top
// left ([glint]). No gradients, no blur.
// GROUND. One flat contact shadow, ink at 24%, under the hero ([ground]);
// smaller and apart when the hero floats.
// COLOUR. Cream, ink and one accent from Toon that stands off the tile's
// colour, with its shade. Card pips (Toon.red, ink) and wood don't count.
// The hero's big mass is cream or the accent, never dark and never the
// tile's own colour: it has to read on the light panel, the dark panel
// (dark mode), the bare tile colour (the small chips) and the coin toss's
// gold.
// CAMERA. Straight on, at eye level; a lean of up to 0.3 rad is the
// emotion.
// THE FAMILY'S MARKS. The eyes on whatever is alive ([eyes]): two tall ink
// ovals with a cream glint, the Duel ghost's and Captain Boo's. Lids, a
// glance, a wink and the mouth do the acting, a different feeling in every
// icon; no brows, no limbs; one character an icon. And one four-point
// [sparkle].
// CHECK. It reads at 27 x 24 ("Jump back in") by its outline and two
// colours.
// COST. One painter an icon on its own layer ([icon]), shouldRepaint false,
// no saveLayer, no blur, nothing that moves; clipPath only to cut shade.
import 'dart:math';

import 'package:flutter/material.dart';

import '../core/theme/toon.dart';

const iconW = 72.0, iconH = 64.0;

/// The one ink weight (every outside edge), and the thinner line allowed
/// inside a shape (a seam, a mouth, a pip's ring).
const line = 2.3, thin = 1.5;

const inkColor = Toon.inkLight;
const cream = Toon.cardFace;

/// Cream in shade (a card's lower edge, a die's side).
const creamShade = Color(0xFFE4D8BF);

/// Light oak: wood bright enough to carry a face.
const oak = Color(0xFFE6B273);

/// The family's yellow, a step lighter than Toon.yellow with an amber
/// shade: Toon.yellow is the coin toss's gold and Goofspiel's tile, and a
/// hero painted in it sinks into both.
const sun = Color(0xFFFFDE6A);
const _amber = Color(0xFFF0A22A);

Paint ink([double width = line, Color color = inkColor]) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeJoin = StrokeJoin.round
  ..strokeCap = StrokeCap.round;

Paint fill(Color c) => Paint()..color = c;

/// A colour's one shade tone (the light is top left, so it falls bottom
/// right) and its one lit tone.
Color shadeOf(Color c) => switch (c) {
  cream => creamShade,
  sun => _amber,
  _ => Color.lerp(c, inkColor, 0.3)!,
};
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
void glint(Canvas canvas, Offset a, Offset b, [double width = 2]) {
  canvas.drawLine(a, b, ink(width, cream.withValues(alpha: 0.8)));
}

/// What the hero stands on: one flat contact shadow.
void ground(Canvas canvas, Offset c, double rx, [double ry = 2.8]) {
  canvas.drawOval(
    Rect.fromCenter(center: c, width: rx * 2, height: ry * 2),
    Paint()..color = inkColor.withValues(alpha: 0.24),
  );
}

/// An ink line that reads on any panel: cream under it.
void keyed(Canvas canvas, Path p, [double width = line]) {
  canvas.drawPath(p, ink(width + 2.4, cream));
  canvas.drawPath(p, ink(width));
}

/// Runs [draw] moved to [o] and turned by [angle].
void at(Canvas canvas, Offset o, double angle, VoidCallback draw) {
  canvas.save();
  canvas.translate(o.dx, o.dy);
  if (angle != 0) canvas.rotate(angle);
  draw();
  canvas.restore();
}

Path oval(Offset c, double rx, double ry) =>
    Path()..addOval(Rect.fromCenter(center: c, width: rx * 2, height: ry * 2));

Path rrect(Offset c, double w, double h, double r) => Path()
  ..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: w, height: h), Radius.circular(r)));

/// A closed shape through [points].
Path poly(List<Offset> points) => Path()..addPolygon(points, true);

/// The family's eyes, on anything alive: two tall ink ovals with one
/// glint each, like Duel's ghost. [look] shifts them (a glance); [lid]
/// (0..1) lowers a flat lid; [size] scales them.
void eyes(
  Canvas canvas,
  Offset c, {
  double gap = 10,
  double size = 1,
  Offset look = Offset.zero,
  double lid = 0,
}) {
  for (final dx in [-gap / 2, gap / 2]) {
    eye(canvas, c + Offset(dx, 0) + look, size: size, lid: lid);
  }
}

void eye(Canvas canvas, Offset c, {double size = 1, double lid = 0}) {
  final w = 5.0 * size, h = 7.2 * size;
  final r = Rect.fromCenter(center: c, width: w, height: h);
  canvas.save();
  if (lid > 0) canvas.clipRect(Rect.fromLTRB(r.left - 1, r.top + h * lid, r.right + 1, r.bottom + 1));
  canvas.drawOval(r, fill(inkColor));
  canvas.drawCircle(c + Offset(-w * 0.16, -h * 0.2 + h * lid * 0.5), w * 0.2, fill(cream));
  canvas.restore();
  if (lid > 0) {
    canvas.drawLine(Offset(r.left - 0.9, r.top + h * lid), Offset(r.right + 0.9, r.top + h * lid), ink(thin));
  }
}

/// An eye shut in a smile (a wink, a laugh): an arch.
void eyeShut(Canvas canvas, Offset c, {double size = 1}) {
  final w = 3.2 * size;
  canvas.drawPath(
    Path()
      ..moveTo(c.dx - w, c.dy + w * 0.5)
      ..quadraticBezierTo(c.dx, c.dy - w * 1.1, c.dx + w, c.dy + w * 0.5),
    ink(thin + 0.4),
  );
}

/// A smile: a curve [w] wide that dips by [dip] (negative: a frown).
void smile(Canvas canvas, Offset c, double w, [double dip = 2.4]) => canvas.drawPath(
  Path()
    ..moveTo(c.dx - w / 2, c.dy)
    ..quadraticBezierTo(c.dx, c.dy + dip * 2, c.dx + w / 2, c.dy),
  ink(thin + 0.3),
);

/// A mouth open in a grin: flat on top, round below, a tongue in it.
void grin(Canvas canvas, Offset c, double w, double h, {bool tongue = true, bool teeth = false}) {
  final p = Path()
    ..moveTo(c.dx - w / 2, c.dy)
    ..lineTo(c.dx + w / 2, c.dy)
    ..cubicTo(c.dx + w / 2, c.dy + h * 1.3, c.dx - w / 2, c.dy + h * 1.3, c.dx - w / 2, c.dy)
    ..close();
  canvas.drawPath(p, fill(inkColor));
  canvas.save();
  canvas.clipPath(p);
  if (tongue) {
    canvas.drawOval(
      Rect.fromCenter(center: c + Offset(0, h * 1.05), width: w * 0.7, height: h),
      fill(Toon.red),
    );
  }
  if (teeth) canvas.drawRect(Rect.fromLTRB(c.dx - w / 2, c.dy, c.dx + w / 2, c.dy + h * 0.32), fill(cream));
  canvas.restore();
  canvas.drawPath(p, ink(thin));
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

/// A bubble.
void bubble(Canvas canvas, Offset c, double r) {
  canvas.drawCircle(c, r, fill(cream));
  canvas.drawCircle(c, r, ink(thin));
}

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

Path club(Offset c, double r) =>
    (Path()
          ..addOval(Rect.fromCircle(center: Offset(0, -r * 0.5), radius: r * 0.46))
          ..addOval(Rect.fromCircle(center: Offset(-r * 0.5, r * 0.22), radius: r * 0.46))
          ..addOval(Rect.fromCircle(center: Offset(r * 0.5, r * 0.22), radius: r * 0.46))
          ..addPolygon([Offset.zero, Offset(-r * 0.36, r * 1.05), Offset(r * 0.36, r * 1.05)], true))
        .shift(c);

/// A card's outline, centred on the origin.
Path cardPath(double w, double h, [double r = 3.4]) => rrect(Offset.zero, w, h, r);

/// A card face down, centred on the origin: a cream edge, a coloured back.
void cardBack(Canvas canvas, double w, double h, Color color, {double r = 3.4}) {
  cel(canvas, cardPath(w, h, r), cream, depth: 1.6);
  canvas.drawPath(rrect(Offset.zero, w - 5.4, h - 5.4, r * 0.5), fill(color));
  canvas.drawPath(diamond(Offset.zero, w * 0.2), fill(cream));
}

/// Fredoka, centred on [c]; with [outline] > 0 inked round first.
void word(Canvas canvas, String s, Offset c, double size, Color color, {double outline = 0}) {
  TextPainter tp(TextStyle style) => TextPainter(
    text: TextSpan(text: s, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  final base = Toon.text(size, weight: FontWeight.w700);
  final face = tp(base.copyWith(color: color));
  final o = c - Offset(face.width / 2, face.height / 2);
  if (outline > 0) tp(base.copyWith(foreground: ink(outline * 2))).paint(canvas, o);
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

/// A poker chip face on: its six inserts, its ring. (The face goes inside
/// [r] - 6.6.)
void chip(Canvas canvas, Offset c, double r, Color color) {
  final disc = oval(c, r, r);
  cel(canvas, disc, color, width: 0);
  final insert = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 6.4
    ..color = cream;
  for (var i = 0; i < 6; i++) {
    canvas.drawArc(Rect.fromCircle(center: c, radius: r - 3.2), deg(i * 60 + 20), deg(24), false, insert);
  }
  canvas.drawCircle(c, r - 6.6, ink(thin));
  canvas.drawPath(disc, ink());
  glint(canvas, c + Offset(-r * 0.56, -r * 0.27), c + Offset(-r * 0.42, -r * 0.5));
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
