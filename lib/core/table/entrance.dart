import 'dart:math';

import 'package:flutter/material.dart';

import 'package:duel_engine/cards.dart' show Suit;

import '../cards/card_view.dart' show suitPath;
import '../theme/toon.dart';

/// How a game's colour covers the page you left and opens on its table.
enum _Way {
  /// Two cards sweep in from the sides and part again (card games).
  cards,

  /// A suit grows over everything; the table shows through the next one.
  spade,
  heart,
  diamond,

  /// Four suits' quarters shut and pull apart (Crazy Eights).
  quarters,

  /// The water comes up and goes down (Go Fish), or you dive (Sunk).
  wave,
  dive,

  /// Discs' columns drop in and drop out (Four in a Row).
  columns,

  /// Two halves meet along a lightning line (Blitz).
  bolt,

  /// Walls close in brick by brick (Mahjong).
  walls,

  /// Round, as a cup comes down over the dice and lifts (dice games).
  cup,

  /// Slanted strips, one after the other (BS, Goofspiel).
  strips,

  /// The table's own oval (poker, Blackjack).
  table,
}

const _ways = {
  'holdem': _Way.table,
  'tourney': _Way.table,
  'blackjack': _Way.cards,
  'spades': _Way.spade,
  'hearts': _Way.heart,
  'gofish': _Way.wave,
  'sunk': _Way.dive,
  'bs': _Way.strips,
  'crazy8': _Way.quarters,
  'gops': _Way.diamond,
  'blitz': _Way.bolt,
  'bank': _Way.cup,
  'farkle': _Way.cup,
  'liars': _Way.cup,
  'mahjong': _Way.walls,
  'connect4': _Way.columns,
};

/// From Play! to the table, in under a second: the game's colour covers the
/// page its own way, its tile art lands on it, and it opens on the table.
/// The table itself is only built once it's covered, so the deal starts as
/// you arrive (and building it can't make the movement stutter). Going back
/// is any page's way back. Reduce motion: straight there.
class TableRoute<T> extends MaterialPageRoute<T> {
  TableRoute({
    required this.game,
    required this.color,
    required this.art,
    required WidgetBuilder builder,
    super.settings,
  }) : super(builder: (_) => const SizedBox.shrink()) {
    _table = builder;
  }

  final String game;
  final Color color;
  final WidgetBuilder art;
  late final WidgetBuilder _table;

  /// How long it all takes, and the moment the page is covered.
  static const time = Duration(milliseconds: 820);
  static const covered = 0.42;

  final _calm = Motion.reduce;
  var _in = false;

  @override
  Duration get transitionDuration => _calm ? super.transitionDuration : time;

  /// Coming in, the page before stays put underneath (the colour covers
  /// it); going back is any page's.
  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) =>
      (_calm || _in) && super.canTransitionFrom(previousRoute);

  @override
  Widget buildContent(BuildContext context) =>
      _calm ? _table(context) : _Late(animation: controller!, builder: _table);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // (Its own clock: [animation] reads finished for the first frame, laid
    // out off the screen.)
    final clock = controller!;
    if (clock.isCompleted) _in = true;
    final entering = !_calm && !_in && clock.status != AnimationStatus.reverse;
    return Stack(
      fit: StackFit.expand,
      children: [
        super.buildTransitions(
          context,
          entering ? kAlwaysCompleteAnimation : animation,
          secondaryAnimation,
          child,
        ),
        if (entering)
          IgnorePointer(
            key: const Key('entrance'),
            child: ExcludeSemantics(
              child: _Entrance(animation: clock, game: game, color: color, art: art),
            ),
          ),
      ],
    );
  }
}

/// The table, from the moment the page is covered.
class _Late extends StatefulWidget {
  const _Late({required this.animation, required this.builder});

  final Animation<double> animation;
  final WidgetBuilder builder;

  @override
  State<_Late> createState() => _LateState();
}

class _LateState extends State<_Late> {
  var _ready = false;

  @override
  void initState() {
    super.initState();
    widget.animation.addListener(_check);
    _check();
  }

  void _check() {
    if (_ready || widget.animation.value < TableRoute.covered) return;
    widget.animation.removeListener(_check);
    mounted ? setState(() => _ready = true) : _ready = true;
  }

  @override
  void dispose() {
    widget.animation.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ready ? widget.builder(context) : const SizedBox.expand();
}

class _Entrance extends StatelessWidget {
  const _Entrance({required this.animation, required this.game, required this.color, required this.art});

  final Animation<double> animation;
  final String game;
  final Color color;
  final WidgetBuilder art;

  @override
  Widget build(BuildContext context) {
    final way = _ways[game] ?? _Way.cup;
    final size = MediaQuery.sizeOf(context);
    final box = (size.shortestSide * 0.52).clamp(140.0, 320.0);
    return RepaintBoundary(
      child: CustomPaint(
        painter: _Cover(animation, way, color),
        child: Center(
          child: AnimatedBuilder(
            animation: animation,
            builder: (context, child) {
              // In as the page is covered, a beat, and out of the way as
              // the table opens.
              final a = ((animation.value - 0.16) / 0.3).clamp(0.0, 1.0);
              final out = ((animation.value - 0.56) / 0.2).clamp(0.0, 1.0);
              if (a == 0 || out == 1) return const SizedBox.shrink();
              return _land(
                way,
                a,
                size,
                Transform.scale(scale: 1 - Curves.easeInBack.transform(out), child: child),
              );
            },
            child: RepaintBoundary(
              child: SizedBox.square(
                dimension: box,
                child: FittedBox(child: Builder(builder: art)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The art arrives as the game's own pieces would.
  static Widget _land(_Way way, double a, Size size, Widget child) {
    final e = Curves.easeOutCubic.transform(a), back = Curves.easeOutBack.transform(a);
    final far = size.height * 0.6;
    return switch (way) {
      // Dropped down the board, with a bounce.
      _Way.columns => Transform.translate(
        offset: Offset(0, -far * (1 - Curves.bounceOut.transform(a))),
        child: child,
      ),
      // Rolled in from the side.
      _Way.cup => Transform.translate(
        offset: Offset(-size.width * 0.8 * (1 - e), -sin(a * pi) * 40),
        child: Transform.rotate(angle: -2 * pi * (1 - e), child: child),
      ),
      // Leaps out of the water; sinks into it.
      _Way.wave => Transform.translate(
        offset: Offset(0, far * (1 - back)),
        child: Transform.rotate(angle: -0.5 * (1 - e), child: child),
      ),
      _Way.dive => Transform.translate(
        offset: Offset(sin(a * 3 * pi) * 10 * (1 - a), -far * (1 - e)),
        child: child,
      ),
      // Turned over like a card.
      _Way.cards || _Way.table || _Way.quarters => Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.001)
          ..rotateY((1 - e) * pi / 2),
        child: Transform.scale(scale: 0.7 + 0.3 * back, child: child),
      ),
      // Set down hard.
      _Way.bolt || _Way.walls => Transform.scale(
        scale: 1 + 1.4 * (1 - e),
        child: Opacity(opacity: e, child: child),
      ),
      // Pops up.
      _Way.spade || _Way.heart || _Way.diamond || _Way.strips => Transform.rotate(
        angle: 0.35 * (1 - back),
        child: Transform.scale(scale: back, child: child),
      ),
    };
  }
}

/// The colour over the page: in until [TableRoute.covered], held a moment,
/// then open.
class _Cover extends CustomPainter {
  _Cover(this.t, this.way, this.color) : super(repaint: t);

  final Animation<double> t;
  final _Way way;
  final Color color;

  static const _open = 0.58;

  @override
  void paint(Canvas canvas, Size size) {
    final v = t.value;
    if (v <= 0) return;
    final fill = Paint()..color = color;
    final line = Paint()
      ..color = Toon.inkLight
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeJoin = StrokeJoin.round;
    if (v >= TableRoute.covered && v <= _open) {
      canvas.drawRect(Offset.zero & size, fill);
      return;
    }
    final opening = v > _open;
    // 0: nothing covered, 1: all of it.
    final p = opening
        ? 1 - Curves.easeInOutCubic.transform((v - _open) / (1 - _open))
        : Curves.easeInOutCubic.transform(v / TableRoute.covered);
    canvas.clipRect(Offset.zero & size);
    final path = _path(size, p, opening);
    canvas
      ..drawPath(path, fill)
      ..drawPath(path, line);
  }

  Path _path(Size s, double p, bool opening) {
    final w = s.width, h = s.height, c = s.center(Offset.zero);
    final all = Rect.fromLTRB(-20, -20, w + 20, h + 20);
    // Grown from the middle; opening, it's the hole that grows.
    Path grown(Path Function(double k) shape) {
      if (!opening) return shape(p);
      return Path.combine(PathOperation.difference, Path()..addRect(all), shape(1 - p));
    }

    // Side of a suit big enough to cover the screen from its middle.
    final big = (w + h) * 1.9;
    Path suit(Suit which) => grown((k) {
      final side = max(1.0, big * k);
      final path = suitPath(which, side);
      // Its widest part over the middle (a spade's and a heart's is above
      // their own).
      final low = which == Suit.diamonds ? 0.0 : side * 0.1 * (which == Suit.hearts ? 0.6 : 1);
      return path.shift(c - path.getBounds().center + Offset(0, low));
    });
    switch (way) {
      case _Way.spade:
        return suit(Suit.spades);
      case _Way.heart:
        return suit(Suit.hearts);
      case _Way.diamond:
        return suit(Suit.diamonds);
      case _Way.table:
        // The oval, lying as the table does.
        return grown(
          (k) => Path()..addOval(Rect.fromCenter(center: c, width: w * 1.6 * k, height: h * 1.6 * k)),
        );
      case _Way.cup:
        final from = opening ? c : Offset(w / 2, h);
        final r = (from - Offset.zero).distance + 20;
        return grown((k) => Path()..addOval(Rect.fromCircle(center: from, radius: r * k)));
      case _Way.cards:
        // Two big cards, a little turned, from the left and the right.
        final path = Path();
        for (final side in [-1.0, 1.0]) {
          final x = c.dx + side * (w * 0.5 + (w + 80) * (1 - p));
          final card = Path()
            ..addRRect(
              RRect.fromRectAndRadius(
                Rect.fromCenter(center: Offset.zero, width: w + 60, height: h * 1.5 + 60),
                const Radius.circular(40),
              ),
            );
          final turn = Matrix4.translationValues(
            x,
            c.dy,
            0,
          ).multiplied(Matrix4.rotationZ(side * 0.25 * (1 - p)));
          path.addPath(card.transform(turn.storage), Offset.zero);
        }
        return path;
      case _Way.quarters:
        final path = Path();
        for (final (dx, dy) in const [(-1, -1), (1, -1), (-1, 1), (1, 1)]) {
          final off = Offset(dx * (w / 2 + 20) * (1 - p), dy * (h / 2 + 20) * (1 - p));
          path.addRect(
            Rect.fromLTRB(
              dx < 0 ? -20 : w / 2 - 1,
              dy < 0 ? -20 : h / 2 - 1,
              dx < 0 ? w / 2 + 1 : w + 20,
              dy < 0 ? h / 2 + 1 : h + 20,
            ).shift(off),
          );
        }
        return path;
      case _Way.wave || _Way.dive:
        // Up from below and down again; a dive carries on up past you.
        final up = way == _Way.dive && opening;
        final amp = min(26.0, h * 0.05);
        final edge = up ? h * p : h * (1 - p);
        final reach = edge + (up ? 1 : -1) * amp * (2 * p - 1);
        final path = Path()..moveTo(-20, up ? -20 : h + 20);
        for (var x = -20.0; x <= w + 20; x += 12) {
          path.lineTo(x, reach + sin(x / w * 3 * pi + p * 5) * amp);
        }
        return path
          ..lineTo(w + 20, up ? -20 : h + 20)
          ..close();
      case _Way.columns:
        final path = Path();
        const n = 7;
        for (var i = 0; i < n; i++) {
          // One after the other: from the middle out.
          final late = (i - n ~/ 2).abs() / n;
          final k = ((p * 1.5) - late).clamp(0.0, 1.0);
          final top = opening ? (h + 40) * (1 - k) - 20 : -20.0 - (h + 40) * (1 - k);
          path.addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(w / n * i - 1, top - 60, w / n + 2, h + 160),
              Radius.circular(w / n / 2),
            ),
          );
        }
        return path;
      case _Way.bolt:
        final path = Path();
        final away = (w / 2 + 80) * (1 - p);
        final zig = [
          for (var i = 0; i <= 6; i++) Offset(c.dx + (i.isEven ? 1 : -1) * w * 0.09, -20 + (h + 40) * i / 6),
        ];
        for (final side in const [-1.0, 1.0]) {
          final half = Path()..moveTo(side < 0 ? -20 - w : w * 2 + 20, -20);
          for (final z in zig) {
            half.lineTo(z.dx - side, z.dy);
          }
          half
            ..lineTo(side < 0 ? -20 - w : w * 2 + 20, h + 20)
            ..close();
          path.addPath(half, Offset(side * away, side * h * 0.12 * (1 - p)));
        }
        return path;
      case _Way.walls:
        final path = Path();
        const rows = 9;
        for (var i = 0; i < rows; i++) {
          final late = (i % 3) / 9;
          final k = ((p * 1.25) - late).clamp(0.0, 1.0);
          final top = h / rows * i - 1, tall = h / rows + 2;
          final wide = (w / 2 + 2) * k;
          if (wide <= 1) continue;
          path
            ..addRect(Rect.fromLTWH(-8, top, wide + 8, tall))
            ..addRect(Rect.fromLTWH(w - wide, top, wide + 8, tall));
        }
        return path;
      case _Way.strips:
        final path = Path();
        const n = 6;
        final lean = h * 0.22, step = (w + lean) / n;
        for (var i = 0; i < n; i++) {
          final late = (opening ? n - 1 - i : i) / n * 0.5;
          final k = ((p * 1.5) - late).clamp(0.0, 1.0);
          if (k == 0) continue;
          final x = i * step - lean, tall = (h + 40) * k;
          final top = i.isEven ? -20.0 : h + 20 - tall;
          double at(double y) => x + lean * (1 - y / h);
          path.addPolygon([
            Offset(at(top), top),
            Offset(at(top) + step + 1, top),
            Offset(at(top + tall) + step + 1, top + tall),
            Offset(at(top + tall), top + tall),
          ], true);
        }
        return path;
    }
  }

  @override
  bool shouldRepaint(_Cover old) => old.way != way || old.color != color;
}
