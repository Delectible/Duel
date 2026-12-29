import 'dart:math';

import 'package:duel/games/farkle/farkle_notes.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/farkle/farkle.dart';
import 'package:duel_engine/farkle/farkle_bot.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('traits: a loose 5, hot dice passed up, a Farkle on one die, hot dice banked, a small bank', () {
    final g = FarkleGame(players: 2);
    final t = FarkleTally(2);
    void roll(List<int> dice) {
      t.rolling(g);
      g.roll(dice);
    }

    void keep(Set<int> k) {
      t.keeping(g, k);
      g.keep(k);
    }

    // You: keep a 1 and a 5, roll four; keep three 5s and leave a scoring
    // 1, roll one die: a Farkle.
    roll([1, 5, 2, 2, 3, 4]);
    keep({0, 1});
    roll([5, 5, 5, 1]);
    keep({0, 1, 2});
    roll([3]);
    expect(g.farkled, isTrue);
    t.farkled(g);
    g.pass();
    // A bot: two triples (hot dice), banked at once.
    roll([1, 1, 1, 5, 5, 5]);
    keep({0, 1, 2, 3, 4, 5});
    expect(g.hotDice, isTrue);
    t.banking(g);
    g.bank();
    // You: 100 banked with five dice to roll.
    roll([1, 2, 3, 4, 6, 6]);
    keep({0});
    t.banking(g);
    g.bank();
    final x = t.finish(g);
    expect([x[0]['turns'], x[0]['rolls'], x[0]['looseFives'], x[0]['missedHot']], [2, 4, 1, 1]);
    expect([x[0]['farkles'], x[0]['lost'], x[0]['farkleFew'], x[0]['riskyRolls']], [1, 650, 1, 1]);
    expect([x[0]['banks'], x[0]['timidBanks'], x[0]['banked']], [1, 1, 100]);
    expect([x[1]['hot'], x[1]['hotTurn'], x[1]['hotBanked'], x[1]['bestTurn']], [1, 1, 1, 2500]);
    final tips = const FarkleNotes().tips(x[0], players: 2, won: false).map((c) => c.title);
    expect(tips, containsAll(['Take the hot dice', 'Keep only what you need']));
    expect(
      const FarkleNotes().tips(x[1], players: 2, won: false).map((c) => c.title),
      contains('Roll the hot dice'),
    );
  });

  test('a whole game with bots: every player has traits; notes and tips read them', () {
    final rng = Random(5);
    final g = FarkleGame(players: 3, target: 4000);
    final t = FarkleTally(3);
    final bots = [
      for (var p = 0; p < 3; p++)
        FarkleBot(me: p, difficulty: Difficulty.normal, style: FarkleStyle.values[p % 3], rng: rng),
    ];
    var behind = 0, thousands = 0; // the first seat's
    while (!g.isOver) {
      behind = max(behind, g.scores.reduce(max) - g.scores[0]);
      t.rolling(g);
      g.roll(g.rollFor(rng));
      if (g.farkled) {
        t.farkled(g);
        g.pass();
        continue;
      }
      final c = bots[g.turn].decide(g);
      t.keeping(g, c.keep.toSet());
      g.keep(c.keep);
      if (!c.rollOn && g.canBank) {
        t.banking(g);
        if (g.turn == 0 && g.turnPoints >= 1000) thousands++;
        g.bank();
      }
    }
    final x = t.finish(g);
    expect(x[0]['thousands'] ?? 0, thousands);
    final w = g.winners.single, order = [...g.scores]..sort();
    expect(x[w]['ahead'], order[2] - order[1]);
    expect(x[w]['chased'], g.closer == w ? null : 1);
    if (w == 0) expect(x[0]['behind'], behind);
    for (var p = 0; p < 3; p++) {
      expect(x[p]['turns'], (x[p]['banks'] ?? 0) + (x[p]['farkles'] ?? 0));
      expect(x[p]['banked'] ?? 0, g.scores[p]);
      const FarkleNotes().notes(x[p], players: 3);
      const FarkleNotes().tips(x[p], players: 3, won: false);
    }
  });
}
