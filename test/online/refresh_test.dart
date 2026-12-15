import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/features/party/party_screen.dart';
import 'package:duel/games/four_in_a_row/ui/row_screen.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// A refresh (the browser) or a relaunch (the app) picks up where you
/// were: in the party's game, or on the party screen.
void main() {
  late FakeServer srv;
  late WidgetTester t;

  Future<void> wait([int ms = 300]) async {
    for (var i = 0; i < 6; i++) {
      unawaited(srv.publish());
      await t.pump(Duration(milliseconds: ms ~/ 6));
    }
  }

  Future<T> run<T>(Future<T> Function() f) async {
    late T result;
    var done = false;
    unawaited(
      f().then((v) {
        result = v;
        done = true;
      }),
    );
    for (var i = 0; i < 200 && !done; i++) {
      unawaited(srv.publish());
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(done, isTrue);
    return result;
  }

  /// Sam's app, (re)started with [sam]'s saved account.
  Future<PartyService> launch(Account sam) async {
    final p = PartyService(srv.player('sam'), account: sam);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(
      DuelApp(
        account: sam,
        setup: PlaySetup(party: p),
        party: p,
      ),
    );
    await wait(1500);
    return p;
  }

  testWidgets('refreshed mid-game: back in the game, seat and all', (tester) async {
    t = tester;
    usePhone(tester, phones['pixel9pro']!);
    srv = FakeServer(seed: 2);
    final sam = Account()..name = 'Sam';
    final luca = PartyService(srv.player('luca'), account: Account()..name = 'Luca');
    var samP = await launch(sam);
    expect(await run(luca.create), isNull);
    expect(await run(() => samP.join(luca.code!)), isNull);
    expect(await run(() => luca.start('connect4')), isNull);
    await wait(1500);
    expect(find.byType(RowScreen), findsOneWidget);

    samP.dispose();
    samP = await launch(sam);
    expect(find.byType(RowScreen), findsOneWidget, reason: 'the game opened again');
    expect(samP.inGame, isTrue);
    expect(samP.leftSeats, isEmpty);
    samP.dispose();
    luca.dispose();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('refreshed on the party screen: back on it', (tester) async {
    t = tester;
    usePhone(tester, phones['pixel9pro']!);
    srv = FakeServer(seed: 2);
    final sam = Account()..name = 'Sam';
    final luca = PartyService(srv.player('luca'), account: Account()..name = 'Luca');
    var samP = await launch(sam);
    expect(await run(luca.create), isNull);
    expect(await run(() => samP.join(luca.code!)), isNull);
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(MaterialPageRoute<void>(builder: (_) => const PartyScreen())),
    );
    await wait(600);
    expect(find.byType(PartyScreen), findsOneWidget);

    samP.dispose();
    samP = await launch(sam);
    expect(samP.inParty, isTrue);
    expect(find.byType(PartyScreen), findsOneWidget, reason: 'back where Sam was');
    expect(PlaySetupScope.read(tester.element(find.byType(PartyScreen)))!.mode, PlayMode.friends);
    samP.dispose();
    luca.dispose();
    await tester.pumpWidget(const SizedBox());
  });
}
