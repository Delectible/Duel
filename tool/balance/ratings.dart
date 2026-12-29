// ignore_for_file: avoid_print
// What the bots are worth in each game's rank (lib/core/recap/rating.dart,
// `Ratings.scales`): every level plays every other at the game's usual
// table sizes, one against a table of the other as in the app, and who
// finished ahead of whom gives the numbers.
//
//   dart run tool/balance/ratings.dart [game,game|all] [seconds]
//
// Easy is 800 and Hard 1200 by definition; how often Hard finishes ahead of
// Easy gives the game's spread (one for two players, one for bigger tables:
// luck counts for more or less with more at the table); Normal and Extra
// Hard are placed by their own results. [seconds] (10) is how long each pairing with Extra Hard
// plays (it thinks for long), the others at most a third of it. The last
// lines are the table to paste.
//
//   dart run tool/balance/ratings.dart settle
//
// plays made-up players of known strength through `Ratings.step`'s steps
// and says how far off their rank still is after so many games.
import 'dart:isolate';
import 'dart:math';

import 'package:duel_engine/difficulty.dart';

import 'duels.dart';

/// One pairing at one table: how much of the points [a] took off each [b]
/// (1 ahead, 0.5 level, 0 behind), over [games] tables.
class Cell {
  Cell(this.a, this.b, this.players, this.games, this.score, this.error);

  final Difficulty a, b;
  final int players, games;
  final double score, error;
}

/// The highest Extra Hard is put: it knows how the other bots think, so how
/// it does against them says too much about how it does against people.
const highest = 1500;

/// The widest spread used. At the luckiest tables one game says so little
/// that with the true one a rank only drifts: `settle` below shows a
/// narrower one ends up nearer, after 30 games and after 500.
const luckiest = 2000.0;

const cores = 2;
const levels = Difficulty.values;

/// [a] in seat 0 against a table of [b]s.
(int, double, double) _play(String id, Difficulty a, Difficulty b, int n, int seconds, int most, int seed) {
  final play = tables[id]!.$1, clock = Stopwatch()..start();
  var games = 0, sum = 0.0, sq = 0.0;
  while (games < most && clock.elapsedMilliseconds < seconds * 1000) {
    final places = play([a, for (var p = 1; p < n; p++) b], games % n, Random(seed + games * cores));
    // (Partners aren't against each other: Spades with four.)
    final against = id == 'spades' && n == 4 ? const [1, 3] : [for (var p = 1; p < n; p++) p];
    var s = 0.0;
    for (final p in against) {
      s += places[0] < places[p] ? 1 : (places[0] == places[p] ? 0.5 : 0);
    }
    s /= against.length;
    sum += s;
    sq += s * s;
    games++;
  }
  return (games, sum, sq);
}

Future<Cell> _cell(String id, Difficulty a, Difficulty b, int n, int seconds) async {
  // (Four in a Row's Hard bot looks far ahead: that takes a while too.)
  final slow = id == 'connect4' ? Difficulty.hard : Difficulty.extraHard;
  final long = max(a.index, b.index) >= slow.index;
  final time = long ? seconds : max(2, seconds ~/ 3);
  final parts = await Future.wait([
    for (var c = 0; c < cores; c++) Isolate.run(() => _play(id, a, b, n, time, 6000, 4100 + c)),
  ]);
  var games = 0, sum = 0.0, sq = 0.0;
  for (final p in parts) {
    games += p.$1;
    sum += p.$2;
    sq += p.$3;
  }
  final mean = sum / games;
  return Cell(a, b, n, games, mean, sqrt(max(1e-6, sq / games - mean * mean) / games));
}

double _expected(double mine, double theirs, double spread) => 1 / (1 + pow(10, (theirs - mine) / spread));

typedef Fit = ({Map<int, double> spread, double normal, double extra});

/// The spread per table size, Normal and Extra Hard from the [cells]' scores.
Fit fit(List<Cell> cells, List<double> scores) {
  final spread = <int, double>{};
  for (final n in {for (final c in cells) c.players}) {
    // Hard against Easy, both ways round alike.
    final eh = [
      for (final (i, c) in cells.indexed)
        if (c.players == n && c.a == Difficulty.hard && c.b == Difficulty.easy)
          scores[i]
        else if (c.players == n && c.a == Difficulty.easy && c.b == Difficulty.hard)
          1 - scores[i],
    ];
    final p = (eh.reduce((a, b) => a + b) / eh.length).clamp(0.51, 0.99);
    spread[n] = 400 / (log(p / (1 - p)) / ln10);
  }
  final at = [800.0, 1000.0, 1200.0, 1250.0];
  double off() {
    var sum = 0.0;
    for (final (i, c) in cells.indexed) {
      final d = scores[i] - _expected(at[c.a.index], at[c.b.index], spread[c.players]!);
      sum += d * d / (c.error * c.error + 1e-4);
    }
    return sum;
  }

  for (var step = 128.0; step >= 1; step /= 2) {
    for (var again = true; again;) {
      again = false;
      for (final k in const [1, 3]) {
        for (final by in [-step, step]) {
          final was = off();
          at[k] += by;
          if (at[k] < 3000 && off() < was - 1e-12) {
            again = true;
          } else {
            at[k] -= by;
          }
        }
      }
    }
  }
  return (spread: spread, normal: at[1], extra: at[3]);
}

int _round(double x, int to) => (x / to).round() * to;

/// How far off (usually) a rank is after so many games, by the true spread
/// and the one the rank reckons with.
void settle() {
  const after = [10, 20, 30, 60, 200, 500];
  const steps = {
    'as now': [56, 30, 20],
    'faster': [110, 56, 20],
    'slower': [40, 24, 14],
  };
  for (final (spread, n) in const [(660.0, 2), (1000.0, 2), (1700.0, 4), (3000.0, 4), (5000.0, 4)]) {
    for (final used in {spread, min(spread, luckiest)}) {
      for (final MapEntry(key: name, value: k) in steps.entries) {
        final rng = Random(1), sq = List.filled(after.length, 0.0);
        // How well someone does one game: luck, as the scale means it.
        double luck() => -log(-log(rng.nextDouble().clamp(1e-12, 1 - 1e-12))) * spread / ln10;
        const strengths = [800.0, 900.0, 1000.0, 1100.0, 1200.0, 1300.0], tries = 400;
        for (final truly in strengths) {
          for (var t = 0; t < tries; t++) {
            var rank = 1000.0;
            for (var i = 0; i < after.last; i++) {
              // Bots about as good as they are.
              final bots =
                  [800.0, 1000.0, 1200.0][truly < 900
                      ? rng.nextInt(2)
                      : truly < 1100
                      ? rng.nextInt(3)
                      : 1 + rng.nextInt(2)];
              final me = truly + luck();
              var sum = 0.0;
              for (var o = 1; o < n; o++) {
                sum += (me > bots + luck() ? 1 : 0) - _expected(rank, bots, used);
              }
              rank += k[i < 10 ? 0 : (i < 30 ? 1 : 2)] * sum / (n - 1);
              final at = after.indexOf(i + 1);
              if (at >= 0) sq[at] += (rank - truly) * (rank - truly);
            }
          }
        }
        print(
          'n=$n spread ${spread.round()} reckoned ${used.round()} steps $name: '
          '${[for (final (i, a) in after.indexed) '$a games ±${sqrt(sq[i] / (strengths.length * tries)).round()}'].join(', ')}',
        );
      }
    }
  }
}

Future<void> main(List<String> args) async {
  if (args.firstOrNull == 'settle') return settle();
  final ids = args.isEmpty || args[0] == 'all' ? tables.keys.toList() : args[0].split(',');
  final seconds = args.length > 1 ? int.parse(args[1]) : 10;
  final out = <String>[];
  for (final id in ids) {
    final cells = <Cell>[];
    for (final n in tables[id]!.$2) {
      for (final a in levels) {
        for (final b in levels) {
          // Two players, or two pairs: the other way round is the same.
          if (a == b || ((n == 2 || (id == 'spades' && n == 4)) && a.index < b.index)) continue;
          cells.add(await _cell(id, a, b, n, seconds));
        }
      }
    }
    final f = fit(cells, [for (final c in cells) c.score]);
    // How sure: the same with every score nudged by its error.
    final rng = Random(5);
    double bell() => sqrt(-2 * log(1 - rng.nextDouble())) * cos(2 * pi * rng.nextDouble());
    final again = [
      for (var i = 0; i < 100; i++) fit(cells, [for (final c in cells) c.score + bell() * c.error]),
    ];
    double sd(double Function(Fit f) of) {
      final v = [for (final x in again) of(x)], m = v.reduce((a, b) => a + b) / v.length;
      return sqrt(v.fold(0.0, (s, x) => s + (x - m) * (x - m)) / v.length);
    }

    print(
      '== $id  ${[for (final n in f.spread.keys) 'spread n=$n ${f.spread[n]!.round()} ±${sd((x) => x.spread[n]!).round()}'].join('  ')}  '
      'Normal ${f.normal.round()} ±${sd((x) => x.normal).round()}  '
      'Extra Hard ${f.extra.round()} ±${sd((x) => x.extra).round()}',
    );
    final at = [800.0, f.normal, 1200.0, f.extra];
    for (final c in cells) {
      final e = _expected(at[c.a.index], at[c.b.index], f.spread[c.players]!);
      print(
        '  ${c.a.name.padRight(9)} v ${c.b.name.padRight(9)} n=${c.players}  '
        '${(100 * c.score).toStringAsFixed(1).padLeft(5)}% ±${(196 * c.error).toStringAsFixed(1)}  '
        'fits ${(100 * e).toStringAsFixed(1).padLeft(5)}%  (${c.games} games)',
      );
    }
    // Never a harder bot worth less than an easier one.
    final normal = _round(f.normal, 10).clamp(800, 1200), extra = _round(f.extra, 10).clamp(1200, highest);
    if (f.normal < 800 || f.normal > 1200) print('  ! Normal measured outside Easy to Hard: kept between');
    if (f.extra < 1200) print('  ! Extra Hard measured below Hard: kept level with it');
    if (f.extra > highest) print('  ! Extra Hard measured above $highest: kept there');
    final duel = min(f.spread[2] ?? 0, luckiest), full = min(f.spread.values.last, luckiest);
    if (f.spread.values.any((x) => x > luckiest)) print('  ! a spread over ${luckiest.round()}: kept there');
    out.add(
      "    '$id': RatingScale(${_round(full, 10)}, [800, $normal, 1200, $extra]"
      "${f.spread.length > 1 ? ', duel: ${_round(duel, 10)}' : ''}),",
    );
  }
  print('\n${out.join('\n')}');
}
