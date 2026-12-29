// ignore_for_file: avoid_print
// What a sitting at blackjack is worth as a rank: bots of every level and
// style, and a perfect book player, by how much their decisions give away
// (`BjSession.lost`) and how well they time their bets.
//
//   flutter pub get, then: dart run tool/balance/blackjack_rating.dart [rounds]
import 'dart:math';

import 'package:duel/games/blackjack/bj_book.dart';
import 'package:duel_engine/blackjack/bj_bot.dart';
import 'package:duel_engine/blackjack/bj_tables.dart';
import 'package:duel_engine/blackjack/blackjack.dart';
import 'package:duel_engine/difficulty.dart';

void main(List<String> args) {
  final n = args.isEmpty ? 40000 : int.parse(args.first);
  final t = bjTables[1];
  ({double lost, double timing, double per, List<double> worths, double up, double decisions}) sit(
    BjBot? bot,
    int rounds,
    int seed, {
    int length = 40,
  }) {
    final rng = Random(seed), shoe = Shoe(rng);
    var lost = 0.0, moves = 0, tallies = BjTally(), ups = 0;
    final all = BjTally(), worths = <double>[];
    var net = 0;
    for (var i = 0; i < rounds; i++) {
      if (shoe.due) shoe.shuffle();
      final count = shoe.trueCount;
      final bet = bot?.bet(min: t.min, max: t.max, chips: 1 << 30, trueCount: count) ?? t.min * 2;
      for (final x in [all, tallies]) {
        x.bet(bet, count);
      }
      final r = BjRound(shoe: shoe, bets: [bet], rules: t.onlineRules);
      if (r.insuring) {
        final yes = bot?.insure(shoe.trueCount) ?? false;
        for (final x in [all, tallies]) {
          x.insured(yes, shoe.trueCount);
        }
        r.insure({if (yes) 0});
      }
      while (r.playing) {
        final h = r.current, can = r.moves(), c = shoe.trueCount;
        final m = bot?.decide(h, r.upCard, can, trueCount: c) ?? bjBook(h, r.upCard, can);
        for (final x in [all, tallies]) {
          x.decided(h, r.upCard, can, m, count: c, rules: t.onlineRules);
        }
        r.act(m);
        moves++;
      }
      net += r.net(0);
      if ((i + 1) % length == 0) {
        worths.add(tallies.worth);
        if (net > 0) ups++;
        net = 0;
        tallies = BjTally();
      }
    }
    lost = all.lost;
    return (
      lost: lost / rounds,
      timing: all.timing,
      per: lost / moves,
      worths: worths,
      up: ups / worths.length,
      decisions: moves / rounds,
    );
  }

  void row(String name, BjBot? bot) {
    final s = sit(bot, n, 7);
    final mean = s.worths.reduce((a, b) => a + b) / s.worths.length;
    final sd = sqrt(s.worths.fold(0.0, (a, b) => a + (b - mean) * (b - mean)) / s.worths.length);
    print(
      '${name.padRight(22)} gives away ${(s.lost * 100).toStringAsFixed(2).padLeft(6)}% of a bet a round, '
      '${(s.per * 100).toStringAsFixed(2)}% a decision, timing ${(s.timing * 100).toStringAsFixed(2)}%, '
      '${s.decisions.toStringAsFixed(2)} decisions, worth ${mean.round()} ±${sd.round()} over 40 rounds, '
      'up ${(s.up * 100).round()}%',
    );
  }

  for (final d in Difficulty.values) {
    for (final s in BjStyle.values) {
      row('${d.label} ${s.name}', BjBot(style: s, difficulty: d, rng: Random(3)));
    }
  }
  row('the book, flat bets', null);
}
