import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/poker/ui/chips.dart';
import 'package:duel/games/poker/ui/poker_controller.dart';
import 'package:duel/games/poker/ui/poker_screen.dart';
import 'package:duel/games/poker/ui/table_view.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

/// Everybody folds to one player: their own chips go back to them from
/// where they lie, never by way of the middle (nor popping up there).
void main() {
  for (final phone in ['pixel9pro', 'pixel9pro_land']) {
    testWidgets('$phone: you fold to a raise before the flop: no pot appears in the middle', (tester) async {
      usePhone(tester, phones[phone]!);
      var seen = 0, later = 0;
      for (var seed = 1; seed < 14 && (seen < 2 || later == 0); seed++) {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(seed),
            theme: Toon.theme(),
            home: PokerScreen(bots: 1, difficulty: Difficulty.normal, pace: 1, seed: seed),
          ),
        );
        await tester.pump();
        PokerController c() => tester.widget<TableView>(find.byType(TableView)).c;
        var folded = false;
        for (var i = 0; i < 700 && !folded; i++) {
          await tester.pump(const Duration(milliseconds: 60));
          if (c().phase == TablePhase.shuffle) {
            c().shuffleDeck();
            c().deal();
          }
          if (!c().yourTurn) continue;
          final h = c().hand!, legal = h.legalMoves();
          // First before the flop, then with a pot already in the middle.
          final late = seen >= 2;
          if (legal.canCheck || (late && h.street == Street.preflop)) {
            c().act(legal.canCheck ? const Move.check() : const Move.call());
            continue;
          }
          final before = h.collectedPot, all = h.pot;
          final hand = c().handNumber;
          expect(before == 0, h.street == Street.preflop);
          c().act(const Move.fold());
          folded = true;
          late ? later++ : seen++;
          for (var f = 0; f < 26; f++) {
            await tester.pump(const Duration(milliseconds: 60));
            if (c().handNumber != hand || c().phase == TablePhase.shuffle) break;
            expect(find.byKey(ValueKey('pot $hand')), findsNothing);
            final going = tester.widgetList<ChipMeld>(find.byType(ChipMeld)).toList();
            expect(going, hasLength(1), reason: 'one go of it: the sweep and the payout');
            expect(going.single.key, ValueKey('walk $hand'));
            expect(going.single.amount, all);
            expect(going.single.from.first.amount, before == 0 ? isNot(all) : before);
            if (seen == 1 || later == 1) {
              if (const [0, 4, 8, 12, 16, 20].contains(f)) {
                await shot(tester, 'walk_${late ? 'late' : 'pre'}_${phone}_${f.toString().padLeft(2, '0')}');
              }
            }
          }
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 20));
      }
      expect(seen, 2);
      expect(later, greaterThan(0));
    });
  }
}
