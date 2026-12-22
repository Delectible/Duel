import 'package:duel/core/session/away.dart';
import 'package:duel/core/table/away_note.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The referee's count of hands folded for you, as a table hears it.
Future<ValueNotifier<int>> _table(WidgetTester tester, {bool stood = false}) async {
  final folded = ValueNotifier(0);
  await tester.pumpWidget(
    MaterialApp(
      theme: Toon.theme(),
      home: Scaffold(
        body: Stack(
          children: [
            const Positioned.fill(child: ColoredBox(color: Colors.green)),
            AwayNote(listenable: folded, count: () => folded.value, stood: stood),
          ],
        ),
      ),
    ),
  );
  return folded;
}

Finder get _note => find.byKey(const Key('away note'));

void main() {
  tearDown(() {
    Away.set(false);
    Absent.reset();
  });

  testWidgets('folded while the app was in the background: told when it\'s back, and why', (tester) async {
    final folded = await _table(tester);
    Away.set(true);
    folded.value = 2;
    await tester.pump();
    expect(_note, findsNothing, reason: 'not while away');
    Away.set(false);
    await tester.pump();
    expect(_note, findsOneWidget);
    expect(find.textContaining('folded 2 hands'), findsOneWidget);
    expect(find.textContaining('wasn\u2019t on screen'), findsOneWidget);
    // One more comes in just after (the referee acts when a phone asks):
    // added to the note.
    folded.value = 3;
    await tester.pump();
    expect(find.textContaining('folded 3 hands'), findsOneWidget);
    // Tapped away (once it's popped up).
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(_note);
    await tester.pump();
    expect(_note, findsNothing);
  });

  testWidgets('out of time while here: no note (you saw it)', (tester) async {
    final folded = await _table(tester);
    folded.value = 1;
    await tester.pump();
    expect(_note, findsNothing);
  });

  testWidgets('"Are you still here?" unanswered: says so; gone by itself after a while', (tester) async {
    final folded = await _table(tester);
    Absent.setIdle(true);
    folded.value = 1;
    await tester.pump();
    Absent.setIdle(false);
    await tester.pump();
    expect(find.textContaining('folded a hand'), findsOneWidget);
    expect(find.textContaining('Are you still here?'), findsOneWidget);
    await tester.pump(AwayNote.showFor + const Duration(seconds: 1));
    expect(_note, findsNothing);
  });

  testWidgets('a desktop tab hidden a moment: the fold that came in meanwhile is told once it\'s back', (
    tester,
  ) async {
    final folded = await _table(tester);
    Absent.background(true, keep: true);
    folded.value = 1;
    await tester.pump(const Duration(seconds: 2));
    expect(Absent.now, isFalse, reason: 'not long enough to be away from the table');
    expect(_note, findsNothing);
    Absent.background(false, keep: true);
    // The next word from the table.
    folded.notifyListeners();
    await tester.pump();
    expect(find.textContaining('folded a hand'), findsOneWidget);
  });

  testWidgets('Blackjack: the dealer stood for you', (tester) async {
    final stood = await _table(tester, stood: true);
    Away.set(true);
    stood.value = 1;
    await tester.pump();
    Away.set(false);
    await tester.pump();
    expect(find.textContaining('The dealer stood for you on a hand'), findsOneWidget);
    await tester.pump(AwayNote.showFor + const Duration(seconds: 1));
  });

  testWidgets('checked for you, not folded: told too, on its own or with the folds', (tester) async {
    final table = ValueNotifier((folds: 0, checks: 0));
    await tester.pumpWidget(
      MaterialApp(
        theme: Toon.theme(),
        home: Scaffold(
          body: AwayNote(listenable: table, count: () => table.value.folds, checks: () => table.value.checks),
        ),
      ),
    );
    Away.set(true);
    table.value = (folds: 0, checks: 1);
    await tester.pump();
    Away.set(false);
    await tester.pump();
    expect(find.textContaining('We checked for you once'), findsOneWidget);
    table.value = (folds: 1, checks: 2);
    await tester.pump();
    expect(find.textContaining('We folded a hand for you and checked for you 2 times'), findsOneWidget);
    await tester.pump(AwayNote.showFor + const Duration(seconds: 1));
  });
}
