import 'package:duel/core/account/account.dart';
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
        final intros = <String>[];
        for (var i = 0; i < 80000 && !has(const Key('again')); i++) {
          await tester.pump(const Duration(milliseconds: 20));
          expect(tester.takeException(), isNull);
          if (find.text('BS!').evaluate().length > 1 && shots.add('reveal')) {
            await tester.pump(const Duration(milliseconds: 60));
            await shot(tester, 'bs_${bots}bots_reveal_$phone');
          }
          if (on(tester, const Key('intro ok'))) {
            final which = find.text('Meet the Ghost').evaluate().isNotEmpty ? 'ghost' : 'feed';
            intros.add(which);
            await tester.pump(const Duration(milliseconds: 500)); // it pops in
            if (shots.add('intro $which')) await shot(tester, 'bs_intro_${which}_${bots}bots_$phone');
            await tester.tap(find.byKey(const Key('intro ok')));
            continue;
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
        expect(intros.where((i) => i == 'ghost'), hasLength(1), reason: 'the Ghost is met once, at the deal');
        expect(intros.where((i) => i == 'feed').length, lessThanOrEqualTo(1));
        expect(plays, greaterThan(0));
        expect(calls + answers, greaterThan(0));
        await tester.pump(const Duration(milliseconds: 1500));
        await shot(tester, 'bs_over_${bots}bots_$phone');
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }

  testWidgets('the Ghost is explained once per account, and the table waits for it', (tester) async {
    usePhone(tester, phones.values.first);
    final account = Account();
    Widget app(Key key) => AccountScope(
      account: account,
      child: MaterialApp(
        theme: Toon.theme(),
        home: BsScreen(key: key, bots: 2, difficulty: Difficulty.normal, pace: 0.05, seed: 4),
      ),
    );
    await tester.pumpWidget(app(const Key('first')));
    for (var i = 0; i < 200 && !has(const Key('intro ok')); i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Meet the Ghost'), findsOneWidget);
    expect(find.textContaining('13 go to the Ghost'), findsOneWidget);
    // Nobody plays while it's up.
    final turn = find.byKey(const Key('play'));
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Meet the Ghost'), findsOneWidget);
    expect(turn.evaluate().isEmpty || !on(tester, const Key('play')), isTrue);
    await tester.tap(find.byKey(const Key('intro ok')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Meet the Ghost'), findsNothing);
    expect(account.sawTip('bs.ghost'), isTrue);

    // A new game on the same phone: straight in.
    await tester.pumpWidget(app(const Key('second')));
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('Meet the Ghost'), findsNothing);
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
