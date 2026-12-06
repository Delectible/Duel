import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/bs/ui/bs_screen.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

bool has(Key k) => find.byKey(k).evaluate().isNotEmpty;

bool on(WidgetTester t, Key k) =>
    has(k) &&
    switch (t.widget(find.byKey(k))) {
      final ToonButton b => b.onPressed != null,
      _ => false,
    };

void main() {
  for (final bots in [1, 3, 5]) {
    for (final MapEntry(key: phone, value: size) in phones.entries) {
      testWidgets('BS with $bots bots on $phone plays to the end', (tester) async {
        usePhone(tester, size);
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: Toon.theme(),
            home: BsScreen(bots: bots, difficulty: Difficulty.normal, pace: 0.05, seed: bots),
          ),
        );
        var plays = 0, answers = 0, calls = 0;
        final shots = <String>{};
        for (var i = 0; i < 80000 && !has(const Key('again')); i++) {
          await tester.pump(const Duration(milliseconds: 20));
          expect(tester.takeException(), isNull);
          if (find.text('BS!').evaluate().length > 1 && shots.add('reveal')) {
            await tester.pump(const Duration(milliseconds: 60));
            await shot(tester, 'bs_${bots}bots_reveal_$phone');
          }
          if (on(tester, const Key('play'))) {
            if (plays == 1 && shots.add('turn')) {
              await tester.pump(const Duration(milliseconds: 300));
              await shot(tester, 'bs_${bots}bots_$phone');
            }
            plays++;
            await tester.tap(find.byKey(const Key('play')));
          } else if (on(tester, const Key('call'))) {
            if (answers == 2 && shots.add('answer')) await shot(tester, 'bs_${bots}bots_answer_$phone');
            answers++;
            if (answers % 4 == 0) {
              calls++;
              await tester.tap(find.byKey(const Key('call')));
            } else if (answers % 2 == 0) {
              await tester.tap(find.byKey(const Key('believe')));
            }
            // Otherwise let the clock run out.
          }
        }
        expect(has(const Key('again')), isTrue);
        expect(plays, greaterThan(0));
        expect(calls + answers, greaterThan(0));
        await tester.pump(const Duration(milliseconds: 1500));
        await shot(tester, 'bs_over_${bots}bots_$phone');
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }
}
