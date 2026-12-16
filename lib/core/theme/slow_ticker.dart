import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// [SingleTickerProviderStateMixin] for slow loops that run on their own
/// for a long time (the sea's sway, a seat's pulse while it's your turn,
/// thinking dots): its ticker ticks about [loopFps] times a second instead
/// of every frame. Every frame redraws the whole screen in the browser (and
/// with Impeller on phones), so a gentle loop at 60 or 120 Hz cost as much
/// as a deal; at 30 it looks the same and costs half (a quarter at 120 Hz).
/// Timing is unchanged: the animation's value still follows the clock.
mixin SlowTickerProviderStateMixin<T extends StatefulWidget> on State<T> implements TickerProvider {
  /// Ticks a second, at most.
  int get loopFps => 30;

  Ticker? _ticker;
  ValueListenable<TickerModeData>? _tickerMode;

  @override
  Ticker createTicker(TickerCallback onTick) {
    assert(_ticker == null, '$runtimeType: one ticker only');
    _ticker = SlowTicker(onTick, every: Duration(microseconds: 1000000 ~/ loopFps));
    _watchTickerMode();
    _updateTicker();
    return _ticker!;
  }

  @override
  void activate() {
    super.activate();
    _watchTickerMode();
    _updateTicker();
  }

  @override
  void dispose() {
    _tickerMode?.removeListener(_updateTicker);
    _tickerMode = null;
    super.dispose();
  }

  void _updateTicker() {
    final mode = _tickerMode?.value;
    if (mode == null || _ticker == null) return;
    _ticker!
      ..muted = !mode.enabled
      ..forceFrames = mode.forceFrames;
  }

  void _watchTickerMode() {
    final now = TickerMode.getValuesNotifier(context);
    if (now == _tickerMode) return;
    _tickerMode?.removeListener(_updateTicker);
    now.addListener(_updateTicker);
    _tickerMode = now;
  }
}

/// A [Ticker] that waits [every] between ticks (rounded to frames) rather
/// than asking for the very next frame.
class SlowTicker extends Ticker {
  SlowTicker(super.onTick, {required this.every, super.debugLabel});

  final Duration every;
  Timer? _wait;

  @override
  bool get scheduled => _wait != null || super.scheduled;

  @override
  void scheduleTick({bool rescheduling = false}) {
    if (!rescheduling) {
      super.scheduleTick();
      return;
    }
    // Wake a little early: the tick itself waits for the next frame.
    final wait = every - const Duration(milliseconds: 12);
    _wait = Timer(wait.isNegative ? Duration.zero : wait, () {
      _wait = null;
      if (shouldScheduleTick) super.scheduleTick();
    });
  }

  @override
  void unscheduleTick() {
    _wait?.cancel();
    _wait = null;
    super.unscheduleTick();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _wait = null;
    super.dispose();
  }
}
