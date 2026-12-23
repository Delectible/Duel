import 'package:flutter/material.dart';

import '../store/cosmetics.dart';
import '../theme/sight.dart';
import '../theme/toon.dart';
import 'package:duel_engine/cards.dart';

const cardRed = Color(0xFFE23B48);
const cardBlack = Toon.inkLight;
const cardGreen = Color(0xFF16803C);
const cardBlue = Color(0xFF1F63D6);

/// What [suit] is printed in: red and black, or a colour each
/// ([Sight.fourColours]).
Color suitColour(Suit suit) => Sight.fourColours
    ? switch (suit) {
        Suit.spades => cardBlack,
        Suit.hearts => cardRed,
        Suit.diamonds => cardBlue,
        Suit.clubs => cardGreen,
      }
    : suit.isRed
    ? cardRed
    : cardBlack;
const cardGold = Color(0xFFD9A93A);

/// Cards inside draw gold-trimmed (the high-roller tables): a gold edge
/// and inner line on the face, a black back with gold lines.
class GoldCards extends InheritedWidget {
  const GoldCards({super.key, required super.child, this.on = true});

  final bool on;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GoldCards>()?.on ?? false;

  @override
  bool updateShouldNotify(GoldCards old) => old.on != on;
}

/// A suit symbol drawn as a path (Fredoka has no suit glyphs), filling a
/// square of [size].
class SuitIcon extends StatelessWidget {
  const SuitIcon(this.suit, {super.key, required this.size, this.color, this.onLight = false});

  final Suit suit;
  final double size;
  final Color? color;

  /// On a light surface (a card face, a yellow chip): never needs an outline.
  final bool onLight;

  @override
  Widget build(BuildContext context) {
    final fill = color ?? suitColour(suit);
    // Dark suits off the card in dark mode get a light outline so they
    // stand out from dark buttons, the felt and the overlays.
    final outline = !onLight && Toon.dark && fill.computeLuminance() < 0.1;
    return CustomPaint(
      size: Size.square(size),
      painter: _SuitPainter(suit, fill, outline ? Toon.cardFace : null),
    );
  }
}

class _SuitPainter extends CustomPainter {
  _SuitPainter(this.suit, this.color, this.outline);

  final Suit suit;
  final Color color;
  final Color? outline;

  @override
  void paint(Canvas canvas, Size size) {
    final path = suitPath(suit, size.width);
    if (outline != null) {
      canvas.drawPath(
        path,
        Paint()
          ..color = outline!
          ..style = PaintingStyle.stroke
          ..strokeWidth = (size.width * 0.14).clamp(1.5, 6.0)
          ..strokeJoin = StrokeJoin.round,
      );
    }
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SuitPainter old) => old.suit != suit || old.color != color || old.outline != outline;
}

/// The suit's outline in a [s] x [s] square.
Path suitPath(Suit suit, double s) {
  Path heart(bool flip) {
    final p = Path()
      ..moveTo(0.5, 0.95)
      ..cubicTo(0.18, 0.72, 0.0, 0.52, 0.04, 0.32)
      ..cubicTo(0.08, 0.1, 0.38, 0.02, 0.5, 0.26)
      ..cubicTo(0.62, 0.02, 0.92, 0.1, 0.96, 0.32)
      ..cubicTo(1.0, 0.52, 0.82, 0.72, 0.5, 0.95)
      ..close();
    return flip
        ? p.transform(
            (Matrix4.identity()
                  ..translateByDouble(0, 1, 0, 1)
                  ..scaleByDouble(1, -1, 1, 1))
                .storage,
          )
        : p;
  }

  final Path unit;
  switch (suit) {
    case Suit.hearts:
      unit = heart(false);
    case Suit.spades:
      unit = Path()
        ..addPath(
          heart(true).transform(
            (Matrix4.identity()
                  ..translateByDouble(0.04, -0.06, 0, 1)
                  ..scaleByDouble(0.92, 0.88, 1, 1))
                .storage,
          ),
          Offset.zero,
        )
        ..addPath(_stem(), Offset.zero);
    case Suit.diamonds:
      unit = Path()
        ..moveTo(0.5, 0.02)
        ..quadraticBezierTo(0.7, 0.3, 0.9, 0.5)
        ..quadraticBezierTo(0.7, 0.7, 0.5, 0.98)
        ..quadraticBezierTo(0.3, 0.7, 0.1, 0.5)
        ..quadraticBezierTo(0.3, 0.3, 0.5, 0.02)
        ..close();
    case Suit.clubs:
      unit = Path()
        ..addOval(Rect.fromCircle(center: const Offset(0.5, 0.27), radius: 0.22))
        ..addOval(Rect.fromCircle(center: const Offset(0.26, 0.56), radius: 0.22))
        ..addOval(Rect.fromCircle(center: const Offset(0.74, 0.56), radius: 0.22))
        ..addRect(const Rect.fromLTRB(0.4, 0.4, 0.6, 0.6))
        ..addPath(_stem(), Offset.zero);
  }
  return unit.transform(Matrix4.diagonal3Values(s, s, 1).storage);
}

Path _stem() => Path()
  ..moveTo(0.5, 0.55)
  ..quadraticBezierTo(0.48, 0.85, 0.3, 0.98)
  ..lineTo(0.7, 0.98)
  ..quadraticBezierTo(0.52, 0.85, 0.5, 0.55)
  ..close();

/// A playing card, [width] wide (height = 1.4 x width). Face down shows the
/// Duel back. [glow] rings it (winning cards), [dim] fades it.
class CardView extends StatelessWidget {
  const CardView({
    super.key,
    required this.card,
    required this.width,
    this.faceUp = true,
    this.glow = false,
    this.dim = false,
  });

  final PlayingCard? card;
  final double width;
  final bool faceUp;
  final bool glow;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final w = width, h = width * 1.4;
    final r = w * 0.14;
    final c = card;
    final border = (w * 0.05).clamp(1.5, 2.5);
    final gold = GoldCards.of(context);
    Widget face;
    if (!faceUp || c == null) {
      face = _CardBack(width: w, radius: r, border: border, gold: gold);
    } else {
      final color = suitColour(c.suit);
      face = Container(
        decoration: BoxDecoration(
          color: Toon.cardFace,
          borderRadius: BorderRadius.circular(r),
          border: Border.all(color: gold ? cardGold : Toon.inkLight, width: gold ? border * 1.3 : border),
        ),
        child: Stack(
          children: [
            if (gold)
              Positioned.fill(
                child: Padding(
                  padding: EdgeInsets.all(w * 0.05),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(r * 0.7),
                      border: Border.all(color: cardGold.withValues(alpha: 0.7), width: 1),
                    ),
                  ),
                ),
              ),
            Positioned(
              left: w * 0.1,
              top: w * 0.05,
              child: Column(
                children: [
                  Text(
                    c.rankLabel,
                    style: Toon.text(w * (c.rank == 10 ? 0.36 : 0.42), weight: FontWeight.w700, color: color),
                  ),
                  // Small cards: the big suit alone (a tiny one reads as a smudge).
                  if (w >= 44) SuitIcon(c.suit, size: w * 0.24, onLight: true),
                ],
              ),
            ),
            Positioned(
              right: w * 0.08,
              bottom: w * 0.08,
              child: SuitIcon(c.suit, size: w * 0.48, onLight: true),
            ),
          ],
        ),
      );
    }
    // The glow: a yellow ring just outside the card, its corners following
    // the card's.
    final gap = (w * 0.07).clamp(2.0, 4.0);
    // On its own layer: cards slide, flip and fan a lot, and a card's
    // paths needn't be drawn again each time it moves.
    // A screen reader says the card ("Queen of hearts"), not its two glyphs.
    return Semantics(
      label: faceUp && c != null ? cardName(c) : 'A card, face down',
      excludeSemantics: true,
      child: _layers(w, h, r, gap, face),
    );
  }

  Widget _layers(double w, double h, double r, double gap, Widget face) {
    return RepaintBoundary(
      child: AnimatedOpacity(
        duration: Motion.of(const Duration(milliseconds: 250)),
        opacity: dim ? 0.45 : 1,
        child: SizedBox(
          width: w,
          height: h,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(r),
                    boxShadow: [
                      BoxShadow(color: Toon.ink.withValues(alpha: 0.35), offset: Offset(0, w * 0.05)),
                    ],
                  ),
                  child: face,
                ),
              ),
              Positioned(
                left: -gap,
                top: -gap,
                right: -gap,
                bottom: -gap,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    duration: Motion.of(const Duration(milliseconds: 250)),
                    opacity: glow ? 1 : 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(r + gap),
                        border: Border.all(color: Toon.yellow, width: gap),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CardBack extends StatelessWidget {
  const _CardBack({required this.width, required this.radius, required this.border, this.gold = false});

  final bool gold;
  final double width;
  final double radius;
  final double border;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: gold ? const Color(0xFF1E1B1A) : CardBack.chosen.color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: gold ? cardGold : Toon.inkLight, width: border),
    ),
    padding: EdgeInsets.all(width * 0.08),
    child: Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius * 0.6),
        border: Border.all(color: gold ? cardGold : Toon.cardFace, width: (width * 0.04).clamp(1, 2)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius * 0.6),
        child: CustomPaint(
          painter: BackPatternPainter(CardBack.chosen, gold: gold),
          child: const SizedBox.expand(),
        ),
      ),
    ),
  );
}
