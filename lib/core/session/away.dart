import 'dart:async';

import 'package:flutter/foundation.dart';

/// Whether the app is in the background (swiped away, another app on
/// top, screen off). Set from main.dart's lifecycle; while away nothing
/// plays: no music, no sounds, and games' timers hold until it's back.
abstract final class Away {
  static final notifier = ValueNotifier<bool>(false);

  static bool get now => notifier.value;

  static void set(bool away) => notifier.value = away;

  /// Runs [then] once the app is back (at once if it already is).
  /// Returns a call that forgets it (nothing left listening).
  static VoidCallback whenBack(VoidCallback then) {
    if (!now) {
      then();
      return _nothing;
    }
    var waiting = true;
    late final VoidCallback back;
    void forget() {
      if (!waiting) return;
      waiting = false;
      _waiting--;
      notifier.removeListener(back);
    }

    back = () {
      if (now) return;
      forget();
      then();
    };

    _waiting++;
    notifier.addListener(back);
    return forget;
  }

  static void _nothing() {}
  static var _waiting = 0;

  /// Callers still waiting for the app to come back (tests: none left
  /// behind by cancelled timers).
  @visibleForTesting
  static int get waiting => _waiting;
}

/// A [Timer] for game pacing that never fires while the app is away: due
/// then, it waits until the app comes back. Cancelling it at any point
/// (before or while it waits) stops it.
class GameTimer implements Timer {
  GameTimer(Duration d, VoidCallback fire) : _fire = fire {
    _timer = Timer(d, _due);
  }

  final VoidCallback _fire;
  late Timer _timer;
  VoidCallback? _forget;
  var _active = true;
  var _ticks = 0;

  void _due() {
    if (!_active) return;
    _forget = Away.whenBack(() {
      if (!_active) return;
      _active = false;
      _ticks = 1;
      _fire();
    });
  }

  @override
  void cancel() {
    _active = false;
    _timer.cancel();
    // Due while away: stop waiting for the app to come back (the listener
    // would keep this timer, and whatever it calls, alive until then).
    _forget?.call();
    _forget = null;
  }

  @override
  bool get isActive => _active;

  @override
  int get tick => _ticks;
}

/// A periodic [Timer] that skips its ticks while the app is away (an
/// online table's heartbeat: a phone in the background stops checking
/// in, so the table treats it as away).
Timer awakeTimer(Duration every, void Function(Timer) tick) => Timer.periodic(every, (t) {
  if (!Away.now) tick(t);
});
