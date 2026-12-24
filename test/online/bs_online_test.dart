import 'dart:async';
import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_server/duel_server.dart' as server;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// BS with the party: Luca plays on the phone (cards, calls), Sam's moves
/// are made on the server, a bot or not; the phone keeps up with hidden
/// hands, calls and pickups to the end.
void main() {
  for (final bots in [1, 0]) {
    testWidgets(
      timeout: const Timeout(Duration(seconds: 180)),
      'bs online with $bots bots plays to the end',
      (tester) async {
        usePhone(tester, phones['pixel9pro']!);
        final srv = FakeServer(seed: 3);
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

        bool on(String key) {
          final f = find.byKey(Key(key));
          if (f.evaluate().isEmpty) return false;
          final w = tester.widget(f.first);
          return w is ToonButton && w.onPressed != null;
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
        if (bots > 0) {
          await run(
            () => party.setBots([
              for (var b = 0; b < bots; b++)
                PartyBot(name: 'Bot$b', look: Look.cap, difficulty: Difficulty.normal),
            ]),
          );
        }
        expect(await run(() => party.start('bs')), isNull);
        await wait(2500);
        final id = party.match!['id']! as String;
        final rng = Random(1);
        var plays = 0, calls = 0, shots = 0;
        for (var step = 0; step < 6000 && party.match!['status'] == 'live'; step++) {
          if (on('intro ok')) {
            await wait(500);
            await tester.tap(find.byKey(const Key('intro ok')));
            await wait(100);
            continue;
          }
          if (on('play')) {
            plays++;
            if (plays == 2 && shots++ == 0) await shot(tester, 'online_bs_turn');
            await tester.tap(find.byKey(const Key('play')));
            await wait(400);
            continue;
          }
          if (on('call')) {
            if (step % 3 == 0) {
              calls++;
              await tester.tap(find.byKey(const Key('call')));
            } else {
              await tester.tap(find.byKey(const Key('believe')));
            }
            await wait(400);
            continue;
          }
          final m = (await run(() => srv.store.get('matches/$id')))!;
          final turn = m['turn'] as int?;
          if (m['status'] != 'live') break;
          if (turn == null) {
            await wait(400);
            continue;
          }
          final uid = (m['seats']! as List)[turn];
          if (uid == 'sam') {
            final secret = (await run(() => srv.store.get('secrets/$id')))!['state']! as Map<String, Object?>;
            final move = server.onlineGames['bs']!.autoMove(secret, turn, rng);
            // Luca's phone may have answered in the same moment: fine.
            await run(
              () => srv.referee
                  .move(const server.Player(uid: 'sam', name: 'sam'), id, m['version']! as int, move)
                  .then((_) => true, onError: (Object _) => false),
            );
          }
          await wait(400);
          expect(tester.takeException(), isNull);
        }
        // The referee first; the phone hears a moment later.
        expect((await run(() => srv.store.get('matches/$id')))!['status'], 'over');
        for (var i = 0; i < 20 && party.match!['status'] == 'live'; i++) {
          await wait(200);
        }
        expect(party.match!['status'], 'over');
        expect(plays, greaterThan(0));
        for (var i = 0; i < 150 && find.text('Back to party').evaluate().isEmpty; i++) {
          await wait(2000);
        }
        await tester.pump(const Duration(seconds: 2));
        await shot(tester, 'online_bs_over');
        expect(find.text('Back to party'), findsWidgets);
        expect(tester.takeException(), isNull);
        // ignore: avoid_print
        print('bs online ($bots bots): $plays plays, $calls calls');
      },
    );
  }
}
