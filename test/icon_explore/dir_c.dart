// Direction C, "Little stages": every icon is the same small round table
// seen from a little above, and on it the game's best moment, mid-move.
import 'package:duel/core/theme/toon.dart';
import 'package:flutter/material.dart';

import 'kit.dart';

final icons = <Widget Function()>[
  () => icon(holdem),
  () => icon(goFish),
  () => icon(liars),
  () => icon(blackjack),
];

const _maroon = Color(0xFF8A3A34);

/// How far the camera's tilt squashes things lying flat.
const _flat = 0.4;

/// The stage: a round table top and its edge, the same in every icon.
void stage(Canvas canvas, Color top, Color edge) {
  const c = Offset(42, 44.5);
  const rx = 39.0, ry = 12.5, h = 4.6;
  final wall = Path()
    ..moveTo(c.dx - rx, c.dy)
    ..lineTo(c.dx - rx, c.dy + h)
    ..arcToPoint(Offset(c.dx + rx, c.dy + h), radius: const Radius.elliptical(rx, ry), clockwise: false)
    ..lineTo(c.dx + rx, c.dy)
    ..close();
  cel(canvas, wall, edge, depth: 0);
  canvas.drawPath(wall, ink());
  shape(canvas, oval(c, rx, ry), top);
}

/// A shadow lying on the stage.
void _cast(Canvas canvas, Offset c, double rx) => ground(canvas, c, rx, rx * 0.3);

/// [p] lying flat on the stage at [o], turned by [angle].
Path _lying(Path p, Offset o, double angle) {
  final m = Matrix4.identity()
    ..translateByDouble(o.dx, o.dy, 0, 1)
    ..scaleByDouble(1, _flat + 0.1, 1, 1)
    ..rotateZ(angle);
  return p.transform(m.storage);
}

void _cardLying(Canvas canvas, Offset o, double angle) {
  shape(canvas, _lying(cardPath(19, 26, 3.4), o, angle), cream);
  canvas.drawPath(_lying(rrect(Offset.zero, 13, 20, 1.6), o, angle), fill(Toon.red));
}

/// A chip from the side and a little above.
void _chip(Canvas canvas, Offset c, [double angle = 0]) => at(canvas, c, angle, () {
  const rx = 11.0, ry = 4.0, h = 4.4;
  final wall = Path()
    ..moveTo(-rx, 0)
    ..lineTo(-rx, h)
    ..arcToPoint(const Offset(rx, h), radius: const Radius.elliptical(rx, ry), clockwise: false)
    ..lineTo(rx, 0)
    ..close();
  canvas.drawPath(wall, fill(shadeOf(Toon.red)));
  canvas.save();
  canvas.clipPath(wall);
  for (final x in [-5.0, 5.0]) {
    canvas.drawRect(Rect.fromCenter(center: Offset(x, 6), width: 3.6, height: 9), fill(cream));
  }
  canvas.restore();
  canvas.drawPath(wall, ink());
  shape(canvas, oval(Offset.zero, rx, ry), Toon.red);
  canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: rx, height: ry), fill(cream));
});

/// Hold'em: all in. The whole stack goes over.
void holdem(Canvas canvas) {
  stage(canvas, Toon.feltClassic, Toon.woodBrown);
  _cardLying(canvas, const Offset(15, 42.5), -0.5);
  _cardLying(canvas, const Offset(26, 46.5), 0.25);
  _cast(canvas, const Offset(54, 50.5), 17);
  for (final (o, a) in [
    (const Offset(45, 47), 0.0),
    (const Offset(45, 42.6), 0.0),
    (const Offset(46, 38.2), 0.05),
    (const Offset(49, 33.4), 0.2),
    (const Offset(55, 27.6), 0.46),
  ]) {
    _chip(canvas, o, a);
  }
  _chip(canvas, const Offset(68.5, 24), 0.95);
}

/// Go Fish: the card comes up out of the pond, and something follows it.
void goFish(Canvas canvas) {
  const water = Color(0xFF2E78E0);
  stage(canvas, water, shadeOf(water));
  final ripple = ink(1.8, litOf(water));
  canvas.drawOval(Rect.fromCenter(center: const Offset(24, 45), width: 26, height: 8.6), ripple);
  canvas.drawOval(Rect.fromCenter(center: const Offset(24, 45), width: 13, height: 4.2), ripple);
  // The line, the hook, the catch.
  canvas.drawLine(const Offset(24, -3), const Offset(24, 8), ink(3.6));
  canvas.drawLine(const Offset(24, -3), const Offset(24, 8), ink(1.2, cream));
  at(canvas, const Offset(24, 22), 0.14, () {
    cel(canvas, cardPath(18, 25, 3.2), cream, depth: 1.6);
    canvas.drawPath(diamond(const Offset(0, 1.5), 6.2), fill(Toon.red));
  });
  canvas.drawPath(
    Path()
      ..moveTo(24, 5)
      ..lineTo(24, 13.5)
      ..quadraticBezierTo(24, 17.5, 20.5, 17)
      ..quadraticBezierTo(18, 16.5, 18.5, 13.5),
    ink(2.2),
  );
  drop(canvas, const Offset(19.5, 40), 1.7, 0, litOf(water));
  drop(canvas, const Offset(29, 41.5), 1.4, 0, litOf(water));
  // The fish, leaping after it.
  final m = Matrix4.identity()
    ..translateByDouble(57, 27, 0, 1)
    ..rotateZ(0.95)
    ..scaleByDouble(0.74, 0.6, 1, 1);
  Path f(Path p) => p.transform(m.storage);
  Offset g(Offset o) => MatrixUtils.transformPoint(m, o);
  final tail = f(
    Path()
      ..moveTo(13, 0)
      ..cubicTo(19, -5, 23, -12, 30, -14)
      ..cubicTo(27, -5, 27, 6, 30, 15)
      ..cubicTo(23, 12, 19, 6, 13, 0)
      ..close(),
  );
  final fin = f(
    Path()
      ..moveTo(-8, -15)
      ..quadraticBezierTo(2, -27, 11, -17)
      ..lineTo(8, -10)
      ..close(),
  );
  final body = f(
    Path()
      ..moveTo(-24, 1)
      ..cubicTo(-22, -13, -5, -19, 5, -14.5)
      ..cubicTo(11, -12, 15.5, -6, 16.5, 0)
      ..cubicTo(15.5, 6, 11, 12, 4, 15)
      ..cubicTo(-6, 19, -22, 14, -24, 1)
      ..close(),
  );
  cel(canvas, tail, shadeOf(Toon.orange), depth: 1.6);
  cel(canvas, fin, shadeOf(Toon.orange), depth: 1.6);
  canvas.drawPath(body, fill(shadeOf(Toon.orange)));
  canvas.save();
  canvas.clipPath(body);
  canvas.drawPath(body.shift(const Offset(-2.2, -2)), fill(Toon.orange));
  canvas.drawPath(f(oval(const Offset(-10, 15), 17, 7.5)), fill(cream));
  canvas.restore();
  canvas.drawPath(body, ink());
  canvas.drawCircle(g(const Offset(-12, -4)), 2.6, fill(inkColor));
  canvas.drawCircle(g(const Offset(-12, -4)) + const Offset(-0.7, -0.8), 0.8, fill(cream));
  canvas.drawCircle(g(const Offset(-21.5, 4)), 2.1, fill(inkColor));
  // Where it left the water.
  canvas.drawOval(Rect.fromCenter(center: const Offset(66, 47), width: 20, height: 6.6), ripple);
  drop(canvas, const Offset(76, 36), 1.7, 0.5, litOf(water));
  drop(canvas, const Offset(55, 42.5), 1.4, -0.3, litOf(water));
}

/// Liar's Dice: the cup says six. The cup has a one.
void liars(Canvas canvas) {
  const table = Color(0xFFA5503F);
  stage(canvas, table, shadeOf(shadeOf(table)));
  _cast(canvas, const Offset(40, 51), 21);
  const pivot = Offset(19, 52);
  // The cup's mouth, tipped up toward us.
  at(canvas, pivot, -0.5, () => shape(canvas, oval(const Offset(18, -1), 18.5, 5.6), shadeOf(_maroon)));
  // The die under it: a one.
  const d = Offset(43, 49);
  shape(
    canvas,
    Path()
      ..moveTo(d.dx + 6.5, d.dy - 5.5)
      ..lineTo(d.dx + 10, d.dy - 9.5)
      ..lineTo(d.dx + 10, d.dy + 1.5)
      ..lineTo(d.dx + 6.5, d.dy + 5.5)
      ..close(),
    creamShade,
  );
  shape(
    canvas,
    Path()
      ..moveTo(d.dx - 6.5, d.dy - 5.5)
      ..lineTo(d.dx - 3, d.dy - 9.5)
      ..lineTo(d.dx + 10, d.dy - 9.5)
      ..lineTo(d.dx + 6.5, d.dy - 5.5)
      ..close(),
    cream,
  );
  shape(canvas, rrect(d, 13, 11, 1.6), cream);
  canvas.drawOval(
    Rect.fromCenter(center: d + const Offset(1.7, -7.5), width: 4, height: 2.2),
    fill(Toon.red),
  );
  canvas.drawCircle(d + const Offset(-3, -2.5), 1.4, fill(inkColor));
  canvas.drawCircle(d + const Offset(3, 2.5), 1.4, fill(inkColor));
  // The cup.
  at(canvas, pivot, -0.5, () {
    final body = Path()
      ..moveTo(2, -4)
      ..lineTo(6.5, -31)
      ..quadraticBezierTo(7.2, -36, 12.5, -36)
      ..lineTo(23.5, -36)
      ..quadraticBezierTo(28.8, -36, 29.5, -31)
      ..lineTo(34, -4)
      ..close();
    canvas.drawPath(body, fill(shadeOf(Toon.yellow)));
    canvas.save();
    canvas.clipPath(body);
    canvas.drawPath(body.shift(const Offset(-3, -1)), fill(Toon.yellow));
    canvas.drawRect(const Rect.fromLTRB(0, -31.5, 40, -27), fill(_maroon));
    canvas.restore();
    canvas.drawPath(body, ink());
    cel(canvas, rrect(const Offset(18, -4), 38, 6.4, 3.2), Toon.yellow, depth: 1.4);
    glint(canvas, const Offset(9.5, -22), const Offset(8, -12));
  });
  // What it claims.
  final bubble = Path.combine(
    PathOperation.union,
    Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(55, 4, 79, 25), const Radius.circular(6))),
    Path()
      ..moveTo(58.5, 20)
      ..lineTo(55, 32)
      ..lineTo(67, 22)
      ..close(),
  );
  canvas.drawPath(bubble, ink(line * 2));
  canvas.drawPath(bubble, fill(cream));
  for (final p in pips(6, 21)) {
    canvas.drawCircle(const Offset(67, 14.5) + Offset(p.dx * 1.05, p.dy), 1.8, fill(inkColor));
  }
}

/// Blackjack: 21, and the 1 is already going.
void blackjack(Canvas canvas) {
  stage(canvas, Toon.feltClassic, Toon.woodBrown);
  _cast(canvas, const Offset(30, 47), 12);
  _cast(canvas, const Offset(62, 49), 8);
  word(canvas, '2', const Offset(27, 24.5), 40, Toon.yellow, outline: 1.5, block: const Offset(2.6, 2.2));
  at(
    canvas,
    const Offset(66.5, 27.5),
    0.42,
    () => word(canvas, '1', Offset.zero, 40, Toon.yellow, outline: 1.5, block: const Offset(2.9, 0.9)),
  );
}
