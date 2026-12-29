import 'dart:math';

import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/recap/mastery.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/balance/mastery_cards.dart' as bots;

/// The new things counted for the card games' and Mahjong's mastery, in
/// games bots play: they have to agree with what was already counted.
void main() {
  void check(String id, int n, int games, void Function(List<Traits> all, List<int> places) sane) {
    test('$id with $n: what mastery counts adds up', () {
      final rng = Random(5);
      for (var i = 0; i < games; i++) {
        final g = bots.played[id]!.$2(List.filled(n, Difficulty.normal), i % n, rng);
        sane(g.traits, g.places);
      }
    });
  }

  int t(Traits x, String k) => x[k] ?? 0;

  /// Only whoever is clear in front has a lead.
  void lead(List<Traits> all, List<int> places) {
    for (final (p, x) in all.indexed) {
      if (places[p] > 1) expect(t(x, 'ahead'), 0);
      if (places.where((q) => q == 1).length == 1 && places[p] == 1) expect(t(x, 'ahead'), greaterThan(0));
    }
  }

  for (final n in [2, 4]) {
    check('spades', n, 25, (all, places) {
      lead(all, places);
      for (final (p, x) in all.indexed) {
        expect(t(x, 'bigMade'), lessThanOrEqualTo(t(x, 'made')));
        expect(t(x, 'covered'), n == 2 ? 0 : lessThanOrEqualTo(t(all[(p + 2) % n], 'nilsMade')));
        expect(t(x, 'behind'), greaterThanOrEqualTo(0));
      }
    });
    check('gofish', n, 40, (all, places) {
      lead(all, places);
      for (final x in all) {
        expect(t(x, 'catchRun'), lessThanOrEqualTo(t(x, 'catches')));
        expect(t(x, 'catchRun') > 0, t(x, 'catches') > 0);
        expect(t(x, 'threes'), lessThanOrEqualTo(t(x, 'catches')));
      }
    });
    check('crazy8', n, 60, (all, places) {
      for (final (p, x) in all.indexed) {
        expect(t(x, 'eightHits'), lessThanOrEqualTo(t(x, 'eights')));
        if (places[p] != 1) continue;
        final others = [
          for (var q = 0; q < n; q++)
            if (q != p) t(all[q], 'left'),
        ];
        expect(t(x, 'leftThem'), others.reduce(min));
      }
    });
    check('blitz', n, 40, (all, places) {
      for (final (p, x) in all.indexed) {
        expect(t(x, 'bigBlitz'), lessThanOrEqualTo(t(x, 'blitzes')));
        if (places[p] == 1) expect(t(x, 'low'), inInclusiveRange(1, 10));
      }
    });
  }
  check('hearts', 4, 15, (all, places) {
    lead(all, places);
    for (final x in all) {
      expect(t(x, 'cleanRun'), lessThanOrEqualTo(t(x, 'clean')));
      expect(t(x, 'cleanRun') > 0, t(x, 'clean') > 0);
      expect(t(x, 'givenLead'), lessThanOrEqualTo(t(x, 'given')));
    }
    final best = all.map((x) => t(x, 'score')).reduce(min);
    for (final (p, x) in all.indexed) {
      expect(t(x, 'score') == best, places[p] == 1);
    }
  });
  check('mahjong', 4, 6, (all, places) {
    for (final x in all) {
      final sections = x.entries.where((e) => e.key.startsWith('in.')).fold(0, (s, e) => s + e.value);
      expect(sections, t(x, 'wins'), reason: 'every hand won is from one part of the card');
      expect(t(x, 'dear') > 0, t(x, 'bestLine') >= 35);
    }
  });

  test('bots of a level: against bots, with people, and a party\'s own bots', () {
    GameRecap game({Difficulty? d, required List<RecapPlayer> them}) => GameRecap(
      gameId: 'hearts',
      title: 'Hearts',
      difficulty: d,
      players: [
        const RecapPlayer(who: Persona.you(), place: 1, you: true, bot: false),
        ...them,
      ],
    );
    RecapPlayer bot([Difficulty? level]) =>
        RecapPlayer(who: Persona.bot('Bo', Look.cap), place: 2, level: level);
    final person = RecapPlayer(who: Persona.bot('Sam', Look.cap), place: 2, bot: false);

    expect(Tasks.beat(game(d: Difficulty.normal, them: [bot()]), 2), isFalse);
    expect(Tasks.beat(game(d: Difficulty.extraHard, them: [bot()]), 2), isTrue);
    // Online there is no level of the game: people count, bots by their own.
    expect(Tasks.beat(game(them: [person, bot(Difficulty.easy)]), 2), isTrue);
    expect(Tasks.beat(game(them: [bot(Difficulty.hard), bot(Difficulty.easy)]), 2), isFalse);
    expect(Tasks.beat(game(them: [bot(Difficulty.hard), bot(Difficulty.hard)]), 2), isTrue);
    expect(Tasks.beat(game(them: [bot()]), 1), isTrue);
  });
}
