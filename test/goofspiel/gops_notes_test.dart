import 'dart:math';

import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel/games/goofspiel/gops_notes.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/goofspiel/goofspiel.dart';
import 'package:duel_engine/goofspiel/gops_bot.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('traits from the bids', () {
    final g = Goofspiel(players: 2, prizeOrder: [13, 12, 2, 11, 10, 9, 8, 7, 6, 5, 4, 3, 1]);
    void round(int a, int b) => g
      ..bid(0, a)
      ..bid(1, b);
    round(13, 1); // 13: you by 12 (overpaid); they let it go
    round(1, 12); // 12: theirs, at its own value
    round(12, 2); // 2: a Queen on a 2
    round(5, 5); // 11: a tie, it rolls over
    round(3, 4); // 11 + 10 for a 4: a steal
    final t = gopsTraits(g);
    expect(t[0], containsPair('rounds', 5));
    expect(t[0], containsPair('took', 2));
    expect(t[0], containsPair('overpaid', 2));
    expect(t[0], containsPair('smallSpent', 1));
    expect(t[0], containsPair('bigWon', 1));
    expect(t[0], containsPair('bigLost', 2));
    expect(t[0], containsPair('ties', 1));
    expect(t[0], containsPair('points', 15));
    expect(t[1], containsPair('carried', 1));
    expect(t[1], containsPair('pot', 21));
    expect(t[1], containsPair('byOne', 1));
    expect(t[0]['byOne'], isNull);
    expect(t[1], containsPair('steal', 1));
    expect(t[1], containsPair('matched', 2));
    expect(t[1], containsPair('points', 33));
    expect(t[1]['royals'], 2);
    expect(t[0]['wins'], isNull, reason: 'not over yet');

    const notes = GopsNotes();
    final tips = notes.tips(t[0], players: 2, won: false).map((c) => c.title);
    expect(tips, containsAll(['Don\'t overpay for small prizes', 'High cards for high prizes']));
    expect(notes.notes(t[0], players: 2), contains('Overpays to win'));

    final recap = GameRecap(
      gameId: 'gops',
      title: 'Goofspiel',
      notes: notes,
      players: [
        RecapPlayer(who: const Persona.you(), place: 1, traits: t[1], you: true, bot: false),
        RecapPlayer(
          who: const Persona.you(name: 'Bot'),
          place: 2,
          traits: t[0],
        ),
      ],
    );
    final feats = {
      for (final f in notes.feats('gops'))
        if (f.check(recap, PlayRecord())) f.id,
    };
    expect(feats, {'gops.steal'});
  });

  test('whole bot games: points add up, one winner or none', () {
    for (var seed = 0; seed < 30; seed++) {
      final rng = Random(seed);
      final n = 2 + seed % 2;
      final g = Goofspiel(players: n, rng: rng);
      final bots = [
        for (var p = 0; p < n; p++) GopsBot(me: p, difficulty: Difficulty.values[seed % 3], rng: rng),
      ];
      while (!g.isOver) {
        for (var p = 0; p < n; p++) {
          g.bid(p, bots[p].decide(g));
        }
      }
      final t = gopsTraits(g);
      expect(t.fold(0, (a, x) => a + x['points']!) + g.lost, 91);
      expect(t.fold(0, (a, x) => a + (x['wins'] ?? 0)), g.winners.length == 1 ? 1 : 0);
      for (final x in t) {
        expect(x['rounds'], 13);
        const GopsNotes()
          ..notes(x, players: n)
          ..tips(x, players: n, won: x['wins'] == 1);
      }
    }
  });
}
