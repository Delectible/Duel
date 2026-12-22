import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// An online game waiting on the other player draws nothing (it used to
/// redraw at the screen's full rate for a spinner nobody could see), and
/// a lost connection shows the one chip, then "Back online".
void main() {
  testWidgets('online Four in a Row at rest: still; offline: Reconnecting…, then Back online', (
    tester,
  ) async {
    usePhone(tester, phones['pixel9pro']!);
    final server = FakeServer();
    final account = Account()..name = 'Luca';
    final party = PartyService(server.player('luca'), account: account);
    final sam = PartyService(server.player('sam'), account: Account()..name = 'Sam');

    Future<void> wait([int ms = 300]) async {
      for (var i = 0; i < 4; i++) {
        unawaited(server.publish());
        await tester.pump(Duration(milliseconds: ms ~/ 4));
      }
    }

    Future<T> on<T>(Future<T> Function() f) async {
      late T result;
      var done = false;
      unawaited(
        f().then((v) {
          result = v;
          done = true;
        }),
      );
      for (var i = 0; i < 40 && !done; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(done, isTrue);
      return result;
    }

    await tester.pumpWidget(
      DuelApp(
        account: account,
        setup: PlaySetup(party: party),
        party: party,
      ),
    );
    await wait();
    expect(await on(party.create), isNull);
    expect(await on(() => sam.join(party.code!)), isNull);
    await wait();
    expect(await on(() => party.start('connect4')), isNull);
    await wait(1500);
    expect(find.textContaining('You vs Sam'), findsOneWidget);
    await wait(3000);

    // At rest: the game's own one-a-second clock at most, never a frame
    // every 16 ms.
    var busy = 0;
    for (var i = 0; i < 100; i++) {
      if (tester.binding.hasScheduledFrame) busy++;
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(busy, lessThan(15), reason: 'frames asked for in 100 looks, 50 ms apart');
    expect(find.byKey(const Key('reconnecting')), findsNothing);

    // The line drops: calls fail, the listeners break.
    server.offline = true;
    server.breakListeners();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('reconnecting')), findsNothing, reason: 'not before the grace is up');
    expect(party.trouble, isTrue);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Reconnecting…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, 'reconnecting_row');

    // And comes back (the watchdog fetches; the listener is heard again).
    server.offline = false;
    for (var i = 0; i < 80 && party.trouble; i++) {
      await wait(200);
    }
    expect(party.trouble, isFalse);
    await tester.pump();
    expect(find.text('Back online'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, 'back_online_row');
    await wait(2400);
    expect(find.text('Back online'), findsNothing);
    expect(find.text('Reconnecting…'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    party.dispose();
    sam.dispose();
  });
}
