import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/account/profile_merge.dart';
import 'package:duel/core/account/stake.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/recap/coaching.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel/core/table/table_bits.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/bank/bank_notes.dart';
import 'package:duel/games/blackjack/bj_notes.dart';
import 'package:duel/games/blitz/blitz_notes.dart';
import 'package:duel/games/bs/bs_notes.dart';
import 'package:duel/games/crazy_eights/eights_notes.dart';
import 'package:duel/games/farkle/farkle_notes.dart';
import 'package:duel/games/four_in_a_row/row_notes.dart';
import 'package:duel/games/go_fish/fish_notes.dart';
import 'package:duel/games/goofspiel/gops_notes.dart';
import 'package:duel/games/hearts/hearts_notes.dart';
import 'package:duel/games/liars/liars_notes.dart';
import 'package:duel/games/mahjong/mahjong_notes.dart';
import 'package:duel/games/poker/poker_notes.dart';
import 'package:duel/games/spades/spades_notes.dart';
import 'package:duel/games/sunk/sunk_notes.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

const _all = <String, GameNotes>{
  'bs': BsNotes(),
  'bank': BankNotes(),
  'blackjack': BjNotes(),
  'goofspiel': GopsNotes(),
  'fish': FishNotes(),
  'spades': SpadesNotes(),
  'crazy8': EightsNotes(),
  'farkle': FarkleNotes(),
  'sunk': SunkNotes(),
  'blitz': BlitzNotes(),
  'mahjong': MahjongNotes(),
  'row': RowNotes(),
  'liars': LiarsNotes(),
  'hearts': HeartsNotes(),
  'holdem': PokerNotes(),
};

GameRecap _game(String id, Traits mine, {int place = 2, int players = 4, String title = 'Crazy Eights'}) =>
    GameRecap(
      gameId: id,
      title: title,
      difficulty: Difficulty.normal,
      notes: _all[id],
      players: [
        RecapPlayer(
          who: const Persona.you(),
          place: place,
          you: true,
          line: '120 points',
          traits: {...mine, 'games': 1},
        ),
        for (var i = 1; i < players; i++)
          RecapPlayer(
            who: Persona.bot(
              ['Crumpet', 'Big Al', 'Rosa', 'Pip', 'Moss'][i - 1],
              Look.values[i % Look.values.length],
            ),
            place: i < place ? i : i + 1,
            line: '${90 - i * 12} points',
            traits: const {'games': 1},
          ),
      ]..sort((a, b) => a.place.compareTo(b.place)),
    );

/// A game of Crazy Eights with [draws] in ten turns.
GameRecap _eights(int draws) => _game('crazy8', {'turns': 10, 'draws': draws, 'left': 1});

/// Every trait a game's numbers look at, at random.
Traits _random(GameNotes notes, int players, Random rng) => {
  for (final m in notes.measures(const {}, players: players))
    for (final k in [...m.of, ...m.per]) k.replaceFirst('-', ''): rng.nextInt(12),
};

void main() {
  test('every game has three to five numbers, each with a range and something to do about it', () {
    for (final MapEntry(key: id, value: notes) in _all.entries) {
      for (final players in [2, 4, 6]) {
        final ms = notes.measures(const {}, players: players);
        expect(ms.length, inInclusiveRange(3, 5), reason: id);
        expect(ms.map((m) => m.id).toSet().length, ms.length, reason: id);
        for (final m in ms) {
          expect(m.low <= m.high && m.high <= m.top && m.low >= 0, isTrue, reason: '$id ${m.id}');
          expect(m.low > 0 || m.high < m.top, isTrue, reason: '$id ${m.id}: some range');
          expect(m.value(const {}), isNull, reason: 'nothing played');
          expect(m.target, isNotEmpty);
          // Off on a side: something to try (or the game's own tip has it).
          if (m.weight > 0 && !(id == 'blackjack' && m.id == 'book')) {
            if (m.low > 0) expect(m.tooLow, isNotNull, reason: '$id ${m.id} low');
            if (m.high < m.top) expect(m.tooHigh, isNotNull, reason: '$id ${m.id} high');
          }
        }
      }
    }
  });

  test('any game at all: something sensible, whatever the numbers', () {
    final rng = Random(4);
    for (final id in _all.keys) {
      for (var i = 0; i < 200; i++) {
        final players = 2 + rng.nextInt(4);
        final past = _random(_all[id]!, players, rng);
        final g = _game(id, _random(_all[id]!, players, rng), players: players, place: 1 + rng.nextInt(2));
        final c = Coaching.of(g, past: past);
        expect(c.onTarget, lessThanOrEqualTo(c.counted));
        for (final r in c.reads) {
          expect(r.now.isFinite && r.now >= 0, isTrue, reason: '$id ${r.measure.id}');
          expect(r.measure.say(r.now), isNotEmpty);
        }
        if (c.next case final n?) {
          expect(n.title, isNotEmpty);
          expect(n.text != null || n.todo != null, isTrue, reason: '$id: ${n.title} says why or what');
          expect(c.more.map((t) => t.title), isNot(contains(n.title)), reason: 'said once');
          final back = Aim.fromJson(n.focus.toJson())!;
          expect(back.id, n.focus.id);
        }
      }
    }
  });

  test('the number furthest off comes first, against your own past', () {
    final c = Coaching.of(_eights(8), past: const {'turns': 100, 'draws': 40});
    expect(c.next!.title, 'Play to your long suit');
    expect(c.next!.todo, isNotNull);
    final r = c.next!.read!;
    expect([r.measure.say(r.now), r.measure.say(r.usual!), r.trend], ['80%', '40%', -1]);
    expect(r.measure.target, '35% or less');
    final good = Coaching.of(_eights(1), past: const {'turns': 100, 'draws': 80});
    expect(good.next, isNull);
    expect(good.reads.first.trend, 1);
  });

  test('what to try is remembered, and the next game says whether you did', () {
    final store = MemoryStore();
    final a = Account(store: store);
    final first = _eights(8);
    a.recordGame(first);
    expect(first.coaching.check, isNull, reason: 'nothing was asked yet');
    expect(a.notebook.record('crazy8').focus!.id, 'draws+');

    // Kept in the save.
    final b = Account(store: store);
    expect(b.notebook.record('crazy8').focus!.was, 0.8);
    final second = _eights(6);
    b.recordGame(second);
    expect([second.coaching.check!.done, second.coaching.check!.better], [false, true]);
    expect([second.coaching.check!.was, second.coaching.check!.now], ['80%', '60%']);
    expect(second.coaching.next!.still, isTrue);

    // A game too short to say: it's still to do.
    final short = _game('crazy8', const {'turns': 2, 'draws': 2, 'left': 1});
    b.recordGame(short);
    expect(short.coaching.check, isNull);

    final third = _eights(2);
    b.notebook.record('crazy8').focus = const Aim('draws+', 0.6);
    b.recordGame(third);
    expect(third.coaching.check!.done, isTrue);
    expect(third.coaching.check!.title, 'Play to your long suit');
    expect(b.notebook.record('crazy8').focus, isNull);
  });

  test('old saves, odd saves and two devices', () {
    expect(PlayRecord.fromJson({'p': 3}).focus, isNull);
    for (final odd in [
      7,
      '',
      <Object>[],
      <Object>['draws+'],
      <Object>[1, 2],
      <String, Object>{},
    ]) {
      expect(Aim.fromJson(odd), isNull, reason: '$odd');
    }
    // A focus on a number the game no longer has says nothing.
    expect(Coaching.of(_eights(8), asked: const Aim('gone+')).check, isNull);

    Map<String, Object?> save(int played, Object? n) => {
      'book': {
        'r': {
          'crazy8': {'p': played, 'n': ?n},
        },
      },
    };
    final m = ProfileMerge.merge(save(3, 't:Old'), save(9, ['draws+', 800]));
    final r = ((m['book']! as Map)['r']! as Map)['crazy8'] as Map;
    expect(r['n'], ['draws+', 800], reason: "it goes with the copy that's played more");
  });

  final eights = {
    'turns': 20,
    'draws': 14,
    'eights': 3,
    'earlyEights': 2,
    'switches': 1,
    'left': 5,
    'played': 6,
  };
  Widget end(Account a, GameRecap r, {bool won = false}) => AccountScope(
    account: a,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: Toon.theme(),
      home: Builder(
        builder: (context) => Scaffold(
          backgroundColor: Toon.green,
          body: SafeArea(
            child: Center(
              child: GameOverCard(
                face: r.players.first.who,
                title: won ? 'You win!' : 'Crumpet wins',
                subtitle: 'Crazy Eights. You had 5 cards left.',
                ticket: StakeTicket(
                  account: a,
                  gameId: r.gameId,
                  stake: 10,
                  opponents: r.size - 1,
                  difficulty: Difficulty.normal,
                ),
                won: won,
                onAgain: () {},
                onLeave: () {},
                recap: r,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  for (final MapEntry(key: phone, value: size) in phones.entries) {
    for (final (look, text) in [('light', 1.0), ('dark', 1.0), ('large', 2.0)]) {
      testWidgets('the end card keeps its buttons in reach, $look on $phone', (tester) async {
        usePhone(tester, size);
        Toon.dark = look == 'dark';
        addTearDown(() => Toon.dark = false);
        final a = Account();
        a.notebook.record('crazy8').traits = {'turns': 100, 'draws': 40, 'eights': 8, 'earlyEights': 1};
        a.notebook.record('crazy8').played = 4;
        tester.platformDispatcher.textScaleFactorTestValue = text;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final won = look == 'dark';
        await tester.pumpWidget(end(a, _game('crazy8', eights, players: 6, place: won ? 1 : 4), won: won));
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(tester.takeException(), isNull);
        await shot(tester, 'end_${look}_$phone');
        for (final k in ['again', 'over leave']) {
          final r = tester.getRect(find.byKey(Key(k)));
          expect(r.top >= 0 && r.bottom <= size.height && r.right <= size.width, isTrue, reason: '$k $r');
          expect(find.byKey(Key(k)).hitTestable(), findsOneWidget);
        }
        await tester.ensureVisible(find.byKey(const Key('improve')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('improve')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('next step')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await shot(tester, 'coach_${look}_$phone');
        await tester.scrollUntilVisible(
          find.byKey(const Key('numbers')),
          200,
          scrollable: find.descendant(of: find.byKey(const Key('tips')), matching: find.byType(Scrollable)),
        );
        await tester.pumpAndSettle();
        await shot(tester, 'coach_numbers_${look}_$phone');
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('the teaser says you did it', (tester) async {
    usePhone(tester, phones['small']!);
    final a = Account()..recordGame(_eights(8));
    final r = _eights(1);
    await tester.pumpWidget(end(a, r));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('You did last time'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('improve')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('improve')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('focus done')), findsOneWidget);
    expect(find.byKey(const Key('all good')), findsOneWidget);
    await shot(tester, 'coach_done');
  });
}
