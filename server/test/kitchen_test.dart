import 'dart:convert';
import 'dart:math';

import 'package:duel_engine/poker/cash.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel_server/duel_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// The Kitchen Table's house rule online (1.10): no blinds, everyone dealt
/// in free, 5 to play before the flop; apps that don't know it are asked
/// to update.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca');
  late MemoryStore store;
  late Referee ref;
  var now = DateTime.utc(2026, 12, 20, 12);

  setUp(() async {
    store = MemoryStore();
    now = DateTime.utc(2026, 12, 20, 12);
    ref = Referee(store, rng: Random(11), clock: () => now);
    await ref.wallet(luca, carry: 3000);
  });

  test('no blinds: the hand starts with nothing in, everyone facing 5', () async {
    var t = await ref.cashSit(luca, 'kitchen', 1000);
    var saw = 0;
    for (var i = 0; i < 300 && saw < 6; i++) {
      final hand = (t['hand']! as Map).cast<String, Object?>();
      final seats = (hand['seats']! as List).cast<int>();
      final stacks = (hand['stacks']! as List).cast<int>();
      final moves = (hand['moves']! as List).cast<List<Object?>>();
      if (moves.isEmpty && t['turn'] != null) {
        // Luca is the first to act: the hand as the referee dealt it.
        final seed = (await store.get('cashSecrets/kitchen'))!['seed']! as int;
        final g = CashGame(stake: CashStake.kitchen, rng: Random(seed), button: hand['button']! as int);
        for (final (k, s) in seats.indexed) {
          g.sit(s, '', stacks[k]);
        }
        final h = g.startHand();
        expect(h.pot, 0, reason: 'nobody posted a blind');
        expect(h.currentBet, 5);
        expect(g.handSeats[h.toAct!], t['turn']);
        expect(h.toAct, (h.button + 1) % seats.length, reason: 'the first to act sits left of the button');
        expect(h.legalMoves().canCheck, isFalse);
        saw++;
      }
      if (t['turn'] != null) {
        t = await ref.cashMove(luca, 'kitchen', t['version']! as int, {'kind': 'fold'});
      } else {
        now = now.add(const Duration(seconds: 6));
        t = await ref.cashTick(luca, 'kitchen');
      }
    }
    expect(saw, greaterThan(0));
  });

  test('staying in costs 5; a check before the flop is refused', () async {
    var t = await ref.cashSit(luca, 'kitchen', 1000);
    for (var i = 0; i < 300 && t['turn'] == null; i++) {
      now = now.add(const Duration(seconds: 6));
      t = await ref.cashTick(luca, 'kitchen');
    }
    final hand = (t['hand']! as Map).cast<String, Object?>();
    expect(hand['board'], isEmpty);
    await expectLater(
      ref.cashMove(luca, 'kitchen', t['version']! as int, {'kind': 'check'}),
      throwsA(isA<RefereeError>()),
    );
    final seat = t['turn']! as int;
    // The hand as the phones replay it, Luca's call the last thing done.
    Future<int> paid() async {
      final h = (t['hand']! as Map).cast<String, Object?>();
      final seats = (h['seats']! as List).cast<int>(), stacks = (h['stacks']! as List).cast<int>();
      final g = CashGame(
        stake: CashStake.kitchen,
        rng: Random((await store.get('cashSecrets/kitchen'))!['seed']! as int),
        button: h['button']! as int,
      );
      for (final (k, s) in seats.indexed) {
        g.sit(s, '', stacks[k]);
      }
      final hand = g.startHand();
      for (final m in (h['moves']! as List).cast<List<Object?>>()) {
        if (g.handSeats[hand.toAct!] == seat && m[0] == MoveKind.call.index) {
          final at = hand.toAct!;
          hand.apply(const Move.call());
          return hand.players[at].committed;
        }
        hand.apply(switch (MoveKind.values[m[0]! as int]) {
          MoveKind.fold => const Move.fold(),
          MoveKind.check => const Move.check(),
          MoveKind.call => const Move.call(),
          MoveKind.raise => Move.raiseTo(m[1]! as int),
          MoveKind.swap => throw StateError('Hold\'em'),
        });
      }
      return 0;
    }

    final raised = (hand['moves']! as List).cast<List<Object?>>().any((m) => m[0] == 3);
    t = await ref.cashMove(luca, 'kitchen', t['version']! as int, {'kind': 'call'});
    expect(await paid(), raised ? greaterThan(CashStake.kitchen.toPlay) : CashStake.kitchen.toPlay);
  });

  group('over HTTP', () {
    late Handler handler;
    setUp(() async {
      handler = api(ref, const TrustingVerifier());
    });

    Future<(int, Map<String, Object?>)> post(String path, Object body) async {
      final res = await handler(
        Request(
          'POST',
          Uri.parse('http://referee$path'),
          headers: {'authorization': 'Bearer luca'},
          body: jsonEncode(body),
        ),
      );
      return (res.statusCode, (jsonDecode(await res.readAsString()) as Map).cast<String, Object?>());
    }

    test('an app without the rule is asked to update, at the Kitchen Table only', () async {
      final (status, body) = await post('/v1/cash/kitchen/sit', {'buyIn': 1000, 'name': 'Luca'});
      expect(status, 426);
      expect(body['error'], contains('update Duel'));
      expect(body['update'], true);
      expect(await store.get('wallets/luca').then((w) => w!['balance']), 3000, reason: 'nothing taken');
      final (ok, table) = await post('/v1/cash/kitchen/sit', {
        'buyIn': 1000,
        'name': 'Luca',
        'rules': cashRules,
      });
      expect(ok, 200);
      expect((table['seats']! as List).any((s) => (s as Map?)?['id'] == 'luca'), isTrue);
    });

    test('seated from an old app: its check-ins and moves are refused, so it is stood up in time', () async {
      await ref.cashSit(luca, 'kitchen', 1000, checksIn: true);
      final (tick, _) = await post('/v1/cash/kitchen/tick', {'here': true});
      expect(tick, 426);
      final (newTick, _) = await post('/v1/cash/kitchen/tick', {'here': true, 'rules': cashRules});
      expect(newTick, 200);
      final (move, _) = await post('/v1/cash/kitchen/move', {
        'version': 0,
        'move': {'kind': 'fold'},
      });
      expect(move, 426);
    });

    test('the other tables never ask', () async {
      await ref.wallet(luca, delta: 20000, id: 'x');
      final (status, _) = await post('/v1/cash/backRoom/sit', {'buyIn': 2500, 'name': 'Luca'});
      expect(status, 200);
    });
  });
}
