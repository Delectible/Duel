import 'dart:io';
import 'dart:math';

import 'package:duel/core/store/daily.dart';
import 'package:duel_engine/shop_prices.dart';

/// How fast pips come in, and what they buy: a thousand made-up players of
/// three kinds over four weeks of bot games (Normal, two at the table), the
/// daily streak and the day's challenges. Feats and online games left out.
///
///   dart run tool/balance/week.dart [the most you may stake]
void main(List<String> args) {
  _cap = args.isEmpty ? null : int.parse(args.first);
  final prices = shopPrices.values.where((p) => p > 0).toList()..sort();
  int at(double q) => prices[((prices.length - 1) * q).round()];
  final things = <String, int>{
    'cheapest': prices.first,
    'typical': at(0.5),
    'dear': at(0.9),
    'dearest': prices.last,
    'Gameplay 15,000': 15000,
    'Gameplay 25,000': 25000,
    'Gameplay 100,000': 100000,
  };
  stdout.writeln('${prices.length} things in the store, ${prices.reduce((a, b) => a + b)} for the lot');
  for (final (who, games, days) in [
    ('light: 3 games, 4 days a week', 3, 4),
    ('regular: 6 a day', 6, 7),
    ('keen: 15 a day', 15, 7),
  ]) {
    for (final share in const [0.0, 0.05, 0.2]) {
      _tell(who, games, days, share, things);
    }
  }
}

int? _cap;
const _streak = [50, 75, 100, 150, 200, 300, 500];

void _tell(String who, int games, int days, double share, Map<String, int> things) {
  const people = 1000, span = 28;
  final had = <int, List<int>>{7: [], 28: []};
  final reached = {for (final k in things.keys) k: <int>[]};
  for (var seed = 0; seed < people; seed++) {
    final rng = Random(seed);
    final skill = 0.42 + rng.nextDouble() * 0.2; // wins at Normal
    var pips = 100, run = 0;
    for (var day = 1; day <= span; day++) {
      if ((day - 1) % 7 < days) {
        run++;
        pips += _streak[min(run, _streak.length) - 1];
        final goals = Challenge.forDay('2027-${seed % 12 + 1}-$day');
        final done = List.filled(goals.length, 0), played = <String>{};
        for (var g = 0; g < games; g++) {
          // Half the time they play what a challenge asks for.
          final wanted = goals.map((c) => c.game).whereType<String>().toList();
          final id = wanted.isNotEmpty && rng.nextBool()
              ? wanted[g % wanted.length]
              : dailyGames[rng.nextInt(8)].$1;
          final won = rng.nextDouble() < skill;
          final stake = min((pips * share).floor(), _cap ?? 1 << 40);
          pips += won ? (stake * 1.25).round() : -stake;
          played.add(id);
          for (final (i, c) in goals.indexed) {
            final before = done[i];
            done[i] = c.kind == ChallengeKind.variety
                ? played.length
                : before + c.progress(gameId: id, won: won, stake: stake);
            if (before < c.goal && done[i] >= c.goal) pips += c.reward;
          }
        }
      } else {
        run = 0;
      }
      for (final e in things.entries) {
        if (pips >= e.value && reached[e.key]!.length == seed) reached[e.key]!.add(day);
      }
      had[day]?.add(pips);
    }
    for (final l in reached.values) {
      if (l.length == seed) l.add(999);
    }
  }
  int mid(List<int> l, [double q = 0.5]) => (l..sort())[((l.length - 1) * q).round()];
  stdout.writeln('\n$who, staking ${(share * 100).round()}% of what they have');
  stdout.writeln(
    '  saved after a week ${mid(had[7]!)}, after four ${mid(had[28]!)} '
    '(one in ten under ${mid(had[28]!, 0.1)}, one in ten over ${mid(had[28]!, 0.9)})',
  );
  stdout.writeln(
    '  day they could buy: ${[for (final e in things.entries) '${e.key} (${e.value}) ${mid(reached[e.key]!) > span ? 'later' : mid(reached[e.key]!)}'].join(', ')}',
  );
}
