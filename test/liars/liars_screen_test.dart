import 'package:duel/core/table/table_bits.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/liars/ui/liars_screen.dart';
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

Rect rectOf(Element e) {
  final box = e.renderObject! as RenderBox;
  // Through any scaling (a long name set smaller), not just the offset.
  return MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
}

/// Seats that run into each other, or the count into your dice, on this
/// frame (layout clashes pass every other test: they only show in pictures,
/// or here).
Set<String> clashes(WidgetTester t) {
  final out = <String>{};
  List<Rect> all(Finder f) => [for (final e in f.evaluate()) rectOf(e).deflate(1)];
  bool hit(Rect a, Rect b) {
    final x = a.intersect(b);
    return x.width > 1 && x.height > 1;
  }

  final names = all(find.byType(NamePlate));
  final faces = all(find.byType(FaceRing));
  final cups = all(find.byWidgetPredicate((w) => '${w.runtimeType}' == '_Cup'));
  for (var i = 0; i < names.length; i++) {
    for (var j = i + 1; j < names.length; j++) {
      if (hit(names[i], names[j])) out.add('two names');
    }
    for (final f in faces) {
      // A face sits beside its own name: 4 px apart at most.
      if (hit(names[i], f)) out.add('a name on a face ${names[i]} $f');
    }
  }
  for (final cup in cups) {
    if (names.any((n) => hit(n, cup))) out.add('a name on a cup');
    for (final f in faces) {
      if (hit(f, cup.deflate(4))) out.add('a face on a cup $f $cup');
    }
  }
  // Your dice and cup stand in the lower half of their box.
  final yours = [
    for (final r in all(find.byKey(const Key('your cup'))))
      Rect.fromLTRB(r.left, r.center.dy, r.right, r.bottom),
  ];
  for (final count in all(find.textContaining('Counting…'))) {
    if (yours.any((y) => hit(y, count))) out.add('the count on your dice $yours $count');
  }
  return out;
}

void main() {
  testWidgets("Liar's Dice: a greyed-out Liar! says why when tapped", (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: Toon.theme(),
        home: const LiarsScreen(bots: 1, difficulty: Difficulty.normal, pace: 0.05, seed: 1),
      ),
    );
    var said = false;
    for (var i = 0; i < 20000 && !said && !has(const Key('again')); i++) {
      await tester.pump(const Duration(milliseconds: 20));
      if (on(tester, const Key('bid')) && !on(tester, const Key('liar'))) {
        // You open the round: there is no bid to call yet.
        await tester.tap(find.byKey(const Key('liar')), warnIfMissed: false);
        await tester.pump();
        expect(find.text('Nobody has bid yet: nothing to call'), findsOneWidget);
        said = true;
      } else if (on(tester, const Key('liar'))) {
        await tester.tap(find.byKey(const Key('liar')));
      }
    }
    expect(said, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  for (final bots in [1, 3, 5]) {
    for (final MapEntry(key: phone, value: size) in phones.entries) {
      testWidgets("Liar's Dice with $bots bots on $phone plays to the end", (tester) async {
        usePhone(tester, size);
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: Toon.theme(),
            home: LiarsScreen(bots: bots, difficulty: Difficulty.normal, pace: 0.05, seed: bots),
          ),
        );
        var turns = 0, calls = 0;
        final clashed = <String>{};
        final shots = <String>{};
        for (var i = 0; i < 60000 && !has(const Key('again')); i++) {
          await tester.pump(const Duration(milliseconds: 20));
          expect(tester.takeException(), isNull);
          if (phone.endsWith('_land')) clashed.addAll(clashes(tester));
          if (shots.isEmpty && find.text('Counting… 1').evaluate().isNotEmpty) {
            shots.add('count');
            await shot(tester, 'liars_${bots}bots_reveal_$phone');
          }
          if (on(tester, const Key('bid')) || on(tester, const Key('liar'))) {
            if (turns == 1 && shots.add('turn')) await shot(tester, 'liars_${bots}bots_$phone');
            turns++;
            if (on(tester, const Key('liar')) && turns % 3 == 0) {
              await tester.tap(find.byKey(const Key('liar')));
              calls++;
            } else if (on(tester, const Key('bid'))) {
              await tester.tap(find.byKey(const Key('bid')));
            } else {
              await tester.tap(find.byKey(const Key('liar')));
              calls++;
            }
          }
        }
        expect(has(const Key('again')), isTrue);
        expect(calls, greaterThan(0));
        expect(clashed, isEmpty, reason: 'on its side, nothing at the table overlaps');
        await shot(tester, 'liars_over_${bots}bots_$phone');
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }
}
