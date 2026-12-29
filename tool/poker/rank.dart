// ignore_for_file: avoid_print
// What poker's ranks go by, measured with the bots.
//
// `table [games]`: how often a bot of each level finishes ahead of bots of
// another, alone and six at a table (for `Ratings.scales['holdem']`).
// `cash [hands]`: big blinds a hand each level wins off each other at a
// cash table of six, and how far one hand swings (`Ratings.cashEdge`,
// `cashSwing`).
// `tasks [games]`: what a Hard shark in your chair does in a game (for the
// mastery tasks).
//
//   dart run tool/poker/rank.dart table|cash|tasks [n] [draw]
import 'dart:isolate';
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/hand_eval.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel_engine/poker/reads.dart';
import 'package:duel_engine/poker/sit_and_go.dart';

/// Plays [h] out; [after] sees each move as it's chosen.
void playHand(
  PokerHand h,
  List<int> seats,
  List<PokerBot> bots,
  TableReads reads, [
  void Function(int seat, Move m)? after,
]) {
  reads.startHand(h, seats);
  while (h.result == null) {
    if (h.toAct == null) {
      h.nextStreet();
      continue;
    }
    final seat = seats[h.toAct!];
    final m = bots[seat].think(h, reads: reads, seats: seats).move;
    after?.call(seat, m);
    reads.observe(h, seats, m);
    h.apply(m);
  }
}

/// [points off the others (a share), games, place counts...].
List<double> sitAndGo(int n, Difficulty you, Difficulty them, int games, int seed, bool draw) {
  final rng = Random(seed);
  var points = 0.0;
  final places = List.filled(n, 0.0);
  for (var i = 0; i < games; i++) {
    final styles = [...BotStyle.values]..shuffle(rng);
    final g = SitAndGo(
      names: [for (var s = 0; s < n; s++) '$s'],
      config: SitAndGoConfig.forPlayers(n),
      rng: Random(rng.nextInt(1 << 30)),
      button: rng.nextInt(n),
      variant: draw ? PokerVariant.draw : PokerVariant.holdem,
    );
    final bots = [
      for (var s = 0; s < n; s++)
        PokerBot(style: styles[s % styles.length], difficulty: s == 0 ? you : them, rng: rng),
    ];
    final reads = TableReads(n);
    while (!g.isOver && g.players[0].place == null) {
      final h = g.startHand();
      playHand(h, g.handSeats, bots, reads);
      reads.endHand(h, g.handSeats, number: g.handsPlayed);
      g.finishHand();
    }
    final place = g.players[0].place ?? 1;
    points += (n - place) / (n - 1);
    places[place - 1]++;
  }
  return [points, games.toDouble(), ...places];
}

/// [big blinds won, squares, hands].
List<double> cash(Difficulty you, Difficulty them, int hands, int seed, bool draw) {
  final rng = Random(seed);
  var sum = 0.0, squares = 0.0;
  const seats = [0, 1, 2, 3, 4, 5];
  late List<PokerBot> bots;
  late TableReads reads;
  for (var i = 0; i < hands; i++) {
    if (i % 60 == 0) {
      final styles = [...BotStyle.values]..shuffle(rng);
      bots = [for (final s in seats) PokerBot(style: styles[s], difficulty: s == 0 ? you : them, rng: rng)];
      reads = TableReads(6);
    }
    // (Stacks vary as at a table that's been going: 40 to 160 big blinds.)
    final h = PokerHand(
      players: [for (final s in seats) HandPlayer(seat: s, stack: 800 + rng.nextInt(2400))],
      button: i % 6,
      smallBlind: 10,
      bigBlind: 20,
      rng: rng,
      variant: draw ? PokerVariant.draw : PokerVariant.holdem,
    );
    playHand(h, seats, bots, reads);
    reads.endHand(h, seats, number: i);
    final x = (h.players[0].stack - h.players[0].startStack) / 20;
    sum += x;
    squares += x * x;
  }
  return [sum, squares, hands.toDouble()];
}

/// What a Hard shark does in each of [games]: its place and a few counts.
List<Map<String, int>> tasks(int n, Difficulty them, int games, int seed, bool draw) {
  final rng = Random(seed), out = <Map<String, int>>[];
  for (var i = 0; i < games; i++) {
    final styles = [...BotStyle.values]..shuffle(rng);
    final g = SitAndGo(
      names: [for (var s = 0; s < n; s++) '$s'],
      config: SitAndGoConfig.forPlayers(n),
      rng: Random(rng.nextInt(1 << 30)),
      button: rng.nextInt(n),
      variant: draw ? PokerVariant.draw : PokerVariant.holdem,
    );
    final bots = [
      for (var s = 0; s < n; s++)
        PokerBot(
          style: s == 0 ? BotStyle.shark : styles[s % styles.length],
          difficulty: s == 0 ? Difficulty.hard : them,
          rng: rng,
        ),
    ];
    final reads = TableReads(n);
    var kos = 0, calls = 0, folds = 0, low = 100.0;
    while (!g.isOver && g.players[0].place == null) {
      final h = g.startHand();
      final alive = {
        for (final p in g.players)
          if (p.place == null) p.seat,
      };
      var called = false, folded = false;
      playHand(h, g.handSeats, bots, reads, (seat, m) {
        if (seat != 0 || h.street != Street.river) return;
        if (m.kind == MoveKind.call) called = true;
        if (m.kind == MoveKind.fold) folded = true;
      });
      reads.endHand(h, g.handSeats, number: g.handsPlayed);
      final me = h.players[g.handSeats.indexOf(0)];
      final net = me.stack - me.startStack;
      if (called && net > 0) calls++;
      if (folded && h.board.length == 5) {
        final mine = evaluateHand([...me.hole, ...h.board]);
        final best = [
          for (final p in h.players)
            if (!p.folded) evaluateHand([...p.hole, ...h.board]),
        ];
        if (best.any((x) => x.compareTo(mine) > 0)) folds++;
      }
      g.finishHand();
      if (net > 0) {
        kos += alive.where((s) => g.players[s].place != null && s != 0).length;
      }
      if (g.players[0].place == null) low = min(low, g.players[0].stack / g.blinds.$2);
    }
    final r = reads.players[0];
    out.add({
      'place': g.players[0].place ?? 1,
      'hands': r.hands,
      'handsWon': r.handsWon,
      'showdownsWon': r.showdownsWon,
      'knockouts': kos,
      'bluffs': r.bluffWins,
      'riverCalls': calls,
      'riverFolds': folds,
      'comeback': low <= 8 && (g.players[0].place ?? 1) == 1 ? 1 : 0,
      'raises': r.raises + r.bets,
    });
  }
  return out;
}

Future<void> main(List<String> args) async {
  final draw = args.contains('draw');
  final n = args.length > 1 ? int.tryParse(args[1]) ?? 400 : 400;
  switch (args.first) {
    case 'table':
      const ranks = [800, 1000, 1200, 1300];
      for (final seats in [2, 6]) {
        for (final (you, them) in [
          (Difficulty.normal, Difficulty.easy),
          (Difficulty.hard, Difficulty.easy),
          (Difficulty.hard, Difficulty.normal),
          (Difficulty.extraHard, Difficulty.normal),
          (Difficulty.extraHard, Difficulty.hard),
        ]) {
          final parts = await Future.wait([
            for (var c = 0; c < 2; c++) Isolate.run(() => sitAndGo(seats, you, them, n ~/ 2, 31 + c, draw)),
          ]);
          final x = (parts[0][0] + parts[1][0]) / (parts[0][1] + parts[1][1]);
          final gap = ranks[you.index] - ranks[them.index];
          print(
            '$seats seats, ${you.label} against ${them.label}: ${(100 * x).toStringAsFixed(1)}% of the points'
            ' ±${(98 / sqrt(n)).toStringAsFixed(1)}, first ${(100 * (parts[0][2] + parts[1][2]) / n).toStringAsFixed(1)}%'
            '  (spread ${(gap / (log(x / (1 - x)) / ln10)).round()})',
          );
        }
      }
    case 'cash':
      for (final (you, them) in [
        (Difficulty.easy, Difficulty.normal),
        (Difficulty.normal, Difficulty.easy),
        (Difficulty.hard, Difficulty.easy),
        (Difficulty.hard, Difficulty.normal),
        (Difficulty.easy, Difficulty.hard),
        (Difficulty.extraHard, Difficulty.hard),
        (Difficulty.hard, Difficulty.hard),
      ]) {
        final parts = await Future.wait([
          for (var c = 0; c < 2; c++) Isolate.run(() => cash(you, them, n ~/ 2, 41 + c, draw)),
        ]);
        final hands = parts[0][2] + parts[1][2], mean = (parts[0][0] + parts[1][0]) / hands;
        final sd = sqrt((parts[0][1] + parts[1][1]) / hands - mean * mean);
        print(
          '${you.label} among ${them.label}: ${mean.toStringAsFixed(3)} big blinds a hand'
          ' ±${(1.96 * sd / sqrt(hands)).toStringAsFixed(3)}, one hand swings ${sd.toStringAsFixed(1)}',
        );
      }
    case 'tasks':
      for (final (seats, them) in [
        (4, Difficulty.easy),
        (4, Difficulty.normal),
        (4, Difficulty.hard),
        (6, Difficulty.normal),
        (6, Difficulty.hard),
      ]) {
        final all = [
          for (final p in await Future.wait([
            for (var c = 0; c < 2; c++) Isolate.run(() => tasks(seats, them, n ~/ 2, 51 + c, draw)),
          ]))
            ...p,
        ];
        String pct(bool Function(Map<String, int>) ok) =>
            '${(100 * all.where(ok).length / all.length).round()}%';
        String avg(String k) => (all.fold(0, (a, g) => a + g[k]!) / all.length).toStringAsFixed(2);
        print(
          '$seats seats, ${them.label}: first ${pct((g) => g['place'] == 1)}, '
          'first two ${pct((g) => g['place']! <= 2)}, comeback ${pct((g) => g['comeback']! > 0)}\n   a game: '
          '${[for (final k in all.first.keys.skip(1)) '$k ${avg(k)}'].join(', ')}\n   '
          '${[
            for (final (k, least) in [('knockouts', 2), ('knockouts', 3), ('knockouts', 4), ('bluffs', 2), ('bluffs', 3), ('bluffs', 4), ('riverFolds', 2), ('riverCalls', 2), ('showdownsWon', 5), ('showdownsWon', 8), ('handsWon', 15)]) '$k $least+ ${pct((g) => g[k]! >= least)}',
          ].join(', ')}',
        );
      }
  }
}
