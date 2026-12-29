import 'package:duel/core/account/account.dart';
import 'package:duel/core/recap/player_card.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/bank/ui/bank_screen.dart';
import 'package:duel/games/bs/ui/bs_screen.dart';
import 'package:duel/games/farkle/ui/farkle_screen.dart';
import 'package:duel/games/four_in_a_row/ui/row_screen.dart';
import 'package:duel/games/goofspiel/ui/gops_screen.dart';
import 'package:duel/games/liars/ui/liars_screen.dart';
import 'package:duel/games/sunk/ui/sunk_screen.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

/// A tap on any face at the table says who it is, in every one of these
/// games, both ways round.
void main() {
  const n = Difficulty.normal;
  // The screen, and how many faces can be tapped (yours too, if shown).
  final tables = <String, (Widget Function(), int)>{
    'bs': (() => const BsScreen(bots: 3, difficulty: n, seed: 2), 3),
    'liars': (() => const LiarsScreen(bots: 3, seed: 2), 3),
    'gops': (() => const GopsScreen(bots: 2, difficulty: n, seed: 2), 2),
    'farkle': (() => const FarkleScreen(bots: 3, difficulty: n, seed: 2), 4),
    'bank': (() => const BankScreen(bots: 3, difficulty: n, seed: 2), 4),
    'sunk': (() => const SunkScreen(bots: 3, seed: 2), 3),
    'connect4': (() => const RowScreen(difficulty: n, seed: 2), 2),
  };
  for (final MapEntry(key: id, value: (make, seats)) in tables.entries) {
    for (final phone in ['small', 'small_land']) {
      testWidgets('$id: every face opens its card on $phone', (tester) async {
        usePhone(tester, phones[phone]!);
        await tester.pumpWidget(
          AccountScope(
            account: Account(),
            child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: make()),
          ),
        );
        await tester.pump(const Duration(seconds: 2));
        // (BS introduces the Ghost first.)
        final ok = find.byKey(const Key('intro ok'));
        for (var i = 0; i < 100 && ok.evaluate().isEmpty && id == 'bs'; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        if (ok.evaluate().isNotEmpty) {
          await tester.pump(const Duration(seconds: 1));
          await tester.ensureVisible(ok);
          await tester.pump(const Duration(milliseconds: 200));
          await tester.tap(ok);
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
        }
        await shot(tester, 'taps_${id}_$phone');
        final faces = find.byType(PlayerTap);
        expect(faces, findsNWidgets(seats));
        for (var i = 0; i < seats; i++) {
          final face = tester.widget<PlayerTap>(faces.at(i));
          expect(face.table.gameId, id);
          await tester.tap(faces.at(i));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
          final card = find.byKey(const Key('player card'));
          expect(card, findsOneWidget, reason: '${face.who.name}, seat $i');
          expect(tester.takeException(), isNull);
          Navigator.of(tester.element(card)).pop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
      });
    }
  }
}
