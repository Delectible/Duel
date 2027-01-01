import 'dart:math';
import 'package:duel_server/duel_server.dart';
import 'package:duel_engine/scoreboard/scoreboard.dart';
import 'package:test/test.dart';

void main() {
  const ana = Player(uid: 'ana', name: 'Ana', version: '1.18.3');
  const ben = Player(uid: 'ben', name: 'Ben', version: '1.18.3');
  const cleo = Player(uid: 'cleo', name: 'Cleo', version: '1.18.3');
  late MemoryStore store;
  late DateTime now;
  late Referee ref;
  setUp(() async {
    store = MemoryStore();
    now = DateTime.utc(2027, 1, 1, 12);
    ref = Referee(store, rng: Random(3), clock: () => now);
    for (final p in [ana, ben, cleo]) {
      await ref.wallet(p, carry: 5000);
      await ref.hello(p, {'installId': p.uid, 'name': p.name, 'version': p.version});
    }
  });
  Future<Doc> party(List<Player> people) async {
    var p = await ref.createParty(people.first);
    for (final x in people.skip(1)) {
      p = await ref.joinParty(x, p['code']! as String);
    }
    return p;
  }

  int pips(Player p) => store.docs['wallets/${p.uid}']!['balance']! as int;
  Future<void> benGone(String id) async {
    await ref.hello(ben, {'installId': 'ben', 'name': 'Ben', 'away': true});
    now = now.add(const Duration(minutes: 11));
    await ref.hello(ana, {'installId': 'ana', 'name': 'Ana'});
    await ref.checkParty(ana, id);
    expect(store.docs['parties/$id']!['away'], ['ben']);
  }

  Future<Doc> playOut(String id) async {
    final m = await ref.startMatch(ana, id, 'connect4', stake: 100);
    final mid = '${m['id']}';
    final seats = m['seats']! as List;
    var d = store.docs['matches/$mid']!;
    for (var k = 0; d['status'] == 'live'; k++) {
      final t = d['turn']! as int;
      await ref.move(seats[t] == 'ana' ? ana : ben, mid, d['version']! as int, {'column': k.isEven ? 0 : 1});
      d = store.docs['matches/$mid']!;
    }
    return d;
  }

  test('two of you, the other phone gone: a Rematch takes no stake they never agreed to', () async {
    final id = (await party([ana, ben]))['id']! as String;
    final d = await playOut(id);
    await benGone(id);
    final before = pips(ben);
    Doc? r;
    try {
      r = await ref.rematch(ana, '${d['id']}');
    } on RefereeError {}
    if (r?['next'] != null) {
      for (var i = 0; i < 20; i++) {
        final m = store.docs['matches/${r!['next']}']!;
        if (m['status'] != 'live') break;
        now = now.add(const Duration(seconds: 100));
        if ((m['seats']! as List)[m['turn']! as int] == 'ana') {
          final cols = [0, 1, 2, 3, 4, 5, 6];
          for (final c in cols) {
            try {
              await ref.move(ana, '${m['id']}', m['version']! as int, {'column': c});
              break;
            } on RefereeError {
              //
            }
          }
        } else {
          await ref.claimTimeout(ana, '${m['id']}');
        }
      }
    }
    expect(pips(ben), before);
  });

  test('two of you voting, the other phone gone: one vote takes no stake from them', () async {
    final id = (await party([ana, ben]))['id']! as String;
    await ref.setMode(ana, id, 'vote');
    await benGone(id);
    final before = pips(ben);
    await ref.vote(ana, id, 'connect4', stake: 100);
    expect(pips(ben), before);
  });

  test('a score sent again after another one of yours counts once', () async {
    final id = (await party([ana, ben]))['id']! as String;
    final b = await ref.board(ana, id, {'op': 'seat', 'once': 1});
    final me = (((b['board']! as Map)['players']! as List).first as Map)['id'];
    await ref.board(ana, id, {'op': 'score', 'id': me, 'delta': 1, 'once': 2}); // answer lost
    await ref.board(ana, id, {'op': 'score', 'id': me, 'delta': 1, 'once': 3});
    final c = await ref.board(ana, id, {'op': 'score', 'id': me, 'delta': 1, 'once': 2}); // again
    expect(ScoreBoard.fromJson(c['board']! as Map).score('$me'), 2);
  });

  test('a top-up sent again after a move counts once', () async {
    await ref.cashSit(ana, 'kitchen', 500);
    await ref.cashSit(ben, 'kitchen', 500);
    final before = pips(ana);
    Doc d = store.docs['cash/kitchen']!;
    await ref.cashTopUp(ana, 'kitchen', 100, once: 7); // answer lost
    for (var i = 0; i < 40; i++) {
      d = store.docs['cash/kitchen']!;
      final seats = d['seats']! as List;
      final t = d['turn'];
      if (t is int && (seats[t] as Map)['id'] == 'ana') break;
      if (t is int && (seats[t] as Map)['id'] == 'ben') {
        await ref
            .cashMove(ben, 'kitchen', d['version']! as int, {'kind': 'call'})
            .catchError((Object _) => ref.cashMove(ben, 'kitchen', d['version']! as int, {'kind': 'check'}));
        continue;
      }
      now = now.add(const Duration(seconds: 3));
      await ref.cashTick(ana, 'kitchen');
    }
    d = store.docs['cash/kitchen']!;
    await ref.cashMove(ana, 'kitchen', d['version']! as int, {'kind': 'fold'}, once: 8);
    await ref.cashTopUp(ana, 'kitchen', 100, once: 7); // sent again
    expect(before - pips(ana), 100);
  });

  test("hold'em: out first and waiting in the party: in the rematch too", () async {
    final id = '${(await party([ana, ben, cleo]))['id']}';
    final by = {'ana': ana, 'ben': ben, 'cleo': cleo};
    final g = onlineGames['holdem']!;
    Doc match(String m) => store.docs['matches/$m']!;
    for (var tries = 0; tries < 40; tries++) {
      final m = '${(await ref.startMatch(ana, id, 'holdem'))['id']}';
      final seats = (match(m)['seats']! as List).cast<String>();
      final b = seats.indexOf('ben');
      Doc state() => (store.docs['secrets/$m']!['state']! as Map).cast();
      Future<void> step(bool Function(int) shoves) async {
        final t = match(m)['turn']! as int;
        final v = match(m)['version']! as int;
        for (final mv in [
          if (shoves(t))
            for (var a = 4500; a > 20; a -= 5) {'kind': 'raise', 'amount': a},
          if (!shoves(t) && seats[t] == 'cleo') {'kind': 'fold'},
          {'kind': 'call'},
          {'kind': 'check'},
        ]) {
          try {
            await ref.move(by[seats[t]]!, m, v, mv);
            return;
          } on RefereeError {
            //
          }
        }
      }

      for (var i = 0; i < 200 && match(m)['status'] == 'live' && !g.isOut(state(), b); i++) {
        await step((s) => s == b);
      }

      if (match(m)['status'] != 'live') continue;
      // What "Back to party" sends once you're out.
      await ref.forfeit(ben, m);
      for (var i = 0; i < 600 && match(m)['status'] == 'live'; i++) {
        await step((s) => true);
      }
      expect((match(m)['result']! as Map)['reason'], 'won');
      await ref.rematch(ana, m);
      final r = await ref.rematch(cleo, m);
      expect(store.docs['parties/$id']!['members'], contains('ben'));
      expect(match('${r['next']}')['seats'], contains('ben'));
      return;
    }
    fail('never out');
  });
}
