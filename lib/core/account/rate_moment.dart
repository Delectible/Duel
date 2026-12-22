import 'package:flutter/foundation.dart';

import '../legal.dart';
import '../recap/recap.dart';
import 'account.dart';

/// When to ask "Enjoying Duel?" (1.13): once ever, after a clearly happy
/// moment: a win in a game with friends, with at least [games] such games
/// finished on this device. Never after a loss, never in the browser,
/// never where there's no store page to rate on, and never again once
/// answered either way. Kept on the device only.
abstract final class RateMoment {
  /// The switch.
  static bool on = true;

  static const games = 5;
  static const _count = 'rate games', _ready = 'rate ready', _done = 'rate done';

  @visibleForTesting
  static bool? webOverride;
  static bool get _web => webOverride ?? kIsWeb;

  static bool get _possible => on && !_web && Legal.rateUrl != null;

  /// A game ended ([Account.recordGame]).
  static void finished(Account a, GameRecap game) {
    if (!game.online || a.deviceNote(_done) != null) return;
    final n = (int.tryParse(a.deviceNote(_count) ?? '') ?? 0) + 1;
    a.setDeviceNote(_count, '$n');
    // The moment passes: a loss after the win, and it waits for the next.
    a.setDeviceNote(_ready, n >= games && game.youWon ? '1' : null);
  }

  static bool ask(Account a) => _possible && a.deviceNote(_ready) != null && a.deviceNote(_done) == null;

  /// Answered ("Rate it" or "Not now"): never again.
  static void answered(Account a) {
    a.setDeviceNote(_done, '1');
    a.setDeviceNote(_ready, null);
    a.setDeviceNote(_count, null);
  }
}
