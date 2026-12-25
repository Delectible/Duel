import 'package:flutter/material.dart';

import '../core/theme/toon.dart';
import 'art_kit.dart';

/// The game picker's tile pictures: one family, drawn by one hand (the
/// language is written out in `art_kit.dart`). Each is the game's own
/// object, alive, caught in the game's twist; 72 x 64, one painter on its
/// own layer, nothing that moves.

// --- Texas Hold'em: a chip with a poker face, its two cards held close --------

class HoldemArt extends StatelessWidget {
  const HoldemArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_holdem);
}

const _straw = Color(0xFFF6DDA4);

void _cowboyHat(Canvas canvas) {
  final crown = Path()
    ..moveTo(-12.6, 3)
    ..lineTo(-10, -10.6)
    ..quadraticBezierTo(-9, -16.4, -3.7, -14.8)
    ..quadraticBezierTo(0, -12.6, 3.7, -14.8)
    ..quadraticBezierTo(9, -16.4, 10, -10.6)
    ..lineTo(12.6, 3)
    ..close();
  cel(canvas, crown, _straw, width: 0);
  canvas.save();
  canvas.clipPath(crown);
  canvas.drawRect(const Rect.fromLTRB(-14, -4.8, 14, 0), fill(Toon.red));
  canvas.restore();
  canvas.drawPath(crown, ink());
  final brim = Path()
    ..moveTo(-24.5, -4.6)
    ..cubicTo(-15, 10.5, 15, 10.5, 24.5, -4.6)
    ..cubicTo(15, 1.6, -15, 1.6, -24.5, -4.6)
    ..close();
  cel(canvas, brim, _straw, depth: 1.6);
}

void _holdem(Canvas canvas) {
  const c = Offset(27.5, 39.6);
  const r = 20.4;
  ground(canvas, const Offset(36, 60.8), 30);
  chip(canvas, c, r, Toon.red);
  // Its poker face: lids half down, a side glance at its cards, a flat mouth.
  eyes(canvas, c + const Offset(2, -0.4), gap: 10.6, size: 1.08, lid: 0.4);
  canvas.drawLine(c + const Offset(-1.6, 9), c + const Offset(5.4, 9), ink(thin + 0.4));
  at(canvas, c + const Offset(-1, -19.6), -0.16, () => _cowboyHat(canvas));
  // Two cards, face down, held close.
  at(canvas, const Offset(60, 44.6), 0.58, () => cardBack(canvas, 16, 22.5, Toon.red));
  at(canvas, const Offset(52.4, 47.6), 0.16, () => cardBack(canvas, 16, 22.5, Toon.red));
  sparkle(canvas, const Offset(62.5, 13.5), 5.2);
}

// --- The Poker Lounge: the host at the velvet rope, and you're on the list ----

class LoungeArt extends StatelessWidget {
  const LoungeArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_lounge);
}

const _night = Color(0xFF454B78);

void _lounge(Canvas canvas) {
  const c = Offset(36, 39.4);
  const r = 19.6;
  ground(canvas, const Offset(36, 60.8), 33);
  // The posts.
  for (final x in [7.0, 65.0]) {
    cel(canvas, rrect(Offset(x, 59), 11.5, 4.2, 2), sun, depth: 1.2);
    cel(canvas, rrect(Offset(x, 48), 4.8, 21, 2), sun, depth: 1.4);
    cel(canvas, oval(Offset(x, 36.4), 4.2, 4.2), sun, depth: 1.4);
  }
  chip(canvas, c, r, sun);
  // A wink and a smile: come on in.
  eye(canvas, c + const Offset(-5.2, -1.6), size: 1.08);
  eyeShut(canvas, c + const Offset(5.6, -1.2), size: 1.1);
  smile(canvas, c + const Offset(0.4, 5.6), 10, 2.3);
  // The top hat.
  at(canvas, c + const Offset(2.4, -17.6), 0.15, () {
    final crown = poly(const [Offset(-10, 1), Offset(-11.4, -15.4), Offset(11.4, -15.4), Offset(10, 1)]);
    cel(canvas, crown, _night, width: 0);
    canvas.save();
    canvas.clipPath(crown);
    canvas.drawRect(const Rect.fromLTRB(-12, -5.6, 12, -1), fill(Toon.red));
    canvas.restore();
    canvas.drawPath(crown, ink());
    cel(canvas, rrect(const Offset(0, 1), 33, 5.4, 2.7), _night, depth: 1.4);
  });
  // The velvet rope, unhooked for you: it hangs from the left post.
  final rope = Path()
    ..moveTo(7, 39.6)
    ..cubicTo(17, 58, 40, 60, 54, 52.4);
  canvas.drawPath(rope, ink(7));
  canvas.drawPath(rope, ink(2.6, Toon.red));
  canvas.drawPath(rope.shift(const Offset(-0.5, -0.7)), ink(1.4, litOf(Toon.red)));
  cel(canvas, oval(const Offset(55.4, 51.6), 3, 3), sun, width: thin, depth: 1);
  sparkle(canvas, const Offset(61.5, 13), 5.2);
}

// --- The poker tournament: the last chip standing ------------------------------

class TourneyArt extends StatelessWidget {
  const TourneyArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_tourney);
}

void _tourney(Canvas canvas) {
  const c = Offset(36, 30.8);
  const r = 19.0;
  ground(canvas, const Offset(36, 61), 26);
  // The winner's step.
  cel(canvas, rrect(const Offset(36, 55.2), 45, 11, 3.4), cream, depth: 2);
  word(canvas, '1', const Offset(36, 55.6), 9.5, inkColor);
  chip(canvas, c, r, Toon.blue);
  // Eyes shut, grinning from edge to edge.
  eyeShut(canvas, c + const Offset(-5.2, -1.4), size: 1.12);
  eyeShut(canvas, c + const Offset(5.2, -1.4), size: 1.12);
  grin(canvas, c + const Offset(0, 2.8), 11.5, 5.4);
  // The crown.
  at(canvas, c + const Offset(0.6, -17.2), -0.12, () {
    final crown = Path()
      ..moveTo(-11.5, 2.4)
      ..lineTo(-13.4, -9)
      ..lineTo(-6.4, -3.6)
      ..lineTo(0, -12)
      ..lineTo(6.4, -3.6)
      ..lineTo(13.4, -9)
      ..lineTo(11.5, 2.4)
      ..close();
    cel(canvas, crown, sun, depth: 1.8);
    canvas.drawCircle(const Offset(0, -2), 1.9, fill(Toon.red));
  });
  sparkle(canvas, const Offset(63.5, 14), 5.2);
  sparkle(canvas, const Offset(8, 24), 3.8);
}

// --- Blackjack: 21, standing as tall as it dares --------------------------------

class BlackjackArt extends StatelessWidget {
  const BlackjackArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_blackjack);
}

void _blackjack(Canvas canvas) {
  ground(canvas, const Offset(36, 60.8), 21);
  // A stack of chips, none of them quite straight.
  for (final (i, x) in [36.0, 32.0, 40.0].indexed) {
    final c = Offset(x, 56.4 - i * 6.1);
    cel(canvas, rrect(c, 35, 7, 2.8), Toon.orange, depth: 1.8);
    for (final dx in [-7.5, 7.5]) {
      canvas.drawRect(
        Rect.fromCenter(center: c + Offset(dx + (i.isOdd ? 2.5 : -1), 0), width: 3.6, height: 4.7),
        fill(cream),
      );
    }
  }
  // The card on top, up on one corner, not daring to look down.
  at(canvas, const Offset(35.6, 21.4), 0.24, () {
    cel(canvas, cardPath(29.5, 35.5, 4.2), cream, depth: 2.2);
    eyes(canvas, const Offset(0.4, -8.6), gap: 10, size: 1.05, look: const Offset(1.2, 1));
    word(canvas, '21', const Offset(0.2, 7), 16.5, Toon.red);
  });
  drop(canvas, const Offset(15.5, 12.5), 2.5, -0.7);
  drop(canvas, const Offset(10.5, 23), 1.9, -1.1);
  sparkle(canvas, const Offset(61.5, 14), 5.2);
}

// --- Spades: the spade that digs, breaking ground --------------------------------

class SpadesArt extends StatelessWidget {
  const SpadesArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_spades);
}

const _steel = Color(0xFFDCE6F0);
const _dirt = Color(0xFFA56A3C);

void _spades(Canvas canvas) {
  ground(canvas, const Offset(38, 61), 31);
  // What it has dug.
  final mound = Path()
    ..moveTo(22, 61.4)
    ..cubicTo(27, 49, 40, 43.6, 50, 45.4)
    ..cubicTo(60, 47.4, 67, 54, 70, 61.4)
    ..close();
  cel(canvas, mound, _dirt, depth: 2);
  for (final (o, r) in [
    (const Offset(9.5, 36), 3.0),
    (const Offset(17, 26.5), 2.2),
    (const Offset(6.5, 47.5), 1.9),
  ]) {
    shape(canvas, oval(o, r, r * 0.86), _dirt, thin);
  }
  // The spade, leaning on it, point up: the pip.
  at(canvas, const Offset(42.4, 25.6), 0.4, () {
    cel(canvas, rrect(const Offset(0, 22), 6, 26, 2.8), oak, depth: 1.4);
    cel(canvas, rrect(const Offset(0, 35.4), 17, 6.4, 3.2), oak, depth: 1.4);
    final blade = Path()
      ..moveTo(0, -22)
      ..cubicTo(4, -15, 19.5, -8.6, 19, 3)
      ..cubicTo(18.5, 13.6, 7, 15.6, 3, 10)
      ..lineTo(-3, 10)
      ..cubicTo(-7, 15.6, -18.5, 13.6, -19, 3)
      ..cubicTo(-19.5, -8.6, -4, -15, 0, -22)
      ..close();
    cel(canvas, blade, _steel, depth: 3);
    shape(canvas, rrect(const Offset(0, 10.8), 9, 5.2, 2), shadeOf(_steel), thin);
    glint(canvas, const Offset(-12.6, -1), const Offset(-9.6, -7));
    // Tongue out: this is the good part.
    eyes(canvas, const Offset(0, -3.4), gap: 12.5, size: 1.08);
    shape(canvas, oval(const Offset(2.6, 5.2), 2.4, 2.7), Toon.red, thin);
    canvas.drawRect(const Rect.fromLTRB(-1, 0.4, 6, 3), fill(_steel));
    smile(canvas, const Offset(0, 2.4), 10.4, 1.3);
  });
  sparkle(canvas, const Offset(13.5, 12), 5);
}

// --- Hearts: the one nobody wants, and it knows ------------------------------------

class HeartsArt extends StatelessWidget {
  const HeartsArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_hearts);
}

void _hearts(Canvas canvas) {
  ground(canvas, const Offset(36, 61), 20);
  at(canvas, const Offset(36, 31.4), -0.1, () {
    final body = Path()
      ..moveTo(0, 27.6)
      ..cubicTo(-14, 17, -28.6, 6, -28.6, -9)
      ..cubicTo(-28.6, -25.6, -8.4, -30, 0, -15.6)
      ..cubicTo(8.4, -30, 28.6, -25.6, 28.6, -9)
      ..cubicTo(28.6, 6, 14, 17, 0, 27.6)
      ..close();
    cel(canvas, body, Toon.red, depth: 3.4);
    glint(canvas, const Offset(-22.6, -10.6), const Offset(-18.4, -17.6), 2.4);
    // Broken once already, and patched up.
    at(canvas, const Offset(14.6, -13.4), 0.62, () {
      shape(canvas, rrect(Offset.zero, 18.6, 7.6, 3.8), sun, thin);
      for (final dx in [-1.7, 1.7]) {
        canvas.drawCircle(Offset(dx, 0), 0.8, fill(inkColor));
      }
    });
    // Looking up at you: pick me?
    eyes(canvas, const Offset(-3, -2.6), gap: 13.6, size: 1.34);
    smile(canvas, const Offset(-3, 8.4), 9.6, -1.7);
  });
  drop(canvas, const Offset(17.6, 40.6), 2.6);
  sparkle(canvas, const Offset(64, 50), 4.8);
}

// --- Go Fish: the fish is the one being fished, and the bait is a card -----------

class FishArt extends StatelessWidget {
  const FishArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_goFish);
}

void _goFish(Canvas canvas) {
  ground(canvas, const Offset(45, 61), 18, 2.3);
  // The line and the card on its hook.
  final cord = Path()
    ..moveTo(11.5, -2)
    ..lineTo(11.5, 16);
  canvas.drawPath(cord, ink(3.6));
  canvas.drawPath(cord, ink(1.2, cream));
  at(canvas, const Offset(11.5, 31.6), -0.2, () {
    cel(canvas, cardPath(17.5, 24.5, 3.4), cream, depth: 1.6);
    canvas.drawPath(diamond(const Offset(0, 1.6), 6.2), fill(Toon.red));
  });
  canvas.drawPath(
    Path()
      ..moveTo(11.5, 13)
      ..lineTo(11.5, 23)
      ..quadraticBezierTo(11.5, 27.2, 8, 26.6)
      ..quadraticBezierTo(5.5, 26, 6, 23),
    ink(2.2),
  );
  // The fish, nose up to it.
  at(canvas, const Offset(45, 38.6), -0.16, () {
    final tail = Path()
      ..moveTo(13, 0)
      ..cubicTo(18, -5, 21, -12, 26.6, -14.5)
      ..cubicTo(24, -5, 24, 6, 26.6, 15.5)
      ..cubicTo(21, 12, 18, 6, 13, 0)
      ..close();
    cel(canvas, tail, shadeOf(Toon.orange), depth: 1.8);
    final fin = Path()
      ..moveTo(-8, -16)
      ..quadraticBezierTo(2, -28.5, 11, -18)
      ..lineTo(8, -10)
      ..close();
    cel(canvas, fin, shadeOf(Toon.orange), depth: 1.8);
    final body = Path()
      ..moveTo(-25, 1)
      ..cubicTo(-23, -14, -5, -20.5, 5, -15.5)
      ..cubicTo(11, -13, 15.5, -6.5, 16.5, 0)
      ..cubicTo(15.5, 6.5, 11, 13, 4, 16)
      ..cubicTo(-6, 20.5, -23, 15, -25, 1)
      ..close();
    canvas.drawPath(body, fill(shadeOf(Toon.orange)));
    canvas.save();
    canvas.clipPath(body);
    canvas.drawPath(body.shift(const Offset(-2.6, -2.2)), fill(Toon.orange));
    // A cream belly.
    canvas.drawOval(Rect.fromCenter(center: const Offset(-10, 16.5), width: 36, height: 16), fill(cream));
    canvas.restore();
    canvas.drawPath(body, ink());
    // A little side fin.
    shape(
      canvas,
      Path()
        ..moveTo(0, 2)
        ..quadraticBezierTo(8, 1, 9, 8.5)
        ..quadraticBezierTo(3, 9.5, 0, 2)
        ..close(),
      shadeOf(Toon.orange),
      thin,
    );
    eye(canvas, const Offset(-12, -4.8), size: 1.18);
    glint(canvas, const Offset(-13.5, -13.5), const Offset(-7, -15.6));
    // Mouth open: it wants that card.
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(-21.6, 5.4), width: 5.8, height: 6.8),
      fill(inkColor),
    );
  });
  bubble(canvas, const Offset(27, 20), 2.5);
  bubble(canvas, const Offset(31.5, 12.5), 1.7);
  sparkle(canvas, const Offset(62.5, 12.5), 5.2);
}

// --- BS: the card that says it's an ace, and its nose ------------------------------

class BsArt extends StatelessWidget {
  const BsArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_bs);
}

void _bs(Canvas canvas) {
  ground(canvas, const Offset(27, 61), 22);
  at(canvas, const Offset(23.6, 34), -0.08, () {
    cel(canvas, cardPath(34, 47, 4.6), cream, depth: 2.6);
    canvas.drawPath(spade(const Offset(-10.4, -16.4), 3.6), fill(inkColor));
    canvas.drawPath(spade(const Offset(10.4, 16.2), 3.6), fill(inkColor));
    // Looking anywhere but at you, a smile that won't hold.
    eyes(canvas, const Offset(-3.4, -5.4), gap: 10.6, size: 1.08, look: const Offset(-1.6, 0.4));
    canvas.drawPath(
      Path()
        ..moveTo(-8.6, 8.4)
        ..quadraticBezierTo(-6.6, 6, -4.6, 8.4)
        ..quadraticBezierTo(-2.6, 10.8, -0.6, 8.4),
      ink(thin + 0.3),
    );
    // The nose it grew telling you.
    final nose = Path()
      ..moveTo(2, -2.8)
      ..lineTo(40, -6.8)
      ..quadraticBezierTo(46, -6.6, 45.6, -2.4)
      ..quadraticBezierTo(45.2, 1.2, 40.6, 1.6)
      ..lineTo(2.4, 5.6)
      ..close();
    cel(canvas, nose, sun, depth: 1.8);
    canvas.drawCircle(const Offset(2.6, 1.4), 4.4, fill(sun));
    canvas.drawArc(
      Rect.fromCircle(center: const Offset(2.6, 1.4), radius: 4.4),
      deg(70),
      deg(215),
      false,
      ink(),
    );
    canvas.drawLine(const Offset(24, -4.2), const Offset(24.5, 2.4), ink(thin));
    canvas.drawLine(const Offset(33, -5.2), const Offset(33.5, 1.4), ink(thin));
    // A leaf on it already.
    canvas.drawLine(const Offset(37.4, -6.4), const Offset(38.6, -11.6), ink(thin));
    at(
      canvas,
      const Offset(41, -13.6),
      -0.5,
      () => shape(canvas, oval(Offset.zero, 3.8, 2.2), Toon.green, thin),
    );
  });
  drop(canvas, const Offset(5, 9.5), 2.4, -0.6);
  sparkle(canvas, const Offset(60, 11.5), 5.2);
}

// --- Crazy Eights: an 8 gone wild, any suit it likes --------------------------------

class EightsArt extends StatelessWidget {
  const EightsArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_eights);
}

final _eight = Path.combine(
  PathOperation.union,
  oval(const Offset(0, -12.6), 15.2, 14.6),
  oval(const Offset(0, 9.4), 19, 17.8),
);

void _eights(Canvas canvas) {
  ground(canvas, const Offset(36, 61), 21);
  // The suits it can be, flung out round it.
  for (final (o, pip, color) in [
    (const Offset(9, 14), heart(Offset.zero, 3.5), Toon.red),
    (const Offset(63.5, 12), spade(Offset.zero, 3.5), inkColor),
    (const Offset(64.5, 43), diamond(Offset.zero, 3.9), Toon.red),
    (const Offset(7.5, 44), club(Offset.zero, 3.7), inkColor),
  ]) {
    bubble(canvas, o, 6);
    canvas.drawPath(pip.shift(o), fill(color));
  }
  at(canvas, const Offset(36, 33.4), -0.1, () {
    cel(canvas, _eight, Toon.blue, depth: 3);
    glint(canvas, const Offset(-10.6, -18), const Offset(-7.6, -22.4));
    // Its top loop: two eyes that don't agree.
    shape(canvas, oval(const Offset(0, -12.6), 8.6, 7.6), cream, thin + 0.3);
    eye(canvas, const Offset(-3.6, -11), size: 0.7);
    eye(canvas, const Offset(3.6, -13.6), size: 1.02);
    // Its bottom loop: a mouth wide open.
    final mouth = oval(const Offset(0, 9.8), 11, 9.6);
    canvas.drawPath(mouth, fill(inkColor));
    canvas.save();
    canvas.clipPath(mouth);
    canvas.drawOval(Rect.fromCenter(center: const Offset(2, 17), width: 15, height: 11), fill(Toon.red));
    canvas.drawRect(const Rect.fromLTRB(-12, 0, 12, 3.6), fill(cream));
    canvas.restore();
    canvas.drawPath(mouth, ink(thin + 0.3));
  });
}

// --- Goofspiel: going, going, gone ---------------------------------------------------

class GopsArt extends StatelessWidget {
  const GopsArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_gops);
}

void _gops(Canvas canvas) {
  ground(canvas, const Offset(33, 61), 28);
  // The lot: a prize card.
  at(canvas, const Offset(15, 46.4), -0.2, () {
    cel(canvas, cardPath(20, 27, 3.6), cream, depth: 1.8);
    canvas.drawPath(diamond(const Offset(0, 0.6), 7), fill(Toon.red));
  });
  // The hammer coming down on it.
  at(canvas, const Offset(37, 23.6), -0.5, () {
    cel(canvas, rrect(const Offset(0, 25), 6.2, 34, 3), oak, depth: 1.4);
    final head = rrect(Offset.zero, 41, 24, 7.4);
    canvas.drawPath(head, fill(shadeOf(Toon.purple)));
    canvas.save();
    canvas.clipPath(head);
    canvas.drawPath(head.shift(const Offset(-2.8, -2.2)), fill(Toon.purple));
    canvas.drawRect(const Rect.fromLTRB(-17.4, -13, -13, 13), fill(sun));
    canvas.drawRect(const Rect.fromLTRB(13, -13, 17.4, 13), fill(sun));
    canvas.restore();
    canvas.drawPath(head, ink());
    glint(canvas, const Offset(-9.6, -7.6), const Offset(-4.4, -8.2));
    // One eye on the lot, sure of the price.
    eyes(canvas, const Offset(-0.6, -2.6), gap: 11.4, size: 1.05, lid: 0.3, look: const Offset(-1.6, 0.5));
    canvas.drawPath(
      Path()
        ..moveTo(-5.6, 5)
        ..quadraticBezierTo(0.6, 8.6, 5.4, 3.4),
      ink(thin + 0.4),
    );
  });
  sparkle(canvas, const Offset(7.5, 25.4), 5);
  sparkle(canvas, const Offset(63.5, 30), 3.6);
}

// --- Blitz: the bolt that knocks the castle down ---------------------------------------

class BlitzArt extends StatelessWidget {
  const BlitzArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_blitz);
}

void _blitz(Canvas canvas) {
  ground(canvas, const Offset(52, 61), 17);
  // A card knocked clean off.
  at(canvas, const Offset(60.5, 15.5), 0.5, () {
    cel(canvas, cardPath(15.5, 21, 3.2), cream, depth: 1.6);
    canvas.drawPath(diamond(Offset.zero, 4.8), fill(Toon.red));
  });
  // The castle: a card with battlements, going over.
  at(canvas, const Offset(55.4, 47), 0.2, () {
    final tower = Path()
      ..moveTo(-11, 12.6)
      ..lineTo(-11, -13)
      ..lineTo(-6, -13)
      ..lineTo(-6, -8.6)
      ..lineTo(-2.4, -8.6)
      ..lineTo(-2.4, -13)
      ..lineTo(2.4, -13)
      ..lineTo(2.4, -8.6)
      ..lineTo(6, -8.6)
      ..lineTo(6, -13)
      ..lineTo(11, -13)
      ..lineTo(11, 12.6)
      ..close();
    cel(canvas, tower, cream, depth: 2);
    canvas.drawPath(heart(const Offset(0, 3), 4.6), fill(Toon.red));
  });
  // The bolt, delighted with itself.
  at(canvas, const Offset(24.6, 28.6), -0.36, () {
    final bolt = poly(const [
      Offset(10, -27),
      Offset(-14, -27),
      Offset(-4.6, -7),
      Offset(-20, -7),
      Offset(10, 28),
      Offset(2.6, 6.4),
      Offset(18, 6.4),
    ]);
    cel(canvas, bolt, sun, depth: 3);
    glint(canvas, const Offset(-8.6, -22.6), const Offset(-6, -17));
    eyes(canvas, const Offset(1.6, -17.6), gap: 9.4, size: 0.98, look: const Offset(0.8, 0.4), lid: 0.34);
    grin(canvas, const Offset(2.4, -7.6), 11.5, 5.6, teeth: true, tongue: false);
  });
  sparkle(canvas, const Offset(43.6, 52.4), 5);
}

// --- Bank!: the piggy bank that wants one more roll ----------------------------------

class BankArt extends StatelessWidget {
  const BankArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_bank);
}

const _pink = Color(0xFFFF9CAB);

void _die(
  Canvas canvas,
  Offset c,
  double size,
  double angle,
  int n, [
  Color color = cream,
  Color pip = inkColor,
]) => at(canvas, c, angle, () {
  cel(canvas, rrect(Offset.zero, size, size, size * 0.24), color, depth: size * 0.11);
  for (final p in pips(n, size)) {
    canvas.drawCircle(p, size * 0.105, fill(pip));
  }
});

void _bank(Canvas canvas) {
  ground(canvas, const Offset(34, 61), 27);
  // One die on its way in, the next close behind.
  _die(canvas, const Offset(27, 9.6), 16, -0.3, 5);
  _die(canvas, const Offset(60.5, 12.5), 13.5, 0.4, 3);
  // The tail.
  final tail = Path()
    ..moveTo(9.6, 37)
    ..cubicTo(3, 37, 2, 29.6, 6.6, 29)
    ..cubicTo(9.8, 28.6, 10, 32.6, 7.4, 32.8);
  canvas.drawPath(tail, ink(4.8));
  canvas.drawPath(tail, ink(1.8, _pink));
  // Legs, then the body over them.
  for (final x in [21.0, 44.0]) {
    cel(canvas, rrect(Offset(x, 55.4), 10, 10.4, 3.6), shadeOf(_pink), depth: 1.4);
  }
  final ear = Path()
    ..moveTo(37, 24)
    ..quadraticBezierTo(39.6, 11.6, 49.6, 13)
    ..quadraticBezierTo(49.6, 20.6, 46, 26)
    ..close();
  cel(canvas, ear, shadeOf(_pink), depth: 1.6);
  final body = oval(const Offset(33, 38.4), 24.6, 19.4);
  cel(canvas, body, _pink, depth: 3.2);
  glint(canvas, const Offset(13.6, 31), const Offset(17, 25.6));
  // The slot.
  canvas.drawLine(const Offset(22.4, 22.6), const Offset(32.4, 20.4), ink(3.2));
  // Eyes half shut, the look of something well fed.
  eyes(canvas, const Offset(42.6, 33.4), gap: 10.6, size: 1.05, lid: 0.42);
  // The snout.
  cel(canvas, oval(const Offset(54.6, 42), 8, 7), litOf(_pink), depth: 1.6, shade: _pink);
  canvas.drawOval(Rect.fromCenter(center: const Offset(52.2, 42), width: 2.4, height: 3.8), fill(inkColor));
  canvas.drawOval(Rect.fromCenter(center: const Offset(57, 42), width: 2.4, height: 3.8), fill(inkColor));
  smile(canvas, const Offset(44.4, 47.6), 7, 1.6);
  sparkle(canvas, const Offset(9, 13.5), 5);
}

// --- Farkle: hot dice ---------------------------------------------------------------

class FarkleArt extends StatelessWidget {
  const FarkleArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_farkle);
}

Path _flame(double x, double w, double h) => Path()
  ..moveTo(x - w, -17)
  ..cubicTo(x - w * 1.3, -17 - h * 0.45, x - w * 0.1, -17 - h * 0.6, x + w * 0.1, -17 - h)
  ..cubicTo(x + w * 0.8, -17 - h * 0.66, x + w * 1.4, -17 - h * 0.4, x + w, -17)
  ..close();

void _farkle(Canvas canvas) {
  ground(canvas, const Offset(36, 61), 23);
  at(canvas, const Offset(36, 39), 0.09, () {
    // On fire, and rolling again anyway.
    cel(canvas, _flame(-11.5, 6, 13.5), sun, depth: 1.6);
    cel(canvas, _flame(11.5, 6, 11), sun, depth: 1.6);
    cel(canvas, _flame(0, 7.6, 20.5), sun, depth: 1.8);
    final die = rrect(Offset.zero, 39, 39, 9.4);
    cel(canvas, die, Toon.red, depth: 3.2);
    glint(canvas, const Offset(-14.6, -8.6), const Offset(-12.4, -13.6));
    for (final p in pips(4, 43)) {
      canvas.drawCircle(p, 3.1, fill(cream));
    }
    eyes(canvas, const Offset(0, -4.4), gap: 11.4, size: 1.12);
    // Teeth gritted.
    final teeth = rrect(const Offset(0, 7.4), 15.4, 7.4, 3.4);
    shape(canvas, teeth, cream, thin + 0.3);
    canvas.drawLine(const Offset(-7.4, 7.4), const Offset(7.4, 7.4), ink(thin));
    canvas.drawLine(const Offset(-2.6, 4), const Offset(-2.6, 10.8), ink(thin));
    canvas.drawLine(const Offset(2.6, 4), const Offset(2.6, 10.8), ink(thin));
  });
  drop(canvas, const Offset(8.5, 30.5), 2.4, -0.9);
  drop(canvas, const Offset(64.5, 36), 2.1, 1);
  sparkle(canvas, const Offset(62, 13), 5);
}

// --- Liar's Dice: the cup whistles, looks away, and hides a die -------------------

class LiarsArt extends StatelessWidget {
  const LiarsArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_liars);
}

const _maroon = Color(0xFF8A3A34);

void _liars(Canvas canvas) {
  ground(canvas, const Offset(37, 61), 31);
  // The die it's hiding, plain to see where the rim has lifted.
  _die(canvas, const Offset(59.4, 51), 17.5, 0.12, 3);
  // The cup, upside down, one side up off the table.
  at(canvas, const Offset(7, 59), -0.3, () {
    final body = Path()
      ..moveTo(3, -4)
      ..lineTo(8, -39)
      ..quadraticBezierTo(8.8, -45, 15, -45)
      ..lineTo(32, -45)
      ..quadraticBezierTo(38.2, -45, 39, -39)
      ..lineTo(44, -4)
      ..close();
    canvas.drawPath(body, fill(shadeOf(sun)));
    canvas.save();
    canvas.clipPath(body);
    canvas.drawPath(body.shift(const Offset(-3.4, -2.2)), fill(sun));
    // A band round the top.
    canvas.drawRect(const Rect.fromLTRB(0, -40, 50, -35), fill(_maroon));
    canvas.restore();
    canvas.drawPath(body, ink());
    cel(canvas, rrect(const Offset(23.5, -3.6), 48.4, 7.8, 3.9), sun, depth: 1.6);
    glint(canvas, const Offset(12, -28), const Offset(10.6, -18.4));
    // Looking anywhere but at you, whistling.
    eyes(canvas, const Offset(22, -21.6), gap: 11, size: 1.14, look: const Offset(-2.6, -1.3));
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(25.6, -11.4), width: 5, height: 5.6),
      fill(inkColor),
    );
  });
  // The whistle.
  at(canvas, const Offset(7.5, 10.5), -0.2, () {
    final head = oval(const Offset(0, 6), 3.1, 2.4);
    final stem = Path()
      ..moveTo(2.7, 6)
      ..lineTo(2.7, -5)
      ..quadraticBezierTo(6.6, -4, 7.1, 0.6);
    canvas.drawPath(head, ink(3, cream));
    canvas.drawPath(stem, ink(4.6, cream));
    canvas.drawPath(head, fill(inkColor));
    canvas.drawPath(stem, ink(1.8));
  });
  sparkle(canvas, const Offset(63.5, 27), 5);
}

// --- Sunk: Captain Boo and what he's guarding ----------------------------------------

class SunkArt extends StatelessWidget {
  const SunkArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_sunk);
}

/// Captain Boo's own colours (as `paintBoo` in the game draws him; the cap a
/// step lighter, to stand off the dark panel).
const _boo = Color(0xFFF7FBFF), _booShade = Color(0xFFD6E6F2), _cap = Color(0xFF3B4270);

void _sunk(Canvas canvas) {
  ground(canvas, const Offset(53, 61), 17);
  ground(canvas, const Offset(23, 61), 12, 2);
  // The chest: lid back, gold to the brim.
  final lid = Path()
    ..moveTo(39.4, 46)
    ..lineTo(39.4, 34)
    ..quadraticBezierTo(39.4, 26.6, 46.8, 26.6)
    ..lineTo(59.2, 26.6)
    ..quadraticBezierTo(66.6, 26.6, 66.6, 34)
    ..lineTo(66.6, 46)
    ..close();
  shape(canvas, lid, shadeOf(Toon.woodBrown));
  canvas.drawPath(rrect(const Offset(53, 30.6), 25, 3.2, 0), fill(sun));
  cel(canvas, oval(const Offset(53, 43.4), 13, 5.6), sun, depth: 1.6);
  canvas.drawPath(diamond(const Offset(57.6, 39.2), 4.6), fill(Toon.red));
  canvas.drawPath(diamond(const Offset(57.6, 39.2), 4.6), ink(thin));
  final box = rrect(const Offset(53, 51.4), 31, 15.6, 2.8);
  canvas.drawPath(box, fill(shadeOf(Toon.woodBrown)));
  canvas.save();
  canvas.clipPath(box);
  canvas.drawPath(box.shift(const Offset(-2.2, -1.8)), fill(Toon.woodBrown));
  canvas.drawRect(const Rect.fromLTRB(42.4, 40, 46.2, 62), fill(sun));
  canvas.drawRect(const Rect.fromLTRB(60, 40, 63.8, 62), fill(sun));
  canvas.restore();
  canvas.drawPath(box, ink());
  shape(canvas, rrect(const Offset(53.2, 47.6), 6, 6.4, 1.8), sun, thin);
  // Captain Boo, an arm's length from none of it.
  at(canvas, const Offset(23.4, 28.4), 0.08, () {
    final body = Path()
      ..moveTo(-17.6, 23)
      ..lineTo(-17.6, 0)
      ..arcToPoint(const Offset(17.6, 0), radius: const Radius.circular(17.6))
      ..lineTo(17.6, 23);
    for (var i = 0; i < 4; i++) {
      final x0 = 17.6 - i * 8.8;
      body
        ..quadraticBezierTo(x0 - 2.2, 17.4, x0 - 4.4, 20.8)
        ..quadraticBezierTo(x0 - 6.6, 25.4, x0 - 8.8, 23);
    }
    body.close();
    cel(canvas, body, _boo, depth: 3.4, shade: _booShade);
    for (final x in [-10.4, 10.4]) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, 6.4), width: 5.6, height: 3.2),
        fill(const Color(0xFFFFB3B3)),
      );
    }
    // One eye on you, a little smirk.
    eyes(canvas, const Offset(0, 0.2), gap: 11.6, size: 1.12, look: const Offset(1.8, 0));
    canvas.drawPath(
      Path()
        ..moveTo(-2.6, 9.4)
        ..quadraticBezierTo(1.4, 12.4, 4.6, 8.4),
      ink(thin + 0.3),
    );
    // His cap, cocked.
    at(canvas, const Offset(1, -14.8), -0.16, () {
      final crown = Path()
        ..moveTo(-12, 1.4)
        ..quadraticBezierTo(-14.4, -8.6, 0, -9.6)
        ..quadraticBezierTo(14.4, -8.6, 12, 1.4)
        ..close();
      canvas.drawPath(crown, fill(_cap));
      canvas.save();
      canvas.clipPath(crown);
      canvas.drawRect(const Rect.fromLTRB(-14, -2.2, 14, 2), fill(sun));
      canvas.restore();
      canvas.drawPath(crown, ink());
      canvas.drawCircle(const Offset(0.4, -5.4), 2.3, fill(sun));
      final peak = Path()
        ..moveTo(-13, 1.4)
        ..quadraticBezierTo(-3, 6.2, 15.6, 2.2)
        ..quadraticBezierTo(4, 0.6, -13, 1.4)
        ..close();
      shape(canvas, peak, _cap);
    });
  });
  bubble(canvas, const Offset(47.5, 21.5), 2.6);
  bubble(canvas, const Offset(52.5, 13.5), 1.8);
  sparkle(canvas, const Offset(65.5, 22), 4.8);
}

// --- Mahjong (American): the joker on the rack ------------------------------------

/// (Its widget, `MahjongArt`, lives with the game: `mahjong_art.dart`.)
void mahjongIcon(Canvas canvas) {
  const jade = Color(0xFF1F8F6B);
  ground(canvas, const Offset(36, 61.4), 33, 2.2);
  void tile(Offset c, double w, double h, double angle, VoidCallback face) => at(canvas, c, angle, () {
    final t = rrect(Offset.zero, w, h, w * 0.17);
    shape(canvas, t.shift(const Offset(2.4, 1.2)), jade);
    cel(canvas, t, cream, depth: 2);
    face();
  });
  // Its neighbours: a dot and a bam.
  tile(const Offset(13, 39.4), 19, 25, -0.05, () {
    canvas.drawCircle(const Offset(0, 0), 5.4, fill(Toon.red));
    canvas.drawCircle(const Offset(0, 0), 2.2, fill(cream));
  });
  tile(const Offset(57.6, 39.4), 19, 25, 0.05, () {
    for (final x in [-3.6, 3.6]) {
      canvas.drawLine(Offset(x, -5.6), Offset(x, 5.6), ink(3.4, jade));
    }
  });
  // The rack.
  cel(canvas, rrect(const Offset(36, 56.2), 68, 9.4, 3.4), oak, depth: 1.8);
  // The joker, up out of the row.
  tile(const Offset(35.6, 33.4), 29, 38, -0.06, () {
    eyes(canvas, const Offset(0, -4.6), gap: 11.4, size: 1.12, look: const Offset(0.8, 0));
    grin(canvas, const Offset(0, 3.4), 15.6, 7.4, teeth: true, tongue: false);
    // Its cap and bells.
    for (final s in [-1.0, 1.0]) {
      final horn = Path()
        ..moveTo(-1.4 * s, -18.6)
        ..cubicTo(-3 * s, -30, 15 * s, -33.5, 20.4 * s, -23.6)
        ..cubicTo(15.6 * s, -26, 12 * s, -24, 12.4 * s, -18.6)
        ..close();
      cel(canvas, horn, s < 0 ? Toon.red : Toon.purple, depth: 1.8);
    }
    for (final o in const [Offset(-20.6, -22.4), Offset(20.6, -22.4), Offset(0, -29)]) {
      shape(canvas, oval(o, 2.9, 2.9), sun, thin);
    }
    cel(canvas, rrect(const Offset(0, -18.6), 27, 5.6, 2.8), sun, depth: 1.2);
  });
}

// --- Four in a Row: the fourth one, on its way down ---------------------------------

class RowArt extends StatelessWidget {
  const RowArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_row);
}

void _row(Canvas canvas) {
  ground(canvas, const Offset(36, 61.6), 34, 2.2);
  // The board: three in a row, and the gap.
  cel(canvas, rrect(const Offset(36, 46), 67, 30, 6.4), Toon.blue, depth: 3);
  const cols = [12.3, 28.1, 43.9, 59.7];
  const fills = [
    [Toon.red, creamShade, creamShade, Toon.red],
    [sun, sun, creamShade, sun],
  ];
  for (final (r, row) in fills.indexed) {
    for (final (i, color) in row.indexed) {
      final c = Offset(cols[i], 38.8 + r * 14.2);
      canvas.drawCircle(c, 5.9, fill(color));
      canvas.drawCircle(c, 5.9, ink(thin + 0.3));
    }
  }
  // The fourth, falling in, having the time of its life.
  for (final x in [31.4, 56.4]) {
    keyed(
      canvas,
      Path()
        ..moveTo(x, 3)
        ..lineTo(x, 10.6),
      1.8,
    );
  }
  const c = Offset(43.9, 16.4);
  cel(canvas, oval(c, 11.6, 11.6), sun, depth: 2.6);
  glint(canvas, c + const Offset(-7.4, -3), c + const Offset(-5.4, -6.6));
  eyes(canvas, c + const Offset(0, -2.6), gap: 9.4, size: 0.98, look: const Offset(0, 0.6));
  grin(canvas, c + const Offset(0, 2.6), 9, 5);
  sparkle(canvas, const Offset(13, 15.5), 5.4);
}
