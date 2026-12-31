import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import 'hand.dart';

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

/// Away from the table while the app keeps running: Duel's tab hidden for
/// [hiddenFor] in a desktop browser that keeps playing in the background
/// ([background] with `keep`), or "Are you still here?" up ([IdleWatch]).
/// Everything else carries on (sounds, music, bot games); online, a bot
/// holds your seat (party games: [PartyService]; cash / Blackjack tables
/// sit you out) and friends see you away, until you're back.
abstract final class Absent {
  static final notifier = ValueNotifier<bool>(false);

  static bool get now => notifier.value;

  /// Hidden this long (keep playing on): away from the table.
  static const hiddenFor = Duration(seconds: 10);

  static var _hidden = false, _idle = false;
  static Timer? _hiding;

  /// The tab has been hidden a while.
  static bool get hidden => _hidden;

  /// The tab is hidden now (a desktop browser playing on in the
  /// background), however long for.
  static bool get tabHidden => _hiding != null;

  /// "Are you still here?" is up.
  static bool get idle => _idle;

  static void _set({bool? hidden, bool? idle}) {
    _hidden = hidden ?? _hidden;
    _idle = idle ?? _idle;
    notifier.value = _hidden || _idle;
  }

  static void setIdle(bool v) => _set(idle: v);

  /// The app was hidden (or shown again). [keep]: a desktop browser that
  /// keeps playing in the background: nothing goes quiet ([Away] stays
  /// off), and after [hiddenFor] you're [Absent] from the table. Otherwise
  /// as ever: hidden is [Away].
  static void background(bool hidden, {required bool keep}) {
    if (!hidden || !keep) {
      _hiding?.cancel();
      _hiding = null;
      if (_hidden) _set(hidden: false);
    }
    if (keep && hidden) _hiding ??= Timer(hiddenFor, () => _set(hidden: true));
    Away.set(hidden && !keep);
  }

  /// Tests: back to the start.
  @visibleForTesting
  static void reset() {
    _hiding?.cancel();
    _hiding = null;
    _set(hidden: false, idle: false);
    IdleWatch.reset();
  }
}

/// "Are you still here?": time an online game has waited on you (your
/// turn, a bet or an answer due) since your last tap or key, counted
/// across turns. Past [limit] the question goes up ([prompt]) and you're
/// [Absent] (a bot holds your seat) until "I'm here" ([here]). Time spent
/// waiting on others never counts. Screens and services say when they're
/// waiting on you with [expect].
abstract final class IdleWatch {
  static const limit = Duration(seconds: 60);

  /// The question is up.
  static final prompt = ValueNotifier<bool>(false);

  static final _expecting = <Object>{};
  static var _owed = Duration.zero;

  /// Whether another of your devices is at the game or table this one
  /// waits at (set by the online side): then nothing counts here.
  static bool Function()? elsewhere;
  static Timer? _tick;

  /// Time owed so far (tests).
  static Duration get owed => _owed;

  /// Whether anything is waiting on you now.
  static bool get expecting => _expecting.isNotEmpty;

  /// [who] is (or isn't any more) waiting on you to act.
  static void expect(Object who, bool waiting) {
    final changed = waiting ? _expecting.add(who) : _expecting.remove(who);
    if (!changed) return;
    if (_expecting.isEmpty) {
      _tick?.cancel();
      _tick = null;
    } else {
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) => count(const Duration(seconds: 1)));
    }
  }

  /// [d] went by while something waited on you (the ticker; tests).
  static void count(Duration d) {
    // Not listening for taps (no app around it: tests of a service alone)
    // means no way to tell: nothing counts.
    if (!_listening || _expecting.isEmpty || prompt.value || Away.now || Absent.hidden) return;
    // Another of your devices is at the same game or table: you're there.
    if (elsewhere?.call() ?? false) {
      _owed = Duration.zero;
      return;
    }
    _owed += d;
    if (_owed >= limit) {
      prompt.value = true;
      Absent.setIdle(true);
    }
  }

  /// Told of every tap and key (the account counts minutes played).
  static VoidCallback? onInput;

  /// A tap or a key: you're here (the question stays until answered).
  static void input() {
    onInput?.call();
    if (!prompt.value) _owed = Duration.zero;
  }

  /// "I'm here": the question goes and your seat comes back.
  static void here() {
    _owed = Duration.zero;
    prompt.value = false;
    Absent.setIdle(false);
  }

  /// Listens for taps and keys anywhere in the app ([stop] undoes it).
  static void start() {
    if (_listening) return;
    _listening = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
    HardwareKeyboard.instance.addHandler(_key);
  }

  static void stop() {
    if (!_listening) return;
    _listening = false;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    HardwareKeyboard.instance.removeHandler(_key);
  }

  static var _listening = false;

  static void _pointer(PointerEvent e) {
    if (e is! PointerDownEvent) return;
    Hand.down(e);
    input();
  }

  static bool _key(KeyEvent e) {
    if (e is KeyDownEvent) input();
    return false;
  }

  @visibleForTesting
  static void reset() {
    _tick?.cancel();
    _tick = null;
    _expecting.clear();
    _owed = Duration.zero;
    prompt.value = false;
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
