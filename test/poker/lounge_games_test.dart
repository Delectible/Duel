import 'package:duel/core/account/account.dart';
import 'package:duel/core/account/achievements.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/poker/lounge/lounge_play.dart';
import 'package:duel/games/poker/ui/lounge_games.dart';
import 'package:duel/games/poker/ui/poker_controller.dart';
import 'package:duel/games/poker/ui/poker_screen.dart';
import 'package:duel_engine/difficulty.dart';
import 'dart:math';

import 'package:duel_engine/poker/reads.dart';
import 'package:duel_engine/poker/tournament.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'poker_screen_test.dart' show settleButtons, shuffleAndDeal, yourTurn;

Widget _app(Account account, Widget home) => AccountScope(
  account: account,
  child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
);

/// Your turns until the game's over or [done]: all in every time (quick
/// games), or folding ([shove] false: a long game).
Future<void> _play(WidgetTester tester, {bool Function()? done, bool shove = true, int steps = 40000}) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (find.byKey(const Key('over title')).evaluate().isNotEmpty) return;
    if (done?.call() ?? false) return;
    if (await shuffleAndDeal(tester)) continue;
    if (!yourTurn()) continue;
    await settleButtons(tester);
    final raise = tester.widget<ToonButton>(find.byKey(const Key('raise')));
    if (shove && raise.onPressed != null) {
      await tester.tap(find.byKey(const Key('raise')));
      await settleButtons(tester);
      // No shortcut when all-in is the only raise left: the panel's already there.
      if (find.byKey(const Key('quick All-in')).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const Key('quick All-in')));
        await tester.pump();
      }
      if (find.byKey(const Key('confirm raise')).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const Key('confirm raise')));
      }
    } else {
      await tester.tap(find.byKey(const Key('fold')));
    }
  }
}

/// A few frames for a page to slide in.
Future<void> _open(WidgetTester tester) async {
  // (The way in, then the table.)
  for (var k = 0; k < 10; k++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  for (final phone in ['pixel9pro', 'small_land']) {
    testWidgets('$phone: the Boss Tables: challenge Lucky Lou, stake taken, the prize if you beat Lou', (
      tester,
    ) async {
      usePhone(tester, phones[phone]!);
      final account = Account()..setBalance(1000);
      await tester.pumpWidget(_app(account, const BossTablesScreen(pace: 0.05, seed: 3)));
      await tester.pump();
      await shot(tester, 'lounge_bosses_$phone');
      // Only the first boss is open.
      expect(find.widgetWithText(ToonButton, 'Locked'), findsNothing);
      expect(tester.widget(find.byKey(const Key('play boss 1'))), isA<Text>());
      await tester.tap(find.byKey(const Key('play boss 0')));
      await _open(tester);
      expect(find.byKey(const Key('over title')), findsNothing);
      expect(find.byType(PokerScreen), findsOneWidget);
      expect(account.balance, 800, reason: 'the stake');
      expect(account.loungeGame(), isNotNull, reason: 'saved from the start');
      await shot(tester, 'boss_table_$phone');
      await _play(tester);
      expect(find.byKey(const Key('over title')), findsOneWidget);
      await tester.pump(const Duration(seconds: 1)); // the card fades in
      await shot(tester, 'boss_over_$phone');
      expect(account.loungeGame(), isNull);
      expect(account.stats('bosses').played, 1);
      final beat = account.bossesBeaten == 1;
      // Achievements pay too.
      final paid = account.earned.keys.fold(0, (s, a) => s + a.reward);
      expect(account.balance - paid, beat ? anyOf(1400, 1600) : 800);
      expect(account.earned.containsKey(Achievement.bossLou), beat);
      expect(account.rivalRecord('Lucky Lou').wins + account.rivalRecord('Lucky Lou').losses, 1);
      expect(account.memoryOf('Lucky Lou').hands, greaterThan(0), reason: 'Lou remembers you');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a boss game left mid-way (the app closed) carries on from the same hand, stake and all', (
    tester,
  ) async {
    usePhone(tester, phones['pixel9pro']!);
    final account = Account()..setBalance(1000);
    await tester.pumpWidget(_app(account, const BossTablesScreen(pace: 0.05, seed: 3)));
    await tester.pump();
    await tester.tap(find.byKey(const Key('play boss 0')));
    await _open(tester);
    // A few hands, folding.
    await _play(
      tester,
      shove: false,
      done: () => ((account.loungeGame()?['game'] as Map?)?['hands'] as int? ?? 0) >= 3,
    );
    final saved = account.loungeGame()!;
    final stacks = (saved['game']! as Map)['stacks'];
    // The app closes.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(_app(account, const BossTablesScreen(pace: 0.05, seed: 3)));
    await tester.pump();
    expect(find.byKey(const Key('lounge continue')), findsOneWidget);
    expect(tester.widget(find.byKey(const Key('play boss 0'))), isA<Text>());
    await shot(tester, 'lounge_continue');
    await tester.tap(find.byKey(const Key('continue lounge game')));
    await _open(tester);
    expect(find.byKey(const Key('over title')), findsNothing);
    expect(find.byType(PokerScreen), findsOneWidget);
    expect(account.balance, 800, reason: 'no second stake');
    final table = tester.widget<PokerScreen>(find.byType(PokerScreen));
    expect(table.lounge?.saved?['stacks'], stacks);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
    'a Regular tournament: buy in, 18 players, played to your finish; the record and the freeroll',
    (tester) async {
      usePhone(tester, phones['pixel9pro']!);
      final account = Account()..setBalance(1000);
      await tester.pumpWidget(_app(account, const TournamentScreen(pace: 0.05, seed: 3)));
      await tester.pump();
      await shot(tester, 'lounge_tournament');
      expect(tester.widget(find.byKey(const Key('play main'))), isA<Text>(), reason: 'locked');
      await tester.tap(find.byKey(const Key('play regular')));
      await _open(tester);
      expect(find.text('Regular'), findsOneWidget);
      expect(find.textContaining('18 left'), findsOneWidget);
      expect(account.balance, 500);
      await shot(tester, 'tournament_table');
      await _play(tester);
      expect(find.byKey(const Key('over title')), findsOneWidget);
      expect(find.byKey(const Key('podium')), findsOneWidget);
      await tester.pump(const Duration(seconds: 1)); // the card fades in
      await shot(tester, 'tournament_over');
      final rec = account.tourneyRecord('regular');
      expect(rec.played, 1);
      expect(rec.best, inInclusiveRange(1, 18));
      final prize = switch (rec.best) {
        1 => 4500,
        2 => 2700,
        3 => 1800,
        _ => 0,
      };
      // The prize, plus any achievement won on the way (an all in won as the
      // underdog, say).
      final earned = account.earned.keys.fold(0, (s, a) => s + a.reward);
      expect(account.balance, 500 + prize + earned);
      expect(account.loungeGame(), isNull);
      expect(tester.takeException(), isNull);
      // Back in the lobby: the freeroll, then it's gone for the day.
      await tester.ensureVisible(find.byKey(const Key('over leave')));
      await tester.tap(find.byKey(const Key('over leave')));
      await _open(tester);
      await tester.ensureVisible(find.byKey(const Key('play freeroll')));
      await tester.tap(find.byKey(const Key('play freeroll')));
      await _open(tester);
      expect(account.balance, 500 + prize + earned, reason: 'free');
      expect(account.freerollPlayed, isTrue);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets('a tournament played long (folding): tables break up and players come to your table', (
    tester,
  ) async {
    usePhone(tester, phones['small']!);
    final account = Account()..setBalance(1000);
    // A fixed shuffle, so the same things happen every run.
    await tester.pumpWidget(
      _app(
        account,
        PokerScreen.lounge(lounge: const LoungeGame.tournament(TournamentTier.regular), pace: 0.05, seed: 2),
      ),
    );
    await _open(tester);
    var fewest = tournamentTables, joined = false;
    await _play(
      tester,
      shove: false,
      done: () {
        final g = account.loungeGame()?['game'] as Map?;
        if (g != null) fewest = min(fewest, Tournament.fromJson(g.cast<String, Object?>()).liveTables.length);
        joined |= find.textContaining('your table').evaluate().isNotEmpty;
        return false;
      },
    );
    expect(find.byKey(const Key('over title')), findsOneWidget);
    expect(fewest, lessThan(tournamentTables), reason: 'a table broke up while you were in');
    expect(joined, isTrue, reason: 'someone moved to your table');
    expect(account.tourneyRecord('regular').played, 1);
    expect(tester.takeException(), isNull);
  });

  test('bosses use what they remember of you, more up the ladder; they say so', () {
    final memory = ReadMemory().remember(
      PlayerReads()
        ..hands = 30
        ..facedBets = 12
        ..foldsToBet = 10,
    );
    expect(memoryLine(memory), contains('folding'));
    expect(memoryLine(ReadMemory()), isNull);
    expect(
      Boss.ladder.map((b) => b.memoryWeight),
      orderedEquals([...Boss.ladder.map((b) => b.memoryWeight)]..sort()),
    );
    expect(Boss.ladder.first.quirkStrength, greaterThan(Boss.ladder.last.quirkStrength));
    final b = Boss.ladder.first;
    final t = PokerController(
      bots: 3,
      difficulty: b.tableDifficulty,
      pace: 0,
      rival: b.rival,
      boss: b,
      rivalMemory: memory,
    );
    // Across the table from you, with more chips than its company.
    expect(t.personas[Boss.seat].name, 'Lucky Lou');
    expect(Boss.seat, 2);
    expect(t.title, 'vs Lucky Lou');
    expect(b.tableDifficulty, Difficulty.easy);
    expect(t.game.players[2].stack, 2000);
    expect(t.game.players[0].stack, 1500);
    // (As many chips as ever: the company brought fewer.)
    expect([
      for (final s in [1, 3]) t.game.players[s].stack,
    ], everyElement(1250));
    final save = t.snapshot();
    final styles = (save['styles']! as List).cast<String?>();
    final company = [for (final s in Boss.company) s.name];
    expect(company, containsAll([styles[1], styles[3]]), reason: 'quiet company: the boss is the show');
    t.dispose();
  });

  test('a boss game saved when bosses sat beside you: the boss moves across, chips and all', () {
    final b = Boss.ladder[1];
    PokerController table([Map<String, Object?>? saved]) => PokerController(
      bots: 3,
      difficulty: b.tableDifficulty,
      pace: 0,
      rival: b.rival,
      boss: b,
      rng: Random(4),
      saved: saved,
    );
    final t = table();
    final now = t.snapshot();
    t.dispose();
    List<Object?> swapped(Object? l) {
      final x = [...(l! as List<Object?>)];
      return [x[0], x[2], x[1], x[3]];
    }

    final old = {
      for (final e in now.entries)
        if (e.key != 'rivalSeat') e.key: e.value is List ? swapped(e.value) : e.value,
      'stacks': [1000, 2600, 700, 1700],
      'button': 1,
    };
    final again = table(old);
    expect([for (final p in again.game.players) p.stack], [1000, 700, 2600, 1700]);
    expect(again.personas[Boss.seat].name, b.name);
    expect(again.game.buttonSeat, Boss.seat);
    expect([for (final p in again.personas.skip(1)) p.name], (now['names']! as List).skip(1));
    again.dispose();
  });
}
