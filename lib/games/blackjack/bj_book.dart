import 'dart:math';

import 'package:duel_engine/blackjack/bj_bot.dart';
import 'package:duel_engine/blackjack/bj_value.dart';
import 'package:duel_engine/blackjack/blackjack.dart';
import 'package:duel_engine/cards.dart';

/// The book's move: basic strategy, plus late surrender (hard 16 against
/// 9, 10 or an Ace; hard 15 against a 10) where the house allows it.
BjMove bjBook(BjHand h, PlayingCard up, List<BjMove> allowed) {
  final book = basicStrategy(h, up, allowed);
  if (book == BjMove.split || !allowed.contains(BjMove.surrender) || h.soft) return book;
  final d = bjValue(up), t = h.total;
  return (t == 16 && d >= 9) || (t == 15 && d == 10) ? BjMove.surrender : book;
}

/// Insurance only pays with a true count of +3 or more.
const bjInsureCount = 3;

/// How well a sitting was played, luck left out: what your decisions gave
/// away against the book, in bets, and whether your bets were big when the
/// shoe was good. It's what your rank goes by.
class BjTally {
  /// Bets given away, all told (a move the count made better than the
  /// book's gives some back).
  double lost = 0;
  int decisions = 0;

  double _bets = 0, _betCount = 0, _count = 0;
  int _rounds = 0;

  /// You chose [m] for [h] against [up]. [count]: the shoe's true count
  /// (0 where it isn't kept).
  void decided(
    BjHand h,
    PlayingCard up,
    List<BjMove> allowed,
    BjMove m, {
    double count = 0,
    BjRules rules = const BjRules(),
  }) {
    decisions++;
    final book = bjBook(h, up, allowed);
    if (m == book) return;
    final value = BjValue(up, count: count, hitSoft17: rules.hitSoft17);
    lost +=
        value.of(h, book, doubleAfterSplit: rules.doubleAfterSplit) -
        value.of(h, m, doubleAfterSplit: rules.doubleAfterSplit);
  }

  /// Insurance answered: half a bet at 2 to 1 on a 10 under the Ace.
  void insured(bool yes, double count) {
    decisions++;
    if (yes) lost -= 0.5 * (3 * (4 / 13) * (1 + count / 40) - 1);
  }

  /// A bet of [amount], the true count at [count].
  void bet(int amount, double count) {
    _rounds++;
    _bets += amount;
    _betCount += amount * count;
    _count += count;
  }

  /// What your bets gained by their timing, as a share of each bet: every
  /// point on the count is worth about half a percent.
  double get timing => _bets == 0 ? 0 : 0.005 * (_betCount / _bets - _count / _rounds);

  /// The rank this play is worth.
  ///
  /// The book is worth 1290 and good betting a little on top. The first
  /// slips cost most: what a Hard bot that plays by the book lets go lands
  /// at 1200, a Normal one's at 1000, an Easy one's at 800
  /// (`tool/balance/blackjack_rating.dart`).
  double get worth {
    if (decisions == 0) return 1000;
    final percent = max(0.0, 100 * lost / decisions);
    return max(400, 1290 - 480 * sqrt(percent) + 5000 * max(0.0, timing));
  }

  /// How much a sitting says: little after five rounds, most of it after a
  /// hundred decisions.
  double get weight => decisions / (decisions + 70);
}
