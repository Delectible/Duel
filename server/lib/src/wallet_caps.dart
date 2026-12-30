part of 'referee.dart';

/// Bounds on what a phone may tell the referee about its own pips
/// (`POST /v1/wallet`, 1.13). Bot games, the store, daily rewards and this
/// device's tables are settled on the phone, so a modified app could
/// report anything; these keep a report within what play can produce.
/// Nothing here is an error: a report over a bound is applied up to the
/// bound, the wallet is marked ([flagOf]) for the moderators, and the
/// app takes the referee's balance as it always does. Stakes between
/// people (party games, shared tables) never come through here: the
/// referee settles those itself.
///
/// Where the numbers come from (the app's own rules, Dec 2026):
/// - **First carry** ([maxFirstCarry], 100,000): a phone with no wallet
///   has only played bots offline from 100 pips; the biggest fixed prize
///   is the Main Event's first place (50% of 90,000 = 45,000). Wallets that
///   exist already are never re-carried, so nobody's balance changes.
/// - **One report** (gain at most max([gainFloor], [gainTimes] x the
///   highest balance seen today or yesterday)): the best single result is
///   an all-in stake against 5 Hard bots (stake x 5 x 1.75 = 8.75x on top
///   of the stake back, so under 10x); the floor covers prizes that don't
///   scale with the balance (Main Event 45,000; a 10,000 blackjack bet
///   split to four hands and doubled wins 80,000).
/// - **One day** (UTC; gains at most max([dayFloor], [dayTimes] x that
///   same balance)): five all-in wins in a row against a Normal bot is
///   about 58x; more than 50x in a day isn't play.
/// - **Rate** ([reportsPerMinute]): the app reports after a result, never
///   faster than a hand every two seconds. Over it, the report isn't
///   applied (nor refused): the app sends the same one again later.
///
/// Losses are never bounded.
extension WalletCaps on Referee {
  static const maxFirstCarry = 100000;
  static const gainFloor = 100000;
  static const gainTimes = 10;
  static const dayFloor = 500000;
  static const dayTimes = 50;
  static const reportsPerMinute = 30;

  /// The switch: false applies reports as before 1.13.
  static bool enforce = true;

  /// The mark a bound left on [wallet]: {n, at, kind, asked, given}, or null.
  static Doc? flagOf(Doc? wallet) => switch (wallet?['flag']) {
    final Map<Object?, Object?> m => {...m.cast<String, Object?>(), 'n': wallet?['flags'] ?? 1},
    _ => null,
  };

  void _flag(Doc wallet, String uid, String kind, int asked, int given) {
    wallet['flags'] = ((wallet['flags'] as int?) ?? 0) + 1;
    wallet['flag'] = {'at': _now, 'kind': kind, 'asked': asked, 'given': given};
    wallet['flagAt'] = _now;
    // ignore: avoid_print
    print('Wallet flag: $uid $kind asked $asked given $given');
  }

  /// A new wallet's balance from the phone's own [carry].
  int _firstCarry(Doc wallet, String uid, int carry) {
    if (!enforce) return carry.clamp(-Referee.maxCarry, Referee.maxCarry);
    final given = carry.clamp(-maxFirstCarry, maxFirstCarry);
    if (given != carry) _flag(wallet, uid, 'carry', carry, given);
    return given;
  }

  /// [w] with report [delta] applied within the bounds; null: too many
  /// reports this minute (nothing applied, the app asks again).
  Doc? _capped(Doc w, String uid, int delta) {
    final balance = w['balance']! as int;
    if (!enforce) return {...w, 'balance': balance + delta.clamp(-Referee.maxCarry, Referee.maxCarry)};
    final next = {...w};
    final day = _now ~/ Duration.millisecondsPerDay, minute = _now ~/ Duration.millisecondsPerMinute;
    if (next['day'] != day) {
      // A new day (or a wallet from before the bounds): yesterday's high
      // still counts, so a stake put down before midnight pays out after.
      next['prevHigh'] = next['day'] == day - 1 ? next['high'] ?? balance : balance;
      next['day'] = day;
      next['high'] = balance;
      next['gained'] = 0;
    }
    final inMinute = next['minute'] == minute ? (next['inMinute'] as int? ?? 0) : 0;
    if (inMinute >= reportsPerMinute) return null;
    next['minute'] = minute;
    next['inMinute'] = inMinute + 1;
    var given = delta.clamp(-Referee.maxCarry, Referee.maxCarry);
    if (given > 0) {
      final gained = next['gained'] as int? ?? 0;
      // The balance the day's play started from, at its highest.
      final base = [
        balance - gained,
        (next['high'] as int? ?? 0) - gained,
        next['prevHigh'] as int? ?? 0,
        0,
      ].reduce(max);
      final one = max(gainFloor, gainTimes * [balance, next['high'] as int? ?? 0, base].reduce(max));
      final today = max(0, max(dayFloor, dayTimes * base) - gained);
      final least = min(one, today);
      if (given > least) {
        _flag(next, uid, one <= today ? 'report' : 'day', delta, least);
        given = least;
      }
      next['gained'] = gained + given;
      if (given > 0) next['earned'] = true;
    }
    next['balance'] = balance + given;
    if (balance + given > (next['high'] as int? ?? 0)) next['high'] = balance + given;
    return next;
  }
}
