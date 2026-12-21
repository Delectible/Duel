import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// A game stopped early (the host ended it, or left it): Rematch asks the
/// host, who hears it in a notice naming everyone who asked, and starts
/// it from there. A game played to the end is still a vote.
void main() {
  group('the button', () {
    late FakeServer srv;
    late PartyService luca, sam;

    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await srv.publish();
        await Future<void>.delayed(Duration.zero);
      }
    }

    setUp(() async {
      srv = FakeServer();
      luca = PartyService(srv.player('luca'), account: Account()..name = 'Luca');
      sam = PartyService(srv.player('sam'), account: Account()..name = 'Sam');
      expect(await luca.create(), isNull);
      expect(await sam.join(luca.code!), isNull);
      await settle();
      expect(await luca.start('connect4'), isNull);
      await settle();
    });

    test('played to the end: a vote, as before', () async {
      for (final c in [0, 1, 0, 1, 0, 1, 0]) {
        final turn = luca.match!['turn'] == luca.seat ? luca : sam;
        expect(await turn.move({'column': c}), isNull);
        await settle();
      }
      expect(sam.asksHost(sam.match!), isFalse);
      expect(sam.rematchButton(sam.match).label, 'Rematch');
      sam.rematchButton(sam.match).press!();
      await settle();
      expect(sam.rematchButton(sam.match).label, 'Waiting…');
      expect(luca.rematchAsks.names, isEmpty, reason: 'no notice for a vote');
      final first = luca.match!['id'];
      luca.rematchButton(luca.match).press!();
      await settle();
      expect(luca.match!['id'], isNot(first));
    });

    test('the host ended it: Ask for a rematch; the host starts it', () async {
      expect(await luca.endGame(), isNull);
      await settle();
      expect(sam.rematchButton(sam.match).label, 'Ask for a rematch');
      expect(luca.rematchButton(luca.match).label, 'Rematch');
      sam.rematchButton(sam.match).press!();
      await settle();
      expect(sam.rematchButton(sam.match).label, 'Asked Luca');
      expect(sam.rematchButton(sam.match).press, isNull);
      expect(luca.rematchAsks.names, ['Sam']);
      expect(sam.rematchAsks.names, isEmpty, reason: "only the host's");
      final first = luca.match!['id'];
      luca.rematchButton(luca.match).press!();
      await settle();
      expect(luca.match!['id'], isNot(first));
      expect(sam.match!['id'], luca.match!['id']);
      expect(sam.playing, isTrue);
    });

    test('the host left it: the other asks the host', () async {
      expect(await luca.forfeit(), isNull);
      await settle();
      expect(sam.rematchButton(sam.match).label, 'Ask for a rematch');
      // Luca left, but hosts: Luca's Rematch starts it for both.
      expect(luca.rematchButton(luca.match).label, 'Rematch');
      expect(await luca.rematch(start: true), isNull);
      await settle();
      expect(sam.playing && luca.playing, isTrue);
    });

    test('the host changes how games are picked; ends the party', () async {
      expect(await luca.endGame(), isNull);
      await settle();
      expect(await sam.setMode('vote'), 'Only the host changes how games are picked');
      expect(await luca.setMode('vote'), isNull);
      await settle();
      expect(sam.mode, 'vote');
      expect(await sam.endParty(), 'Only the host can end the party');
      expect(await luca.endParty(), isNull);
      await settle();
      expect(luca.inParty || sam.inParty, isFalse);
      expect(sam.account.partyId, isNull);
    });
  });

  testWidgets("the host's notice: who asked, Everyone, ✕, Rematch", (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final srv = FakeServer();
    final account = Account()..name = 'Luca';
    final luca = PartyService(srv.player('luca'), account: account);
    final sam = PartyService(srv.player('sam'), account: Account()..name = 'Sam');
    final kit = PartyService(srv.player('kit'), account: Account()..name = 'Kit');

    Future<void> publish() async {
      for (var i = 0; i < 10; i++) {
        unawaited(srv.publish());
        await tester.pump(const Duration(milliseconds: 50));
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
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(done, isTrue);
      return result;
    }

    await tester.pumpWidget(
      DuelApp(
        account: account,
        setup: PlaySetup(party: luca),
        party: luca,
      ),
    );
    await publish();
    expect(await run(luca.create), isNull);
    expect(await run(() => sam.join(luca.code!)), isNull);
    expect(await run(() => kit.join(luca.code!)), isNull);
    await publish();
    expect(await run(() => luca.start('crazy8')), isNull);
    await publish();
    expect(await run(luca.endGame), isNull);
    await publish();
    expect(find.byKey(const Key('rematch notice')), findsNothing);

    expect(await run(sam.rematch), isNull);
    await publish();
    expect(find.byKey(const Key('rematch notice')), findsOneWidget);
    expect(find.text('Sam is asking for a rematch'), findsOneWidget);
    // Put away: back once someone else asks.
    await tester.tap(find.byKey(const Key('rematch close')));
    await publish();
    expect(find.byKey(const Key('rematch notice')), findsNothing);
    expect(await run(kit.rematch), isNull);
    await publish();
    expect(find.text('Everyone is asking for a rematch'), findsOneWidget);
    await shot(tester, 'rematch_notice');

    final first = luca.match!['id'];
    await tester.tap(find.byKey(const Key('rematch now')));
    await publish();
    expect(luca.match!['id'], isNot(first));
    expect(luca.playing, isTrue);
    expect(find.byKey(const Key('rematch notice')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
