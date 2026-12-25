import 'dart:convert';
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:duel_engine/mahjong/mahjong_bot.dart';
import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// Mahjong online: bots fill the table, everyone chooses at once and in
/// secret, and the game always gets to its end.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca', version: '1.16.0'),
      sam = Player(uid: 'sam', name: 'Sam', version: '1.16.0'),
      ana = Player(uid: 'ana', name: 'Ana', version: '1.16.0');
  const all = {'luca': luca, 'sam': sam, 'ana': ana};
  const game = MahjongOnline();

  var now = DateTime(2026);
  Future<(Referee, String)> party([List<Player> others = const [sam]]) async {
    now = DateTime(2026);
    final ref = Referee(MemoryStore(), rng: Random(3), clock: () => now);
    final p = await ref.createParty(luca);
    for (final x in [luca, ...others]) {
      await ref.wallet(x, carry: 10000);
      if (x != luca) await ref.joinParty(x, p['code']! as String);
    }
    return (ref, p['id']! as String);
  }

  Future<Doc> secret(Referee ref, Object? id) async =>
      ((await ref.store.get('secrets/$id'))!['state']! as Map).cast<String, Object?>();

  /// The people the table is waiting on now.
  List<int> waiting(Doc m, Doc state) {
    final g = MahjongOnline.replay(state);
    if (g.phase == MjPhase.turn) return [g.turn];
    if (g.phase == MjPhase.claims) {
      return [
        for (final p in (state['ask']! as List).cast<int>())
          if (!(state['pend']! as Map).containsKey('$p')) p,
      ];
    }
    return (((m['state']! as Map)['waiting'] as List?) ?? const []).cast<int>();
  }

  int step(Doc state) => (state['log']! as List).length;

  /// A phone for each person, fed only what it's sent.
  Future<void> phoneMatches(Referee ref, Doc m, Doc state) async {
    final g = MahjongOnline.replay(state);
    final public = m['state']! as Map;
    for (final (seat, uid) in (m['seats']! as List).indexed) {
      if ((m['bots']! as List)[seat] != null) continue;
      final mine = (await ref.store.get('matches/${m['id']}/hands/$uid'))!;
      final phone =
          MjPhone(
              me: seat,
              first: public['first']! as int,
              rules: MahjongRules(hands: public['hands']! as int),
            )
            ..gets = MjPhone.groups(mine['gets'])
            ..gave = MjPhone.groups(mine['gave']);
      for (final e in (public['log']! as List).cast<String>()) {
        expect(phone.ready(e), isTrue);
        phone.hear(e);
      }
      expect(phone.game.phase, g.phase);
      expect([...phone.game.concealed[0]]..sort(), [...g.concealed[seat]]..sort());
      expect(
        [for (var p = 0; p < 4; p++) phone.game.scores[p]],
        [for (var p = 0; p < 4; p++) g.scores[(p + seat) % 4]],
      );
    }
  }

  test('two people: bots fill the table, for that game only', () async {
    final (ref, id) = await party();
    final m = await ref.startMatch(luca, id, 'mahjong');
    expect((m['seats']! as List).length, 4);
    expect((m['bots']! as List).where((b) => b != null).length, 2);
    expect((m['names']! as List).toSet().length, 4);
    expect(((await ref.store.get('parties/$id'))!['bots'] as List?) ?? const [], isEmpty);
    // Nothing public gives the tiles away.
    final public = jsonEncode(m['state']);
    expect(public, isNot(contains('seed')));
    expect((m['state']! as Map)['log'], hasLength(1));
    // Both people still to pass, the bots have.
    final people = [
      for (var i = 0; i < 4; i++)
        if ((m['bots']! as List)[i] == null) i,
    ];
    expect((m['state']! as Map)['waiting'], people);
  });

  test('an app without Mahjong online is asked to update', () async {
    const old = Player(uid: 'sam', name: 'Sam', version: '1.15.2');
    final (ref, id) = await party([old]);
    await expectLater(ref.startMatch(luca, id, 'mahjong'), throwsA(isA<RefereeError>()));
  });

  test('one answer in: hidden, the clock runs on; a late or double one is refused', () async {
    final (ref, id) = await party();
    var m = await ref.startMatch(luca, id, 'mahjong');
    final mid = m['id']! as String;
    var state = await secret(ref, mid);
    final g = MahjongOnline.replay(state);
    final [a, b] = ((m['state']! as Map)['waiting']! as List).cast<int>();
    final deadline = m['deadline'];
    final uids = (m['seats']! as List).cast<String>();
    final bot = MahjongBot(difficulty: Difficulty.normal, rng: Random(1));
    final pass = bot.passTiles(g, a);
    now = now.add(const Duration(seconds: 5));
    m = await ref.move(all[uids[a]]!, mid, 0, {'k': 'x', 't': pass, 'at': 1});
    expect((m['state']! as Map)['waiting'], [b]);
    expect(m['turn'], b);
    expect(m['deadline'], deadline);
    expect(jsonEncode(m['state']), isNot(contains(pass.join(','))));
    expect((await ref.store.get('matches/$mid/hands/${uids[b]}'))!.containsKey('chose'), isFalse);
    expect((await ref.store.get('matches/$mid/hands/${uids[a]}'))!['chose'], {'at': 1, 'what': pass});
    await expectLater(
      ref.move(all[uids[a]]!, mid, 0, {'k': 'x', 't': pass, 'at': 1}),
      throwsA(isA<RefereeError>()),
    );
    await expectLater(
      ref.move(all[uids[b]]!, mid, 0, {
        'k': 'x',
        't': const [0, 0, 0],
        'auto': 'all',
        'at': 1,
      }),
      throwsA(isA<RefereeError>()),
    );
    // The refused ones left nothing behind.
    state = await secret(ref, mid);
    m = await ref.move(all[uids[b]]!, mid, 0, {
      'k': 'x',
      't': bot.passTiles(MahjongOnline.replay(state), b),
      'at': 1,
    });
    // (Round it went; the bots have passed again already.)
    expect((m['state']! as Map)['log'], hasLength(2));
    expect((m['state']! as Map)['waiting'], [a, b]);
    expect(m['deadline'], isNot(deadline));
    await expectLater(
      ref.move(all[uids[b]]!, mid, 0, {'k': 'x', 't': pass, 'at': 1}),
      throwsA(isA<RefereeError>()),
    );
    await phoneMatches(ref, m, await secret(ref, mid));
  });

  for (final (name, others, hands, slow) in [
    ('two people', const [sam], 1, 0.0),
    ('three people, four hands', const [sam, ana], 4, 0.0),
    ('people whose time runs out', const [sam], 4, 0.25),
  ]) {
    test('played to the end: $name', () async {
      final (ref, id) = await party(others);
      final rng = Random(7);
      final bot = MahjongBot(difficulty: Difficulty.hard, rng: rng);
      var m = await ref.startMatch(luca, id, 'mahjong', options: {'hands': hands}, stake: 100);
      final mid = m['id']! as String;
      var moves = 0, timeouts = 0;
      while (m['status'] == 'live' && moves < 4000) {
        moves++;
        final state = await secret(ref, mid);
        if (moves % 25 == 0) await phoneMatches(ref, m, state);
        final wait = waiting(m, state);
        expect(wait, isNotEmpty);
        final seat = wait[rng.nextInt(wait.length)];
        expect((m['bots']! as List)[seat], isNull);
        final uid = (m['seats']! as List)[seat] as String;
        if (rng.nextDouble() < slow && ((m['timeouts']! as List)[m['turn']! as int] as int) == 0) {
          timeouts++;
          now = DateTime.fromMillisecondsSinceEpoch(m['deadline']! as int);
          m = await ref.claimTimeout(luca, mid);
          continue;
        }
        now = now.add(const Duration(milliseconds: 700));
        final move = game.botMove(state, seat, const {'difficulty': 'hard'}, rng);
        m = await ref.move(all[uid]!, mid, 0, {
          ...move,
          'at': step(state),
          'pins': [bot.targets(MahjongOnline.replay(state), seat).firstOrNull?.line.id],
        });
      }
      expect(m['status'], 'over');
      if (slow > 0) expect(timeouts, greaterThan(5));
      final state = await secret(ref, mid);
      await phoneMatches(ref, m, state);
      final g = MahjongOnline.replay(state);
      expect(g.results.length, hands);
      final r = m['result']! as Map;
      if (r['draw'] != true) expect(g.leaders, contains(r['winner']));
      // Small enough to send with every move.
      expect(jsonEncode(m).length, lessThan(12000));
      expect(jsonEncode(state).length, lessThan(80000));
      // Again, all of them: the same bots, the next to deal.
      for (final p in [luca, ...others]) {
        m = await ref.rematch(p, mid);
      }
      final next = await ref.store.get('matches/${m['next']}');
      expect(next!['bots'], m['bots']);
      expect((next['state']! as Map)['first'], ((m['first']! as int) + 1) % 4);
    });
  }

  test('someone leaves: a bot plays on for them, and a rematch fills the table', () async {
    final (ref, id) = await party(const [sam, ana]);
    var m = await ref.startMatch(luca, id, 'mahjong', options: const {'hands': 1});
    final mid = m['id']! as String;
    m = await ref.forfeit(ana, mid);
    expect(m['paused'], isNotNull);
    m = await ref.decide(luca, mid, 'bot');
    final rng = Random(2);
    for (var i = 0; m['status'] == 'live' && i < 2000; i++) {
      final state = await secret(ref, mid);
      final gone = (m['seats']! as List).indexOf('ana');
      final seat = waiting(m, state).firstWhere((s) => s != gone);
      final uid = (m['seats']! as List)[seat] as String;
      m = await ref.move(all[uid]!, mid, 0, {...game.botMove(state, seat, const {}, rng), 'at': step(state)});
    }
    expect(m['status'], 'over');
    await ref.leaveParty(ana, id);
    for (final p in [luca, sam]) {
      m = await ref.rematch(p, mid);
    }
    final next = (await ref.store.get('matches/${m['next']}'))!;
    expect(next['seats'], hasLength(4));
    expect(next['seats'], isNot(contains('ana')));
  });
}
