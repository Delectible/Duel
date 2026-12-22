// Direction A, "Table folk": the game's own object, alive. One hero with
// the family's eyes, caught in the moment that is the game's twist.
import 'package:duel/core/theme/toon.dart';
import 'package:flutter/material.dart';

import 'kit.dart';

final icons = <Widget Function()>[
  () => icon(holdem),
  () => icon(goFish),
  () => icon(liars),
  () => icon(blackjack),
];

const _straw = Color(0xFFF6DDA4);
const _maroon = Color(0xFF8A3A34);

/// Hold'em: a chip with a poker face, its two cards held close.
void holdem(Canvas canvas) {
  const c = Offset(35, 39);
  const r = 19.0;
  ground(canvas, const Offset(42, 60.5), 25);
  // The chip.
  final disc = oval(c, r, r);
  cel(canvas, disc, Toon.red, width: 0);
  final insert = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 6
    ..color = cream;
  for (var i = 0; i < 6; i++) {
    canvas.drawArc(Rect.fromCircle(center: c, radius: r - 3), deg(i * 60 + 20), deg(24), false, insert);
  }
  canvas.drawCircle(c, r - 6.2, ink(thin));
  canvas.drawPath(disc, ink());
  glint(canvas, c + const Offset(-10.5, -5), c + const Offset(-8, -9));
  // Its poker face: lids half down, a side glance at its cards, a flat mouth.
  eyes(canvas, c + const Offset(1.8, 0), gap: 9.5, lid: 0.4);
  canvas.drawLine(c + const Offset(-1.5, 8.2), c + const Offset(5, 8.2), ink(thin + 0.3));
  // The hat.
  at(canvas, c + const Offset(-1.5, -18.5), -0.16, () {
    final crown = Path()
      ..moveTo(-12, 3)
      ..lineTo(-9.5, -10)
      ..quadraticBezierTo(-8.5, -15.5, -3.5, -14)
      ..quadraticBezierTo(0, -12, 3.5, -14)
      ..quadraticBezierTo(8.5, -15.5, 9.5, -10)
      ..lineTo(12, 3)
      ..close();
    cel(canvas, crown, _straw, width: 0);
    canvas.save();
    canvas.clipPath(crown);
    canvas.drawRect(const Rect.fromLTRB(-14, -4.5, 14, 0), fill(Toon.red));
    canvas.restore();
    canvas.drawPath(crown, ink());
    final brim = Path()
      ..moveTo(-25, -4.5)
      ..cubicTo(-15, 10, 15, 10, 25, -4.5)
      ..cubicTo(15, 1.5, -15, 1.5, -25, -4.5)
      ..close();
    cel(canvas, brim, _straw, depth: 1.6);
  });
  // Two cards, face down, held close.
  at(canvas, const Offset(69.5, 44.5), 0.6, () => cardBack(canvas, 15, 21, Toon.red));
  at(canvas, const Offset(59, 47.5), 0.16, () => cardBack(canvas, 15, 21, Toon.red));
  sparkle(canvas, const Offset(69, 15), 5);
}

/// Go Fish: the fish is the one being fished, and the bait is a card.
void goFish(Canvas canvas) {
  ground(canvas, const Offset(48, 60.5), 17, 2.4);
  // The line and the card on its hook.
  canvas.drawLine(const Offset(15, -2), const Offset(15, 17), ink(3.6));
  canvas.drawLine(const Offset(15, -2), const Offset(15, 17), ink(1.2, cream));
  at(canvas, const Offset(15, 32), -0.2, () {
    cel(canvas, cardPath(17, 24, 3.2), cream, depth: 1.6);
    canvas.drawPath(diamond(const Offset(0, 1.5), 6), fill(Toon.red));
  });
  canvas.drawPath(
    Path()
      ..moveTo(15, 14)
      ..lineTo(15, 23.5)
      ..quadraticBezierTo(15, 27.5, 11.5, 27)
      ..quadraticBezierTo(9, 26.5, 9.5, 23.5),
    ink(2.2),
  );
  // The fish, nose up to it.
  at(canvas, const Offset(50, 38), -0.16, () {
    final tail = Path()
      ..moveTo(13, 0)
      ..cubicTo(19, -5, 23, -12, 30, -14)
      ..cubicTo(27, -5, 27, 6, 30, 15)
      ..cubicTo(23, 12, 19, 6, 13, 0)
      ..close();
    cel(canvas, tail, shadeOf(Toon.orange), depth: 1.8);
    final fin = Path()
      ..moveTo(-8, -15)
      ..quadraticBezierTo(2, -27, 11, -17)
      ..lineTo(8, -10)
      ..close();
    cel(canvas, fin, shadeOf(Toon.orange), depth: 1.8);
    final body = Path()
      ..moveTo(-24, 1)
      ..cubicTo(-22, -13, -5, -19, 5, -14.5)
      ..cubicTo(11, -12, 15.5, -6, 16.5, 0)
      ..cubicTo(15.5, 6, 11, 12, 4, 15)
      ..cubicTo(-6, 19, -22, 14, -24, 1)
      ..close();
    canvas.drawPath(body, fill(shadeOf(Toon.orange)));
    canvas.save();
    canvas.clipPath(body);
    canvas.drawPath(body.shift(const Offset(-2.6, -2.2)), fill(Toon.orange));
    // A cream belly.
    canvas.drawOval(Rect.fromCenter(center: const Offset(-10, 15), width: 34, height: 15), fill(cream));
    canvas.restore();
    canvas.drawPath(body, ink());
    // A little side fin.
    shape(
      canvas,
      Path()
        ..moveTo(0, 2)
        ..quadraticBezierTo(8, 1, 9, 8)
        ..quadraticBezierTo(3, 9, 0, 2)
        ..close(),
      shadeOf(Toon.orange),
      thin,
    );
    eye(canvas, const Offset(-11.5, -4.5), w: 5.4, h: 7.6);
    glint(canvas, const Offset(-13, -12.5), const Offset(-7, -14.5));
    // Mouth open: it wants that card.
    canvas.drawOval(Rect.fromCenter(center: const Offset(-21, 5), width: 5.4, height: 6.4), fill(inkColor));
  });
  // Bubbles.
  for (final (o, r) in [(const Offset(31, 21), 2.4), (const Offset(36, 13.5), 1.6)]) {
    canvas.drawCircle(o, r, fill(cream));
    canvas.drawCircle(o, r, ink(thin));
  }
  sparkle(canvas, const Offset(72, 13), 5);
}

/// Liar's Dice: the cup whistles, looks away, and hides a die.
void liars(Canvas canvas) {
  ground(canvas, const Offset(43, 60.5), 28);
  // The die it's hiding, plain to see where the rim has lifted.
  at(canvas, const Offset(62, 51.2), 0.12, () {
    cel(canvas, rrect(Offset.zero, 16, 16, 3.8), cream, depth: 1.8);
    for (final p in pips(3, 16)) {
      canvas.drawCircle(p, 1.8, fill(inkColor));
    }
  });
  // The cup, upside down, one side up off the table.
  at(canvas, const Offset(15, 58.5), -0.3, () {
    final body = Path()
      ..moveTo(3, -4)
      ..lineTo(7.5, -35)
      ..quadraticBezierTo(8.3, -40.5, 14, -40.5)
      ..lineTo(29, -40.5)
      ..quadraticBezierTo(34.7, -40.5, 35.5, -35)
      ..lineTo(40, -4)
      ..close();
    canvas.drawPath(body, fill(shadeOf(Toon.yellow)));
    canvas.save();
    canvas.clipPath(body);
    canvas.drawPath(body.shift(const Offset(-3.2, -2)), fill(Toon.yellow));
    // A band round the top.
    canvas.drawRect(const Rect.fromLTRB(0, -36, 45, -31.5), fill(_maroon));
    canvas.restore();
    canvas.drawPath(body, ink());
    cel(canvas, rrect(const Offset(21.5, -3.5), 44, 7.2, 3.6), Toon.yellow, depth: 1.6);
    glint(canvas, const Offset(11, -25), const Offset(9.8, -16.5));
    // Looking anywhere but at you, whistling.
    eyes(canvas, const Offset(20, -19.5), gap: 10, size: 1.08, look: const Offset(-2.4, -1.2));
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(23.5, -10.5), width: 4.6, height: 5.2),
      fill(inkColor),
    );
  });
  // The whistle.
  _note(canvas, const Offset(9, 12));
  sparkle(canvas, const Offset(72, 27), 4.8);
}

void _note(Canvas canvas, Offset o) => at(canvas, o, -0.2, () {
  final head = oval(const Offset(0, 6), 3, 2.3);
  final stem = Path()
    ..moveTo(2.6, 6)
    ..lineTo(2.6, -5)
    ..quadraticBezierTo(6.5, -4, 7, 0.5);
  // Cream behind, so it reads on a dark panel too.
  canvas.drawPath(head, ink(3, cream));
  canvas.drawPath(stem, ink(4.6, cream));
  canvas.drawPath(head, fill(inkColor));
  canvas.drawPath(stem, ink(1.8));
});

/// Blackjack: 21, standing as tall as it dares.
void blackjack(Canvas canvas) {
  ground(canvas, const Offset(43, 60.5), 19);
  // A stack of chips, none of them quite straight.
  for (final (i, x) in [42.0, 38.5, 45.5].indexed) {
    final c = Offset(x, 56 - i * 6.2);
    cel(canvas, rrect(c, 31, 7, 2.6), Toon.yellow, depth: 1.8);
    for (final dx in [-6.5, 6.5]) {
      canvas.drawRect(
        Rect.fromCenter(center: c + Offset(dx + (i.isOdd ? 2.5 : -1), 0), width: 3.2, height: 4.6),
        fill(cream),
      );
    }
  }
  // The card on top, up on one corner.
  at(canvas, const Offset(42, 21), 0.24, () {
    cel(canvas, cardPath(29, 35, 4), cream, depth: 2);
    eyes(canvas, const Offset(0.5, -8.5), gap: 9.5, size: 1.06, look: const Offset(1.2, 0.8));
    word(canvas, '21', const Offset(0.2, 6.8), 16, Toon.red);
  });
  drop(canvas, const Offset(23.5, 13), 2.4, -0.7);
  drop(canvas, const Offset(19, 23), 1.8, -1.1);
  sparkle(canvas, const Offset(69, 14), 5);
}
