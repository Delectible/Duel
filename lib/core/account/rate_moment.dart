import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';

import '../legal.dart';
import '../recap/recap.dart';
import 'account.dart';

/// When to bring up the store's own rating window: after a clearly happy
/// moment, a win in a game with friends, with at least [games] such games
/// finished on this device since the last time. Never after a loss, never
/// in the browser, never where there's no store page to rate on. The
/// stores don't say whether it showed (both limit how often), so it's tried
/// up to [times] times, [apart] apart. Kept on the device only.
abstract final class RateMoment {
  /// The switch.
  static bool on = true;

  static const games = 5, times = 3;
  static const apart = Duration(days: 120);

  /// [_done]: when it was last asked (ms), as "count:ms". (1.13's card, once
  /// answered, left "1": those people have said what they wanted to.)
  static const _count = 'rate games', _ready = 'rate ready', _done = 'rate done';

  @visibleForTesting
  static bool? webOverride;
  static bool get _web => webOverride ?? kIsWeb;

  /// Opens the store's window (tests swap it). Never throws.
  static Future<void> Function() window = _window;

  static Future<void> _window() async {
    try {
      if (await InAppReview.instance.isAvailable()) await InAppReview.instance.requestReview();
    } on Object catch (e) {
      debugPrint('rating window: $e');
    }
  }

  static bool get _possible => on && !_web && Legal.rateUrl != null;

  static (int, int) _asked(Account a) {
    final note = a.deviceNote(_done);
    if (note == null) return (0, 0);
    final parts = note.split(':');
    if (parts.length != 2) return (times, 0);
    return (int.tryParse(parts[0]) ?? times, int.tryParse(parts[1]) ?? 0);
  }

  static bool _open(Account a, DateTime now) {
    final (n, at) = _asked(a);
    return n == 0 || n < times && now.millisecondsSinceEpoch - at >= apart.inMilliseconds;
  }

  /// A game ended ([Account.recordGame]).
  static void finished(Account a, GameRecap game, [DateTime? now]) {
    if (!game.online || !_open(a, now ?? DateTime.now())) return;
    final n = (int.tryParse(a.deviceNote(_count) ?? '') ?? 0) + 1;
    a.setDeviceNote(_count, '$n');
    // The moment passes: a loss after the win, and it waits for the next.
    a.setDeviceNote(_ready, n >= games && game.youWon ? '1' : null);
  }

  static bool ask(Account a) => _possible && a.deviceNote(_ready) != null;

  /// It has been brought up.
  static void asked(Account a, [DateTime? now]) {
    a.setDeviceNote(_done, '${_asked(a).$1 + 1}:${(now ?? DateTime.now()).millisecondsSinceEpoch}');
    a.setDeviceNote(_ready, null);
    a.setDeviceNote(_count, null);
  }
}
