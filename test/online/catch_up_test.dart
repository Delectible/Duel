import 'dart:async';
import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/main.dart';
import 'package:duel_server/duel_server.dart' as server;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// Back to the app after a while: an online game well behind the server is
/// rebuilt at once from its state (as when it's opened), not played
/// through move by move; a move or two behind just carries on.
void main() {
  for (final (behind, rebuilt) in [(8, true), (1, false)]) {
    testWidgets('crazy8: back with $behind moves missed: ${rebuilt ? 'straight to now' : 'plays on'}', (
      tester,
    ) async {
      usePhone(tester, phones['small']!);
      final srv = FakeServer(seed: 2);
      final account = Account()..name = 'Luca';
      final party = PartyService(srv.player('luca'), account: account);
      final sam = PartyService(srv.player('sam'), account: Account()..name = 'Sam');

      Future<void> wait([int ms = 300]) async {
        for (var i = 0; i < 4; i++) {
          unawaited(srv.publish());
          await tester.pump(Duration(milliseconds: ms ~/ 4));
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
        for (var i = 0; i < 400 && !done; i++) {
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
      await run(party.create);
      await run(() => sam.join(party.code!));
      expect(await run(() => party.start('crazy8')), isNull);
      await wait(1500);
      final id = party.match!['id']! as String;
      final rng = Random(1);

      /// Someone's turn, as an Easy bot would play it.
      Future<void> moveOn() async {
        final m = (await run(() => srv.store.get('matches/$id')))!;
        final turn = m['turn']! as int;
        final uid = (m['seats']! as List)[turn];
        final secret = (await run(() => srv.store.get('secrets/$id')))!['state']! as Map<String, Object?>;
        final move = server.onlineGames['crazy8']!.autoMove(secret, turn, rng);
        await run(
          () => srv.referee.move(server.Player(uid: '$uid', name: '$uid'), id, m['version']! as int, move),
        );
      }

      // A couple of turns with the phone in hand.
      for (var i = 0; i < 2; i++) {
        await moveOn();
        await wait(2500);
      }
      expect(find.byKey(ValueKey('$id-0')), findsOneWidget);

      // In a pocket while the game goes on.
      Away.set(true);
      for (var i = 0; i < behind; i++) {
        await moveOn();
        await wait(100);
      }
      Away.set(false);
      await wait(600);
      expect(find.byKey(ValueKey('$id-${rebuilt ? 1 : 0}')), findsOneWidget);
      await wait(3000);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
