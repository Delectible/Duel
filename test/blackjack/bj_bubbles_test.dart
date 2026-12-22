import 'dart:io';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/cards/card_view.dart';
import 'package:duel/core/table/table_bits.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/blackjack/ui/bj_screen.dart';
import 'package:duel/games/poker/ui/chips.dart';
import 'package:duel_engine/blackjack/bj_tables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

bool has(Key k) => find.byKey(k).evaluate().isNotEmpty;

bool on(WidgetTester t, Key k) => has(k) && t.widget<ToonButton>(find.byKey(k)).onPressed != null;

Rect rectOf(Element e) {
  final box = e.renderObject! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// What the bots say never covers a card, a face, a name or (theirs or
/// anyone's) chips: checked on every frame of a few hands, at each phone
/// size both ways round. (Layout clashes pass every other test: they only
/// show in pictures, or here.)
void main() {
  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('Blackjack on $phone: a bot\'s speech bubble is clear of cards, faces and chips', (
      tester,
    ) async {
      usePhone(tester, size);
      final account = Account()..setBalance(5000);
      await tester.pumpWidget(
        AccountScope(
          account: account,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: Toon.theme(),
            home: BjScreen(table: bjTables.first, bots: 4, pace: 0.2, seed: 5),
          ),
        ),
      );
      var hands = 0, shots = 0;
      final clashes = <String>{}, who = <String>{};
      for (var i = 0; i < 40000 && hands <= 14; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        expect(tester.takeException(), isNull);
        final bubbles = find.byWidgetPredicate(
          (w) =>
              w is SpeechBubble &&
              w.key is ValueKey<String> &&
              !(w.key! as ValueKey<String>).value.startsWith('say-1'),
        );
        if (bubbles.evaluate().isNotEmpty) {
          final busy = [
            for (final f in [
              find.byType(CardView),
              find.byType(Face),
              find.byType(NamePlate),
              find.byType(ChipPile),
            ])
              for (final e in f.evaluate())
                // (A card in the air from the shoe has no face yet: it only passes.)
                if (!(e.widget is CardView && (e.widget as CardView).card == null))
                  (e.widget.runtimeType, rectOf(e)),
          ];
          String? picture;
          for (final b in bubbles.evaluate().toList()) {
            final said = (b.widget.key! as ValueKey<String>).value;
            if (who.add(said.substring(3, 4))) picture = 'bj_bubble_${phone}_seat${said.substring(3, 4)}';
            final r = rectOf(b).deflate(1);
            for (final (what, rect) in busy) {
              final x = r.intersect(rect);
              if (x.width > 1 && x.height > 1) {
                if (clashes.add('$what under "${(b.widget as SpeechBubble).text}"') && shots++ < 3) {
                  picture = 'bj_bubble_clash_${phone}_$shots';
                }
              }
            }
          }
          if (picture != null && Platform.environment['SHOTS'] != null) {
            await tester.pump(const Duration(milliseconds: 250)); // popped in
            await shot(tester, picture);
          }
        }
        if (on(tester, const Key('deal'))) {
          await tester.tap(find.byKey(const Key('deal')));
          hands++;
        } else if (on(tester, const Key('no insurance'))) {
          await tester.tap(find.byKey(const Key('no insurance')));
        } else if (on(tester, const Key('stand'))) {
          await tester.tap(find.byKey(const Key('stand')));
        }
      }
      // Those up the table and those beside you both find room to talk.
      expect(who.length, greaterThanOrEqualTo(2), reason: 'seats that spoke: $who');
      expect(clashes, isEmpty);
    });
  }
}
