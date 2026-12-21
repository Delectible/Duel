import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/bank/ui/bank_companion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

bool has(Key k) => find.byKey(k).evaluate().isNotEmpty;

Widget _app(Widget home) => MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home);

void main() {
  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('Bank! companion on $phone: names, the dice, banking, undo, rounds to the end', (
      tester,
    ) async {
      usePhone(tester, size);
      await tester.pumpWidget(_app(const BankCompanionSetup()));
      await tester.pump();
      await tester.scrollUntilVisible(
        find.byKey(const Key('add player')),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byKey(const Key('add player')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('add player')));
      await tester.pump();
      await tester.scrollUntilVisible(
        find.byKey(const Key('name 2')),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byKey(const Key('name 2')));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('name 2')), 'Sam');
      await tester.scrollUntilVisible(
        find.byKey(const Key('rounds 10')),
        -100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byKey(const Key('rounds 10')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('rounds 10')));
      await tester.pump();
      await shot(tester, 'bank_home_setup_$phone');
      await tester.scrollUntilVisible(
        find.byKey(const Key('start companion')),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byKey(const Key('start companion')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('start companion')));
      await tester.pumpAndSettle();
      expect(find.text('Sam'), findsOneWidget);
      var rolls = 0, shots = 0;
      for (var i = 0; i < 3000 && !find.text('Play again').evaluate().isNotEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        if (has(const Key('next round'))) {
          await tester.pump();
          await tester.pump(const Duration(seconds: 2));
          if (shots == 1) {
            shots++;
            await shot(tester, 'bank_home_round_$phone');
          }
          if (find.text('Play again').evaluate().isNotEmpty) break;
          await tester.tap(find.byKey(const Key('next round')));
          continue;
        }
        // Bank a player every few rolls in the danger zone.
        if (rolls % 4 == 3) {
          for (var p = 0; p < 3; p++) {
            final t = find.byKey(Key('player $p'));
            if (find.descendant(of: t, matching: find.text('Tap to BANK')).evaluate().isNotEmpty) {
              await tester.tap(t);
              break;
            }
          }
        }
        await tester.tap(find.byKey(const Key('roll')));
        rolls++;
        if (rolls == 5 && shots == 0) {
          await tester.pump(const Duration(seconds: 1));
          shots++;
          await shot(tester, 'bank_home_dice_$phone');
          // Undo puts the last roll back.
          final before = find.textContaining('roll ').evaluate().length;
          await tester.tap(find.byKey(const Key('undo')));
          await tester.pump();
          expect(find.textContaining('roll ').evaluate().length, before);
        }
      }
      expect(find.text('Play again'), findsOneWidget);
      await shot(tester, 'bank_home_over_$phone');
    });
  }

  testWidgets('scoring only: tap in the totals; doubles after the safe rolls double the bank', (
    tester,
  ) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(_app(const BankCompanion(names: ['Ann', 'Bo'], rounds: 10, dice: false)));
    await tester.pump();
    await tester.tap(find.byKey(const Key('sum 7')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('70'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sum 5')));
    await tester.tap(find.byKey(const Key('sum 9')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('84'), findsOneWidget);
    expect(find.byKey(const Key('sum 12')), findsNothing, reason: '12 is always doubles now');
    await tester.tap(find.byKey(const Key('doubles')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('168'), findsOneWidget);
    await shot(tester, 'bank_home_scores');
    // Ann banks; then a 7 ends it and Bo gets nothing.
    await tester.tap(find.byKey(const Key('player 0')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('sum 7')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Round 1 done'), findsOneWidget);
    expect(find.textContaining('Nothing for Bo'), findsOneWidget);
    // Fix a score by hand: from the leaderboard.
    await tester.tap(find.byKey(const Key('next round')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('leaderboard')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('board 1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('edit score')), '50');
    await tester.tap(find.byKey(const Key('save score')));
    await tester.pumpAndSettle();
    expect(find.text('50'), findsOneWidget);
  });

  String rollerLine(WidgetTester tester) =>
      tester.widgetList<Text>(find.textContaining('\'s roll')).first.data!;

  testWidgets('the roller: hold a name to hand them the dice; after a 7 the next one along goes', (
    tester,
  ) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(
      _app(const BankCompanion(names: ['Ann', 'Bo', 'Cy', 'Di'], rounds: 10, dice: false)),
    );
    await tester.pump();
    expect(rollerLine(tester), startsWith('Ann'));
    // A safe 7 is blue, and a 12 in the safe rolls is just 12.
    expect(tester.widget<ToonButton>(find.byKey(const Key('sum 7'))).color, Toon.blue);
    await tester.tap(find.byKey(const Key('sum 12')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Double'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(rollerLine(tester), startsWith('Bo'));
    // Hold Di: Di rolls now.
    await tester.longPress(find.byKey(const Key('player 3')));
    await tester.pump();
    expect(rollerLine(tester), startsWith('Di'));
    await tester.tap(find.byKey(const Key('sum 7')));
    await tester.tap(find.byKey(const Key('sum 7')));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.widget<ToonButton>(find.byKey(const Key('sum 7'))).color, Toon.red);
    // Ann (152) banks and leads; the board says what the others would have.
    await tester.tap(find.byKey(const Key('player 0')));
    await tester.pump();
    expect(find.byKey(const Key('leader 0')), findsOneWidget);
    await tester.tap(find.byKey(const Key('leaderboard')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('if banked 1')), findsOneWidget);
    expect(find.byKey(const Key('if banked 3')), findsOneWidget);
    await shot(tester, 'bank_home_board');
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    // Bo rolls the 7; the next round starts with Cy, the next one along.
    expect(rollerLine(tester), startsWith('Bo'));
    await tester.tap(find.byKey(const Key('sum 7')));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.byKey(const Key('next round')));
    await tester.pump();
    expect(rollerLine(tester), startsWith('Cy'));
  });

  testWidgets('the drama climbs with the bank', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(_app(const BankCompanion(names: ['Ann', 'Bo'], rounds: 10, dice: false)));
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const Key('sum 7')));
    }
    await tester.pump(const Duration(seconds: 1));
    var bank = 210;
    for (final name in ['Getting hot', 'On fire', 'Inferno', 'MELTDOWN']) {
      while (bank < {'Getting hot': 600, 'On fire': 1000, 'Inferno': 2000, 'MELTDOWN': 4000}[name]!) {
        await tester.tap(find.byKey(const Key('doubles')));
        bank *= 2;
      }
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(name), findsOneWidget);
      expect(tester.takeException(), isNull);
      await shot(tester, 'bank_home_stage_${name.toLowerCase().replaceAll(' ', '_')}');
    }
  });
}
