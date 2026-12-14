// ignore_for_file: avoid_print
// Blackjack odds for one player at each table's rules: edge per hand,
// how sessions go, and how long the dealer's streaks run.
//
//   dart run tool/balance/blackjack.dart [hands]   (from packages/duel_engine)
import 'dart:math';

import 'package:duel_engine/blackjack/bj_bot.dart';
import 'package:duel_engine/blackjack/bj_tables.dart';
import 'package:duel_engine/blackjack/blackjack.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';

typedef Player = BjMove Function(BjHand h, PlayingCard up, List<BjMove> allowed);

class Stats {
  int hands = 0, net = 0, wins = 0, losses = 0, pushes = 0;
  final streaks = <int, int>{};
  int sessionsUp = 0, sessions = 0, worstSession = 0;
}

/// [bjBonus]: extra per blackjack, as a fraction of the bet (0.5 = pays
/// 2 to 1 instead of 3 to 2). [mercyAfter]/[mercy]: after that many losses
/// in a row, a hand that would lose is dealt again with chance [mercy] (an
/// invisible second chance).
Stats run(
  BjRules rules,
  Player play,
  int n, {
  int seed = 1,
  int session = 50,
  double bjBonus = 0,
  int mercyAfter = 0,
  double mercy = 0,
}) {
  final rng = Random(seed);
  final shoe = Shoe(rng, decks: rules.decks);
  final s = Stats();
  var streak = 0, sessionNet = 0;
  for (var i = 0; i < n; i++) {
    BjRound deal() {
      if (shoe.due) shoe.shuffle();
      final r = BjRound(shoe: shoe, bets: [100], rules: rules);
      if (r.insuring) r.insure({});
      while (r.playing) {
        final h = r.current;
        r.act(play(h, r.upCard, r.moves()));
      }
      return r;
    }

    var r = deal();
    if (mercyAfter > 0 && streak >= mercyAfter && r.net(0) < 0 && rng.nextDouble() < mercy) r = deal();
    var net = r.net(0);
    if (r.hands[0].any((h) => h.result == BjResult.blackjack)) net += (100 * bjBonus).round();
    s.hands++;
    s.net += net;
    sessionNet += net;
    if (net > 0) {
      s.wins++;
      if (streak > 0) s.streaks[streak] = (s.streaks[streak] ?? 0) + 1;
      streak = 0;
    } else if (net < 0) {
      s.losses++;
      streak++;
    } else {
      s.pushes++;
    }
    if ((i + 1) % session == 0) {
      s.sessions++;
      if (sessionNet > 0) s.sessionsUp++;
      s.worstSession = min(s.worstSession, sessionNet);
      sessionNet = 0;
    }
  }
  return s;
}

String pct(double x) => '${(x * 100).toStringAsFixed(2)}%';

void report(String name, Stats s) {
  final edge = s.net / (s.hands * 100);
  final long = s.streaks.entries.where((e) => e.key >= 6).fold(0, (a, e) => a + e.value);
  final longest = s.streaks.keys.fold(0, max);
  print('${name.padRight(34)} edge ${pct(edge).padLeft(7)}  win ${pct(s.wins / s.hands)} '
      'lose ${pct(s.losses / s.hands)}  50-hand sessions up ${pct(s.sessionsUp / s.sessions)}  '
      '6+ loss streaks per 100 hands ${(long * 100 / s.hands).toStringAsFixed(2)}  longest $longest');
}

void main(List<String> args) {
  final n = args.isEmpty ? 400000 : int.parse(args.first);
  BjMove book(BjHand h, PlayingCard up, List<BjMove> a) => basicStrategy(h, up, a);
  final casualBot = BjBot(style: BjStyle.gut, difficulty: Difficulty.normal, rng: Random(9));
  BjMove casual(BjHand h, PlayingCard up, List<BjMove> a) => casualBot.decide(h, up, a);
  final timidBot = BjBot(style: BjStyle.timid, difficulty: Difficulty.normal, rng: Random(8));
  BjMove timid(BjHand h, PlayingCard up, List<BjMove> a) => timidBot.decide(h, up, a);
  for (final t in bjTables) {
    print('--- ${t.name} (online rules): ${t.onlineRules.toJson()}');
    report('  by the book', run(t.onlineRules, book, n));
    report('  casual (gut, Normal)', run(t.onlineRules, casual, n));
    report('  timid (stands 12+)', run(t.onlineRules, timid, n));
  }
  print('--- Friendlier options on the Main floor rules, casual player');
  const main = BjRules();
  report('  as now', run(main, casual, n));
  report('  blackjack pays 2:1', run(main, casual, n, bjBonus: 0.5));
  report('  second chance after 4 losses, 50%', run(main, casual, n, mercyAfter: 4, mercy: 0.5));
  report('  second chance after 3 losses, 100%', run(main, casual, n, mercyAfter: 3, mercy: 1));
  report('  2:1 + second chance after 4, 50%', run(main, casual, n, bjBonus: 0.5, mercyAfter: 4, mercy: 0.5));
  report('  Corner rules, 2:1 instead of 6:5', run(const BjRules(decks: 8, hitSoft17: true), casual, n, bjBonus: 0.5));
  print('--- The same, played by the book (what a grinder could get)');
  report('  as now', run(main, book, n));
  report('  blackjack pays 2:1', run(main, book, n, bjBonus: 0.5));
  report('  second chance after 4 losses, 50%', run(main, book, n, mercyAfter: 4, mercy: 0.5));
  report('  second chance after 5 losses, 50%', run(main, book, n, mercyAfter: 5, mercy: 0.5));
  report('  2:1 + second chance after 4, 50%', run(main, book, n, bjBonus: 0.5, mercyAfter: 4, mercy: 0.5));
  print('--- Candidate rule sets (by the book / casual)');
  final candidates = {
    'default S17 3:2 6 decks DAS': const BjRules(),
    '+ surrender': const BjRules(surrender: true),
    '+ surrender, 2 decks': const BjRules(surrender: true, decks: 2),
    '1 deck 3:2 S17 DAS surrender': const BjRules(decks: 1, surrender: true),
  };
  for (final e in candidates.entries) {
    report('  ${e.key} / book', run(e.value, book, n));
    report('  ${e.key} / casual', run(e.value, casual, n));
  }
}
