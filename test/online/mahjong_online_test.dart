import 'dart:async';
import 'dart:math';

import 'package:duel/core/recap/recap_view.dart';
import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/mahjong/ui/mahjong_controller.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:duel_engine/mahjong/mahjong_bot.dart';
import 'package:duel_server/duel_server.dart' as server;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../mahjong/mahjong_screen_test.dart' show controllerOf;
import '../screens.dart';
import 'fake_server.dart';

/// Mahjong with the party: Luca plays on the phone, Sam's moves are made on
/// the server, and bots fill the other two seats. The phone keeps up to the
/// end with nobody else's tiles, and always says who it's waiting for.
void main() {
  for (final (name, phone, hands, skip, away) in [
    ('upright, one hand', 'pixel9pro', 1, false, false),
    ('on its side, skipping the passes, four hands', 'pixel9pro_land', 4, true, false),
    ('a table rebuilt over and over', 'small', 1, false, true),
  ]) {
    testWidgets(timeout: const Timeout(Duration(seconds: 240)), 'mahjong online: $name', (tester) async {
      usePhone(tester, phones[phone]!);
      final srv = FakeServer(seed: 5);
      final account = Account()
        ..name = 'Luca'
        ..tipShown('mahjong.intro');
      if (skip) account.saveToolState('mahjong', const MjOptions(start: MjStart.skip).toJson());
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
      expect(await run(() => party.start('mahjong', options: {'hands': hands})), isNull);
      await wait(2500);
      final id = party.match!['id']! as String;
      final rng = Random(1);
      final helper = MahjongBot(difficulty: Difficulty.normal, rng: rng);
      const mahjong = server.MahjongOnline();
      final said = <String>{};
      var discards = 0, calls = 0, passes = 0, resets = 0;

      Future<server.Doc> match() async => run(() => srv.store.get('matches/$id').then((m) => m!));

      /// Sam's move if the table wants one; false if it doesn't.
      Future<bool> samMoves() async {
        final m = await match();
        if (m['status'] != 'live') return false;
        final state = ((await run(() => srv.store.get('secrets/$id')))!['state']! as Map)
            .cast<String, Object?>();
        final g = server.MahjongOnline.replay(state);
        final seat = (m['seats']! as List).indexOf('sam');
        final wanted = switch (g.phase) {
          MjPhase.turn => g.turn == seat,
          MjPhase.claims =>
            (state['ask']! as List).contains(seat) && !(state['pend']! as Map).containsKey('$seat'),
          _ => ((m['state']! as Map)['waiting']! as List).contains(seat),
        };
        if (!wanted) return false;
        // (Between hands Sam reads the scores until you've tapped, so the
        // table has someone to name.)
        if (g.phase == MjPhase.handOver && ((m['state']! as Map)['waiting']! as List).length > 1) {
          return false;
        }
        final move = mahjong.botMove(state, seat, const {'difficulty': 'normal'}, rng);
        return run(
          () => srv.referee
              .move(const server.Player(uid: 'sam', name: 'Sam'), id, 0, {
                ...move,
                'at': (state['log']! as List).length,
              })
              .then((_) => true, onError: (Object _) => false),
        );
      }

      Future<void> tapTile(int tile) async {
        final c = controllerOf(tester);
        c.tapTile(c.rack.firstWhere((r) => r.tile == tile && !c.picked.contains(r.id)).id);
        await tester.pump();
      }

      for (var step = 0; step < 6000 && (await match())['status'] == 'live'; step++) {
        final c = controllerOf(tester);
        said.add(c.commentary());
        // Nobody else's tiles, ever (but a winner's).
        for (var p = 1; p < 4; p++) {
          if (c.game.lastResult?.winner == p && !c.game.passingPhase && c.game.phase != MjPhase.turn) {
            continue;
          }
          expect(c.game.concealed[p].every((t) => t == mjHidden), isTrue);
        }
        if (away && step % 40 == 39) {
          // A table built again from the referee's (back from the
          // background): it picks up where it was.
          resets++;
          final before = c;
          c.link!.onReset!();
          await wait(900);
          expect(identical(before, controllerOf(tester)), isFalse);
          continue;
        }
        if (on('skip') && skip) {
          await tester.tap(find.byKey(const Key('skip')).last);
          await wait(200);
          continue;
        }
        if (c.picking) {
          if (c.game.phase == MjPhase.passing) {
            passes++;
            for (final t in helper.passTiles(c.game, 0)) {
              await tapTile(t);
            }
            if (passes == 1) await shot(tester, 'online_mahjong_pass_$phone');
          } else {
            for (final t in helper.courtesyTiles(c.game, 0)) {
              await tapTile(t);
            }
          }
          expect(on('pass'), isTrue);
          await tester.tap(find.byKey(const Key('pass')));
          await wait(500);
          // Sam's still picking: that's who it says.
          if (c.sent && c.waitingNames.isNotEmpty) {
            expect(c.commentary(), contains('Waiting for Sam'));
            if (passes == 1) {
              await tester.pump(const Duration(milliseconds: 400));
              await shot(tester, 'online_mahjong_waiting_$phone');
            }
          }
          continue;
        }
        if (on('go on')) {
          await tester.tap(find.byKey(const Key('go on')));
          await wait();
          continue;
        }
        if (on('courtesy 2')) {
          await tester.tap(find.byKey(const Key('courtesy 2')));
          await wait();
          continue;
        }
        if (c.stage == MjStage.calling) {
          final key = c.calls.first.mahjong ? 'mahjong' : 'call ${c.calls.first.size}';
          if (calls++ == 0) await shot(tester, 'online_mahjong_call_$phone');
          await tester.tap(find.byKey(Key(calls % 3 == 0 ? 'let go' : key)));
          await wait();
          continue;
        }
        if (c.yourTurn) {
          discards++;
          final m = helper.turn(c.game, 0);
          switch (m['k']) {
            case 'w':
              await tester.tap(find.byKey(const Key('mahjong')));
            case 'j':
              await tester.tap(find.byKey(const Key('swap')));
            default:
              await tapTile(m['t']! as int);
              if (discards == 3) await shot(tester, 'online_mahjong_turn_$phone');
              await tester.tap(find.byKey(const Key('discard')));
          }
          await wait(200);
          continue;
        }
        if (on('next hand') && !c.game.isOver) {
          await tester.tap(find.byKey(const Key('next hand')));
          await wait();
          expect(find.textContaining('Waiting for Sam'), findsWidgets);
          await shot(tester, 'online_mahjong_next_$phone');
        }
        await samMoves();
        await wait(400);
        expect(tester.takeException(), isNull);
      }
      for (var i = 0; i < 60 && !on('next hand'); i++) {
        await wait(1000);
      }
      final c = controllerOf(tester);
      final state = ((await run(() => srv.store.get('secrets/$id')))!['state']! as Map)
          .cast<String, Object?>();
      final g = server.MahjongOnline.replay(state);
      expect(
        c.game.isOver,
        isTrue,
        reason:
            '${c.stage} ${c.game.phase} turn ${c.game.turn} sent ${c.sent} log ${(party.match!['state']! as Map)['log']}'
            ' ${party.match!['status']} moves ${c.game.moves.length} ${c.commentary()} mine ${party.mine}',
      );
      final me = (party.match!['seats']! as List).indexOf('luca');
      expect(c.game.scores, [for (var p = 0; p < 4; p++) g.scores[(p + me) % 4]]);
      await tester.tap(find.byKey(const Key('next hand')));
      await tester.pump(const Duration(seconds: 3));
      await shot(tester, 'online_mahjong_over_$phone');
      final recap = tester.widget<RecordGame>(find.byType(RecordGame).first).recap!;
      expect(recap.online, isTrue);
      expect(recap.difficulty, isNull, reason: 'people have no level');
      expect(recap.players.where((p) => p.bot && p.level == null), isEmpty, reason: 'its bots do');
      expect(find.text('Back to party'), findsWidgets);
      expect(tester.takeException(), isNull);
      if (away) expect(resets, greaterThan(1));
      // ignore: avoid_print
      print('$name: $passes passes, $discards discards, $calls calls, $resets rebuilds\n${said.join('\n')}');
    });
  }
}
