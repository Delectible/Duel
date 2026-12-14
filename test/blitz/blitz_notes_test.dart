import 'dart:math';

import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel/games/blitz/blitz_notes.dart';
import 'package:duel_engine/blitz/blitz.dart';
import 'package:duel_engine/blitz/blitz_bot.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('traits add up to what happened in bot games', () {
    for (var seed = 0; seed < 40; seed++) {
      final rng = Random(seed);
      final n = 2 + seed % 4;
      final g = Blitz(players: n, rng: rng, wars: seed.isEven);
      final bots = [for (var p = 0; p < n; p++) BlitzBot(difficulty: Difficulty.values[seed % 3], rng: rng)];
      while (!g.isOver) {
        g.apply(bots[g.turn].decide(g, g.turn));
      }
      final t = blitzTraits(g);
      int sum(String k) => t.fold(0, (a, x) => a + (x[k] ?? 0));
      expect(sum('strikes'), g.events.whereType<Struck>().length);
      expect(sum('hits'), sum('strikes'));
      expect(sum('blitzes'), g.events.whereType<Blitzed>().length);
      expect(sum('blitzed'), sum('blitzes'));
      expect(sum('scouts'), g.events.whereType<Scouted>().length);
      expect(sum('fortifies'), g.events.whereType<Fortified>().length);
      // Every castle that fell was knocked out by someone's hit.
      expect(sum('knockouts'), g.events.whereType<Out>().length);
      expect(sum('wins'), 1);
      expect(t[g.winner!]['wins'], 1);
      for (final x in t) {
        expect(x['games'], 1);
        expect(
          (x['atLeader'] ?? 0) + (x['offLeader'] ?? 0),
          lessThanOrEqualTo(x['strikes']! + (x['blitzes'] ?? 0)),
        );
      }
      // Notes and tips never throw, one game or many summed.
      const notes = BlitzNotes();
      for (final x in t) {
        notes.notes(x, players: n);
        notes.tips(x, players: n, won: x['wins'] == 1);
      }
    }
  });

  test('tips and feats read the traits', () {
    const notes = BlitzNotes();
    final mine = {
      'games': 1,
      'turns': 12,
      'strikes': 1,
      'scouts': 4,
      'offLeader': 3,
      'atLeader': 0,
      'out': 1,
    };
    final titles = notes.tips(mine, players: 3, won: false).map((t) => t.title).toList();
    expect(titles, containsAll(['Hit the leader', 'Strike more, scout less', 'Fortify when you\'re low']));
    expect(titles, contains('Save up for a Blitz'));
    expect(notes.notes(mine, players: 3), containsAll(['Scouts a lot', 'Picks on small castles']));

    final won = {'games': 1, 'turns': 10, 'blitzes': 2, 'blitzKO': 1, 'wins': 1};
    final recap = GameRecap(
      gameId: 'blitz',
      title: 'Blitz',
      notes: notes,
      players: [
        RecapPlayer(who: const Persona.you(), place: 1, traits: won, you: true, bot: false),
        const RecapPlayer(who: Persona.you(name: 'Bot'), place: 2),
      ],
    );
    final feats = {
      for (final f in notes.feats('blitz'))
        if (f.check(recap, PlayRecord())) f.id,
    };
    expect(feats, {'blitz.lightning', 'blitz.double', 'blitz.untouched'});
    expect(recap.tips.where((t) => t.good).map((t) => t.title), contains('BLITZ!'));
  });
}
