import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/poker/lounge/cash_lobby.dart';
import 'package:duel/games/poker/ui/cash_screen.dart';
import 'package:duel/games/poker/ui/poker_controller.dart';
import 'package:duel/games/poker/ui/table_view.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// Five-card draw at a shared cash table: the lobby shows its own four, and
/// the phone plays the hands the referee has, swap and all.
void main() {
  for (final phone in ['small', 'pixel9pro_land']) {
    testWidgets('$phone: hands of five-card draw at a shared table', (tester) async {
      usePhone(tester, phones[phone]!);
      final srv = FakeServer(seed: 5);
      final account = Account()
        ..name = 'Luca'
        ..bonus('test', 2900)
        ..poker = PokerVariant.draw;
      final party = PartyService(srv.player('luca'), account: account);
      Future<void> wait([int ms = 400]) async {
        for (var i = 0; i < 4; i++) {
          srv.now = srv.now.add(Duration(milliseconds: ms ~/ 4));
          unawaited(srv.publish());
          await tester.pump(Duration(milliseconds: ms ~/ 4));
        }
      }

      await wait(1500);
      await tester.pumpWidget(
        AccountScope(
          account: account,
          child: PlaySetupScope(
            setup: PlaySetup(party: party),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: Toon.theme(),
              home: const CashLobbyScreen(pace: 0.05),
            ),
          ),
        ),
      );
      await wait(800);
      expect(find.byKey(const Key('online tables')), findsOneWidget);
      expect(find.byKey(const Key('table kitchen')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('table drawKitchen')));
      await wait();
      await tester.tap(find.byKey(const Key('table drawKitchen')));
      await wait();
      await pickSeat(tester, () => wait());
      await tester.tap(find.byKey(const Key('buy in go')));
      await wait(1200);
      expect(find.byType(CashScreen), findsOneWidget);
      expect(srv.store.docs.keys, contains('cash/drawKitchen'));

      OnlineCashController c() => tester.widget<TableView>(find.byType(TableView)).c as OnlineCashController;
      List<String> hole() => [for (final x in c().handPlayer(0)!.hole) '$x'];
      var swaps = 0, shown = 0;
      int? checked;
      for (var i = 0; i < 900 && (swaps < 3 || shown < 3); i++) {
        await wait(80);
        final t = c();
        expect(t.isDraw, isTrue);
        final mine = srv.store.docs['cash/drawKitchen/hands/luca'];
        final h = t.hand;
        if (h != null && t.phase == TablePhase.payout) {
          // Hands turned up are the ones the referee has.
          final doc = CashTableState.fromJson(srv.store.docs['cash/drawKitchen']!);
          final hand = srv.store.docs['cash/drawKitchen']!['hand']! as Map;
          final up = hand['shown'];
          if (up is Map && up.isNotEmpty && hand['no'] != checked) {
            checked = hand['no'] as int?;
            for (final e in up.entries) {
              final seat = (int.parse('${e.key}') - t.mySeat) % cashSeats;
              expect([for (final x in t.handPlayer(seat)!.hole) '$x'], e.value);
            }
            expect(doc.stake, CashStake.drawKitchen);
            shown++;
          }
        }
        if (t.waitingForYou) t.nextHand();
        if (t.yourSwap) {
          expect(hole(), mine!['cards']);
          if (swaps == 0) await shot(tester, 'draw_cash_online_swap_$phone');
          final no = mine['no'];
          t.act(const Move.swap(21));
          for (var k = 0; k < 12; k++) {
            await wait(40);
          }
          final after = srv.store.docs['cash/drawKitchen/hands/luca']!;
          if (after['no'] == no && t.handPlayer(0) != null && t.phase != TablePhase.shuffle) {
            expect(hole(), after['drawn'], reason: 'the new cards came');
            expect(hole(), isNot(mine['cards']));
            swaps++;
          }
        } else if (t.yourTurn) {
          t.act(h!.legalMoves().canCheck ? const Move.check() : const Move.call());
        }
      }
      expect(swaps, 3);
      expect(shown, 3);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await wait(16000);
    });
  }
}
