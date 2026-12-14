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
  static void whenBack(VoidCallback then) {
    if (!now) return then();
    void back() {
      if (now) return;
      notifier.removeListener(back);
      then();
    }

    notifier.addListener(back);
  }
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
  var _active = true;
  var _ticks = 0;

  void _due() {
    if (!_active) return;
    Away.whenBack(() {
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
