// ignore_for_file: avoid_print
// Spades bot balance: dart run tool/balance/spades.dart [games per row] [target]
// Two-handed draw and four-player partners (team 0 = seats 0 + 2).
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/spades/spades.dart';
import 'package:duel_engine/spades/spades_bot.dart';

import 'stats.dart';

const e = Difficulty.easy, m = Difficulty.normal, h = Difficulty.hard;
var target = 250;
final stalls = <String>[];
final hands = {2: 0, 4: 0}, games = {2: 0, 4: 0}, mercy = {2: 0, 4: 0};

/// Plays one game; returns the winning team.
int game(List<Difficulty> levels, int seed, int dealer) {
  final players = levels.length;
  final rng = Random(seed);
  final g = Spades(players: players, target: target, rng: rng, dealer: dealer);
  final bots = [for (final d in levels) SpadesBot(difficulty: d, rng: rng)];
  while (!g.isOver) {
    final p = g.turn;
    switch (g.phase) {
      case SpadesPhase.draw:
        g.draw(p, keep: bots[p].keep(g, p, g.offered!));
      case SpadesPhase.bid:
        g.bid(p, bots[p].bid(g, p));
      case SpadesPhase.play:
        g.play(p, bots[p].play(g, p));
      case SpadesPhase.handOver:
        g.nextHand();
      case SpadesPhase.gameOver:
        break;
    }
    if (g.handNumber > 300) {
      stalls.add('${levels.map((d) => d.label).join('/')} seed $seed dealer $dealer: scores ${g.scores}, bags ${g.bagCount}');
      return -1; // counts as a loss for team 0
    }
  }
  hands[players] = hands[players]! + g.handNumber;
  games[players] = games[players]! + 1;
  if (g.scores.any((s) => s <= Spades.mercy)) mercy[players] = mercy[players]! + 1;
  return g.winner!;
}

void main(List<String> args) {
  final n = argInt(args, 3000);
  if (args.length > 1) target = int.parse(args[1]);
  var seed = 1;
  print('Spades to $target, $n games per row, dealer rotates by game\n');
  print('Two-handed, seat 0 vs opponent:');
  for (final me in [m, e]) {
    for (final opp in me == m ? [e, m, h] : [e, m]) {
      final t = Tally();
      for (var i = 0; i < n; i++) {
        t.add(game([me, opp], seed++, i % 2) == 0 ? 1 : 0);
      }
      print('  ${me.label.padRight(6)} vs ${opp.label.padRight(6)}: ${t.show(0.5)}');
    }
  }
  print('\nPartners, team 0 = seat 0 + partner (seat 2):');
  void four(Difficulty me, Difficulty partner, Difficulty opp) {
    final t = Tally();
    for (var i = 0; i < n; i++) {
      t.add(game([me, opp, partner, opp], seed++, i % 4) == 0 ? 1 : 0);
    }
    print('  ${me.label.padRight(6)} + ${partner.label.padRight(6)} vs ${opp.label.padRight(6)}: ${t.show(0.5)}');
  }

  for (final me in [m, e]) {
    for (final opp in me == m ? [e, m, h] : [e, m]) {
      four(me, m, opp);
    }
  }
  print('  (as in the app: partner at the opponents\' level)');
  for (final opp in [e, h]) {
    four(m, opp, opp);
  }
  four(e, e, e);
  print('\nHead-to-head, two-handed (first named; dealer alternates):');
  for (final (a, b) in [(e, m), (m, h), (e, h)]) {
    final t = Tally();
    for (var i = 0; i < n; i++) {
      t.add(game([a, b], seed++, i % 2) == 0 ? 1 : 0);
    }
    print('  ${a.label} vs ${b.label}: ${t.show(0.5)}');
  }
  print('Head-to-head, partners (team of two vs team of two):');
  for (final (a, b) in [(e, m), (m, h), (e, h)]) {
    final t = Tally();
    for (var i = 0; i < n; i++) {
      t.add(game([a, b, a, b], seed++, i % 4) == 0 ? 1 : 0);
    }
    print('  ${a.label}s vs ${b.label}s: ${t.show(0.5)}');
  }
  print('\nFirst-deal advantage, equal bots (win rate of the team that leads the first hand):');
  for (final d in [e, m, h]) {
    final t2 = Tally(), t4 = Tally();
    for (var i = 0; i < n; i++) {
      // Dealer 1: seat 0 leads (and, two-handed, draws first).
      t2.add(game([d, d], seed++, 1) == 0 ? 1 : 0);
      t4.add(game([d, d, d, d], seed++, 3) == 0 ? 1 : 0);
    }
    print('  ${d.label.padRight(6)}: 2p ${t2.show(0.5)} | 4p ${t4.show(0.5)}');
  }
  for (final p in [2, 4]) {
    print('${p}p: ${(hands[p]! / games[p]!).toStringAsFixed(1)} hands/game, '
        'mercy rule (-200) ended ${(100 * mercy[p]! / games[p]!).toStringAsFixed(1)}%');
  }
  print('Games stopped after 300 hands (no winner): ${stalls.length}');
  for (final s in stalls.take(5)) {
    print('  $s');
  }
}
