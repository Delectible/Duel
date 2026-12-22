import 'dart:math';

import 'package:flutter/material.dart';

import 'ghost_mark.dart';
import 'haptics.dart';
import 'motion.dart';

/// Something with a face that minds being prodded: a tap squashes it and it
/// hops back up. Nothing says so, and nothing moves until it's tapped.
class Poke extends StatefulWidget {
  const Poke({super.key, required this.builder});

  /// [t] runs 0..1 through one poke (0 at rest).
  final Widget Function(BuildContext context, double t) builder;

  /// A plain [child] that hops.
  Poke.child({super.key, required Widget child}) : builder = ((_, _) => child);

  @override
  State<Poke> createState() => _PokeState();
}

class _PokeState extends State<Poke> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));

  void _poke() {
    if (_c.isAnimating) return;
    Haptics.tick();
    if (Motion.reduce) return;
    _c.forward(from: 0).whenComplete(() {
      if (mounted) _c.value = 0;
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onTap: _poke,
    child: RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          // Down for the first quarter, then off the ground and back.
          final squash = t < 0.25 ? sin(pi * t / 0.25) * 0.16 : 0.0;
          final up = t < 0.25 ? 0.0 : sin(pi * (t - 0.25) / 0.75) * 7;
          return Transform.translate(
            offset: Offset(0, -up),
            child: Transform(
              alignment: Alignment.bottomCenter,
              transform: Matrix4.diagonal3Values(1 + squash * 0.7, 1 - squash, 1),
              child: widget.builder(context, t),
            ),
          );
        },
      ),
    ),
  );
}

/// Duel's ghost, who shuts his eyes and comes apart a little when poked.
class PokeGhost extends StatelessWidget {
  const PokeGhost({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Poke(
    builder: (context, t) {
      final hurt = sin(pi * t);
      return GhostMark(size: size, split: 5 + 9 * hurt, open: 1 - 0.85 * hurt, look: Offset(6 * hurt, 0));
    },
  );
}

/// Water: a poke anywhere on [child] sends two rings out from there. Still
/// until then, and never in the way of [onTap] (what the tap was for).
class Ripples extends StatefulWidget {
  const Ripples({super.key, required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  State<Ripples> createState() => _RipplesState();
}

class _RipplesState extends State<Ripples> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900), value: 1);
  var _at = Offset.zero;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapDown: (d) => _at = d.localPosition,
    onTap: () {
      if (widget.onTap case final go?) return go();
      if (Motion.reduce) return;
      _c.forward(from: 0);
    },
    child: RepaintBoundary(
      child: CustomPaint(foregroundPainter: _RingsPainter(_c, () => _at), child: widget.child),
    ),
  );
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.t, this.at) : super(repaint: t);

  final Animation<double> t;
  final Offset Function() at;

  @override
  void paint(Canvas canvas, Size size) {
    if (t.value >= 1) return;
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.shortestSide / 2)));
    for (final late in const [0.0, 0.22]) {
      final k = ((t.value - late) / (1 - late)).clamp(0.0, 1.0);
      if (k == 0) continue;
      canvas.drawCircle(
        at(),
        6 + 62 * Curves.easeOut.transform(k),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5 * (1 - k) + 0.5
          ..color = Colors.white.withValues(alpha: 0.7 * (1 - k)),
      );
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) => false;
}
