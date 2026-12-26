import 'dart:math';

import 'package:duel_engine/poker/cash.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// Five-card draw at the shared cash tables (1.17): the same four stakes
/// again, the swap in the middle, new cards for their owner only.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca'), sam = Player(uid: 'sam', name: 'Sam');
  late MemoryStore store;
  late Referee ref;
  late DateTime now;

  Future<void> open(int seed) async {
    store = MemoryStore();
    now = DateTime.utc(2026, 12, 26, 12);
    ref = Referee(store, rng: Random(seed), clock: () => now);
    for (final p in [luca, sam]) {
      await ref.wallet(p, carry: 10000);
    }
  }

  test('the lobby: each poker its own four; an app that does not ask sees Hold’em', () async {
    await open(1);
    final old = await ref.cashLobby(luca);
    expect(
      [for (final t in old['tables']! as List) (t as Map)['stake']],
      ['kitchen', 'backRoom', 'highRollers', 'penthouse'],
    );
    final draw = await ref.cashLobby(luca, game: PokerVariant.draw);
    expect(
      [for (final t in draw['tables']! as List) (t as Map)['stake']],
      ['drawKitchen', 'drawBackRoom', 'drawHighRollers', 'drawPenthouse'],
    );
    // Sat at one: the other game's lobby says so.
    await ref.cashSit(luca, 'drawBackRoom', 5000);
    expect((await ref.cashLobby(luca, game: PokerVariant.draw))['mine'], 'drawBackRoom');
    final other = await ref.cashLobby(luca);
    expect(other['mine'], isNull);
    expect((other['elsewhere']! as Map)['name'], 'the five-card Back Room');
    // An app from before these tables is asked to update.
    await expectLater(
      ref.cashSit(sam, 'drawKitchen', 500, rules: 1),
      throwsA(isA<RefereeError>().having((e) => e.status, 'status', 426)),
    );
    await ref.cashSit(sam, 'kitchen', 500, rules: 1);
  });

  for (final stake in [CashStake.drawKitchen, CashStake.drawBackRoom]) {
    test('${stake.name}: hands with a swap, played through by two people', () async {
      var swaps = 0, shown = 0, over = 0;
      for (var seed = 1; seed <= 6; seed++) {
        await open(seed);
        final id = stake.name;
        await ref.cashSit(luca, id, stake.maxBuyIn);
        var t = await ref.cashSit(sam, id, stake.maxBuyIn);
        final rng = Random(seed);
        int? last;
        for (var i = 0; i < 250; i++) {
          final hand = (t['hand'] as Map?)?.cast<String, Object?>();
          if (hand != null) {
            expect(hand['board'], isEmpty, reason: 'nothing is shared');
            if (hand['won'] == null) {
              expect(hand['shown'], isNull);
            } else if (hand['no'] != last) {
              last = hand['no'] as int?;
              over++;
              final up = (hand['shown'] as Map?) ?? const {};
              if (up.isNotEmpty) shown++;
              for (final cards in up.values) {
                expect(cards, hasLength(5));
              }
            }
          }
          final turn = t['turn'] as int?;
          if (turn == null) {
            now = now.add(const Duration(seconds: 6));
            t = await ref.cashTick(luca, id, here: true);
            await ref.cashTick(sam, id, here: true);
            t = (await store.get('cash/$id'))!;
            continue;
          }
          final uid = ((t['seats']! as List)[turn] as Map)['id'];
          final p = uid == 'luca' ? luca : sam;
          final v = t['version']! as int;
          final mine = (await store.get('cash/$id/hands/${p.uid}'))!;
          expect(mine['no'], hand!['no']);
          expect(mine['cards'], hasLength(5));
          // The second round comes with the cards after the swap.
          try {
            final swapped = await ref.cashMove(p, id, v, {'kind': 'swap', 'amount': 1 + rng.nextInt(31)});
            t = swapped;
            swaps++;
            final after = (await store.get('cash/$id/hands/${p.uid}'))!;
            expect(after['drawn'], hasLength(5));
            expect(after['drawn'], isNot(after['cards']));
            expect(after['cards'], mine['cards']);
            // The new cards aren't in what everyone reads.
            if ((t['hand']! as Map)['won'] == null) expect('$t', isNot(contains('drawn')));
            continue;
          } on RefereeError catch (e) {
            expect(e.status, 400, reason: 'only not the time to swap');
          }
          final (kind, amount) = switch (rng.nextInt(8)) {
            0 => ('fold', 0),
            1 => ('raise', stake.bigBlind * (2 + rng.nextInt(6))),
            _ => ('call', 0),
          };
          try {
            t = await ref.cashMove(p, id, v, {'kind': kind, 'amount': amount});
          } on RefereeError {
            t = await ref.cashMove(p, id, v, {'kind': 'call'});
          }
          now = now.add(const Duration(seconds: 2));
        }
      }
      expect(over, greaterThan(20));
      expect(swaps, greaterThan(10));
      expect(shown, greaterThan(5));
    });
  }

  test('gone, leaving or out of time at the swap: the hand is let go, never stuck', () async {
    var seen = 0;
    for (var seed = 1; seed <= 40 && seen < 6; seed++) {
      await open(seed);
      var t = await ref.cashSit(luca, 'drawKitchen', 1000);
      for (var i = 0; i < 30; i++) {
        if (t['turn'] == null) {
          now = now.add(const Duration(seconds: 6));
          t = await ref.cashTick(luca, 'drawKitchen', here: true);
          continue;
        }
        // In for the price, then their swap comes.
        final moves = ((t['hand']! as Map)['moves']! as List).cast<List<Object?>>();
        final atSwap = moves.any((m) => m[0] == MoveKind.swap.index);
        if (atSwap) {
          seen++;
          switch (seen % 3) {
            case 0:
              await ref.cashLeave(luca, 'drawKitchen');
            case 1:
              await ref.cashSitOut(luca, 'drawKitchen', true);
            default:
              now = now.add(const Duration(minutes: 1));
              await ref.cashTick(luca, 'drawKitchen');
          }
          final after = (await store.get('cash/drawKitchen'))!;
          expect(after['version'], greaterThan(t['version']! as int));
          break;
        }
        t = await ref.cashMove(luca, 'drawKitchen', t['version']! as int, {'kind': 'call'});
      }
    }
    expect(seen, greaterThan(3));
  });
}
