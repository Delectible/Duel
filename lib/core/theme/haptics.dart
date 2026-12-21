import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The phone's little taps, in one place: used sparingly, off with
/// Settings' Vibration switch, and nothing at all in a browser or on a
/// desktop (no motor there, and the browser's vibrate would buzz).
abstract final class Haptics {
  /// Settings' Vibration (set from the account in main.dart).
  static var on = true;

  /// Tests: what was asked for, newest last (null: not recording).
  @visibleForTesting
  static List<String>? debugLog;

  static bool get _can =>
      on &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  static void _do(String what, Future<void> Function() buzz) {
    if (!on) return;
    debugLog?.add(what);
    if (_can) buzz();
  }

  /// A choice moved: a toggle, a segment, a slider's notch, a repeat.
  static void tick() => _do('tick', HapticFeedback.selectionClick);

  /// A button pressed.
  static void tap() => _do('tap', HapticFeedback.lightImpact);

  /// Something confirmed or landing: bought, a coin caught.
  static void confirm() => _do('confirm', HapticFeedback.mediumImpact);

  /// A big moment: a long press taking hold, the winner picked.
  static void thud() => _do('thud', HapticFeedback.heavyImpact);
}
