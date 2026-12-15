import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/main.dart';
import 'package:duel_server/duel_server.dart' as server;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// A moderator's maintenance notice shows atop home on every phone, and
/// goes when it's cleared.
void main() {
  testWidgets('the maintenance notice: shown on home, gone once cleared', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final srv = FakeServer();
    final account = Account()..name = 'Luca';
    final party = PartyService(srv.player('luca'), account: account);

    Future<void> publish() async {
      for (var i = 0; i < 10; i++) {
        unawaited(srv.publish());
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await tester.pumpWidget(
      DuelApp(
        account: account,
        setup: PlaySetup(party: party),
        party: party,
      ),
    );
    await publish();
    expect(find.byKey(const Key('notice banner')), findsNothing);

    unawaited(
      server.Moderation(srv.referee).setNotice(message: 'Back in ten minutes.', paused: true, by: 'mod'),
    );
    await publish();
    expect(find.byKey(const Key('notice banner')), findsOneWidget);
    expect(find.textContaining('Back in ten minutes.'), findsOneWidget);
    expect(find.textContaining('paused'), findsOneWidget);
    await shot(tester, 'notice_banner');

    unawaited(server.Moderation(srv.referee).setNotice(message: '', paused: false, by: 'mod'));
    await publish();
    expect(find.byKey(const Key('notice banner')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
