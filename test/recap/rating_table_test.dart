import 'dart:math';

import 'package:duel/core/recap/rating.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the measured table: Easy 800, Hard 1200, never a harder bot worth less', () {
    for (final id in rankedGames.keys) {
      final s = Ratings.scales[id];
      // (Poker and Blackjack are ranked their own way.)
      if (s == null) {
        expect(['holdem', 'blackjack'], contains(id));
        continue;
      }
      if (id == 'holdem' || id == 'blackjack') continue;
      expect([s.bots[0], s.bots[2]], [800, 1200], reason: id);
      expect(s.bots, [...s.bots]..sort(), reason: id);
      expect(s.bots.last, lessThanOrEqualTo(1500), reason: id);
      expect(max(s.spread, s.duel), lessThanOrEqualTo(2000), reason: id);
    }
  });

  test('two players have their own spread; more at the table share the other', () {
    final duel = Rating(), table = Rating();
    Ratings.played('bs', duel, [(rating: 1200, score: 1)]);
    Ratings.played('bs', table, [for (var i = 0; i < 3; i++) (rating: 1200, score: 1)]);
    expect(duel.value, greaterThan(table.value), reason: 'beating a better one says more with two');
  });

  test('someone as good as a Hard bot: on the way after ten games, about there after thirty', () {
    for (final id in rankedGames.keys) {
      final s = Ratings.scales[id];
      if (s == null || s.duel > 1000) continue;
      final rng = Random(8);
      final after = {10: <double>[], 30: <double>[]};
      for (var player = 0; player < 300; player++) {
        final r = Rating();
        for (var i = 1; i <= 30; i++) {
          final d = Difficulty.values[1 + rng.nextInt(2)], theirs = Ratings.bot(id, d).toDouble();
          final won = rng.nextDouble() < Ratings.expected(id, 1200, theirs, duel: true);
          Ratings.played(id, r, [(rating: theirs, score: won ? 1 : 0)]);
          after[i]?.add(r.value);
        }
      }
      double mean(List<double> v) => v.reduce((a, b) => a + b) / v.length;
      final ten = mean(after[10]!), thirty = mean(after[30]!);
      expect(ten, greaterThan(1040), reason: id);
      expect(thirty, inInclusiveRange(ten, 1230), reason: id);
      expect(thirty, greaterThan(1090), reason: id);
      final off = sqrt(mean([for (final v in after[30]!) (v - thirty) * (v - thirty)]));
      expect(off, lessThan(110), reason: '$id swings');
    }
  });
}
