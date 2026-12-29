import 'dart:async';

import 'dart:convert';

import 'package:duel/core/session/away.dart';
import 'package:duel/core/startup/launch_curtain.dart';
import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel/games/crazy_eights/eights_notes.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel/core/recap/recap_view.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/home/daily_streak.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

GameRecap game({required int myPlace, Difficulty d = Difficulty.normal, Traits mine = const {}}) => GameRecap(
  gameId: 'crazy8',
  title: 'Crazy Eights',
  difficulty: d,
  notes: const EightsNotes(),
  players: [
    RecapPlayer(who: const Persona.you(), place: myPlace, you: true, traits: {...mine}),
    RecapPlayer(
      who: Persona.bot('Crumpet', Look.cap),
      place: myPlace == 1 ? 2 : 1,
      traits: const {'turns': 10, 'eights': 2, 'earlyEights': 2, 'games': 1},
    ),
  ],
);

void main() {
  views();

  test('places from scores: ties share, the winner first', () {
    expect(placesFrom([3, 9, 3, 1]), [2, 1, 2, 4]);
    expect(placesFrom([0, 2, 1], lowWins: true, winner: 0), [1, 3, 2]);
  });

  test('a game is written down once: record, streak, who you met, feats kept', () {
    final a = Account();
    final start = a.balance;
    final g = game(myPlace: 1, d: Difficulty.hard);
    final earned = a.recordGame(g);
    expect(earned.map((f) => f.id), containsAll(['crazy8.win', 'crazy8.hard']));
    expect(a.balance, start + (g.mastery?.reward ?? 0), reason: 'feats are only kept now');
    expect(earned.map((f) => f.id), contains('crazy8.noDraw'), reason: 'never drew');
    expect(a.recordGame(g), same(earned), reason: 'shown twice, written once');
    expect(a.notebook.record('crazy8').played, 1);
    a.recordGame(game(myPlace: 1));
    final third = a.recordGame(game(myPlace: 1));
    expect(third.map((f) => f.id), contains('crazy8.streak'));
    a.recordGame(game(myPlace: 2));
    final r = a.notebook.record('crazy8');
    expect([r.played, r.won, r.streak, r.best, r.hardWins], [4, 3, 0, 3, 1]);
    final c = a.notebook.acquaintance('crazy8', 'Crumpet')!;
    expect([c.games, c.yours, c.theirs], [4, 3, 1]);
    expect(const EightsNotes().notes(c.traits, players: 2), contains('Throws eights early'));
  });

  test('the notebook comes back from the save', () {
    final store = MemoryStore();
    final a = Account(store: store);
    a.recordGame(game(myPlace: 1));
    a.dailyCheckIn(DateTime(2026, 12, 1));
    final b = Account(store: store);
    expect(b.notebook.record('crazy8').won, 1);
    expect(b.notebook.acquaintance('crazy8', 'Crumpet')?.who.name, 'Crumpet');
    expect(b.notebook.feats.keys, contains('crazy8.win'));
    expect(b.notebook.streakDays, 1);
    expect(jsonDecode(store.data!), contains('book'));
  });

  test('daily streak: grows day by day, once a day, starts again after a miss', () {
    final a = Account();
    final start = a.balance;
    expect(a.dailyCheckIn(DateTime(2026, 12, 1, 9)), 50);
    expect(a.dailyCheckIn(DateTime(2026, 12, 1, 20)), isNull);
    expect(a.dailyCheckIn(DateTime(2026, 12, 2)), 75);
    expect(a.dailyCheckIn(DateTime(2026, 12, 3)), 100);
    expect(a.balance, start + 225);
    expect(a.dailyCheckIn(DateTime(2026, 12, 5)), 50, reason: 'missed a day');
    for (var d = 6; d < 16; d++) {
      a.dailyCheckIn(DateTime(2026, 12, d));
    }
    expect(a.notebook.streakDays, 11);
    expect(a.dailyCheckIn(DateTime(2026, 12, 16)), streakRewards.last);
  });
}

void views() {
  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('the leaderboard and the daily streak on $phone', (tester) async {
      usePhone(tester, size);
      final a = Account();
      a.recordGame(game(myPlace: 1));
      a.recordGame(game(myPlace: 2));
      await tester.pumpWidget(
        AccountScope(
          account: a,
          child: MaterialApp(
            theme: Toon.theme(),
            home: const DailyStreak(
              on: true,
              child: Scaffold(
                body: Leaderboard(gameId: 'crazy8', title: 'Crazy Eights', notes: EightsNotes()),
              ),
            ),
          ),
        ),
      );
      // (Your tasks come first: on a small phone on its side the players are
      // a scroll away.)
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('board Crumpet')),
        80,
        scrollable: find
            .descendant(of: find.byKey(const Key('leaderboard sheet')), matching: find.byType(Scrollable))
            .first,
      );
      expect(find.byKey(const ValueKey('board Crumpet')), findsOneWidget);
      expect(find.text('• Throws eights early'), findsOneWidget);
      await shot(tester, 'leaderboard_$phone');
      Startup.lift();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('daily streak')), findsOneWidget);
      await shot(tester, 'daily_streak_$phone');
      await tester.tap(find.byKey(const Key('streak ok')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('daily streak')), findsNothing);
    });
  }
  testWidgets('the daily streak comes as you arrive, never while you are busy', (tester) async {
    Startup.lift();
    final nav = GlobalKey<NavigatorState>();
    final a = Account();
    await tester.pumpWidget(
      AccountScope(
        account: a,
        child: MaterialApp(
          navigatorKey: nav,
          home: const DailyStreak(on: true, child: Scaffold(body: Text('home'))),
        ),
      ),
    );
    final card = find.byKey(const Key('daily streak'));
    // Off to a game at once (a join link): not there, however long.
    unawaited(
      nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('game')))),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(minutes: 5));
    expect(card, findsNothing);
    // Back on home: there within a second.
    nav.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(card, findsOneWidget);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    // Had today's: nothing more, wherever you go or come back from.
    unawaited(
      nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('game')))),
    );
    await tester.pumpAndSettle();
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    Away.set(true);
    Away.set(false);
    await tester.pump(const Duration(seconds: 20));
    expect(card, findsNothing);
  });
}
