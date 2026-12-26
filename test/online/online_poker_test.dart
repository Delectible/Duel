import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/games/poker/ui/table_view.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel_server/duel_server.dart' as server;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// Texas Hold'em online: Luca's phone on screen, Sam's driven by its party
/// service, two bots run by the referee (in memory).
void main() {
  for (final MapEntry(key: phone, value: size) in phones.entries) {
    if (phone.startsWith('pixel')) continue;
    testWidgets('online poker on $phone: bots in the party, hands replayed to match the server', (
      tester,
    ) async {
      usePhone(tester, size);
      final srv = FakeServer(seed: 5);
      final account = Account()..name = 'Luca';
      final party = PartyService(srv.player('luca'), account: account);
      final sam = PartyService(srv.player('sam'), account: Account()..name = 'Sam');
      final setup = PlaySetup(party: party);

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
        for (var i = 0; i < 200 && !done; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(done, isTrue);
        return result;
      }

      await tester.pumpWidget(DuelApp(account: account, setup: setup, party: party));
      await wait();
      await tester.tap(find.text('Friend'));
      await wait();
      await tester.tap(find.textContaining('Party ·'));
      await wait();
      await tester.scrollUntilVisible(
        find.byKey(const Key('create party')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('create party')));
      await wait();
      expect(await run(() => sam.join(party.code!)), isNull);
      await wait();

      // The host adds two bots and makes one Hard.
      for (var i = 0; i < 2; i++) {
        await tester.ensureVisible(find.byKey(const Key('add bot')));
        await tester.tap(find.byKey(const Key('add bot')));
        await wait(600);
      }
      expect(party.bots, hasLength(2));
      expect(sam.bots, hasLength(2), reason: 'Sam sees them too');
      await tester.ensureVisible(find.byKey(const Key('bot 1 difficulty')));
      await tester.tap(find.byKey(const Key('bot 1 difficulty')));
      await wait(600);
      await tester.tap(find.byKey(const Key('level hard')));
      await wait(600);
      expect(party.bots.map((b) => b.difficulty), [Difficulty.normal, Difficulty.hard]);
      await shot(tester, 'online_bots_$phone');

      // Four in a Row doesn't fit four; Hold'em does. Host starts it.
      await tester.ensureVisible(find.byKey(const Key('pick game')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('pick game')));
      await wait(600);
      await openFromHome(tester, 'holdem', '', () => wait(600));
      await tester.tap(find.byKey(const Key('play')));
      await wait(1500);
      expect(find.byType(TableView), findsOneWidget);
      expect(sam.playing, isTrue);

      final table = tester.widget<TableView>(find.byType(TableView)).c;
      expect(table.personas.first.name, 'Luca');
      expect(table.personas.map((p) => p.name), containsAll(['Sam', ...party.bots.map((b) => b.name)]));

      /// The server's table, replayed from its secret state.
      server.PokerTable truth() {
        final id = party.match!['id'];
        return server.PokerGame.replay(
          ((srv.store.docs['secrets/$id']!['state']! as Map).cast<String, Object?>()),
        );
      }

      // Play a few hands: Luca taps Check / Call, Sam calls (or checks).
      var shotTaken = false, reading = false;
      var held = 0;
      for (var step = 0; step < 400 && table.handNumber < 4 && party.playing; step++) {
        await wait(400);
        reading |= find.textContaining('Sam may still be reading the last hand').evaluate().isNotEmpty;
        if (!shotTaken && table.yourTurn) {
          await shot(tester, 'online_poker_$phone');
          shotTaken = true;
        }
        if (find.byKey(const Key('next hand')).evaluate().isNotEmpty) {
          await tester.tap(find.byKey(const Key('next hand')));
          continue;
        }
        if (table.yourTurn && find.byKey(const Key('call')).evaluate().isNotEmpty) {
          await tester.tap(find.byKey(const Key('call')));
          continue;
        }
        final m = sam.match!;
        if (m['status'] == 'live' && m['turn'] == sam.seat) {
          // Sam takes a moment over a new hand, as people do.
          final dealt = ((m['state']! as Map)['hands']! as List).length;
          if (dealt > 1 && !reading && held++ < 60) continue;
          final e = await run(() => sam.move({'kind': 'call'}));
          if (e != null) await run(() => sam.move({'kind': 'check'}));
        }
      }
      expect(table.handNumber, greaterThanOrEqualTo(2), reason: 'hands went by');
      if (phone == 'small') expect(reading, isTrue, reason: 'why the new hand waits');
      // Between hands, every stack here is the server's.
      final t = truth();
      final me = party.seat;
      final n = table.personas.length;
      if (table.hand == null || table.hand!.street == Street.preflop) {
        for (var local = 0; local < n; local++) {
          final s = (local + me) % n;
          expect(
            table.game.players[local].stack + (table.handPlayer(local)?.committed ?? 0),
            t.game.players[s].stack + (t.hand.players.where((p) => p.seat == s).firstOrNull?.committed ?? 0),
            reason: 'seat $local',
          );
        }
      }
      expect(table.hand?.players[table.handIndex(0) ?? 0].hole.first, isNot(const Object()));
      expect(tester.takeException(), isNull);

      // Luca leaves: Sam is the only person left with the bots, so the game
      // ends (Sam's stake back); Luca's back home in the party.
      await tester.tap(find.byTooltip('Leave table'));
      await wait();
      await tester.tap(find.byKey(const Key('leave')));
      await wait(800);
      expect(find.byType(TableView), findsNothing);
      expect(sam.match!['status'], 'over');
      expect(sam.match!['result'], containsPair('reason', 'ended'));
      expect((sam.match!['result'] as Map)['left'], [party.seat]);
      await tester.pumpWidget(const SizedBox());
    }, timeout: const Timeout(Duration(minutes: 3)));
  }

  for (final phone in ['small', 'pixel9pro_land']) {
    testWidgets(
      'online five-card draw on $phone: picked in the preview, swapped on screen, the hand the referee has',
      (tester) async {
        usePhone(tester, phones[phone]!);
        final srv = FakeServer(seed: 5);
        final account = Account()..name = 'Luca';
        final party = PartyService(srv.player('luca'), account: account);
        final sam = PartyService(srv.player('sam'), account: Account()..name = 'Sam');
        final setup = PlaySetup(party: party)..mode = PlayMode.friends;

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

        await tester.pumpWidget(DuelApp(account: account, setup: setup, party: party));
        await wait();
        await run(party.create);
        await run(() => sam.join(party.code!));
        await run(
          () => party.setBots(const [PartyBot(name: 'Pip', look: Look.cap, difficulty: Difficulty.easy)]),
        );
        await wait(600);
        // The lounge's switch: picked once, for everything.
        account.poker = PokerVariant.draw;
        await openFromHome(tester, 'holdem', '', () => wait(600));
        expect(find.byKey(const Key('choice 1')), findsNothing);
        await wait(600);
        expect(find.textContaining('ive-card draw'), findsWidgets);
        await shot(tester, 'draw_preview_$phone');
        await tester.tap(find.byKey(const Key('play')));
        await wait(1500);
        expect(party.match!['options'], {'game': 'draw'});
        final table = tester.widget<TableView>(find.byType(TableView)).c;
        expect(table.isDraw, isTrue);

        server.PokerTable truth() => server.PokerGame.replay(
          ((srv.store.docs['secrets/${party.match!['id']}']!['state']! as Map).cast<String, Object?>()),
        );

        var swaps = 0, checked = 0;
        for (var step = 0; step < 900 && swaps < 3 && party.playing; step++) {
          await wait(400);
          if (find.byKey(const Key('next hand')).evaluate().isNotEmpty) {
            await tester.tap(find.byKey(const Key('next hand')));
            continue;
          }
          if (table.yourSwap) {
            await wait(1200);
            await tester.tap(find.byKey(const Key('swap card 3')));
            await wait(200);
            await tester.tap(find.byKey(const Key('swap card 4')));
            await wait(400);
            if (swaps == 0) await shot(tester, 'online_draw_$phone');
            await tester.tap(find.byKey(const Key('swap')));
            swaps++;
            await wait(1200);
            // The new cards came, and they're the referee's.
            final t = truth();
            if (t.hand.players.length == table.hand!.players.length &&
                !(table.handPlayer(0)?.folded ?? true)) {
              final mine = t.hand.players[t.seats.indexOf(party.seat)];
              if (mine.swapped == 2) {
                expect([for (final x in table.handPlayer(0)!.hole) '$x'], [for (final x in mine.hole) '$x']);
                checked++;
              }
            }
            continue;
          }
          if (table.yourTurn && find.byKey(const Key('call')).evaluate().isNotEmpty) {
            await tester.tap(find.byKey(const Key('call')));
            continue;
          }
          final m = sam.match!;
          if (m['status'] == 'live' && m['turn'] == sam.seat) {
            if (await run(() => sam.move({'kind': 'swap', 'amount': 5})) == null) continue;
            if (await run(() => sam.move({'kind': 'call'})) != null) {
              await run(() => sam.move({'kind': 'check'}));
            }
          }
        }
        expect(swaps, 3);
        expect(checked, greaterThan(0));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );
  }

  testWidgets('both people bust: the bots are placed, a full lineup on the card', (tester) async {
    usePhone(tester, phones['small']!);
    // The same deal as the referee's test (seed 5): the people go out first.
    final srv = FakeServer(seed: 5);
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
    await run(
      () => party.setBots(const [
        PartyBot(name: 'Pip', look: Look.cap, difficulty: Difficulty.easy),
        PartyBot(name: 'Finn', look: Look.fin, difficulty: Difficulty.hard),
      ]),
    );
    await run(() => party.start('holdem', stake: 10));
    await wait(1500);
    final table = tester.widget<TableView>(find.byType(TableView)).c;

    // Both shove whenever they can (as in the referee's test).
    for (var step = 0; step < 3000 && party.match!['status'] == 'live'; step++) {
      await wait(400);
      if (find.byKey(const Key('next hand')).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const Key('next hand')));
        continue;
      }
      if (table.yourTurn) {
        final legal = table.hand!.legalMoves();
        table.act(
          legal.canRaise
              ? Move.raiseTo(legal.maxRaiseTo)
              : legal.canCheck
              ? const Move.check()
              : const Move.call(),
        );
        continue;
      }
      final m = sam.match!;
      if (m['status'] == 'live' && m['turn'] == sam.seat) {
        Future<String?> go(String kind) => sam.move({'kind': kind, 'amount': 100000});
        if (await run(() => go('raise')) != null && await run(() => go('call')) != null) {
          await run(() => go('check'));
        }
      }
    }
    expect(party.match!['status'], 'over');
    expect((party.match!['state']! as Map)['simulated'], isTrue);
    for (var i = 0; i < 60 && find.byKey(const Key('lineup')).evaluate().isEmpty; i++) {
      await wait(500);
      if (find.byKey(const Key('next hand')).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const Key('next hand')));
      }
    }
    expect(find.byKey(const Key('lineup')), findsOneWidget);
    for (final place in ['1st', '2nd', '3rd', '4th']) {
      expect(
        find.descendant(of: find.byKey(const Key('lineup')), matching: find.text(place)),
        findsOneWidget,
      );
    }
    expect(find.textContaining('placed by their chances'), findsOneWidget);
    expect(find.text('Rematch'), findsOneWidget);
    await shot(tester, 'online_poker_lineup');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  }, timeout: const Timeout(Duration(minutes: 5)));

  testWidgets('Sam shows their cards after a hand: Luca sees them, long enough to look', (tester) async {
    usePhone(tester, phones['small']!);
    final srv = FakeServer(seed: 9);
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
    await run(
      () => party.setBots(const [
        PartyBot(name: 'Pip', look: Look.cap, difficulty: Difficulty.easy),
        PartyBot(name: 'Finn', look: Look.fin, difficulty: Difficulty.easy),
      ]),
    );
    await run(() => party.start('holdem'));
    await wait(1500);
    final table = tester.widget<TableView>(find.byType(TableView)).c;
    final n = table.personas.length;
    final samLocal = (sam.seat - party.seat) % n;

    server.PokerTable truth() {
      final id = party.match!['id'];
      return server.PokerGame.replay(
        ((srv.store.docs['secrets/$id']!['state']! as Map).cast<String, Object?>()),
      );
    }

    // Luca folds; Sam bets. Each hand everyone folds to Sam, Sam shows.
    final showed = <int>{};
    DateTime? seenAt;
    var seenFor = Duration.zero;
    var clock = Duration.zero;
    for (var step = 0; step < 3000 && party.match!['status'] == 'live' && seenFor.inSeconds < 3; step++) {
      await wait(200);
      clock += const Duration(milliseconds: 200);
      // A hand Sam showed (not a showdown, where everyone's turned up).
      if (showed.contains(table.game.handsPlayed) &&
          table.revealed.contains(samLocal) &&
          table.phase.name == 'payout') {
        seenAt ??= DateTime.utc(0).add(clock);
        seenFor = DateTime.utc(0).add(clock).difference(seenAt);
        continue;
      }
      seenAt = null;
      final t = truth();
      for (final (k, allowed) in t.canShow.indexed) {
        // Everyone folded to Sam (the case where the table used to move on).
        final shown = (t.history[k]['shown'] as Map?) ?? const {};
        if (allowed.contains(sam.seat) && shown.isEmpty && showed.add(k)) {
          await run(() => sam.move({'kind': 'show', 'hand': k}));
        }
      }
      if (table.yourTurn) {
        final legal = table.hand!.legalMoves();
        table.act(legal.canCheck ? const Move.check() : const Move.fold());
        continue;
      }
      final m = sam.match!;
      if (m['status'] == 'live' && m['turn'] == sam.seat) {
        Future<String?> go(String kind) => sam.move({'kind': kind, 'amount': 600});
        if (await run(() => go('raise')) != null && await run(() => go('call')) != null) {
          await run(() => go('check'));
        }
      }
    }
    expect(showed, isNotEmpty, reason: 'Sam had something to show');
    expect(seenFor.inSeconds, greaterThanOrEqualTo(3), reason: "Sam's cards up on Luca's table for a while");
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  }, timeout: const Timeout(Duration(minutes: 5)));

  testWidgets('back after a while: the table is at the current hand, not replaying the ones missed', (
    tester,
  ) async {
    usePhone(tester, phones['small']!);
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
    await run(
      () => party.setBots(const [
        PartyBot(name: 'Pip', look: Look.cap, difficulty: Difficulty.easy),
        PartyBot(name: 'Finn', look: Look.fin, difficulty: Difficulty.easy),
      ]),
    );
    await run(() => party.start('holdem'));
    await wait(1500);
    int serverHands() => ((party.match!['state']! as Map)['hands']! as List).length;

    // Luca's phone goes in a pocket; the others play six hands.
    Away.set(true);
    final from = serverHands();
    for (var step = 0; step < 600 && serverHands() < from + 6; step++) {
      await wait(200);
      final m = sam.match!;
      if (m['status'] != 'live') break;
      if (m['turn'] == sam.seat) {
        if (await run(() => sam.move({'kind': 'check'})) != null) await run(() => sam.move({'kind': 'fold'}));
      } else if (m['turn'] == party.seat) {
        // Luca folds (no bot standing in, which would rebuild the table).
        if (await run(() => party.move({'kind': 'check'})) != null) {
          await run(() => party.move({'kind': 'fold'}));
        }
      }
    }
    expect(serverHands(), greaterThanOrEqualTo(from + 6));
    final left = tester.widget<TableView>(find.byType(TableView)).c;
    expect(left.game.handsPlayed, lessThan(serverHands() - 2), reason: 'nothing played on while away');

    // Back: a moment later this phone is on the hand being played.
    Away.set(false);
    await wait(1000);
    final table = tester.widget<TableView>(find.byType(TableView)).c;
    expect(table.game.handsPlayed, serverHands() - 1);
    // A fresh table from the server's state, not the missed hands played
    // through one by one.
    expect(identical(table, left), isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  }, timeout: const Timeout(Duration(minutes: 5)));
}
