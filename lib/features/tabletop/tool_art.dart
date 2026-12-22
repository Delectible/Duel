import 'package:flutter/material.dart';

import '../../core/theme/toon.dart';
import '../../games/art_kit.dart';

/// The Tabletop tools' pictures: the games' family (`art_kit.dart` has the
/// language), one object each, alive, doing its job. 72 x 64, one painter
/// on its own layer, nothing that moves. (Bank! at the table is the game's
/// own piggy: `BankArt`.)

const _steel = Color(0xFFDCE6F0);
const _pink = Color(0xFFFF9CAB);

// --- Score counter: the pencil, pleased with its tally -------------------------

class ScoreArt extends StatelessWidget {
  const ScoreArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_score);
}

void _score(Canvas canvas) {
  ground(canvas, const Offset(31, 61), 27);
  // The pad: five, and two more.
  at(canvas, const Offset(22.6, 36.6), -0.08, () {
    final pad = cardPath(35, 45, 3.8);
    cel(canvas, pad, cream, width: 0, depth: 2);
    canvas.save();
    canvas.clipPath(pad);
    canvas.drawRect(const Rect.fromLTRB(-18, -23, 18, -15.4), fill(Toon.red));
    canvas.restore();
    canvas.drawPath(pad, ink());
    for (final x in [-10.0, -5.4, -0.8, 3.8]) {
      canvas.drawLine(Offset(x, -8.4), Offset(x, 3), ink(2));
    }
    canvas.drawLine(const Offset(-13.4, 1.4), const Offset(7.2, -6.8), ink(2, Toon.red));
    for (final x in [-10.0, -5.4]) {
      canvas.drawLine(Offset(x, 8.4), Offset(x, 18), ink(2));
    }
  });
  // The pencil, point still on the paper.
  at(canvas, const Offset(47.6, 30.4), 0.42, () {
    cel(canvas, rrect(const Offset(0, -23.4), 17, 11, 4.2), _pink, depth: 1.6);
    final point = poly(const [Offset(-8.5, 13.6), Offset(8.5, 13.6), Offset(0, 28.4)]);
    cel(canvas, point, cream, depth: 1.6);
    canvas.drawPath(poly(const [Offset(-2.5, 24), Offset(2.5, 24), Offset(0, 28.4)]), fill(inkColor));
    cel(canvas, rrect(const Offset(0, -2), 17, 32.4, 2.6), sun, depth: 2.4);
    shape(canvas, rrect(const Offset(0, -18.2), 17.6, 4.6, 1.2), _steel, thin);
    glint(canvas, const Offset(-5, 4), const Offset(-5, 10));
    // Looking over its work.
    eyes(canvas, const Offset(0, -8), gap: 7.6, size: 0.88, look: const Offset(-0.9, 0.7));
    smile(canvas, const Offset(-0.4, -1.4), 6.4, 1.6);
  });
  sparkle(canvas, const Offset(9.5, 8.5), 4.8);
}

// --- Who goes first: the foam finger, sure it's you ----------------------------

class FirstArt extends StatelessWidget {
  const FirstArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_first);
}

final _mitt = Path.combine(
  PathOperation.union,
  Path.combine(
    PathOperation.union,
    rrect(const Offset(1, 9.4), 36, 29, 10),
    rrect(const Offset(-6.6, -14.6), 14, 31, 7),
  ),
  oval(const Offset(19.4, 5), 6.4, 8.6),
);

void _first(Canvas canvas) {
  ground(canvas, const Offset(36, 61.2), 21);
  at(canvas, const Offset(35, 34.4), -0.1, () {
    // The cuff, then the hand with one finger up.
    cel(canvas, rrect(const Offset(1, 23), 25, 8, 3), cream, depth: 1.4);
    cel(canvas, _mitt, sun, depth: 3);
    glint(canvas, const Offset(-9.6, -24), const Offset(-9.6, -17));
    for (final x in [5.4, 12.0]) {
      canvas.drawLine(Offset(x, -4.2), Offset(x, -0.6), ink(thin));
    }
    // Me! Me!
    eyes(canvas, const Offset(0.6, 7), gap: 11.4, size: 1.08, look: const Offset(-0.6, -0.8));
    grin(canvas, const Offset(0.6, 12.8), 10.4, 4.8);
  });
  sparkle(canvas, const Offset(54, 10.5), 5.2);
  sparkle(canvas, const Offset(9.5, 24), 3.6);
}

// --- Team picker: two sides, sizing each other up --------------------------------

class TeamsArt extends StatelessWidget {
  const TeamsArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_teams);
}

/// A pawn standing on the origin, [k] times the size.
Path _pawn(double k) => Path.combine(
  PathOperation.union,
  Path.combine(
    PathOperation.union,
    oval(Offset(0, -34 * k), 9.4 * k, 9.4 * k),
    Path()
      ..moveTo(-4.6 * k, -27 * k)
      ..cubicTo(-4.6 * k, -17 * k, -12 * k, -12 * k, -12.4 * k, -4 * k)
      ..lineTo(12.4 * k, -4 * k)
      ..cubicTo(12 * k, -12 * k, 4.6 * k, -17 * k, 4.6 * k, -27 * k)
      ..close(),
  ),
  rrect(Offset(0, -3.4 * k), 29 * k, 6.8 * k, 3 * k),
);

void _teams(Canvas canvas) {
  ground(canvas, const Offset(36, 61.2), 31);
  // (Two characters, the one exception: a team of one isn't a team.)
  at(canvas, const Offset(51.6, 59.6), 0.07, () {
    cel(canvas, _pawn(1), Toon.blue, depth: 2.6);
    eyes(canvas, const Offset(-1, -34.6), gap: 7.4, size: 0.84, look: const Offset(-1.2, 0), lid: 0.34);
    canvas.drawLine(const Offset(-3.6, -28.6), const Offset(0.6, -28.6), ink(thin + 0.2));
  });
  at(canvas, const Offset(22.4, 60), -0.07, () {
    cel(canvas, _pawn(1.14), Toon.red, depth: 2.8);
    glint(canvas, const Offset(-6.6, -40), const Offset(-4.4, -43.6));
    eyes(canvas, const Offset(1, -39.6), gap: 8.2, size: 0.92, look: const Offset(1.2, 0));
    smile(canvas, const Offset(1.6, -33.4), 6.4, 1.5);
  });
  sparkle(canvas, const Offset(38, 9.5), 5);
}

// --- Dice tray: one more bounce ----------------------------------------------------

class DiceArt extends StatelessWidget {
  const DiceArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_dice);
}

void _die(Canvas canvas, Offset c, double size, double angle, Color color, Color pip, List<Offset> dots) =>
    at(canvas, c, angle, () {
      cel(canvas, rrect(Offset.zero, size, size, size * 0.24), color, depth: size * 0.11);
      for (final p in dots) {
        canvas.drawCircle(p, size * 0.1, fill(pip));
      }
    });

void _dice(Canvas canvas) {
  ground(canvas, const Offset(36, 61.4), 33, 2.2);
  // The tray: its back rail, its felt.
  cel(canvas, rrect(const Offset(36, 46.4), 68, 21, 7), oak, depth: 2);
  shape(canvas, rrect(const Offset(36, 46), 58, 12, 4), Toon.feltClassic, thin);
  // One landed.
  _die(canvas, const Offset(53.4, 39.4), 15.5, 0.2, cream, inkColor, pips(5, 15.5));
  // The front rail.
  cel(canvas, rrect(const Offset(36, 55), 68, 11, 5), oak, depth: 2);
  // One still up.
  for (final (a, b, c) in [
    (const Offset(42, 7), const Offset(48, 10.6), const Offset(50, 16.6)),
    (const Offset(45.6, 2.6), const Offset(53.6, 6.6), const Offset(56, 14)),
  ]) {
    keyed(
      canvas,
      Path()
        ..moveTo(a.dx, a.dy)
        ..quadraticBezierTo(b.dx, b.dy - 2, c.dx, c.dy),
      1.8,
    );
  }
  _die(canvas, const Offset(24.6, 21), 27, -0.26, Toon.blue, cream, pips(4, 29.5));
  at(canvas, const Offset(24.6, 21), -0.26, () {
    glint(canvas, const Offset(-9.6, -5.4), const Offset(-8.4, -9.4));
    // Whee.
    eyes(canvas, const Offset(0, -3), gap: 8.6, size: 0.98, look: const Offset(0, -0.6));
    canvas.drawOval(Rect.fromCenter(center: const Offset(0, 5), width: 5.2, height: 5.8), fill(inkColor));
  });
  sparkle(canvas, const Offset(63.5, 26), 4.4);
}

// --- Coin flip: heads, and loving it -------------------------------------------------

class CoinArt extends StatelessWidget {
  const CoinArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_coin);
}

void _coin(Canvas canvas) {
  ground(canvas, const Offset(36, 61.2), 14, 2.2);
  // How fast it's coming down.
  for (final (x, y) in [(25.0, 51.0), (36.0, 54.4), (47.0, 51.0)]) {
    keyed(
      canvas,
      Path()
        ..moveTo(x, y - 5.6)
        ..lineTo(x, y),
      1.8,
    );
  }
  at(canvas, const Offset(36, 24.6), -0.2, () {
    // Its edge, then its face.
    shape(canvas, oval(const Offset(0, 4.6), 22, 18.6), shadeOf(_steel));
    cel(canvas, oval(Offset.zero, 22, 18.6), _steel, depth: 2.6);
    canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 35, height: 28.4), ink(thin));
    glint(canvas, const Offset(-15.4, -5), const Offset(-11.6, -10.4));
    eyeShut(canvas, const Offset(-5.4, -2.6), size: 1.1);
    eyeShut(canvas, const Offset(5.4, -2.6), size: 1.1);
    grin(canvas, const Offset(0, 1.6), 11, 5.2);
  });
  sparkle(canvas, const Offset(62.5, 12), 5);
  sparkle(canvas, const Offset(8.5, 38), 3.8);
}

// --- Spinner: watching the pointer -----------------------------------------------------

class WheelArt extends StatelessWidget {
  const WheelArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_wheel);
}

const _hub = Offset(36, 35.6);
const _rim = 22.6;
final _wheelShade = Path.combine(
  PathOperation.difference,
  oval(_hub, _rim, _rim),
  oval(_hub + const Offset(-2.8, -2.2), _rim, _rim),
);

void _wheel(Canvas canvas) {
  ground(canvas, const Offset(36, 61.6), 20, 2.2);
  cel(canvas, rrect(const Offset(36, 58.6), 30, 5.6, 2.4), oak, depth: 1.2);
  // Six choices.
  final disc = Rect.fromCircle(center: _hub, radius: _rim);
  for (final (i, color) in [Toon.red, sun, Toon.blue, Toon.red, sun, Toon.blue].indexed) {
    canvas.drawArc(disc, deg(i * 60 - 90), deg(60), true, fill(color));
  }
  canvas.drawPath(_wheelShade, Paint()..color = inkColor.withValues(alpha: 0.2));
  for (var i = 0; i < 6; i++) {
    canvas.drawLine(_hub, _hub + Offset.fromDirection(deg(i * 60 - 90), _rim), ink(thin));
  }
  canvas.drawCircle(_hub, _rim, ink());
  glint(canvas, _hub + const Offset(-17.6, -5.6), _hub + const Offset(-14, -12));
  // The hub, eyes on the pointer.
  canvas.drawCircle(_hub, 10, fill(cream));
  canvas.drawCircle(_hub, 10, ink());
  eyes(canvas, _hub + const Offset(0, -1.6), gap: 7.4, size: 0.84, look: const Offset(0, -1.1));
  smile(canvas, _hub + const Offset(0, 4.4), 5.4, 1.2);
  // The pointer.
  cel(canvas, poly(const [Offset(29.6, 3.6), Offset(42.4, 3.6), Offset(36, 17.6)]), cream, depth: 1.4);
  sparkle(canvas, const Offset(63.5, 11), 4.8);
}

// --- Card dealer: the deck in the eyeshade ----------------------------------------------

class DealerArt extends StatelessWidget {
  const DealerArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_dealer);
}

void _dealer(Canvas canvas) {
  ground(canvas, const Offset(29, 61.2), 21);
  // Two dealt, face down.
  at(canvas, const Offset(54.6, 20.6), 0.5, () => cardBack(canvas, 14, 19.5, Toon.red, r: 3));
  at(canvas, const Offset(61.6, 42.6), 1.0, () => cardBack(canvas, 14, 19.5, Toon.red, r: 3));
  at(canvas, const Offset(25.6, 36.6), -0.09, () {
    // The deck: the cards under the top one.
    for (final i in [2.0, 1.0]) {
      shape(canvas, cardPath(32, 43, 4.2).shift(Offset(i * 2.3, i * 1.7)), cream);
    }
    cel(canvas, cardPath(32, 43, 4.2), cream, depth: 1.8);
    canvas.drawPath(rrect(Offset.zero, 25.6, 36.6, 2.2), fill(Toon.red));
    // Cool as you like, under the eyeshade.
    eyes(canvas, const Offset(0.6, 6.4), gap: 10, size: 1.05, lid: 0.3, look: const Offset(1.3, 0));
    canvas.drawPath(
      Path()
        ..moveTo(-3.6, 13.6)
        ..quadraticBezierTo(1.6, 16.2, 5.6, 12.4),
      ink(thin + 0.4),
    );
    // The eyeshade: its band, its bill out past both sides.
    cel(canvas, rrect(const Offset(0, -10), 33.6, 5, 2.4), shadeOf(Toon.green), depth: 1.2);
    final bill = Path()
      ..moveTo(-25.6, -8.6)
      ..cubicTo(-16, 8.4, 16, 8.4, 25.6, -8.6)
      ..cubicTo(13, -4, -13, -4, -25.6, -8.6)
      ..close();
    cel(canvas, bill, Toon.green, depth: 1.6);
    glint(canvas, const Offset(-13.6, -2.4), const Offset(-9, -0.6), 1.6);
  });
  sparkle(canvas, const Offset(9.5, 8.5), 4.6);
}

// --- Chip bank: a bank, on columns of chips ------------------------------------------------

class ChipsArt extends StatelessWidget {
  const ChipsArt({super.key});

  @override
  Widget build(BuildContext context) => icon(_chips);
}

void _chips(Canvas canvas) {
  ground(canvas, const Offset(36, 61.6), 33, 2.2);
  // Three stacks for columns.
  for (final (x, color) in [(16.6, Toon.red), (36.0, sun), (55.4, Toon.green)]) {
    for (var i = 0; i < 4; i++) {
      final c = Offset(x, 51.4 - i * 6.5);
      cel(canvas, rrect(c, 15.6, 6.5, 2.4), color, width: thin + 0.3, depth: 1.4);
      canvas.drawRect(Rect.fromCenter(center: c, width: 3.6, height: 3.8), fill(cream));
    }
  }
  cel(canvas, rrect(const Offset(36, 57.6), 62, 6.4, 2.6), cream, depth: 1.4);
  // The roof, minding the pot.
  cel(canvas, poly(const [Offset(4.6, 24), Offset(67.4, 24), Offset(36, 3.4)]), cream, depth: 2.2);
  cel(canvas, rrect(const Offset(36, 26.2), 64, 5.6, 2.2), cream, depth: 1.4);
  eyes(canvas, const Offset(36, 14.4), gap: 8.6, size: 0.82);
  smile(canvas, const Offset(36, 19.4), 5.6, 1.2);
}
