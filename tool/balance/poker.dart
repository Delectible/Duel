// ignore_for_file: avoid_print
// Bot difficulty balance for Hold'em Sit & Gos: seat 0 is a stand-in for a
// person. Styles are dealt like the app (shuffled, no two alike). With
// `app`, seat 1 is the app's rival (Vinnie / Roxy / The Professor: shark,
// maniac or rock) a level up, as in every bot Sit & Go; without it, every
// bot plays at the cell's level. Runs on every core.
//
//   dart run tool/balance/poker.dart [sit&gos per cell] [app|pure]
import 'dart:isolate';
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/reads.dart';
import 'package:duel_engine/poker/sit_and_go.dart';

const rivalStyles = [BotStyle.shark, BotStyle.maniac, BotStyle.rock];

/// Plays [games] Sit & Gos; returns [wins per seat..., hands total].
List<int> run(List<int> levels, bool app, int? button, int games, int seed) {
  final rng = Random(seed);
  final n = levels.length;
  final out = List.filled(n + 1, 0);
  for (var t = 0; t < games; t++) {
    final g = SitAndGo(
      names: [for (var i = 0; i < n; i++) 'P$i'],
      config: SitAndGoConfig.forPlayers(n),
      rng: rng,
      button: button,
    );
    final deck = [...BotStyle.values]..shuffle(rng);
    final styles = [for (var i = 0; i < n; i++) deck[i % deck.length]];
    final lv = [for (final l in levels) Difficulty.values[l]];
    if (app) {
      styles[1] = rivalStyles[rng.nextInt(3)];
      lv[1] = Difficulty.values[min(lv[1].index + 1, 2)];
    }
    final bots = [for (var i = 0; i < n; i++) PokerBot(style: styles[i], difficulty: lv[i], rng: rng)];
    final reads = TableReads(n);
    while (!g.isOver) {
      final h = g.startHand();
      reads.startHand(h, g.handSeats);
      while (h.result == null) {
        if (h.toAct == null) {
          h.nextStreet();
          continue;
        }
        final m = bots[g.handSeats[h.toAct!]].decide(h, reads: reads, seats: g.handSeats);
        reads.observe(h, g.handSeats, m);
        h.apply(m);
      }
      reads.endHand(h, g.handSeats, number: g.handsPlayed);
      g.finishHand();
    }
    out[g.players.firstWhere((p) => p.place == 1).seat]++;
    out[n] += g.handsPlayed;
  }
  return out;
}

late int perCell;
late bool app;
var seed = 100;

/// Splits a cell over the cores; returns wins per seat and hands total.
Future<List<int>> cell(List<int> levels, {int? button}) async {
  const cores = 4;
  final a = app, each = (perCell + cores - 1) ~/ cores, s0 = seed;
  final parts = await Future.wait([
    for (var c = 0; c < cores; c++)
      Isolate.run(() => run(levels, a, button, each, s0 + c)),
  ]);
  seed += cores;
  return [for (var i = 0; i <= levels.length; i++) parts.fold(0, (s, p) => s + p[i])];
}

String pc(double x) => '${(100 * x).toStringAsFixed(1)}%'.padLeft(6);
double rate(List<int> r, int seat) => r[seat] / r.take(r.length - 1).reduce((a, b) => a + b);

Future<void> main(List<String> args) async {
  perCell = args.isNotEmpty ? int.parse(args[0]) : 400;
  app = args.length < 2 || args[1] == 'app';
  const e = 0, nm = 1, h = 2;
  const names = ['Easy', 'Normal', 'Hard'];
  print("Hold'em Sit & Go, ${app ? 'app lineup (seat 1 = rival, a level up)' : 'pure lineup'}; "
      '~$perCell per cell; 1st-place rate');
  for (final n in [2, 6]) {
    print('$n players (fair ${pc(1 / n)}):');
    for (final me in [nm, e]) {
      final row = <String>[];
      for (final them in me == nm ? [e, nm, h] : [e, nm]) {
        final r = await cell([me, for (var p = 1; p < n; p++) them]);
        row.add('${names[them]} ${pc(rate(r, 0))}');
      }
      print('  seat0 ${names[me].padRight(6)} vs ${row.join('  ')}');
    }
  }
  final was = app;
  app = false;
  print('Head to head (pure, button alternates by random deal):');
  for (final (a, b) in [(e, nm), (nm, h), (e, h)]) {
    final r = await cell([a, b]);
    print('  ${names[a]} vs ${names[b]}: ${names[a]} ${pc(rate(r, 0))}');
  }
  print('Seat (all Normal, pure, seat 0 on the button for hand 1):');
  for (final n in [2, 6]) {
    final r = await cell(List.filled(n, nm), button: 0);
    final games = r.take(n).reduce((a, b) => a + b);
    print('  $n players: ${[for (var s = 0; s < n; s++) pc(rate(r, s))].join(' ')}'
        '  | ${(r[n] / games).toStringAsFixed(0)} hands a game');
  }
  app = was;
}
