// Direction B, "Die-cut emblems": two things from the game welded into
// one bold shape, cut out like a sticker. Front on, flat, no faces.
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

/// Hold'em: two aces kept under the hat.
void holdem(Canvas canvas) {
  final crown = Path()
    ..moveTo(25, 44)
    ..lineTo(28.5, 20)
    ..quadraticBezierTo(29.5, 10.5, 37, 13)
    ..quadraticBezierTo(42, 16, 47, 13)
    ..quadraticBezierTo(54.5, 10.5, 55.5, 20)
    ..lineTo(59, 44)
    ..close();
  final brim = Path()
    ..moveTo(6, 35)
    ..cubicTo(18, 57, 66, 57, 78, 35)
    ..cubicTo(64, 46.5, 20, 46.5, 6, 35)
    ..close();
  final left = placed(cardPath(19, 27, 3.4), const Offset(24, 25), -0.36);
  final right = placed(cardPath(19, 27, 3.4), const Offset(60, 25), 0.36);
  dieCut(canvas, [Cut(left), Cut(right), Cut(crown), Cut(brim)]);
  // The aces.
  cel(canvas, left, cream, depth: 1.6);
  cel(canvas, right, cream, depth: 1.6);
  at(
    canvas,
    const Offset(24, 25),
    -0.36,
    () => canvas.drawPath(spade(const Offset(-3.5, -6.5), 4.2), fill(inkColor)),
  );
  at(
    canvas,
    const Offset(60, 25),
    0.36,
    () => canvas.drawPath(heart(const Offset(3.5, -6.5), 4.2), fill(Toon.red)),
  );
  // The hat over them.
  canvas.drawPath(crown, fill(shadeOf(Toon.yellow)));
  canvas.save();
  canvas.clipPath(crown);
  canvas.drawPath(crown.shift(const Offset(-3, -2)), fill(Toon.yellow));
  canvas.drawRect(const Rect.fromLTRB(20, 31, 64, 39), fill(Toon.red));
  canvas.restore();
  canvas.drawPath(crown, ink());
  glint(canvas, const Offset(33, 19), const Offset(32, 26));
  cel(canvas, brim, Toon.yellow, depth: 2);
  // A chip on the band.
  canvas.drawCircle(const Offset(42, 35.5), 5.2, fill(cream));
  canvas.drawCircle(const Offset(42, 35.5), 5.2, ink(thin));
  canvas.drawCircle(const Offset(42, 35.5), 2.2, fill(Toon.red));
}

/// Go Fish: the card is the fish.
void goFish(Canvas canvas) {
  const turn = -0.13;
  Path t(Path p) => placed(p.shift(const Offset(-41, -37)), const Offset(42, 37), turn);
  final body = t(rrect(const Offset(40, 37), 41, 28, 6.5));
  final tail = t(
    Path()
      ..moveTo(57, 33)
      ..quadraticBezierTo(69, 30, 79, 16)
      ..quadraticBezierTo(71.5, 37, 79, 58)
      ..quadraticBezierTo(69, 44, 57, 41)
      ..close(),
  );
  final fin = t(
    Path()
      ..moveTo(30, 25)
      ..cubicTo(32, 13, 43, 8, 55, 11)
      ..quadraticBezierTo(50, 18, 53, 25)
      ..close(),
  );
  final under = t(
    Path()
      ..moveTo(36, 49)
      ..quadraticBezierTo(40, 59, 50, 59)
      ..quadraticBezierTo(47, 54, 48, 49)
      ..close(),
  );
  final hook = Path()
    ..moveTo(8, -3)
    ..lineTo(8, 19)
    ..quadraticBezierTo(8, 27, 14, 26.5)
    ..quadraticBezierTo(18.5, 26, 18, 20.5);
  dieCut(canvas, [Cut(tail), Cut(fin), Cut(under), Cut(body), Cut(hook, line)]);
  cel(canvas, tail, Toon.orange, depth: 2);
  cel(canvas, fin, Toon.orange, depth: 2);
  cel(canvas, under, Toon.orange, depth: 2);
  cel(canvas, body, cream, depth: 2.2);
  at(canvas, const Offset(42, 37), turn, () {
    // Three diamonds: its pips, its scales.
    for (final x in [-5.0, 4.0, 13.0]) {
      canvas.drawPath(diamond(Offset(x, 0), 5.4), fill(Toon.red));
    }
    canvas.drawCircle(const Offset(-14.5, -4.5), 2.9, fill(inkColor));
    canvas.drawLine(const Offset(-21.5, 4.5), const Offset(-17, 4.5), ink(thin + 0.3));
  });
  canvas.drawPath(hook, ink());
}

/// Liar's Dice: a die whose nose has grown, under the cup for a hat.
void liars(Canvas canvas) {
  final die = rrect(const Offset(29, 39.5), 34, 34, 7.5);
  final nose = Path()
    ..moveTo(29, 35)
    ..lineTo(71, 29.5)
    ..quadraticBezierTo(77.5, 30, 77, 34.5)
    ..quadraticBezierTo(76.5, 38.5, 72, 38.7)
    ..lineTo(29, 44)
    ..close();
  final cup = placed(
    Path()
      ..moveTo(-12, 6)
      ..lineTo(-8.5, -9)
      ..quadraticBezierTo(-8, -12.5, -4.5, -12.5)
      ..lineTo(4.5, -12.5)
      ..quadraticBezierTo(8, -12.5, 8.5, -9)
      ..lineTo(12, 6)
      ..close(),
    const Offset(22, 17.5),
    -0.3,
  );
  final rim = placed(rrect(const Offset(0, 6.5), 29, 5.6, 2.8), const Offset(22, 17.5), -0.3);
  dieCut(canvas, [Cut(die), Cut(nose), Cut(cup), Cut(rim)]);
  cel(canvas, die, cream, depth: 2.4);
  for (final p in pips(4, 34)) {
    canvas.drawCircle(const Offset(29, 39.5) + p, 2.8, fill(inkColor));
  }
  // The nose, out of the middle pip.
  cel(canvas, nose, Toon.yellow, depth: 2);
  canvas.drawCircle(const Offset(29.5, 39.5), 4.6, fill(Toon.yellow));
  canvas.drawArc(
    Rect.fromCircle(center: const Offset(29.5, 39.5), radius: 4.6),
    deg(75),
    deg(210),
    false,
    ink(),
  );
  canvas.drawLine(const Offset(54, 33.2), const Offset(54.6, 39.6), ink(thin));
  canvas.drawLine(const Offset(63, 32), const Offset(63.5, 38.2), ink(thin));
  // The cup.
  canvas.drawPath(cup, fill(shadeOf(_maroon)));
  canvas.save();
  canvas.clipPath(cup);
  canvas.drawPath(cup.shift(const Offset(-2.4, -1.6)), fill(_maroon));
  canvas.restore();
  canvas.drawPath(cup, ink());
  cel(canvas, rim, Toon.yellow, depth: 1.4);
}

/// Blackjack: the table is a dial, and the needle sits on 21.
void blackjack(Canvas canvas) {
  const hub = Offset(42, 49);
  Path half(double r) => Path()
    ..moveTo(hub.dx - r, hub.dy)
    ..arcToPoint(Offset(hub.dx + r, hub.dy), radius: Radius.circular(r))
    ..close();
  final rail = half(34);
  final base = rrect(const Offset(42, 51.5), 74, 7.5, 3.6);
  dieCut(canvas, [Cut(rail), Cut(base)]);
  cel(canvas, rail, Toon.woodBrown, depth: 2);
  canvas.drawPath(half(28.5), fill(Toon.feltDark));
  canvas.drawPath(half(28.5), ink(thin));
  // The scale: safe, then bust.
  Paint band(Color c) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 5.4
    ..color = c;
  final arc = Rect.fromCircle(center: hub, radius: 21.5);
  canvas.drawArc(arc, deg(188), deg(124), false, band(cream));
  canvas.drawArc(arc, deg(314), deg(38), false, band(Toon.red));
  for (final a in [268.0, 289.0]) {
    at(canvas, hub, deg(a), () => canvas.drawLine(const Offset(19.4, 0), const Offset(23.6, 0), ink(thin)));
  }
  cel(canvas, base, Toon.woodBrown, depth: 1.6);
  // The needle, a breath short of the red.
  at(canvas, hub + const Offset(0, -1), deg(308), () {
    shape(
      canvas,
      Path()
        ..moveTo(-3, -3)
        ..lineTo(25, 0)
        ..lineTo(-3, 3)
        ..close(),
      Toon.yellow,
      thin + 0.3,
    );
  });
  canvas.drawCircle(hub + const Offset(0, -1), 4.6, fill(Toon.yellow));
  canvas.drawCircle(hub + const Offset(0, -1), 4.6, ink(thin + 0.3));
  word(canvas, '21', const Offset(27, 38.5), 17, cream, outline: 1.4);
}
