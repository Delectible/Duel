import 'dart:math';

import 'package:duel_engine/blackjack/blackjack.dart';
import 'package:duel_engine/blackjack/showdown.dart';
import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// Blackjack Showdown with the party: bets in together (hidden until all
/// are in), seats play in turn, timeouts bet the least or stand, leaving
/// mid-game, the pot to whoever has the most chips (a tie shares it).
void main() {
  const v = '1.8.2';
  const luca = Player(uid: 'luca', name: 'Luca', version: v),
      sam = Player(uid: 'sam', name: 'Sam', version: v),
      kim = Player(uid: 'kim', name: 'Kim', version: v);
  const bot = {'name': 'Pip', 'look': 'cap', 'difficulty': 'normal'};
  final people = {'luca': luca, 'sam': sam, 'kim': kim};

  var now = DateTime(2026);
  Future<(Referee, String)> party(List<Player> who, {List<Map<String, Object?>> bots = const []}) async {
    now = DateTime(2026);
    final ref = Referee(MemoryStore(), rng: Random(5), clock: () => now);
    final p = await ref.createParty(who.first);
    for (final x in who) {
      await ref.wallet(x, carry: 1000);
    }
    for (final x in who.skip(1)) {
      await ref.joinParty(x, p['code']! as String);
    }
    if (bots.isNotEmpty) await ref.setBots(who.first, p['id']! as String, bots);
    return (ref, p['id']! as String);
  }

  Player at(Map<String, Object?> m, int seat) => people[(m['seats']! as List)[seat]]!;
  Future<int> balance(Referee ref, String uid) async =>
      (await ref.store.get('wallets/$uid'))!['balance']! as int;

  /// Plays on until the game's over: people bet the least (on any version)
  /// and play as a Normal bot would.
  Future<Map<String, Object?>> playOut(Referee ref, Map<String, Object?> m) async {
    final mid = m['id']! as String;
    final rng = Random(9);
    for (var i = 0; i < 2000 && m['status'] == 'live'; i++) {
      final state = m['state']! as Map;
      if (state['phase'] == 'betting') {
        final chips = (state['chips']! as List).cast<int>();
        final ready = (state['ready']! as List).cast<int>();
        final bots = m['bots']! as List;
        for (var s = 0; s < chips.length && m['status'] == 'live'; s++) {
          if (bots[s] != null || ready.contains(s) || chips[s] == 0) continue;
          if (((m['left'] as List?) ?? const []).contains(s)) continue;
          m = await ref.move(at(m, s), mid, 0, {'k': 'bet', 'amount': min(25, chips[s])});
          if ((m['state']! as Map)['phase'] != 'betting') break;
        }
        continue;
      }
      final turn = m['turn']! as int;
      final secret = (await ref.store.get('secrets/$mid'))!['state']! as Map<String, Object?>;
      final move = onlineGames['blackjack']!.botMove(secret, turn, bot, rng);
      m = await ref.move(at(m, turn), mid, m['version']! as int, move);
    }
    return m;
  }

  test('a full game: two people and a bot, bets hidden, the pot to the most chips', () async {
    final (ref, id) = await party([luca, sam], bots: [bot]);
    var m = await ref.startMatch(luca, id, 'blackjack', stake: 100, options: const {'rounds': 5});
    final mid = m['id']! as String;
    expect(await balance(ref, 'luca'), 900);
    var state = m['state']! as Map;
    expect(state.containsKey('seed'), isFalse);
    expect(state['rounds'], 5);
    expect(state['phase'], 'betting');
    expect(state['chips'], [1000, 1000, 1000]);
    // The bot has bet; nobody sees what.
    expect(state['ready'], hasLength(1));
    expect(state['cur'], isNull);
    final seats = (m['seats']! as List).cast<String>();
    final l = seats.indexOf('luca'), s = seats.indexOf('sam');
    // Sam bets on an old version; too much and twice are refused.
    await expectLater(ref.move(sam, mid, 0, {'k': 'bet', 'amount': 5000}), throwsA(isA<RefereeError>()));
    m = await ref.move(sam, mid, 0, {'k': 'bet', 'amount': 50});
    expect((await ref.store.get('matches/$mid/hands/sam'))!['bet'], 50);
    await expectLater(ref.move(sam, mid, 0, {'k': 'bet', 'amount': 60}), throwsA(isA<RefereeError>()));
    state = m['state']! as Map;
    expect(state['ready'], containsAll([s]));
    expect(state['cur'], isNull);
    // Luca's clock runs out: the least goes in for him, and the cards out.
    expect(m['turn'], l);
    now = DateTime.fromMillisecondsSinceEpoch(m['deadline']! as int).add(const Duration(seconds: 1));
    m = await ref.claimTimeout(sam, mid);
    state = m['state']! as Map;
    final cur = (state['log'] as List).isEmpty ? state['cur']! as Map : (state['log'] as List).first as Map;
    expect((cur['bets']! as List)[l], showdownTable.min);
    expect((cur['bets']! as List)[s], 50);
    // The dealer's hole card stays down while people play.
    if (state['phase'] == 'playing') {
      final c = state['cur']! as Map;
      expect((c['cards']! as List)[c['hole']! as int], isNull);
      // Out of turn: refused.
      final turn = m['turn']! as int;
      final other = turn == l ? sam : luca;
      await expectLater(
        ref.move(other, mid, m['version']! as int, {'k': 'move', 'm': 'stand'}),
        throwsA(isA<RefereeError>()),
      );
    }
    m = await playOut(ref, m);
    expect(m['status'], 'over');
    final result = m['result']! as Map;
    final finalChips = ((m['state']! as Map)['chips']! as List).cast<int>();
    final top = finalChips.reduce(max);
    final winners = [
      for (var i = 0; i < finalChips.length; i++)
        if (finalChips[i] == top) i,
    ];
    expect((result['winners'] as List?) ?? [result['winner']], winners);
    // Finished rounds show every card.
    for (final r in ((m['state']! as Map)['log']! as List)) {
      expect(((r as Map)['cards']! as List).every((c) => c != null), isTrue);
    }
    // The pot: 300 to the winner (split on a tie; a bot's share stays in the bank).
    final payouts = (result['payouts']! as Map).cast<String, Object?>();
    for (final w in winners) {
      if (w == l || w == s) expect(payouts['$w'], 300 ~/ winners.length);
    }
    expect(await balance(ref, 'luca'), 900 + ((payouts['$l'] as int?) ?? 0));
  });

  test('a tie shares the pot', () async {
    // A seed where Luca and Sam end one round level (same bets, both standing).
    int? seed;
    for (var x = 0; x < 2000 && seed == null; x++) {
      final g = Showdown(seed: x, players: 2, rounds: 1)..deal([20, 20]);
      while (g.round != null) {
        g.act(BjMove.stand);
      }
      if (g.chips[0] == g.chips[1] && g.chips[0] != 1000) seed = x;
    }
    final (ref, id) = await party([luca, sam]);
    var m = await ref.startMatch(luca, id, 'blackjack', stake: 100, options: const {'rounds': 5});
    final mid = m['id']! as String;
    await ref.store.transaction((tx) async {
      final secret = (await tx.get('secrets/$mid'))!;
      final state = (secret['state']! as Map).cast<String, Object?>();
      tx.set('secrets/$mid', {
        ...secret,
        'state': {...state, 'seed': seed, 'rounds': 1},
      });
    });
    m = await ref.move(luca, mid, 0, {'k': 'bet', 'amount': 20});
    m = await ref.move(sam, mid, 0, {'k': 'bet', 'amount': 20});
    for (var i = 0; i < 10 && m['status'] == 'live'; i++) {
      m = await ref.move(at(m, m['turn']! as int), mid, m['version']! as int, {'k': 'move', 'm': 'stand'});
    }
    expect(m['status'], 'over');
    final result = m['result']! as Map;
    // Both on the same chips, but not where they started: a shared win.
    expect(result['draw'], isTrue);
    expect(await balance(ref, 'luca'), 1000);
    expect(await balance(ref, 'sam'), 1000);
  });

  test('two level of three: they share the pot', () async {
    int? seed;
    for (var x = 0; x < 2000 && seed == null; x++) {
      final g = Showdown(seed: x, players: 3, rounds: 1)..deal([20, 20, 20]);
      while (g.round != null) {
        g.act(BjMove.stand);
      }
      if (g.winners.length == 2) seed = x;
    }
    final (ref, id) = await party([luca, sam, kim]);
    var m = await ref.startMatch(luca, id, 'blackjack', stake: 100, options: const {'rounds': 5});
    final mid = m['id']! as String;
    await ref.store.transaction((tx) async {
      final secret = (await tx.get('secrets/$mid'))!;
      final state = (secret['state']! as Map).cast<String, Object?>();
      tx.set('secrets/$mid', {
        ...secret,
        'state': {...state, 'seed': seed, 'rounds': 1},
      });
    });
    for (final p in [luca, sam, kim]) {
      m = await ref.move(p, mid, 0, {'k': 'bet', 'amount': 20});
    }
    for (var i = 0; i < 10 && m['status'] == 'live'; i++) {
      m = await ref.move(at(m, m['turn']! as int), mid, m['version']! as int, {'k': 'move', 'm': 'stand'});
    }
    expect(m['status'], 'over');
    final winners = ((m['result']! as Map)['winners']! as List).cast<int>();
    expect(winners, hasLength(2));
    final seats = (m['seats']! as List).cast<String>();
    for (final (i, uid) in seats.indexed) {
      expect(await balance(ref, uid), winners.contains(i) ? 1050 : 900);
    }
  });

  test('leaving mid-game: paused for the host, a bot plays on; alone among bots it ends', () async {
    final (ref, id) = await party([luca, sam, kim]);
    var m = await ref.startMatch(luca, id, 'blackjack', stake: 50, options: const {'rounds': 5});
    final mid = m['id']! as String;
    m = await ref.forfeit(kim, mid);
    expect(m['paused'], isNotNull);
    m = await ref.decide(luca, mid, 'bot');
    expect(m['paused'], isNull);
    m = await playOut(ref, m);
    expect(m['status'], 'over');
    expect(await balance(ref, 'kim'), 950);

    final (ref2, id2) = await party([luca, sam], bots: [bot]);
    m = await ref2.startMatch(luca, id2, 'blackjack', stake: 50);
    m = await ref2.forfeit(sam, m['id']! as String);
    expect(m['status'], 'over');
    expect((m['result']! as Map)['reason'], 'ended');
    expect(await balance(ref2, 'luca'), 1000);
    expect(await balance(ref2, 'sam'), 950);
  });

  test('an app too old for Showdown is asked to update', () async {
    const old = Player(uid: 'sam', name: 'Sam', version: '1.8.1');
    final ref = Referee(MemoryStore(), rng: Random(5), clock: () => now);
    final p = await ref.createParty(luca);
    await ref.joinParty(old, p['code']! as String);
    await expectLater(
      ref.startMatch(luca, p['id']! as String, 'blackjack'),
      throwsA(isA<RefereeError>().having((e) => e.message, 'message', contains('Sam needs the latest Duel'))),
    );
    // Other games still start.
    expect((await ref.startMatch(luca, p['id']! as String, 'gops'))['status'], 'live');
  });

  test('the engine: out of chips is out; everyone else out ends it', () {
    final g = Showdown(seed: 1, players: 2, rounds: 5);
    g.chips[1] = 0;
    expect(g.isOver, isTrue);
    expect(g.winners, [0]);
    final h = Showdown(seed: 1, players: 3, rounds: 5)..chips[2] = 0;
    expect(h.canBet(2), isFalse);
    expect(() => h.deal([10, 10, 10]), throwsArgumentError);
    h.deal([10, 10, null]);
    expect(h.round == null || h.round!.hands[2].isEmpty, isTrue);
    // Short of the minimum: all in.
    final k = Showdown(seed: 1, players: 2)..chips[0] = 4;
    expect((k.minBet(0), k.maxBet(0)), (4, 4));
  });
}
