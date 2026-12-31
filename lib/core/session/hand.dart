import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

/// Whether a hand has touched the screen since Duel opened, or only a
/// program (the app stores' test robots): for the moderators' "is this a
/// person?" (`Who` in the referee). Only the answer is sent.
///
/// Android says where each tap came from (`MainActivity.byHand`). An iPhone
/// says how big it was: fingertips differ from tap to tap, so three sizes
/// are a hand (fewer say nothing). The browser tells us neither.
abstract final class Hand {
  static const _device = MethodChannel('duel/device');
  static final _sizes = <double>{};

  static String? _touch;

  /// `hand`, `sent` (taps so far all came from a program), or null: can't
  /// tell. Known as of the last tap, so nothing ever waits for Android.
  static String? get touch => _touch;

  /// Every tap, from `IdleWatch`, until one was by hand.
  static void down(PointerDownEvent e) {
    if (kIsWeb || _touch == 'hand') return;
    if (defaultTargetPlatform == TargetPlatform.android) {
      _ask();
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      if (e.kind != PointerDeviceKind.touch || e.radiusMajor <= 0) return;
      _sizes.add(e.radiusMajor);
      if (_sizes.length >= 3) _touch = 'hand';
    }
  }

  static Future<void> _ask() async {
    try {
      final said = await _device.invokeMethod<String>('touch');
      if (_touch != 'hand') _touch = said;
    } on Object {
      // Not told: can't tell.
    }
  }

  @visibleForTesting
  static void reset() {
    _sizes.clear();
    _touch = null;
  }
}
