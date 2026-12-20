import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/sunk/ui/sunk_screen.dart';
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
      testWidgets('Sunk with $bots bots on $phone plays to the end', (tester) async {
        usePhone(tester, size);
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: Toon.theme(),
            home: SunkScreen(bots: bots, difficulty: Difficulty.normal, rounds: 2, pace: 0.05, seed: bots),
          ),
        );
        // The first game's walkthrough: read it through.
        for (var page = 0; page < 6 && has(const Key('intro ok')); page++) {
          await tester.pump(const Duration(milliseconds: 100));
          if (bots == 3) await shot(tester, 'sunk_intro${page}_$phone');
          await tester.tap(
            find.byKey(has(const Key('intro next')) ? const Key('intro next') : const Key('intro ok')),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(has(const Key('intro ok')), isFalse);
        var dives = 0;
        final shots = <String>{};
        for (var i = 0; i < 80000 && !has(const Key('again')); i++) {
          await tester.pump(const Duration(milliseconds: 20));
          expect(tester.takeException(), isNull);
          if (find.textContaining('SANK').evaluate().isNotEmpty && shots.add('sank')) {
            await shot(tester, 'sunk_${bots}bots_sank_$phone');
          }
          if (find.text('BOO!').evaluate().isNotEmpty && shots.add('boo')) {
            await shot(tester, 'sunk_${bots}bots_boo_$phone');
          }
          if (on(tester, const Key('keep new'))) {
            if (shots.add('choose')) {
              await tester.pump(const Duration(milliseconds: 400));
              await shot(tester, 'sunk_${bots}bots_choose_$phone');
            }
            await tester.tap(find.byKey(Key(dives.isEven ? 'keep new' : 'keep drift')));
          } else if (on(tester, const Key('dive'))) {
            if (dives == 2 && shots.add('turn')) await shot(tester, 'sunk_${bots}bots_$phone');
            // Surface once the bag's worth a bit.
            if (on(tester, const Key('surface')) && dives % 4 == 3) {
              await tester.tap(find.byKey(const Key('surface')));
            } else {
              await tester.tap(find.byKey(const Key('dive')));
            }
            dives++;
          }
        }
        expect(has(const Key('again')), isTrue);
        await shot(tester, 'sunk_over_${bots}bots_$phone');
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }
}
