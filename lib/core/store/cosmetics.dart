import 'dart:math';

import 'package:flutter/material.dart';

import '../theme/ghost_mark.dart';
import '../theme/toon.dart';

/// The pattern printed on a card back.
enum BackPattern { lattice, stripes, dots, stars, ghosts, diamonds }

/// Card backs from the store: every face-down card in every game wears the
/// one you pick (black tables keep their gold ones).
enum CardBack {
  classic('Classic red', Toon.red, BackPattern.lattice, Toon.cardFace),
  navy('Navy', Color(0xFF2F5FB3), BackPattern.lattice, Toon.cardFace),
  stripes('Mint stripes', Color(0xFF2FA36B), BackPattern.stripes, Toon.cardFace),
  polka('Polka', Color(0xFF9B6BFF), BackPattern.dots, Toon.cardFace),
  stars('Starry night', Color(0xFF23264A), BackPattern.stars, Toon.yellow),
  ghost('Ghosts', Color(0xFF17171D), BackPattern.ghosts, Colors.white),
  royal('Royal', Color(0xFF6E1F2E), BackPattern.diamonds, Color(0xFFD9A93A));

  const CardBack(this.label, this.color, this.pattern, this.ink);

  final String label;
  final Color color;
  final BackPattern pattern;
  final Color ink;

  /// What face-down cards wear now (the account sets it).
  static CardBack chosen = classic;
}

/// Table felts from the store: the card games' tables (Crazy Eights, Go
/// Fish, Spades, Goofspiel, Blitz) wear the one you pick. Casino tables
/// keep their stake colours.
enum TableFelt {
  classic('Classic green', Color(0xFF3DA35D), Color(0xFFB0703A)),
  ocean('Ocean', Color(0xFF2C7FB8), Color(0xFF6B4A2E)),
  berry('Berry', Color(0xFFB0344A), Color(0xFF4A2A22)),
  teal('Lagoon', Color(0xFF1E9C94), Color(0xFF8A5A32)),
  desert('Saloon', Color(0xFFC07A3C), Color(0xFF5A3A1E)),
  plum('Plum', Color(0xFF7A4FB5), Color(0xFF3E2A1E)),
  midnight('Midnight', Color(0xFF262A44), Color(0xFF15151B));

  const TableFelt(this.label, this.felt, this.rail);

  final String label;
  final Color felt, rail;

  /// What the card tables wear now (the account sets it).
  static TableFelt get chosen => _chosen;
  static TableFelt _chosen = classic;
  static set chosen(TableFelt f) {
    _chosen = f;
    Toon.useFelt(f.felt, f.rail);
  }
}

/// Dice from the store: every die on every table is thrown in the colour you
/// pick (Bank!, Farkle, Liar's Dice, Mahjong, the dice tray).
enum DiceStyle {
  classic('Classic', Toon.cardFace, Toon.inkLight, Toon.red),
  cherry('Cherry', Color(0xFFD8343C), Colors.white),
  ocean('Ocean', Color(0xFF2E86D1), Colors.white),
  mint('Mint', Color(0xFF7FD9B0), Color(0xFF17402F)),
  tangerine('Tangerine', Color(0xFFFF9A3D), Color(0xFF4A2408)),
  bubblegum('Bubblegum', Color(0xFFFF9CC8), Color(0xFF7A1650)),
  grape('Grape', Color(0xFF7A4FD0), Color(0xFFF3E6FF)),
  midnight('Midnight', Color(0xFF2A2D4C), Color(0xFFF2C14E)),
  gold('Solid gold', Color(0xFFE9B93C), Color(0xFF4A3208));

  const DiceStyle(this.label, this.color, this.pip, [this._one]);

  final String label;
  final Color color, pip;
  final Color? _one;

  /// The lone pip on a one.
  Color get one => _one ?? pip;

  /// What the dice wear now (the account sets it).
  static DiceStyle chosen = classic;
}

/// Chip designs from the store, for poker, Blackjack and the chip bank. The
/// colours stay what they're worth; only what's stamped on them changes.
enum ChipStyle {
  classic('Classic'),
  candy('Candy stripe'),
  dots('Dotty'),
  diamonds('Diamond'),
  suits('Suited'),
  stars('Star'),
  royal('Royal');

  const ChipStyle(this.label);

  final String label;

  static const _gold = Color(0xFFF2C14E);

  /// What the chips wear now (the account sets it).
  static ChipStyle chosen = classic;

  /// Stripes round a chip's edge (on the half you see), and how wide each
  /// is (of the chip's width).
  (int, double) get edge => switch (this) {
    candy => (9, 0.07),
    dots => (7, 0.06),
    royal => (3, 0.16),
    _ => (5, 0.11),
  };

  /// What the edge and rim are stamped in, on a chip of [color].
  Color ink(Color color) => this == royal
      ? (color == Toon.yellow ? Toon.inkLight : _gold)
      : (color.computeLuminance() > 0.6 ? Toon.red : Colors.white);

  /// The face of a chip [w] wide seen from a little above, centred at [c]
  /// (half as tall as it's wide): the rim, and what's in the middle.
  void paintFace(Canvas canvas, Offset c, double w, Color color) {
    final stamp = Paint()..color = ink(color);
    canvas.save();
    // (Drawn round, squashed to the angle it's seen from.)
    canvas.translate(c.dx, c.dy);
    canvas.scale(w, w * 0.5);
    void rim(int n, void Function(Offset p, double a) mark) {
      for (var k = 0; k < n; k++) {
        final a = k * 2 * pi / n + 0.3;
        mark(Offset(cos(a) * 0.4, sin(a) * 0.4), a);
      }
    }

    void spin(Offset p, double a, VoidCallback draw) {
      canvas.save();
      canvas.translate(p.dx, p.dy);
      canvas.rotate(a);
      draw();
      canvas.restore();
    }

    void ring(double r, double width, [double alpha = 1]) => canvas.drawCircle(
      Offset.zero,
      r,
      Paint()
        ..color = stamp.color.withValues(alpha: alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = width,
    );

    switch (this) {
      case classic:
        break;
      case candy:
        rim(
          12,
          (p, a) => spin(p, a, () => canvas.drawRect(const Rect.fromLTRB(-0.09, -0.045, 0.09, 0.045), stamp)),
        );
        canvas.drawCircle(Offset.zero, 0.15, stamp);
      case dots:
        rim(9, (p, _) => canvas.drawCircle(p, 0.052, stamp));
        ring(0.2, 0.05);
      case diamonds:
        rim(6, (p, a) => spin(p, a, () => canvas.drawPath(_diamond(0.085, 0.06), stamp)));
        canvas.drawPath(_diamond(0.2, 0.16), stamp);
      case suits:
        rim(
          4,
          (p, a) => spin(p, a, () => canvas.drawRect(const Rect.fromLTRB(-0.07, -0.1, 0.07, 0.1), stamp)),
        );
        canvas.drawCircle(Offset.zero, 0.27, stamp);
        canvas.drawPath(_spade, Paint()..color = Color.lerp(color, Colors.black, 0.55)!);
      case stars:
        rim(5, (p, _) => canvas.drawPath(_starAt(p, 0.075), stamp));
        canvas.drawPath(_starAt(Offset.zero, 0.24), stamp);
      case royal:
        ring(0.42, 0.07);
        ring(0.29, 0.025, 0.8);
        canvas.drawPath(_crown, stamp);
    }
    canvas.restore();
  }

  static Path _diamond(double w, double h) => Path()
    ..moveTo(-w, 0)
    ..lineTo(0, -h)
    ..lineTo(w, 0)
    ..lineTo(0, h)
    ..close();

  static Path _starAt(Offset c, double r) => Path()
    ..addPolygon([
      for (var i = 0; i < 10; i++) c + Offset.fromDirection(-pi / 2 + i * pi / 5, i.isEven ? r : r * 0.45),
    ], true);

  static final _spade = Path()
    ..moveTo(0, -0.19)
    ..cubicTo(0.03, -0.08, 0.17, -0.03, 0.17, 0.06)
    ..cubicTo(0.17, 0.14, 0.06, 0.14, 0.02, 0.08)
    ..lineTo(0.06, 0.19)
    ..lineTo(-0.06, 0.19)
    ..lineTo(-0.02, 0.08)
    ..cubicTo(-0.06, 0.14, -0.17, 0.14, -0.17, 0.06)
    ..cubicTo(-0.17, -0.03, -0.03, -0.08, 0, -0.19)
    ..close();

  static final _crown = Path()
    ..addPolygon(const [
      Offset(-0.18, 0.13),
      Offset(-0.2, -0.1),
      Offset(-0.09, 0),
      Offset(0, -0.17),
      Offset(0.09, 0),
      Offset(0.2, -0.1),
      Offset(0.18, 0.13),
    ], true);
}

/// A card back's pattern, inside its border.
class BackPatternPainter extends CustomPainter {
  BackPatternPainter(this.back, {this.gold = false});

  final CardBack back;
  final bool gold;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final ink = (gold ? const Color(0xFFD9A93A) : back.ink).withValues(alpha: 0.4);
    final paint = Paint()..color = ink;
    switch (gold ? BackPattern.lattice : back.pattern) {
      case BackPattern.lattice:
        paint.strokeWidth = w * 0.08;
        final step = w / 3;
        for (var x = -h; x < w + h; x += step) {
          canvas.drawLine(Offset(x, 0), Offset(x + h, h), paint);
          canvas.drawLine(Offset(x + h, 0), Offset(x, h), paint);
        }
      case BackPattern.stripes:
        paint.strokeWidth = w * 0.12;
        for (var x = -h; x < w + h; x += w / 2.5) {
          canvas.drawLine(Offset(x, 0), Offset(x + h, h), paint);
        }
      case BackPattern.dots:
        final r = w * 0.09, step = w / 3;
        for (var y = step / 2, row = 0; y < h + r; y += step * 0.8, row++) {
          for (var x = row.isEven ? step / 2 : 0.0; x < w + r; x += step) {
            canvas.drawCircle(Offset(x, y), r, paint);
          }
        }
      case BackPattern.stars:
        final rng = Random(7);
        paint.color = back.ink.withValues(alpha: 0.85);
        for (var i = 0; i < 9; i++) {
          final c = Offset(rng.nextDouble() * w, rng.nextDouble() * h);
          _star(canvas, c, w * (0.05 + rng.nextDouble() * 0.06), paint);
        }
        canvas.drawCircle(
          Offset(w * 0.68, h * 0.25),
          w * 0.13,
          Paint()..color = back.ink.withValues(alpha: 0.9),
        );
        canvas.drawCircle(Offset(w * 0.74, h * 0.21), w * 0.12, Paint()..color = back.color);
      case BackPattern.ghosts:
        final body = GhostPainter.body();
        final s = w * 0.36 / 112;
        for (final (i, c) in [
          Offset(w * 0.28, h * 0.25),
          Offset(w * 0.72, h * 0.5),
          Offset(w * 0.3, h * 0.78),
        ].indexed) {
          canvas.save();
          canvas.translate(c.dx, c.dy);
          canvas.rotate(i.isEven ? -0.2 : 0.2);
          canvas.scale(s);
          canvas.translate(-96, -100);
          canvas.drawPath(body, Paint()..color = back.ink.withValues(alpha: 0.75));
          final eye = Paint()..color = back.color;
          canvas.drawOval(Rect.fromCenter(center: const Offset(72, 94), width: 20, height: 28), eye);
          canvas.drawOval(Rect.fromCenter(center: const Offset(108, 94), width: 20, height: 28), eye);
          canvas.restore();
        }
      case BackPattern.diamonds:
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(1, w * 0.03)
          ..color = back.ink.withValues(alpha: 0.8);
        final c = Offset(w / 2, h / 2);
        for (final k in [0.42, 0.28, 0.14]) {
          canvas.drawPath(
            Path()..addPolygon([
              c + Offset(0, -h * k),
              c + Offset(w * k, 0),
              c + Offset(0, h * k),
              c + Offset(-w * k, 0),
            ], true),
            paint,
          );
        }
    }
  }

  static void _star(Canvas canvas, Offset c, double r, Paint paint) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final a = -pi / 2 + i * pi / 5;
      final d = i.isEven ? r : r * 0.45;
      final p = c + Offset(cos(a) * d, sin(a) * d);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path..close(), paint);
  }

  @override
  bool shouldRepaint(BackPatternPainter old) => old.back != back || old.gold != gold;
}
