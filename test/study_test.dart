import 'dart:convert';
import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/account/profile_merge.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel/core/recap/recap_view.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/goofspiel/gops_notes.dart';
import 'package:duel/games/goofspiel/ui/gops_controller.dart';
import 'package:duel_engine/bs/bs.dart';
import 'package:duel_engine/bs/bs_study.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/goofspiel/goofspiel.dart';
import 'package:duel_engine/goofspiel/gops_study.dart';
import 'package:duel_engine/liars/liars.dart';
import 'package:duel_engine/liars/liars_study.dart';
import 'package:duel_engine/study.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Notes on someone who did [key] [did] times of [seen], when [expected] of
/// each was to be expected.
StudyNotes habit(String key, int seen, double expected, int did) {
  final n = StudyNotes(games: 10);
  for (var i = 0; i < seen; i++) {
    n.saw(key, expected, i < did ? 1 : 0);
  }
  return n;
}

GameRecap over({StudyNotes? study, String? learned, Difficulty d = Difficulty.extraHard}) => GameRecap(
  gameId: 'gops',
  title: 'Goofspiel',
  difficulty: d,
  notes: const GopsNotes(),
  study: study,
  learned: learned,
  players: [
    const RecapPlayer(who: Persona.you(), place: 1, line: '50', you: true, bot: false),
    RecapPlayer(who: Persona.bot('Ava', Look.cap), place: 2, line: '41'),
  ],
);

void main() {
  test('a habit counts for little until it has been seen often, and fades', () {
    expect(StudyNotes().lean('lie'), 1);
    final little = habit('lie', 2, 0.2, 2), much = habit('lie', 40, 0.2, 40);
    expect(little.lean('lie'), inInclusiveRange(1.0, 2.0));
    expect(much.lean('lie'), greaterThan(3));
    // They stop doing it: twenty games later it's forgotten.
    for (var g = 0; g < 20; g++) {
      much.next();
      for (var i = 0; i < 4; i++) {
        much.saw('lie', 0.2, i == 0 ? 0.8 : 0);
      }
    }
    expect(much.lean('lie'), lessThan(1.6));
  });

  test('saved and read back; anything else is no notes at all', () {
    final n = habit('call.1', 7, 0.4, 3)..recent.addAll([12, 30]);
    final back = StudyNotes.fromJson(jsonDecode(jsonEncode(n.toJson())))!;
    expect(back.toJson(), n.toJson());
    expect([back.games, back.seen('call.1'), back.recent.length], [10, 7, 2]);
    for (final x in [
      null,
      3,
      'x',
      <int>[],
      [1, 2],
    ]) {
      expect(StudyNotes.fromJson(x), isNull);
    }
  });

  test('BS: only what came to light is learned', () {
    final g = BsGame(hands: [PlayingCard.parseAll('Ah 9c 9d 5h'), PlayingCard.parseAll('As 2d 4c 9h')]);
    final watch = BsStudy();
    void play(int p, String cards, {required bool call}) {
      g.play(p, PlayingCard.parseAll(cards));
      watch.follow(g);
      g.answer(1 - p, call: call);
      watch.follow(g);
    }

    play(0, '9c', call: false); // a lie nobody called: nobody knows
    expect(watch.learn(StudyNotes()).seen('lie'), 0);
    play(1, '2d', call: false);
    expect(watch.learn(StudyNotes()).seen('call.1'), 1);
    play(0, '9d', call: true); // caught
    final n = watch.learn(StudyNotes());
    expect(n.games, 1);
    expect(n.rate('lie'), 1);
    expect(n.seen('lie'), 1, reason: 'you took the pile back yourself: the first lie stays yours');
  });

  test('nothing is said until there is something real, then it is the habit', () {
    expect([BsStudy.words(StudyNotes()), LiarsStudy.words(StudyNotes())], [null, null]);
    expect(GopsStudy.words(StudyNotes()), isNull);
    expect(BsStudy.words(habit('call.1', 4, 0.4, 0)), isNull);
    expect(BsStudy.words(habit('call.1', 60, 0.4, 3)), 'You hardly ever call BS.');
  });

  test('Liar\'s Dice and Goofspiel games are learned from, a little each', () {
    final rng = Random(4);
    final l = LiarsGame(players: 2, rules: const LiarsRules(dice: 2));
    l.roll([
      [2, 2],
      [3, 5],
    ]);
    l.raise(0, const LiarsBid(2, 2));
    l.challenge(1, LiarsCall.liar);
    expect(LiarsStudy.learn(StudyNotes(), l).games, 1);

    var n = StudyNotes();
    for (var i = 0; i < 12; i++) {
      final g = Goofspiel(players: 2, rng: rng);
      while (!g.isOver) {
        g
          ..bid(0, (g.hands[0].toList()..sort()).last)
          ..bid(1, g.hands[1].first);
      }
      n = GopsStudy.learn(n, g);
    }
    expect(n.games, 12);
    expect(n.recent.length, lessThanOrEqualTo(GopsStudy.keep));
    expect(GopsStudy.words(n), isNotNull, reason: 'always the highest card');
    expect(jsonEncode(n.toJson()).length, lessThan(1200));
  });

  test('kept on the account, with the longer of two phones\' notes, gone on a reset', () {
    final n = habit('open', 12, 0.4, 9);
    Map<String, Object?> saved(MemoryStore s) => (jsonDecode(s.data!) as Map).cast<String, Object?>();
    final here = MemoryStore(), there = MemoryStore();
    final a = Account(store: here)..recordGame(over(study: n));
    expect(a.study('gops').toJson(), n.toJson());
    expect(a.study('bs').games, 0);
    expect(Account(store: here).study('gops').toJson(), n.toJson());
    final more = habit('open', 20, 0.4, 2)..games = 30;
    Account(store: there).recordGame(over(study: more));
    final mine = saved(here), theirs = saved(there);
    for (final both in [ProfileMerge.merge(mine, theirs), ProfileMerge.merge(theirs, mine)]) {
      expect((both['study']! as Map)['gops'], more.toJson());
    }
    a.wipe();
    expect(a.study('gops').games, 0);
  });

  testWidgets('a kept Extra Hard game goes on with the notes it began with', (tester) async {
    StudyNotes who(int games) => StudyNotes(games: games);
    GopsController make({
      Map<String, Object?>? saved,
      required int games,
      Difficulty d = Difficulty.extraHard,
    }) => GopsController(
      bots: 1,
      difficulty: d,
      rng: Random(3),
      pace: 0.05,
      saved: saved,
      studied: () => who(games),
    );
    Future<Map<String, Object?>> some(GopsController c) async {
      for (var i = 0; i < 3000 && ((c.snapshot()?['bids'] as List?)?.length ?? 0) < 3; i++) {
        if (c.canBid) {
          c
            ..pick(c.game.hands[0].first)
            ..bid();
        }
        await tester.pump(const Duration(milliseconds: 20));
      }
      return (jsonDecode(jsonEncode(c.snapshot())) as Map).cast<String, Object?>();
    }

    final a = make(games: 7);
    final save = await some(a);
    a.dispose();
    expect((save['study']! as List).first, 7);
    final b = make(saved: save, games: 9);
    expect((b.snapshot()!['study']! as List).first, 7);
    b.dispose();
    // Easier bots don't use it, so it isn't kept with their games.
    final c = make(games: 7, d: Difficulty.hard);
    expect((await some(c)).containsKey('study'), isFalse);
    c.dispose();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the end card says what they have noticed, or nothing', (tester) async {
    Future<void> show(GameRecap r) => tester.pumpWidget(
      MaterialApp(
        theme: Toon.theme(),
        home: Scaffold(body: SingleChildScrollView(child: RecapBoard(r))),
      ),
    );
    await show(over(learned: 'You hardly ever call BS.'));
    expect(find.textContaining('hardly ever call BS'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await show(over());
    expect(find.byKey(const Key('learned')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}
