import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/features.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/blackjack/ui/bj_lobby.dart';
import 'package:duel/games/poker/lounge/cash_lobby.dart';
import 'package:duel_engine/blackjack/bj_tables.dart';
import 'package:duel_server/duel_server.dart' as server show Features;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'comply_harness.dart';
import 'fake_server.dart';

/// The shared tables behind the moderators' switch: closed (2.0's
/// default), the lobbies show this device's tables with no Online switch
/// and nothing that leads nowhere; open, they're as before.
void main() {
  Future<void> pumpLobby(WidgetTester tester, Account account, PartyService party, Widget lobby, bool dark) =>
      tester.pumpWidget(
        AccountScope(
          account: account,
          child: PlaySetupScope(
            setup: PlaySetup(party: party),
            child: PartyScope(
              party: party,
              child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: lobby),
            ),
          ),
        ),
      );

  for (final look in Comply.looks) {
    for (final game in ['poker', 'blackjack']) {
      testWidgets('closed, $game lobby, ${look.$1}: this device’s tables, no switch', (tester) async {
        Comply.use(tester, look);
        Toon.dark = look.$3;
        addTearDown(() => Toon.dark = false);
        final srv = FakeServer(seed: 5);
        server.Features(srv.referee).sharedTablesUnset = false;
        final account = Account()
          ..name = 'Luca'
          ..bonus('test', 2900);
        final party = PartyService(srv.player('luca'), account: account);
        Future<void> wait([int ms = 400]) async {
          for (var i = 0; i < 4; i++) {
            unawaited(srv.publish());
            await tester.pump(Duration(milliseconds: ms ~/ 4));
          }
        }

        await wait(1500);
        await pumpLobby(
          tester,
          account,
          party,
          game == 'poker' ? const CashLobbyScreen(pace: 0.05) : const BjLobby(pace: 0),
          look.$3,
        );
        await wait(1200);
        expect(find.byKey(const Key('where online')), findsNothing);
        expect(find.byKey(const Key('where local')), findsNothing);
        expect(find.byKey(const Key('online problem')), findsNothing);
        expect(find.textContaining('coming soon'), findsNothing);
        expect(Features.of(party)!.sharedTables, isFalse);
        if (game == 'poker') {
          expect(find.byKey(const Key('table kitchen')), findsOneWidget);
          expect(find.byKey(const Key('finding tables')), findsNothing);
        } else {
          // The casino's tables are this device's (no waiting on the referee's).
          expect(find.byType(ToonSpinner), findsNothing);
          expect(find.text(bjTables.first.name), findsWidgets);
        }
        await shot(tester, 'tables_closed_${game}_${look.$1}');
        // Nothing was sat at or dealt on the server.
        expect(srv.store.docs.keys.where((k) => k.startsWith('cash/') || k.startsWith('bj/')), isEmpty);
        expect(tester.takeException(), isNull);

        // Opened again from scratch: known closed, so no waiting on them.
        await tester.pumpWidget(const SizedBox());
        await pumpLobby(
          tester,
          account,
          party,
          game == 'poker' ? const CashLobbyScreen(pace: 0.05) : const BjLobby(pace: 0),
          look.$3,
        );
        await tester.pump();
        expect(find.byKey(const Key('finding tables')), findsNothing);
        expect(find.byKey(const Key('where online')), findsNothing);
        await tester.pumpWidget(const SizedBox());
        party.dispose();
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }

  testWidgets('open: the poker lobby has its switch and the shared tables', (tester) async {
    usePhone(tester, phones['small']!);
    final srv = FakeServer(seed: 5);
    final account = Account()..name = 'Luca';
    final party = PartyService(srv.player('luca'), account: account);
    await tester.pump(const Duration(milliseconds: 500));
    await pumpLobby(tester, account, party, const CashLobbyScreen(pace: 0.05), false);
    for (var i = 0; i < 8; i++) {
      unawaited(srv.publish());
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byKey(const Key('online tables')), findsOneWidget);
    expect(Features.of(party)!.sharedTables, isTrue);
    await tester.pumpWidget(const SizedBox());
    party.dispose();
    await tester.pump(const Duration(seconds: 1));
  });
}
