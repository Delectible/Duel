import 'dart:async';
import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/bank/ui/bank_bits.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_server/duel_server.dart' as server;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

bool _has(Key k) => find.byKey(k).evaluate().isNotEmpty;

bool _on(WidgetTester t, Key k) =>
    _has(k) &&
    switch (t.widget(find.byKey(k).first)) {
      final ToonButton b => b.onPressed != null,
      final SwipeToRoll s => s.enabled,
      _ => false,
    };

/// Farkle with the party: Luca plays on his phone (rolls, picks the
/// scoring dice, keeps and banks through the screen) while Sam's moves are
/// made on the server and the party's bot plays there; the phone throws
/// the referee's dice and plays the log back to the end card.
void main() {
  for (final (phone, dark, bots) in [
    ('pixel9pro', false, 1),
    ('pixel9pro_land', true, 1),
    ('small', false, 0),
  ]) {
    testWidgets(
      timeout: const Timeout(Duration(seconds: 180)),
      'farkle online on $phone ($bots bots) plays to the end',
      (tester) async {
        usePhone(tester, phones[phone]!);
        final look = dark ? 'dark' : 'light';
        final srv = FakeServer(seed: 3);
        final account = Account()
          ..name = 'Luca'
          ..theme = dark ? ThemeChoice.dark : ThemeChoice.light;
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
        if (bots > 0) {
          await run(
            () => party.setBots([const PartyBot(name: 'Pip', look: Look.cap, difficulty: Difficulty.normal)]),
          );
        }
        // Online Farkle needs 1.9.0: until the version's bumped, say so.
        final pid = party.partyId!;
        await run(
          () => srv.store.transaction((tx) async {
            final p = (await tx.get('parties/$pid'))!;
            tx.set('parties/$pid', {
              ...p,
              'versions': {'luca': '1.9.0', 'sam': '1.9.0'},
            });
          }),
        );
        expect(await run(() => party.start('farkle', options: const {'target': 1000})), isNull);
        await wait(1500);
        final id = party.match!['id']! as String;
        final lucaSeat = party.seat;
        final rng = Random(1);
        final shots = <String>{};
        var rolls = 0, mine = 0;
        for (var step = 0; step < 6000 && party.match!['status'] == 'live'; step++) {
          final m = (await run(() => srv.store.get('matches/$id')))!;
          final turn = m['turn'] as int?;
          if (turn == null || m['status'] != 'live') break;
          expect((m['bots']! as List)[turn], isNull, reason: 'bots play on the server at once');
          if (turn != lucaSeat) {
            final secret = (await run(() => srv.store.get('secrets/$id')))!['state']! as Map<String, Object?>;
            final move = server.onlineGames['farkle']!.autoMove(secret, turn, rng);
            await run(
              () => srv.referee.move(
                const server.Player(uid: 'sam', name: 'Sam'),
                id,
                m['version']! as int,
                move,
              ),
            );
            await wait(600);
            if (shots.add('watch')) {
              await wait(900);
              await shot(tester, 'online_farkle_watch_${phone}_$look');
            }
            continue;
          }
          // Luca's turn: through the screen, once it has caught up.
          if (_on(tester, const Key('best'))) {
            await tester.tap(find.byKey(const Key('best')));
            await tester.pump();
            if (shots.add('pick')) {
              await tester.pump(const Duration(milliseconds: 600));
              await shot(tester, 'online_farkle_pick_${phone}_$look');
            }
            final bank = _on(tester, const Key('keep bank')) && rolls % 3 == 2;
            await tester.tap(find.byKey(Key(bank ? 'keep bank' : 'keep roll')));
            rolls++;
            mine++;
            await wait(400);
          } else if (_on(tester, const Key('roll'))) {
            await tester.tap(find.byKey(const Key('roll')));
            mine++;
            await wait(400);
          } else {
            await wait(500);
          }
          expect(tester.takeException(), isNull);
        }
        expect(party.match!['status'], 'over');
        expect(mine, greaterThan(2));
        for (var i = 0; i < 150 && find.text('Back to party').evaluate().isEmpty; i++) {
          await wait(2000);
        }
        expect(find.text('Back to party'), findsWidgets);
        expect(tester.takeException(), isNull);
        await shot(tester, 'online_farkle_over_${phone}_$look');
      },
    );
  }
}
