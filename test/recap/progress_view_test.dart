import 'package:duel/core/account/account.dart';
import 'package:duel/core/recap/mastery.dart';
import 'package:duel/core/recap/mastery_view.dart';
import 'package:duel/core/recap/recap_view.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/preview/game_preview_screen.dart';
import 'package:duel/features/profile/profile_screen.dart';
import 'package:duel/games/catalog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'progress.dart';

/// Where you see how far you are: your profile's list of games, a game's
/// preview, and the end of a game that cleared a layer.
Widget _app(Widget home, Account a) => PlaySetupScope(
  setup: PlaySetup(),
  child: AccountScope(
    account: a,
    child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
  ),
);

Future<void> _wait(WidgetTester tester, [int steps = 20]) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Scrolls whichever list holds [what] until it's built and in view.
Future<void> _find(WidgetTester tester, Finder what) async {
  final lists = tester.stateList<ScrollableState>(find.byType(Scrollable, skipOffstage: false));
  for (final list in [...lists]) {
    if (!list.mounted || list.position.axis != Axis.vertical) continue;
    for (var y = 0.0; what.evaluate().isEmpty && y <= list.position.maxScrollExtent; y += 150) {
      list.position.jumpTo(y);
      await tester.pump();
    }
    if (what.evaluate().isNotEmpty) break;
  }
  await tester.ensureVisible(what);
  await tester.pump(const Duration(milliseconds: 300));
}

void _large(WidgetTester tester) {
  tester.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  tearDown(() => Toon.dark = false);
  // The games these tests need tasks for.
  const mine = ['spades', 'hearts', 'gofish', 'crazy8', 'blitz', 'mahjong'];

  for (final MapEntry(key: phone, value: size) in phones.entries) {
    for (final ranks in [false, true]) {
      for (final large in [false, true]) {
        final name = '${ranks ? 'ranks' : 'plain'}${large ? '_large' : ''}_$phone';
        testWidgets('your games on your profile: $name', (tester) async {
          usePhone(tester, size);
          if (large) _large(tester);
          Toon.dark = phone.startsWith('small');
          final a = seasoned(ranks: ranks);
          await tester.pumpWidget(_app(const ProfileScreen(), a));
          await _wait(tester);
          for (final id in mine) {
            final card = find.byKey(Key('record $id'));
            await _find(tester, card);
            Finder on(Finder f) => find.descendant(of: card, matching: f);
            final record = a.notebook.record(id);
            expect(on(find.byType(MasteryRing)), findsOneWidget);
            expect(on(find.byKey(Key('rank $id'))), ranks ? findsOneWidget : findsNothing, reason: id);
            expect(on(find.byIcon(Icons.chevron_right_rounded)), ranks ? findsNothing : findsOneWidget);
            expect(
              on(find.text('${record.rating.shown}')),
              ranks && record.rating.placed ? findsOneWidget : findsNothing,
            );
            if (id == 'spades') await shot(tester, 'profile_$name');
          }
          await shot(tester, 'profile_end_$name');
          expect(tester.takeException(), isNull);
        });
      }
    }

    for (final large in [false, true]) {
      final name = '${large ? 'large_' : ''}$phone';
      testWidgets('a preview shows the three tasks you\'re on: $name', (tester) async {
        usePhone(tester, size);
        if (large) _large(tester);
        Toon.dark = phone.startsWith('small');
        final a = seasoned();
        await tester.pumpWidget(_app(GamePreviewScreen(game: gameOf('hearts')), a));
        await _wait(tester);
        await _find(tester, find.byKey(const Key('mastery tasks')));
        final now = gameOf('hearts').notes!.mastery[a.notebook.record('hearts').mastery.layer];
        for (final t in now) {
          expect(find.text(t.text), findsOneWidget);
        }
        await shot(tester, 'preview_$name');
        expect(tester.takeException(), isNull);
      });

      testWidgets('clearing a layer gets its banner at the end of the game: $name', (tester) async {
        usePhone(tester, size);
        if (large) _large(tester);
        Toon.dark = phone.startsWith('small');
        final a = seasoned(ranks: true);
        final tasks = gameOf('hearts').notes!.mastery[0];
        // All of the first layer but its last bit.
        a.notebook.record('hearts').mastery
          ..layer = 0
          ..done.setAll(0, [for (final t in tasks) t.need - 1]);
        final before = a.balance;
        final r = wonGame('hearts', traits: {'clean': 2, 'given': 1});
        a.recordGame(r);
        expect(r.mastery!.cleared, isTrue);
        expect(a.balance, before + Mastery.rewards[0]);
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: SafeArea(child: SingleChildScrollView(child: RecapBoard(r))),
            ),
            a,
          ),
        );
        await _wait(tester, 40);
        final banner = find.byKey(const Key('layer cleared'));
        expect(banner, findsOneWidget);
        expect(find.descendant(of: banner, matching: find.textContaining(Mastery.names[0])), findsOneWidget);
        expect(
          find.descendant(of: banner, matching: find.text('+${a.money(Mastery.rewards[0])}')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('mastery moved')), findsNothing);
        expect(find.byKey(const Key('rank moved')), findsOneWidget);
        await shot(tester, 'cleared_$name');
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('a game that only moved a task shows that one, not the others', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final a = seasoned()..notebook.record('hearts').mastery.layer = 1;
    final r = wonGame('hearts', traits: {'clean': 1});
    a.notebook.record('hearts').mastery.done.setAll(0, [0, 0, 0]);
    a.recordGame(r);
    await tester.pumpWidget(_app(Scaffold(body: SafeArea(child: RecapBoard(r))), a));
    await _wait(tester);
    expect(find.byKey(const Key('layer cleared')), findsNothing);
    final moved = [
      for (var i = 0; i < 3; i++)
        if (r.mastery!.after[i] > r.mastery!.before[i]) i,
    ];
    expect(moved, isNotEmpty);
    expect(find.byType(TaskLine), findsNWidgets(moved.length));
    await shot(tester, 'moved_pixel9pro');
  });

  test('every one of these games is on the list', () {
    expect(games.map((g) => g.id), containsAll(mine));
  });
}
