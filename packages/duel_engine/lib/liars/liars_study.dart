import 'dart:math';

import '../study.dart';
import 'liars.dart';

/// What the bots pick up about how one player plays Liar's Dice
/// ([StudyNotes]). Every cup comes up when someone calls, so each of their
/// bids can be held against the dice they had; and their calls against
/// how often a level-headed player calls a bid like that.
abstract final class LiarsStudy {
  /// How often a good player calls a bid, by how likely it looks to
  /// someone who sees no dice at all ([odds]): with two players, with more
  /// (measured over games of Hard bots).
  static double calls(double odds, int players) {
    const two = [0.78, 0.61, 0.47, 0.37, 0.28, 0.25, 0.11, 0.07, 0.1, 0.02];
    const more = [0.7, 0.48, 0.36, 0.21, 0.17, 0.09, 0.05, 0.03, 0.05, 0.01];
    return (players == 2 ? two : more)[min(9, (odds * 10).floor())];
  }

  /// The matching dice a bid says are in the bidder's own cup of [cup],
  /// over what chance gives (measured over bot games; [LiarsBot]).
  static double extra(int cup, {bool again = false}) => again ? 0.45 + 0.17 * cup : 0.35 + 0.09 * cup;

  /// How high a bid is for a table of [total] dice: 'low', 'fair' or
  /// 'high' (past what's to be expected).
  static String height(LiarsBid b, int total, double chance) {
    final usual = total * chance;
    return b.count > usual + 0.5 ? 'high' : (b.count > usual - 1 ? 'fair' : 'low');
  }

  /// [before] with [g] (finished) added: how seat [player] played it.
  static StudyNotes learn(StudyNotes before, LiarsGame g, {int player = 0}) {
    final n = before.copy()..next();
    final bids = <(int, LiarsBid)>[];
    for (final e in g.events) {
      switch (e) {
        case LiarsRolled():
          bids.clear();
        case LiarsBidMade(player: final p, :final bid):
          bids.add((p, bid));
        case LiarsCalled(:final reveal):
          _round(n, g.rules, player, bids, reveal);
        case LiarsOut():
          break;
      }
    }
    return n;
  }

  static void _round(StudyNotes n, LiarsRules rules, int me, List<(int, LiarsBid)> bids, LiarsReveal r) {
    final cup = r.dice[me];
    if (cup.isEmpty) return;
    final total = r.dice.fold(0, (s, c) => s + c.length);
    double chance(int f) => rules.onesWild && f != 1 ? 1 / 3 : 1 / 6;
    int mine(int f) => cup.where((d) => d == f || (rules.onesWild && d == 1 && f != 1)).length;
    // Their last word on each face they bid.
    final said = <int, (LiarsBid, bool, bool)>{};
    for (final (i, (p, b)) in bids.indexed) {
      if (p == me) said[b.face] = (b, said.containsKey(b.face), i == 0);
      // Someone else's bid was up to them.
      final next = i + 1 < bids.length ? bids[i + 1].$1 : r.caller;
      if (p == me || next != me) continue;
      final odds = LiarsGame.atLeast(b.count, total, chance(b.face));
      final called = i + 1 == bids.length;
      n.saw(
        'call.${odds < 0.3 ? 'tall' : (odds < 0.6 ? 'even' : 'safe')}',
        calls(odds, r.dice.where((c) => c.isNotEmpty).length),
        called ? 1 : 0,
      );
    }
    for (final (b, again, opening) in said.values) {
      final c = chance(b.face), more = mine(b.face) - cup.length * c;
      final usual = extra(cup.length, again: again), high = height(b, total, c);
      n
        ..saw('hold', usual, more)
        ..saw('hold.$high', usual, more);
      // For the words: bids with nothing (or next to it) behind them.
      final empty = mine(b.face) == 0 ? 1.0 : 0.0;
      n.saw('empty', pow(1 - c, cup.length) * 0.4, empty);
      if (opening) n.saw('open', 0.12, high == 'high' && mine(b.face) < 2 ? 1 : 0);
    }
  }

  // --- What the bots do with it -------------------------------------------------

  /// How much a bid of theirs says about their cup: 1 = as much as anyone's,
  /// 0 = nothing at all, below: they bid what they haven't got.
  static double holds(StudyNotes n, String height) {
    final all = n.lean('hold', trust: 5);
    return n.lean('hold.$height', trust: 4, from: all).clamp(-3.0, 1.8);
  }

  /// How much more (or less) often than anyone they call a bid that looks
  /// this likely to someone with no dice.
  static double eager(StudyNotes n) {
    var expected = 3.0, did = 3.0;
    for (final k in const ['tall', 'even', 'safe']) {
      expected += n.seen('call.$k') * n.usual('call.$k');
      did += n.seen('call.$k') * n.rate('call.$k');
    }
    return (did / expected).clamp(0.1, 3.0);
  }

  /// The one thing most worth saying about them, or null when nothing
  /// stands out yet.
  static String? words(StudyNotes n) {
    final said = <(double, String)>[];
    void say(double sure, String text) {
      if (sure >= 2.5) said.add((sure, text));
    }

    double off(String key, double least) {
      final seen = n.seen(key), u = n.usual(key).clamp(0.05, 0.95);
      return seen < least ? 0 : (n.rate(key) - u) * sqrt(seen) / sqrt(u * (1 - u));
    }

    say(off('open', 5), 'You open higher than your dice.');
    say(off('empty', 8), 'You often bid a face you don\'t hold.');
    final held = n.seen('hold.high');
    if (held >= 6) {
      // (Matching dice in a cup spread by about one.)
      final more = (n.rate('hold.high') - n.usual('hold.high')) * sqrt(held);
      say(-more, 'Your high bids are mostly air.');
      say(more, 'When you bid high, you have the dice.');
    }
    var seen = 0.0, usual = 0.0, did = 0.0;
    for (final k in const ['tall', 'even', 'safe']) {
      final s = n.seen('call.$k');
      seen += s;
      usual += s * n.usual('call.$k');
      did += s * n.rate('call.$k');
    }
    if (seen >= 15) {
      final sure = (did - usual) / sqrt(usual * (1 - usual / seen));
      if (did < usual * 0.6) say(-sure, 'You hardly ever call Liar.');
      if (did > usual * 1.4) say(sure, 'You\'re quick to call Liar.');
    }
    if (said.isEmpty) return null;
    return said.reduce((a, b) => b.$1 > a.$1 ? b : a).$2;
  }
}
