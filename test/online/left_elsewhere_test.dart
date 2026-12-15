import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/games/crazy_eights/ui/eights_screen.dart';
import 'package:duel/games/four_in_a_row/ui/row_screen.dart';
import 'package:duel/games/poker/ui/table_view.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// Luca plays on his phone (on screen) and in a browser (the same player):
/// leaving in the browser is leaving. The phone shows "You left" and offers
/// Rejoin, instead of playing on a seat the referee has given up.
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

  for (final (game, screen) in [('crazy8', EightsScreen), ('holdem', TableView)]) {
    testWidgets('$game: left in the browser, the phone says so; Rejoin takes the seat back', (tester) async {
      t = tester;
      usePhone(tester, phones['pixel9pro']!);
      srv = FakeServer(seed: 6);
      final luca = Account()..name = 'Luca';
      final phone = PartyService(srv.player('luca'), account: luca);
      final browser = PartyService(srv.player('luca'), account: Account()..name = 'Luca');
      final sam = PartyService(srv.player('sam'), account: Account()..name = 'Sam');
      final kit = PartyService(srv.player('kit'), account: Account()..name = 'Kit');
      await tester.pumpWidget(
        DuelApp(
          account: luca,
          setup: PlaySetup(party: phone),
          party: phone,
        ),
      );
      await wait();
      expect(await run(phone.create), isNull);
      for (final p in [browser, sam, kit]) {
        expect(await run(() => p.join(phone.code!)), isNull);
      }
      expect(await run(() => phone.start(game)), isNull);
      await wait(1500);
      expect(find.byType(screen), findsOneWidget);
      expect(find.byKey(const Key('left game')), findsNothing);

      // The browser leaves.
      expect(await run(browser.forfeit), isNull);
      await wait(1500);
      expect(find.byKey(const Key('left game')), findsOneWidget);
      expect(find.byKey(const Key('paused')), findsNothing, reason: 'that card is for the others');
      // Sam (host now) brings in a bot.
      final decider = [sam, kit].firstWhere((p) => p.deciding);
      expect(await run(() => decider.decide('bot')), isNull);
      await wait(1500);
      expect(find.textContaining('A bot is playing your seat'), findsOneWidget);

      await tester.tap(find.byKey(const Key('left rejoin')));
      await wait(2000);
      expect(find.byKey(const Key('left game')), findsNothing);
      expect(phone.inGame && browser.inGame, isTrue);
      expect(find.byType(screen), findsOneWidget);
      expect(tester.takeException(), isNull);
      for (final p in [browser, sam, kit]) {
        p.dispose();
      }
      await tester.pumpWidget(const SizedBox());
      await wait();
    });
  }

  testWidgets('Four in a Row: left in the browser, the phone shows the game lost', (tester) async {
    t = tester;
    usePhone(tester, phones['pixel9pro']!);
    srv = FakeServer(seed: 6);
    final luca = Account()..name = 'Luca';
    final phone = PartyService(srv.player('luca'), account: luca);
    final browser = PartyService(srv.player('luca'), account: Account()..name = 'Luca');
    final sam = PartyService(srv.player('sam'), account: Account()..name = 'Sam');
    await tester.pumpWidget(
      DuelApp(
        account: luca,
        setup: PlaySetup(party: phone),
        party: phone,
      ),
    );
    await wait();
    expect(await run(phone.create), isNull);
    expect(await run(() => sam.join(phone.code!)), isNull);
    expect(await run(() => browser.join(phone.code!)), isNull);
    expect(await run(() => phone.start('connect4')), isNull);
    await wait(1500);
    expect(find.byType(RowScreen), findsOneWidget);
    expect(await run(browser.forfeit), isNull);
    await wait(3000);
    expect(phone.match!['status'], 'over');
    expect(find.textContaining('You gave up'), findsWidgets);
    expect(tester.takeException(), isNull);
    browser.dispose();
    sam.dispose();
    await tester.pumpWidget(const SizedBox());
    await wait();
  });
}
