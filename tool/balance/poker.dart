// ignore_for_file: avoid_print
// Bot difficulty balance for Hold'em Sit & Gos: one player is a stand-in
// for a person. Styles are dealt like the app (shuffled, no two alike).
// With `app`, the stand-in's left-hand neighbour is the app's rival
// (Vinnie / Roxy / The Professor: shark, maniac or rock) a level up, as in
// every bot Sit & Go; with `pure` (the default), every bot plays at the
// cell's level.
//
// Deals are duplicated to cut the luck: each deal (the same decks hand by
// hand, the same button) is played once per seat, the stand-in moving round
// the table, so over a set every player gets every seat's cards. Rows give
// the stand-in's 1st-place rate, x its fair share, and a 95% interval.
// Runs on every core.
//
//   dart run tool/balance/poker.dart [deals per cell] [app|pure] [sizes, e.g. 2,6] [quick] [H:N ...]
//
// `quick` plays only the key rows (N vs E, N vs H, E vs N); `H:N` and the
// like pick rows (stand-in : opponents).
import 'dart:isolate';
import 'dart:math';

import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/reads.dart';
import 'package:duel_engine/poker/sit_and_go.dart';

const rivalStyles = [BotStyle.shark, BotStyle.maniac, BotStyle.rock];

/// Plays [deals] duplicated deals; returns [stand-in wins, games, hands].
List<int> run(int me, int them, int n, bool app, int deals, int seed) {
  final rng = Random(seed);
  var wins = 0, games = 0, hands = 0;
  for (var d = 0; d < deals; d++) {
    final deckSeed = rng.nextInt(1 << 30);
    final button = rng.nextInt(n);
    // Player j's style and level (player 0 is the stand-in).
    final deck = [...BotStyle.values]..shuffle(rng);
    final styles = [for (var j = 0; j < n; j++) deck[j % deck.length]];
    final levels = [for (var j = 0; j < n; j++) Difficulty.values[j == 0 ? me : them]];
    if (app) {
      styles[1] = rivalStyles[rng.nextInt(3)];
      levels[1] = Difficulty.values[min(them + 1, 2)];
    }
    for (var r = 0; r < n; r++) {
      // Player j sits at seat (j + r) % n.
      final at = [for (var j = 0; j < n; j++) (j + r) % n];
      final bySeat = List.filled(n, 0);
      for (var j = 0; j < n; j++) {
        bySeat[at[j]] = j;
      }
      final g = SitAndGo(
        names: [for (var s = 0; s < n; s++) 'P$s'],
        config: SitAndGoConfig.forPlayers(n),
        rng: rng,
        button: button,
      );
      final botRng = Random(rng.nextInt(1 << 30));
      final bots = [
        for (var s = 0; s < n; s++)
          PokerBot(style: styles[bySeat[s]], difficulty: levels[bySeat[s]], rng: botRng),
      ];
      final reads = TableReads(n);
      while (!g.isOver) {
        final h = g.startHand(deck: Deck.shuffled(Random(deckSeed + g.handsPlayed)));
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
      if (g.players.firstWhere((p) => p.place == 1).seat == at[0]) wins++;
      games++;
      hands += g.handsPlayed;
    }
  }
  return [wins, games, hands];
}

late int perCell;
late bool app;
var seed = 100;

/// Splits a cell over the cores.
Future<List<int>> cell(int me, int them, int n) async {
  const cores = 4;
  final a = app, each = (perCell + cores - 1) ~/ cores, s0 = seed;
  final parts = await Future.wait([
    for (var c = 0; c < cores; c++) Isolate.run(() => run(me, them, n, a, each, s0 + c)),
  ]);
  seed += cores;
  return [for (var i = 0; i < 3; i++) parts.fold(0, (s, p) => s + p[i])];
}

String show(List<int> r, int n) {
  final p = r[0] / r[1];
  // The plain binomial interval over games: duplicated deals cancel some
  // of the luck, so the real one is a little tighter.
  final ci = 1.96 * sqrt(p * (1 - p) / r[1]);
  return '${(100 * p).toStringAsFixed(1).padLeft(5)}% ±${(100 * ci).toStringAsFixed(1)} '
      'x${(p * n).toStringAsFixed(2)}';
}

Future<void> main(List<String> args) async {
  perCell = args.isNotEmpty ? int.parse(args[0]) : 200;
  app = args.length > 1 && args[1] == 'app';
  final sizes = args.length > 2 ? args[2].split(',').map(int.parse).toList() : [2, 6];
  final quick = args.contains('quick');
  const e = 0, nm = 1, h = 2;
  const names = ['Easy', 'Normal', 'Hard'];
  print(
    "Hold'em Sit & Go, ${app ? 'app lineup (left of the stand-in = rival, a level up)' : 'pure lineup'}; "
    '$perCell deals per cell, each played from every seat; stand-in 1st-place rate',
  );
  final picked = [
    for (final a in args)
      if (RegExp(r'^[ENH]:[ENH]$').hasMatch(a)) ('ENH'.indexOf(a[0]), 'ENH'.indexOf(a[2])),
  ];
  final cells = picked.isNotEmpty
      ? picked
      : quick
      ? [(nm, e), (nm, h), (e, nm)]
      : [(nm, e), (nm, nm), (nm, h), (e, e), (e, nm), (h, nm)];
  for (final n in sizes) {
    print('$n players (fair ${(100 / n).toStringAsFixed(1)}%):');
    for (final (me, them) in cells) {
      final r = await cell(me, them, n);
      print(
        '  ${names[me].padRight(6)} vs ${names[them].padRight(6)} ${show(r, n)}'
        '  (${(r[2] / r[1]).toStringAsFixed(0)} hands)',
      );
    }
  }
}
