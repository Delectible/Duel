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

  /// Every tap, from `IdleWatch`.
  static void down(PointerDownEvent e) {
    if (_sizes.length == 3 || e.kind != PointerDeviceKind.touch || e.radiusMajor <= 0) return;
    _sizes.add(e.radiusMajor);
  }

  /// `hand`, `sent` (taps so far all came from a program), or null: can't
  /// tell.
  static Future<String?> read() async {
    if (kIsWeb) return null;
    if (defaultTargetPlatform == TargetPlatform.iOS) return _sizes.length < 3 ? null : 'hand';
    if (defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      return await _device.invokeMethod<String>('touch');
    } on Object {
      return null;
    }
  }

  @visibleForTesting
  static void reset() => _sizes.clear();
}
