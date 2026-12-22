import 'dart:math';

import 'package:duel_engine/farkle/farkle.dart';
import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// Farkle with the party: the referee rolls (the seed stays secret), turns
/// in order with the version check, a Farkle passes by itself, bots play
/// on the server, timeouts keep the best and bank, the pot to the winner.
void main() {
  const v = '1.9.0';
  const luca = Player(uid: 'luca', name: 'Luca', version: v),
      sam = Player(uid: 'sam', name: 'Sam', version: v);
  const bot = {'name': 'Pip', 'look': 'cap', 'difficulty': 'hard'};
  final people = {'luca': luca, 'sam': sam};

  var now = DateTime(2026);
  Future<(Referee, String)> party({List<Map<String, Object?>> bots = const []}) async {
    now = DateTime(2026);
    final ref = Referee(MemoryStore(), rng: Random(2), clock: () => now);
    final p = await ref.createParty(luca);
    for (final x in [luca, sam]) {
      await ref.wallet(x, carry: 1000);
    }
    await ref.joinParty(sam, p['code']! as String);
    if (bots.isNotEmpty) await ref.setBots(luca, p['id']! as String, bots);
    return (ref, p['id']! as String);
  }

  Player at(Map<String, Object?> m, int seat) => people[(m['seats']! as List)[seat]]!;
  Future<Map<String, Object?>> secret(Referee ref, String mid) async =>
      (await ref.store.get('secrets/$mid'))!['state']! as Map<String, Object?>;
  List<Map<Object?, Object?>> log(Map<String, Object?> m) =>
      ((m['state']! as Map)['moves']! as List).cast<Map<Object?, Object?>>();

  /// The phone's way: the public log played through the engine.
  FarkleGame phone(Map<String, Object?> m) {
    final s = m['state']! as Map;
    final g = FarkleGame(players: s['n']! as int, target: s['target']! as int, first: s['first']! as int);
    for (final e in log(m)) {
      switch (e['k']) {
        case 'roll':
          g.roll((e['dice']! as List).cast<int>());
        case 'keep':
          g.keep((e['i']! as List).cast<int>());
        case 'bank':
          g.bank();
        case 'pass':
          g.pass();
      }
    }
    return g;
  }

  test('the referee rolls; keeps are checked; a Farkle passes by itself', () async {
    final (ref, id) = await party();
    var m = await ref.startMatch(luca, id, 'farkle', options: const {'target': 3000});
    final mid = m['id']! as String;
    expect((m['state']! as Map).containsKey('seed'), isFalse);
    expect((m['state']! as Map)['target'], 3000);
    var turn = m['turn']! as int;
    // Out of turn, and keeping before a roll, are refused.
    await expectLater(
      ref.move(at(m, 1 - turn), mid, m['version']! as int, {'k': 'roll'}),
      throwsA(isA<RefereeError>()),
    );
    await expectLater(
      ref.move(at(m, turn), mid, m['version']! as int, {
        'k': 'keep',
        'i': [0],
      }),
      throwsA(isA<RefereeError>()),
    );
    var farkles = 0, keeps = 0;
    for (var i = 0; i < 400 && m['status'] == 'live'; i++) {
      turn = m['turn']! as int;
      final g = phone(m);
      if (!g.mustKeep) {
        final before = log(m).length;
        m = await ref.move(at(m, turn), mid, m['version']! as int, {'k': 'roll'});
        final added = log(m).skip(before).toList();
        expect(added.first['k'], 'roll');
        expect((added.first['dice']! as List).length, g.diceLeft);
        if (added.length > 1) {
          // Nothing scored: the turn passed at once.
          expect(added[1]['k'], 'pass');
          expect(farkleBest((added.first['dice']! as List).cast<int>()), 0);
          expect(m['turn'], isNot(turn));
          farkles++;
        }
        continue;
      }
      // Dice that don't score can't be kept.
      final dud = [
        for (var d = 0; d < g.rolled.length; d++)
          if (g.rolled[d] != 1 && g.rolled[d] != 5) d,
      ];
      if (dud.isNotEmpty && farkleScore([for (final d in dud) g.rolled[d]]) == null) {
        await expectLater(
          ref.move(at(m, turn), mid, m['version']! as int, {'k': 'keep', 'i': dud}),
          throwsA(isA<RefereeError>()),
        );
      }
      final (best, _) = farkleBestKeep(g.rolled);
      keeps++;
      m = await ref.move(at(m, turn), mid, m['version']! as int, {
        'k': 'keep',
        'i': best,
        'then': g.turnPoints >= 300 ? 'bank' : 'roll',
      });
      // A stale version is refused (moves go strictly in turn).
      if (m['status'] == 'live') {
        await expectLater(
          ref.move(at(m, m['turn']! as int), mid, (m['version']! as int) - 1, {'k': 'roll'}),
          throwsA(isA<RefereeError>()),
        );
      }
    }
    expect(m['status'], 'over');
    expect(keeps, greaterThan(5));
    expect(farkles, greaterThan(0));
    // The phone's replay agrees with the referee's.
    final server = FarkleOnline.replay(await secret(ref, mid));
    expect(phone(m).scores, server.scores);
    expect(server.isOver, isTrue);
  });

  test('an older app is told to update', () async {
    final ref = Referee(MemoryStore(), rng: Random(7), clock: () => now);
    const old = Player(uid: 'sam', name: 'Sam', version: '1.8.2');
    final p = await ref.createParty(luca);
    await ref.joinParty(old, p['code']! as String);
    await expectLater(
      ref.startMatch(luca, p['id']! as String, 'farkle'),
      throwsA(isA<RefereeError>().having((e) => e.message, 'message', contains('Sam needs the latest Duel'))),
    );
  });

  test('the same seed and log roll the same dice', () async {
    const game = FarkleOnline();
    final s = game.start(2, Random(1), first: 0, humans: const {0, 1});
    final a = game.play(s, 0, const {'k': 'roll'}), b = game.play(s, 0, const {'k': 'roll'});
    expect(a['moves'], b['moves']);
  });

  test('bots play on the server, logged with a tempo; the winner takes the pot', () async {
    final (ref, id) = await party(bots: [bot]);
    var m = await ref.startMatch(luca, id, 'farkle', stake: 50, options: const {'target': 2000});
    final mid = m['id']! as String;
    final botSeat = (m['bots']! as List).indexWhere((b) => b != null);
    expect([await _balance(ref, 'luca'), await _balance(ref, 'sam')], [950, 950]);
    final rng = Random(2);
    for (var i = 0; i < 1000 && m['status'] == 'live'; i++) {
      final turn = m['turn']! as int;
      expect(turn, isNot(botSeat), reason: 'the referee plays the bot at once');
      final move = onlineGames['farkle']!.autoMove(await secret(ref, mid), turn, rng);
      m = await ref.move(at(m, turn), mid, m['version']! as int, move);
    }
    expect(m['status'], 'over');
    final botKeeps = [
      for (final e in log(m))
        if (e['p'] == botSeat && e['k'] == 'keep') e,
    ];
    expect(botKeeps, isNotEmpty);
    expect(botKeeps.every((e) => e['tempo'] is int), isTrue);
    final g = phone(m);
    expect(g.isOver, isTrue);
    final r = m['result']! as Map;
    final winner = r['winner'] as int?;
    expect(winner, isNotNull);
    expect(g.winners, [winner]);
    final pot = 150; // (The bot's stake too, on the house.)
    if (winner == botSeat) {
      expect([await _balance(ref, 'luca'), await _balance(ref, 'sam')], [950, 950]);
    } else {
      final uid = (m['seats']! as List)[winner!] as String;
      expect(await _balance(ref, uid), 950 + pot);
    }
  });

  test('out of time: the referee keeps the best and banks for you', () async {
    final (ref, id) = await party();
    var m = await ref.startMatch(luca, id, 'farkle');
    final mid = m['id']! as String;
    // Roll until something's there to keep.
    while (!phone(m).mustKeep) {
      m = await ref.move(at(m, m['turn']! as int), mid, m['version']! as int, {'k': 'roll'});
    }
    final who = m['turn']! as int;
    final before = phone(m);
    now = DateTime.fromMillisecondsSinceEpoch(m['deadline']! as int).add(const Duration(seconds: 2));
    m = await ref.claimTimeout(at(m, 1 - who), mid);
    final last = log(m).reversed.take(2).toList().reversed.toList();
    expect([for (final e in last) e['k']], ['keep', 'bank']);
    expect(phone(m).scores[who], before.turnPoints + farkleBest(before.rolled));
    expect(m['turn'], isNot(who));
  });

  test('leaving: alone with a bot, the game ends and stakes come back', () async {
    final (ref, id) = await party(bots: [bot]);
    final m = await ref.startMatch(luca, id, 'farkle', stake: 20, options: const {'target': 1500});
    final mid = m['id']! as String;
    await ref.forfeit(sam, mid);
    final after = (await ref.store.get('matches/$mid'))!;
    expect(after['status'], 'over');
    expect((after['result']! as Map)['reason'], 'ended');
    expect(await _balance(ref, 'luca'), 1000);
  });
}

Future<int> _balance(Referee ref, String uid) async =>
    (await ref.store.get('wallets/$uid'))!['balance']! as int;
