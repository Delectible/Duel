import 'dart:async';
import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_server/duel_server.dart' as ref;
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart';
import 'social_fakes.dart';

/// A live online game never goes out of step: whoever leaves, drops out,
/// comes back, or plays from two devices at once, every phone ends up
/// showing what the referee has, the seat is held for whoever's coming
/// back, and the pot is paid once. Four in a Row, Crazy Eights and
/// Hold'em, each with the referee in memory.
void main() {
  late FakeServer srv;
  late Map<String, PartyService> phones;

  Future<void> settle() async {
    for (var i = 0; i < 6; i++) {
      await srv.publish();
      await pumpEventQueue(times: 20);
    }
  }

  PartyService phone(String uid) =>
      phones[uid] = PartyService(srv.player(uid), account: Account()..name = uid, clock: () => srv.now);

  /// A party of [people] (the first is the host) and [bots].
  Future<List<PartyService>> party(List<String> people, {int bots = 0}) async {
    srv = FakeServer(seed: 4);
    phones = {};
    final all = [for (final p in people) phone(p)];
    await settle();
    expect(await all.first.create(), isNull);
    for (final p in all.skip(1)) {
      expect(await p.join(all.first.code!), isNull);
    }
    if (bots > 0) {
      expect(
        await all.first.setBots([
          for (var b = 0; b < bots; b++) PartyBot(name: 'Bot$b', look: Look.cap, difficulty: Difficulty.easy),
        ]),
        isNull,
      );
    }
    await settle();
    return all;
  }

  tearDown(() {
    for (final p in phones.values) {
      p.dispose();
    }
    Away.set(false);
  });

  Future<Doc> serverMatch(PartyService p) async => (await srv.store.get('matches/${p.match!['id']}'))!;
  Future<int?> balance(String uid) async => (await srv.store.get('wallets/$uid'))?['balance'] as int?;

  /// A legal move for whoever's turn it is (what the referee would make).
  Future<Doc> someMove(PartyService p, {int seed = 1}) async {
    final m = await serverMatch(p);
    final secret = (await srv.store.get('secrets/${m['id']}'))!['state']! as Map<String, Object?>;
    return ref.onlineGames[m['game']]!.autoMove(secret, m['turn']! as int, Random(seed));
  }

  /// The phone whose turn it is.
  PartyService toMove(List<PartyService> ps) => ps.firstWhere((p) => p.match!['turn'] == p.seat);

  /// Every phone shows the referee's match.
  Future<void> inStep(Iterable<PartyService> ps) async {
    for (final p in ps) {
      final m = await serverMatch(p);
      expect(p.match!['version'], m['version'], reason: '${p.uid} is in step');
      expect(p.match!['status'], m['status']);
    }
  }

  int movesIn(Doc m) => switch (m['game']) {
    'connect4' => ((m['state']! as Map)['moves']! as List).length,
    _ => '${m['state']}'.length, // grows with every move
  };

  const one = ['connect4', 'crazy8', 'holdem'];

  // --- 1. Someone leaves ------------------------------------------------------

  for (final game in one) {
    test('$game one-on-one: Sam leaves, Luca wins at once; the pot is paid once', () async {
      final [luca, sam] = await party(['luca', 'sam']);
      expect(await luca.start(game, stake: 10), isNull);
      await settle();
      expect([await balance('luca'), await balance('sam')], [90, 90]);
      expect(await sam.forfeit(stake: 10), isNull);
      expect(await sam.forfeit(stake: 10), isNull, reason: 'a second tap does nothing');
      await settle();
      expect(luca.match!['status'], 'over');
      expect((luca.match!['result']! as Map)['winner'], luca.seat);
      expect((luca.match!['result']! as Map)['reason'], 'forfeit');
      await inStep([luca, sam]);
      expect([await balance('luca'), await balance('sam')], [110, 90]);
      expect(await luca.move(const {'column': 0, 'kind': 'fold'}), isNotNull, reason: 'over');
      expect([await balance('luca'), await balance('sam')], [110, 90]);
    });
  }

  for (final game in ['crazy8', 'holdem']) {
    test('$game with a bot: Sam leaves, the game ends, Luca gets his stake back', () async {
      final [luca, sam] = await party(['luca', 'sam'], bots: 1);
      expect(await luca.start(game, stake: 10), isNull);
      await settle();
      expect(await sam.forfeit(stake: 10), isNull);
      await settle();
      expect(luca.match!['status'], 'over');
      expect((luca.match!['result']! as Map)['reason'], 'ended');
      await inStep([luca, sam]);
      expect([await balance('luca'), await balance('sam')], [100, 90]);
    });

    test('$game with three people: Kit leaves, the game pauses for the host; a bot sits in', () async {
      final [luca, sam, kit] = await party(['luca', 'sam', 'kit']);
      expect(await luca.start(game, stake: 10), isNull);
      await settle();
      expect(await kit.forfeit(stake: 10), isNull);
      await settle();
      for (final p in [luca, sam, kit]) {
        expect(p.paused, isNotNull, reason: '${p.uid} sees the pause');
      }
      expect(kit.leftGame, isTrue);
      expect(luca.deciding, isTrue);
      expect(await luca.decide('bot'), isNull);
      await settle();
      expect(luca.paused, isNull);
      expect(luca.standIn(kit.seat), isTrue);
      await inStep([luca, sam, kit]);
      // Kit's phone can't play the seat it gave up (the bot has it).
      expect(await kit.move(await someMove(kit)), isNotNull);
      await inStep([luca, sam, kit]);
      // Kit comes back: the seat is theirs again.
      expect(await kit.rejoin(), isNull);
      await settle();
      expect(kit.inGame, isTrue);
      expect(luca.standIn(kit.seat), isFalse);
      await inStep([luca, sam, kit]);
    });
  }

  // --- 2. A connection drops mid-turn -----------------------------------------

  for (final game in one) {
    for (final secs in [10, 60, 300]) {
      test('$game: Sam drops for $secs s on his turn, comes back in step with his seat held', () async {
        final [luca, sam] = await party(['luca', 'sam']);
        expect(await luca.start(game), isNull);
        await settle();
        if (toMove([luca, sam]) == luca) {
          expect(await luca.move(await someMove(luca)), isNull);
          await settle();
        }
        expect(sam.match!['turn'], sam.seat);

        srv.cut.add('sam');
        // Luca's phone claims each turn that runs out (as the game screen
        // does), and plays his own.
        // (A few moves of his own, then he waits: the game stays live.)
        final until = srv.now.add(Duration(seconds: secs));
        var own = 0;
        while (srv.now.isBefore(until) && luca.match!['status'] == 'live') {
          srv.now = srv.now.add(const Duration(seconds: 5));
          final m = luca.match!;
          if (m['turn'] == luca.seat) {
            if (own++ >= 3) continue;
            expect(await luca.move(await someMove(luca)), isNull);
          } else if (srv.now.millisecondsSinceEpoch > (m['deadline'] as int? ?? 1 << 50)) {
            await luca.claimTimeout();
          }
          await settle();
        }
        final m = await serverMatch(luca);
        expect(m['left'] ?? const [], isEmpty, reason: 'nobody was forfeited');
        if (secs >= 300) {
          expect((m['standIns'] as Map?)?['${sam.seat}'], containsPair('away', isA<int>()));
        }

        // Back, but its listeners say nothing yet (stalled): the watchdog
        // fetches the game within a few seconds and takes the seat back.
        srv.cut.remove('sam');
        srv.stalled.add('sam');
        for (var i = 0; i < 8; i++) {
          srv.now = srv.now.add(const Duration(seconds: 1));
          sam.watchdog();
          await settle();
        }
        srv.stalled.remove('sam');
        await settle();
        await inStep([luca, sam]);
        expect(sam.inGame, isTrue);
        expect(sam.standIn(sam.seat), isFalse, reason: 'the seat is his again');
        expect(sam.trouble, isFalse);
      });
    }
  }

  // --- 3. A move sent during a drop -------------------------------------------

  for (final game in one) {
    test('$game: a move sent while the network is down goes once it is back', () async {
      final [luca, sam] = await party(['luca', 'sam']);
      expect(await luca.start(game), isNull);
      await settle();
      final mover = toMove([luca, sam]);
      final before = movesIn(await serverMatch(luca));
      final v = (await serverMatch(luca))['version'] as int;
      srv.cut.add(mover.uid!);
      final sent = mover.move(await someMove(mover));
      await Future<void>.delayed(const Duration(seconds: 3));
      expect(mover.trouble, isTrue, reason: 'Reconnecting… shows');
      srv.cut.remove(mover.uid!);
      expect(await sent, isNull);
      await settle();
      final after = await serverMatch(luca);
      expect(after['version'], greaterThan(v));
      expect(movesIn(after), greaterThan(before));
      await inStep([luca, sam]);
      expect(mover.trouble, isFalse);
    });

    testWidgets('$game: a move made during a minute-long drop still lands once it is back', (tester) async {
      // On the test clock: every wait is a pump.
      Future<T> run<T>(Future<T> Function() f) async {
        late T result;
        var done = false;
        unawaited(
          f().then((v) {
            result = v;
            done = true;
          }),
        );
        for (var i = 0; i < 500 && !done; i++) {
          await tester.pump(const Duration(milliseconds: 20));
          await srv.publish();
        }
        expect(done, isTrue);
        return result;
      }

      srv = FakeServer(seed: 4);
      phones = {};
      final luca = phone('luca'), sam = phone('sam');
      expect(await run(luca.create), isNull);
      expect(await run(() => sam.join(luca.code!)), isNull);
      expect(await run(() => luca.start(game)), isNull);
      await run(() async => srv.publish());
      final mover = toMove([luca, sam]);
      final v = (await run(() => serverMatch(luca)))['version'] as int;
      final move = await run(() => someMove(mover));
      srv.cut.add(mover.uid!);
      String? error = 'pending';
      unawaited(mover.move(move).then((e) => error = e));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(error, 'pending', reason: 'still trying');
      expect(mover.trouble, isTrue);
      srv.cut.remove(mover.uid!);
      for (var i = 0; i < 100 && error == 'pending'; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await srv.publish();
      }
      expect(error, isNull);
      expect((await run(() => serverMatch(luca)))['version'], greaterThan(v));
      expect(mover.trouble, isFalse);
      for (final p in phones.values) {
        p.dispose();
      }
      phones = {};
    });

    test('$game: a move whose answer was lost is never played twice', () async {
      final [luca, sam] = await party(['luca', 'sam']);
      expect(await luca.start(game), isNull);
      await settle();
      final mover = toMove([luca, sam]);
      final v = (await serverMatch(luca))['version'] as int;
      // Its live documents are stalled too: only the referee knows it landed.
      srv.stalled.add(mover.uid!);
      srv.loseAnswers = 1;
      await mover.move(await someMove(mover));
      srv.stalled.remove(mover.uid!);
      await settle();
      final after = await serverMatch(luca);
      // One move (and, for Four in a Row, nothing else: bots don't play there).
      if (game == 'connect4') expect(((after['state']! as Map)['moves']! as List), hasLength(1));
      expect(after['version'], greaterThan(v));
      await inStep([luca, sam]);
    });

    test('$game: a stale move is refused and the phone catches up', () async {
      final [luca, sam] = await party(['luca', 'sam']);
      expect(await luca.start(game), isNull);
      await settle();
      final mover = toMove([luca, sam]);
      final other = mover == luca ? sam : luca;
      final move = await someMove(mover);
      // The mover's phone hears nothing; its turn runs out and the other
      // phone claims it.
      srv.stalled.add(mover.uid!);
      srv.now = srv.now.add(const Duration(seconds: 50));
      expect(await other.claimTimeout(), isNull);
      expect(await mover.move(move), isNotNull, reason: 'refused: out of date');
      await settle();
      expect(mover.match!['version'], (await serverMatch(luca))['version'], reason: 'fetched');
      srv.stalled.remove(mover.uid!);
      await settle();
      await inStep([luca, sam]);
    });
  }

  // --- 5. Background and back; a listener that stalls ----------------------------

  for (final game in one) {
    test('$game: back from the background, the phone catches up at once', () async {
      final [luca, sam] = await party(['luca', 'sam']);
      expect(await luca.start(game), isNull);
      await settle();
      final mover = toMove([luca, sam]);
      final other = mover == luca ? sam : luca;
      srv.stalled.add(other.uid!);
      Away.set(true);
      expect(await mover.move(await someMove(mover)), isNull);
      await settle();
      Away.set(false); // _awayChanged fetches the match
      await settle();
      expect(other.match!['version'], (await serverMatch(luca))['version']);
      srv.stalled.remove(other.uid!);
    });
  }

  // --- 6. The party moves on while a phone is away -------------------------------

  for (final stalls in [false, true]) {
    test(
      'the game ends and another starts while Sam is offline (listeners ${stalls ? 'stall' : 'resume'})',
      () async {
        final [luca, sam] = await party(['luca', 'sam']);
        expect(await luca.start('connect4'), isNull);
        await settle();
        final first = sam.match!['id'];
        srv.cut.add('sam');
        expect(await luca.endGame(), isNull);
        expect(await luca.start('crazy8'), isNull);
        await settle();
        srv.cut.remove('sam');
        if (stalls) srv.stalled.add('sam');
        for (var i = 0; i < 8; i++) {
          srv.now = srv.now.add(const Duration(seconds: 1));
          sam.watchdog();
          await settle();
        }
        expect(sam.match!['id'], isNot(first));
        expect(sam.match!['game'], 'crazy8');
        expect(sam.inGame, isTrue);
        srv.stalled.remove('sam');
      },
    );
  }

  // --- 4. One player, two devices ---------------------------------------------------

  group('one player on two devices', () {
    late List<Phone> all;
    late Phone a, b;

    Future<void> sync() async {
      for (var i = 0; i < 6; i++) {
        await srv.publish();
        await pumpEventQueue(times: 20);
      }
    }

    /// Luca on a phone ([a]) and a browser ([b]), with [others] in the party.
    Future<List<Phone>> linked(List<String> others) async {
      srv = socialServer();
      phones = {};
      a = Phone(srv, account: Account()..name = 'Luca');
      a.social.start();
      await a.party.signedIn();
      await a.social.hello(force: true);
      final (:code, until: _) = await a.social.linkOut();
      b = Phone(srv, account: Account()..name = 'Guest', label: 'Browser');
      b.social.start();
      await b.party.signedIn();
      expect(await b.social.linkIn(code), isNull);
      await sync();
      final rest = <Phone>[];
      for (final name in others) {
        final p = Phone(srv, account: Account()..name = name);
        p.social.start();
        await p.party.signedIn();
        await p.social.hello(force: true);
        rest.add(p);
      }
      expect(await a.party.create(), isNull);
      for (final p in rest) {
        expect(await p.party.join(a.party.code!), isNull);
      }
      await b.social.hello(force: true);
      await sync();
      expect(b.party.partyId, a.party.partyId);
      all = [a, b, ...rest];
      return rest;
    }

    tearDown(() {
      for (final p in all) {
        p.dispose();
      }
    });

    Future<Doc> someMoveFor(Phone p) async {
      final m = (await srv.store.get('matches/${p.party.match!['id']}'))!;
      final secret = (await srv.store.get('secrets/${m['id']}'))!['state']! as Map<String, Object?>;
      return ref.onlineGames[m['game']]!.autoMove(secret, m['turn']! as int, Random(1));
    }

    Future<void> same(List<Phone> ps) async {
      final m = (await srv.store.get('matches/${ps.first.party.match!['id']}'))!;
      for (final p in ps) {
        expect(p.party.match!['version'], m['version'], reason: '${p.account.name} in step');
      }
    }

    for (final game in one) {
      test('$game: both devices move at once: one lands, the other catches up', () async {
        final [sam] = await linked(['Sam']);
        expect(await a.party.start(game), isNull);
        await sync();
        if (sam.party.match!['turn'] == sam.party.seat) {
          expect(await sam.party.move(await someMoveFor(sam)), isNull);
          await sync();
        }
        final move = await someMoveFor(a);
        final results = await Future.wait([a.party.move(move), b.party.move(move)]);
        expect(results.where((e) => e == null), hasLength(1), reason: 'one lands');
        await sync();
        await same([a, b, sam]);
        expect(a.party.trouble || b.party.trouble, isFalse);
      });

      test('$game: the browser goes quiet while the phone plays: no bot, no forfeit', () async {
        final [sam] = await linked(['Sam']);
        expect(await a.party.start(game), isNull);
        await sync();
        // The browser is in the background and offline.
        b.dispose();
        for (var turn = 0; turn < 6 && a.party.match!['status'] == 'live'; turn++) {
          final who = a.party.match!['turn'] == a.party.seat ? a : sam;
          srv.now = srv.now.add(const Duration(seconds: 20));
          expect(await who.party.move(await someMoveFor(who)), isNull);
          await sync();
        }
        final m = (await srv.store.get('matches/${a.party.match!['id']}'))!;
        expect((m['standIns'] as Map?) ?? const {}, isEmpty);
        expect(m['left'] ?? const [], isEmpty);
        all.remove(b);
      });

      test('$game: the browser leaves: the phone shows "you left" too', () async {
        final [sam, kit] = await linked(['Sam', 'Kit']);
        if (game == 'connect4') {
          // Two seats: Kit sits it out. One-on-one: leaving hands Sam the win.
          expect(await kit.party.leave(), isNull);
          await sync();
        }
        expect(await a.party.start(game), isNull);
        await sync();
        expect(a.party.inGame && b.party.inGame, isTrue);
        expect(await b.party.forfeit(), isNull);
        await sync();
        if (game == 'connect4') {
          expect(a.party.match!['status'], 'over');
          expect((a.party.match!['result']! as Map)['winner'], sam.party.seat);
          return;
        }
        expect(a.party.leftGame, isTrue, reason: 'the phone knows the seat was left');
        expect(a.party.inGame, isFalse);
        // The phone can't keep playing a seat the server has given up.
        final decider = [sam, kit].firstWhere((p) => p.party.deciding);
        expect(await decider.party.decide('bot'), isNull);
        await sync();
        expect(await a.party.move(await someMoveFor(a)), isNotNull);
        // Rejoin from the phone: both devices are back in.
        expect(await a.party.rejoin(), isNull);
        await sync();
        expect(a.party.inGame && b.party.inGame, isTrue);
        await same([a, b, sam, kit]);
      });
    }
  });
}
