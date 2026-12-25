import 'package:duel/core/cards/card_view.dart';
import 'package:duel/games/poker/ui/chips.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'poker_screen_test.dart' show app, settleButtons, shuffleAndDeal, yourTurn;
import 'package:flutter/material.dart';

/// Hold'em, on every phone both ways round, with 2 to 6 at the table: no
/// bet lies on the cards in the middle.
void main() {
  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('$phone: bets keep off the board', (tester) async {
      usePhone(tester, size);
      for (var bots = 1; bots <= 5; bots++) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(app(bots));
        var looks = 0;
        for (var i = 0; i < 4000 && looks < 5; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          await shuffleAndDeal(tester);
          if (!yourTurn()) continue;
          final bets = find.byWidgetPredicate((w) => w is ChipPile && w.label.isEmpty);
          await settleButtons(tester);
          // The last bet's chips land.
          await tester.pump(const Duration(milliseconds: 500));
          final dealt = find.descendant(
            of: find.byKey(const ValueKey('board')),
            matching: find.byType(CardView),
          );
          if (dealt.evaluate().isNotEmpty && bets.evaluate().isNotEmpty) {
            // The cards have turned over and the chips have landed.
            await tester.pump(const Duration(milliseconds: 900));
            final board = [
              for (final e
                  in find
                      .descendant(of: find.byKey(const ValueKey('board')), matching: find.byType(CardView))
                      .evaluate())
                tester.getRect(find.byElementPredicate((x) => x == e)),
            ];
            looks++;
            if (looks == 1) await shot(tester, 'bets_${phone}_${bots + 1}');
            for (final e in bets.evaluate()) {
              final r = tester.getRect(find.byElementPredicate((x) => x == e));
              for (final c in board) {
                expect(r.overlaps(c), isFalse, reason: '$phone, ${bots + 1} players: bet $r on card $c');
              }
            }
          }
          if (!yourTurn()) continue;

          await tester.tap(find.byKey(const Key('call')));
        }
        expect(looks, greaterThan(0), reason: '${bots + 1} players: no bets seen');
      }
    });
  }
}
