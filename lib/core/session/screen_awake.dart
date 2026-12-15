import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'away.dart';

/// Keeps the screen on while a live online game (or a shared table) is on
/// screen: the others are waiting on you, so the phone mustn't dim or lock
/// mid-turn. Off again once nothing holds it. wakelock_plus: Android's
/// keep-screen-on flag, iOS's idle timer, the browser's Screen Wake Lock
/// (asked again when the tab comes back).
///
/// Does nothing until [start] (main.dart), so tests never touch the
/// plugin; [held] still says whether it would be on.
abstract final class ScreenAwake {
  static var _started = false;
  static final _holders = <Object>{};
  static var _applied = false;

  /// The screen is being kept on.
  static bool get held => _holders.isNotEmpty;

  /// Called once in main(): from now on holding it really keeps the screen on.
  static void start() {
    if (_started) return;
    _started = true;
    // Back in front: the browser drops its wake lock when the tab hides.
    Away.notifier.addListener(() {
      if (!Away.now && held) _apply(force: true);
    });
    _apply();
  }

  static void hold(Object who) {
    if (_holders.add(who)) _apply();
  }

  static void release(Object who) {
    if (_holders.remove(who)) _apply();
  }

  static void _apply({bool force = false}) {
    final on = held;
    if (!_started || (!force && _applied == on)) return;
    _applied = on;
    unawaited(
      WakelockPlus.toggle(enable: on).catchError((Object e) {
        // Not supported here (an old browser): the screen just sleeps.
        debugPrint('Duel: keep screen on unavailable ($e)');
      }),
    );
  }

  @visibleForTesting
  static void reset() => _holders.clear();
}

/// Holds [ScreenAwake] while it's mounted and [on] (the game is live).
class KeepAwake extends StatefulWidget {
  const KeepAwake({super.key, required this.on, required this.child});

  final bool on;
  final Widget child;

  @override
  State<KeepAwake> createState() => _KeepAwakeState();
}

class _KeepAwakeState extends State<KeepAwake> {
  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(KeepAwake old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() => widget.on ? ScreenAwake.hold(this) : ScreenAwake.release(this);

  @override
  void dispose() {
    ScreenAwake.release(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
