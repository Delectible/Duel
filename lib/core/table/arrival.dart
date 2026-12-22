import 'package:flutter/material.dart';

import '../sound/sound.dart';
import '../theme/haptics.dart';
import '../theme/motion.dart';

/// Who has just walked in, from the lists a screen draws anyway (nothing is
/// asked of the server). The first list of a [group] (a party) is who was
/// already there; anyone new in a later one arrives, once.
class Arrivals {
  String? _group;
  Set<String> _here = {};

  /// Waiting to be shown: id -> their place among those arriving together.
  final _new = <String, int>{};

  /// The most that make a sound when a crowd walks in at once.
  static const heard = 3;

  /// Everyone in [group] now, you included. Safe to call on every build;
  /// an empty list is one that hasn't loaded yet.
  void saw(String? group, Iterable<String> ids) {
    final now = ids.toSet();
    if (now.isEmpty) return;
    if (group != _group) {
      _group = group;
      _new.clear();
    } else {
      _new.removeWhere((id, _) => !now.contains(id));
      for (final id in now.difference(_here)) {
        _new[id] = _new.length;
      }
    }
    _here = now;
  }

  /// [id]'s place in the queue if they've just arrived (told once, so a
  /// turned phone doesn't greet them again); else null.
  int? take(String id) => _new.remove(id);
}

/// A face taking its place: if [id] has just arrived ([Arrivals]) it drops
/// in and bounces once, with a soft sound, the first of them with one tick
/// of the phone; several at once land one after another. Anyone who was
/// already here is simply there. With motion reduced nobody bounces; the
/// sound and the tick stay (they have their own switches).
class Arrives extends StatefulWidget {
  const Arrives(this.arrivals, this.id, {super.key, required this.child});

  final Arrivals arrivals;
  final String id;
  final Widget child;

  /// Between one landing and the next.
  static const gap = Duration(milliseconds: 160);

  /// The drop and its bounce.
  static const drop = Duration(milliseconds: 520);

  @override
  State<Arrives> createState() => _ArrivesState();
}

class _ArrivesState extends State<Arrives> with SingleTickerProviderStateMixin {
  AnimationController? _c;
  late Animation<double> _t;
  var _place = 0, _landed = false;

  /// Where in the drop it first touches down (Curves.bounceOut's).
  static const _touch = 1 / 2.75;

  @override
  void initState() {
    super.initState();
    final place = widget.arrivals.take(widget.id);
    if (place == null) return;
    _place = place;
    if (Motion.reduce) {
      _land();
      return;
    }
    // One controller for the wait and the drop: no timer to outlive us.
    final wait = Arrives.gap * place, total = wait + Arrives.drop;
    final start = wait.inMicroseconds / total.inMicroseconds;
    final c = _c = AnimationController(vsync: this, duration: total);
    _t = CurvedAnimation(parent: c, curve: Interval(start, 1));
    c
      ..addListener(() {
        if (_t.value >= _touch) _land();
      })
      ..forward();
  }

  void _land() {
    if (_landed) return;
    _landed = true;
    if (_place == 0) Haptics.tick();
    if (_place < Arrivals.heard) Sound.play(Sfx.arrive, gain: 0.8 - 0.2 * _place);
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null) return widget.child;
    return AnimatedBuilder(
      animation: c,
      builder: (context, child) {
        final t = _t.value;
        return Opacity(
          opacity: (t * 6).clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, -26 * (1 - Curves.bounceOut.transform(t))),
            child: child,
          ),
        );
      },
      child: RepaintBoundary(child: widget.child),
    );
  }
}
