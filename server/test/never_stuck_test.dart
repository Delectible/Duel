import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// What the storms found (`storm_test.dart` in the app's tests,
/// `tables_storm_test.dart` here), one small test each.
void main() {
  const ana = Player(uid: 'ana', name: 'Ana', version: '1.18.2');
  const ben = Player(uid: 'ben', name: 'Ben', version: '1.18.2');
  const cleo = Player(uid: 'cleo', name: 'Cleo', version: '1.18.2');
  const dan = Player(uid: 'dan', name: 'Dan', version: '1.18.2');
  late MemoryStore store;
  late DateTime now;
  late Referee ref;

  setUp(() async {
    store = MemoryStore();
    now = DateTime.utc(2027, 1, 1, 12);
    ref = Referee(store, rng: Random(3), clock: () => now);
    for (final p in [ana, ben, cleo, dan]) {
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

  Doc match(Doc m) => store.docs['matches/${m['id']}']!;

  test('Spades: someone away while partners are picked', () async {
    final p = await party([ana, ben, cleo, dan]);
    final m = await ref.startMatch(ana, p['id']! as String, 'spades');
    final id = m['id']! as String;
    // Ben's phone is locked: a bot keeps the seat, and picks nobody.
    await ref.standAside(ben, id);
    final by = {
      for (final x in [ana, ben, cleo, dan]) x.uid: x,
    };
    Future<void> pick(Doc m) async {
      while ((match(m)['state']! as Map)['order'] == null) {
        final who = by[(m['seats']! as List)[match(m)['turn']! as int]]!;
        await ref.move(who, m['id']! as String, match(m)['version']! as int, {'kind': 'partner', 'want': -1});
      }
    }

    await pick(m);
    await ref.endMatch(ana, id);
    // All away but one: the same.
    final n = await ref.startMatch(ana, p['id']! as String, 'spades');
    for (final x in [ben, cleo, dan]) {
      await ref.standAside(x, n['id']! as String);
    }
    await pick(n);
  });

  test('one party at a time: joining or making another leaves the last', () async {
    final a = await party([ana, ben]), b = await party([cleo, dan]);
    // Ben's phone never heard that the first join got through.
    await ref.joinParty(ben, b['code']! as String);
    expect(store.docs['parties/${a['id']}']!['members'], ['ana']);
    expect(store.docs['parties/${b['id']}']!['members'], ['cleo', 'dan', 'ben']);
    final c = await ref.createParty(ben);
    expect(store.docs['parties/${b['id']}']!['members'], ['cleo', 'dan']);
    expect(store.docs['players/ben']!['party'], c['id']);
    // The last one out closes it, and a game going on goes on without them.
    await ref.joinParty(ana, b['code']! as String);
    expect(store.docs['parties/${a['id']}'], isNull);
    final m = await ref.startMatch(cleo, b['id']! as String, 'farkle', stake: 10);
    await ref.joinParty(dan, c['code']! as String);
    expect(match(m)['left'], [(m['seats']! as List).indexOf('dan')]);
    // Full, or gone: you stay where you are.
    await expectLater(ref.joinParty(ben, 'NOSUCH'), throwsA(isA<RefereeError>()));
    expect(store.docs['parties/${c['id']}']!['members'], contains('ben'));
  });

  test('a move sent again because its answer was lost is played once, and said to be in', () async {
    final p = await party([ana, ben]);
    final m = await ref.startMatch(ana, p['id']! as String, 'connect4');
    final id = m['id']! as String, v = m['version']! as int;
    final who = (m['turn'] == 0) == ((m['seats']! as List).first == 'ana') ? ana : ben;
    final other = who == ana ? ben : ana;
    final first = await ref.move(who, id, v, {'column': 3}, once: 77);
    final again = await ref.move(who, id, v, {'column': 3}, once: 77);
    expect(again['version'], first['version']);
    // Even once the other has played, and when the phone knows it's late.
    await ref.move(other, id, first['version']! as int, {'column': 3}, once: 5);
    final late = await ref.move(who, id, v, {'column': 3}, once: 77, late: true);
    expect(late['version'], (first['version']! as int) + 1);
    // Anything else at an old version is still turned down.
    for (final once in [78, null]) {
      await expectLater(ref.move(who, id, v, {'column': 3}, once: once), throwsA(isA<RefereeError>()));
    }
    // A move that isn't tied to a version (a bid), late: not played then.
    final g = await ref.startMatch(ana, (await party([ana, ben]))['id']! as String, 'gops');
    await expectLater(
      ref.move(ben, g['id']! as String, 1, {'bid': 3}, once: 9, late: true),
      throwsA(isA<RefereeError>()),
    );
  });

  test('someone locking their phone or coming back never spoils the move being made', () async {
    final p = await party([ana, ben, cleo]);
    final m = await ref.startMatch(ana, p['id']! as String, 'farkle');
    final id = m['id']! as String;
    final by = {
      for (final x in [ana, ben, cleo]) x.uid: x,
    };
    Player who() => by[(m['seats']! as List)[match(m)['turn']! as int]]!;
    final me = who(), other = by.values.firstWhere((x) => x != me);
    final saw = match(m)['version']! as int;
    await ref.standAside(other, id);
    await ref.rejoin(other, id);
    expect(match(m)['version'], saw + 2);
    final after = await ref.move(me, id, saw, {'k': 'roll'});
    expect(after['version'], saw + 3);
    // Once the game has moved on, an old tap is an old tap.
    for (final v in [saw, saw + 2, saw + 9]) {
      await expectLater(ref.move(who(), id, v, {'k': 'roll'}), throwsA(isA<RefereeError>()));
    }
  });

  test('the last one to leave a cash table settles up with those already leaving', () async {
    await ref.cashSit(ana, 'kitchen', 1000);
    await ref.cashSit(ben, 'kitchen', 1000);
    Doc table() => store.docs['cash/kitchen']!;
    bool live() => table()['hand'] != null && (table()['hand']! as Map)['won'] == null;
    List<Object?> seated() => [
      for (final s in table()['seats']! as List)
        if (s != null && (s as Map)['look'] == null) s['id'],
    ];
    // Play on until both are in one hand and it's Ben's turn.
    bool bens() =>
        live() &&
        ((table()['seats']! as List)[table()['turn']! as int] as Map)['id'] == 'ben' &&
        ((table()['hand']! as Map)['seats']! as List).length == ((table()['seats']! as List).nonNulls.length);
    for (var i = 0; i < 400 && !bens(); i++) {
      now = now.add(const Duration(seconds: 9));
      await ref.cashTick(ana, 'kitchen');
      if (!live()) continue;
      final turn = ((table()['seats']! as List)[table()['turn']! as int] as Map)['id'];
      if (turn == 'ana') await ref.cashSitOut(ana, 'kitchen', false);
      await ref.cashMove(turn == 'ana' ? ana : ben, 'kitchen', table()['version']! as int, {'kind': 'fold'});
    }
    expect(bens(), isTrue);
    // Ana gets up in the middle of it (in the hand: paid once it's over).
    await ref.cashLeave(ana, 'kitchen');
    if (live()) {
      await ref.cashMove(ben, 'kitchen', table()['version']! as int, {'kind': 'fold'});
    }
    while (live()) {
      now = now.add(const Duration(minutes: 1));
      await ref.cashTick(ben, 'kitchen');
    }
    await ref.cashLeave(ben, 'kitchen');
    expect(seated(), isEmpty, reason: 'nobody waits for the hourly sweep');
  });

  test('Blackjack: a seat taken mid-round comes without the last one\'s hand', () async {
    Doc table() => store.docs['bj/main']!;
    for (var i = 0; i < 40; i++) {
      await ref.bjSit(ana, 'main');
      await ref.bjSit(ben, 'main');
      int seat(String uid) => (table()['seats']! as List).indexWhere((s) => (s as Map?)?['id'] == uid);
      while (table()['phase'] != 'betting') {
        now = now.add(const Duration(seconds: 12));
        await ref.bjTick(ana, 'main');
      }
      await ref.bjBet(ana, 'main', 50);
      await ref.bjBet(ben, 'main', 50);
      final at = seat('ben');
      if (table()['phase'] == 'playing' && table()['turn'] == seat('ana') && at > seat('ana')) {
        // Ben gets up while Ana thinks; Cleo takes that seat.
        final before = store.docs['wallets/cleo']!['balance'];
        await ref.bjLeave(ben, 'main');
        await ref.bjSit(cleo, 'main', seat: at);
        expect(seat('cleo'), at);
        await ref.bjMove(ana, 'main', table()['version']! as int, 'stand');
        expect(table()['phase'], 'done', reason: "the dealer stood for Ben: Cleo isn't asked");
        expect(store.docs['wallets/cleo']!['balance'], before);
        return;
      }
      await ref.bjLeave(ana, 'main');
      await ref.bjLeave(ben, 'main');
      now = now.add(const Duration(minutes: 1));
    }
    fail('never got that far');
  });

  test('Blackjack: the only one still to bet gets up: the cards go out', () async {
    Doc table() => store.docs['bj/main']!;
    await ref.bjSit(ana, 'main');
    await ref.bjSit(ben, 'main');
    while (table()['phase'] != 'betting') {
      now = now.add(const Duration(seconds: 12));
      await ref.bjTick(ana, 'main');
    }
    await ref.bjBet(ana, 'main', 50);
    expect(table()['phase'], 'betting');
    await ref.bjLeave(ben, 'main');
    expect(table()['phase'], isNot('betting'));
  });

  test("a wallet's stamp always goes up, whatever the clock of the one writing", () async {
    await ref.wallet(ana, id: 'a', delta: 10);
    final before = store.docs['wallets/ana']!['updatedAt']! as int;
    now = now.subtract(const Duration(milliseconds: 80));
    await ref.wallet(ana, id: 'b', delta: 10);
    expect(store.docs['wallets/ana']!['updatedAt'], greaterThan(before));
  });

  // --- Rematches, votes and helpers -----------------------------------------

  /// A Hold'em game for 100 among ana, ben and cleo, played to its end.
  Future<(String, Doc)> played() async {
    final p = await party([ana, ben, cleo]);
    final id = p['id']! as String;
    final by = {'ana': ana, 'ben': ben, 'cleo': cleo};
    var m = await ref.startMatch(ana, id, 'holdem', stake: 100);
    for (var i = 0; i < 4000 && m['status'] == 'live'; i++) {
      now = now.add(const Duration(seconds: 1));
      final who = by[(m['seats']! as List)[m['turn'] as int? ?? 0]]!;
      try {
        m = await ref.move(who, m['id']! as String, m['version']! as int, {'kind': 'call'});
      } on RefereeError {
        m = await ref.move(who, m['id']! as String, m['version']! as int, {'kind': 'check'});
      }
    }
    expect(m['status'], 'over');
    return (id, m);
  }

  int pips() => [
    for (final u in ['ana', 'ben', 'cleo']) store.docs['wallets/$u']!['balance']! as int,
  ].fold(0, (a, b) => a + b);

  test('a rematch is for who is still in the party, and nobody waits for the rest', () async {
    final (id, m) = await played();
    final mid = m['id']! as String;
    // Cleo asks for it too, then leaves the party: not dealt in, not charged.
    await ref.rematch(cleo, mid);
    await ref.leaveParty(cleo, id);
    final had = store.docs['wallets/cleo']!['balance'];
    await ref.rematch(ben, mid);
    final after = await ref.rematch(ana, mid);
    expect(after['next'], isNotNull);
    expect(store.docs['matches/${after['next']}']!['seats'], unorderedEquals(['ana', 'ben']));
    expect(store.docs['wallets/cleo']!['balance'], had);
  });

  test('a Rematch pressed late never swaps the game the party already plays', () async {
    final (id, m) = await played();
    final mid = m['id']! as String;
    await ref.rematch(ana, mid);
    await ref.rematch(cleo, mid);
    final other = await ref.startMatch(ana, id, 'holdem', stake: 200);
    final before = pips();
    await expectLater(
      ref.rematch(ben, mid),
      throwsA(isA<RefereeError>().having((e) => e.status, 'status', 409)),
    );
    expect(store.docs['parties/$id']!['matchId'], other['id']);
    expect(pips(), before);
  });

  test('Spades of four, one went home: a rematch asks the host, and nothing breaks', () async {
    final p = await party([ana, ben, cleo, dan]);
    final id = '${p['id']}';
    final m = await ref.startMatch(ana, id, 'spades');
    await store.transaction(
      (tx) async => tx.set('matches/${m['id']}', {
        ...match(m),
        'status': 'over',
        'result': {
          'reason': 'won',
          'winners': [0],
        },
      }),
    );
    await ref.leaveParty(dan, id);
    final asked = await ref.rematch(ben, '${m['id']}');
    expect(asked['next'], isNull);
    await ref.rematch(cleo, '${m['id']}');
    await expectLater(
      ref.rematch(ana, '${m['id']}'),
      throwsA(isA<RefereeError>().having((e) => '$e', 'says', contains('2 or 4'))),
    );
  });

  test('a phone gone for hours holds up neither a vote nor a rematch', () async {
    final (id, m) = await played();
    Future<void> hours() async {
      await ref.hello(cleo, {'installId': 'cleo', 'name': 'Cleo', 'away': true});
      now = now.add(const Duration(hours: 2));
      for (final p in [ana, ben]) {
        await ref.hello(p, {'installId': p.uid, 'name': p.name});
      }
      await ref.checkParty(ana, id);
    }

    await hours();
    final mid = m['id']! as String;
    await ref.rematch(ana, mid);
    final after = await ref.rematch(ben, mid);
    expect(after['next'], isNotNull);
    expect(store.docs['matches/${after['next']}']!['seats'], isNot(contains('cleo')));
    await ref.endMatch(ana, after['next']! as String);
    await ref.setMode(ana, id, 'vote');
    await ref.vote(ana, id, 'holdem');
    expect((await ref.vote(ben, id, 'holdem'))['match'], isNotNull);
  });

  test('a phone that is back is in the next game, before its hello gets through', () async {
    final id = (await party([ana, ben, cleo]))['id']! as String;
    await ref.hello(cleo, {'installId': 'cleo', 'name': 'Cleo', 'away': true});
    now = now.add(const Duration(minutes: 15));
    await ref.checkParty(ana, id);
    expect(store.docs['parties/$id']!['away'], ['cleo']);
    await ref.checkParty(cleo, id);
    expect(store.docs['parties/$id']!['away'], isEmpty);
    expect((await ref.startMatch(ana, id, 'holdem'))['seats'], contains('cleo'));
  });

  test('a vote for a game that no longer fits never stops the vote', () async {
    final p = await party([ana, ben]);
    final id = p['id']! as String;
    await ref.setMode(ana, id, 'vote');
    await ref.vote(ana, id, 'connect4', stake: 100);
    await ref.joinParty(cleo, p['code']! as String);
    await ref.vote(ben, id, 'holdem', stake: 200);
    // (Cleo is nearly broke: they play for what everyone has.)
    await ref.wallet(cleo, id: 'x', delta: 50 - (store.docs['wallets/cleo']!['balance']! as int));
    final m = (await ref.vote(cleo, id, 'connect4'))['match']! as Map;
    expect(m['game'], 'holdem');
    expect(m['stake'], lessThanOrEqualTo(50));
  });

  test('a game left for a day whose cards have gone is over, not waiting', () async {
    final id = (await party([ana, ben]))['id']! as String;
    final m = await ref.startMatch(ana, id, 'holdem', stake: 100);
    now = now.add(const Duration(days: 1, hours: 1));
    await store.transaction((tx) async => tx.delete('secrets/${m['id']}'));
    expect((await ref.claimTimeout(ben, m['id']! as String))['status'], 'over');
  });

  test("a vote goes with the one who leaves", () async {
    final id = (await party([ana, ben, cleo]))['id']! as String;
    await ref.setMode(ana, id, 'vote');
    await ref.vote(cleo, id, 'bank');
    await ref.leaveParty(cleo, id);
    expect(store.docs['parties/$id']!['votes'], isEmpty);
  });

  test('a game whose cards have been tidied away never keeps anybody in', () async {
    final id = (await party([ana, ben, cleo]))['id']! as String;
    final before = pips();
    final m = await ref.startMatch(ana, id, 'holdem', stake: 100);
    now = now.add(const Duration(days: 1, hours: 2));
    await store.transaction((tx) async => tx.delete('secrets/${m['id']}'));
    await ref.createParty(ben);
    expect(store.docs['parties/$id']!['members'], isNot(contains('ben')));
    expect(match(m)['status'], 'over');
    expect(pips(), before, reason: 'the stakes went back');
  });

  test('a score or a cash top-up sent twice with one number counts once', () async {
    final id = (await party([ana, ben]))['id']! as String;
    var b = await ref.board(ana, id, {'op': 'seat', 'once': 1});
    final me = (((b['board']! as Map)['players']! as List).first as Map)['id'];
    final op = {'op': 'score', 'id': me, 'delta': 5, 'once': 2};
    b = await ref.board(ana, id, op);
    final again = await ref.board(ana, id, op);
    expect(again['board'], b['board']);
    expect(again['version'], b['version']);

    await ref.cashSit(ben, 'kitchen', 500);
    final before = store.docs['wallets/ben']!['balance']! as int;
    await ref.cashTopUp(ben, 'kitchen', 100, once: 7);
    await ref.cashTopUp(ben, 'kitchen', 100, once: 7);
    expect(before - (store.docs['wallets/ben']!['balance']! as int), 100);
  });

  test('the hourly tidying leaves a party with its chips on the table alone', () async {
    final id = (await party([ana, ben]))['id']! as String;
    await ref.chipTable(ana, id, {'op': 'setup', 'start': 200, 'id': 'a'});
    now = now.add(const Duration(minutes: 70));
    await ref.chipTable(ana, id, {'op': 'bet', 'p': 'ana', 'n': 5, 'id': 'b'});
    final stats = ServerStats(clock: () => now);
    final desk = ModDesk(
      referee: ref,
      browser: MemoryBrowser(store, stats: stats),
      stats: stats,
      passwordHash: PasswordHash.of('x', iterations: 50).toString(),
      clock: () => now,
      autoSweep: false,
    );
    await desk.sweep();
    expect(store.docs['parties/$id'], isNotNull);
    now = now.add(const Duration(hours: 3));
    await desk.sweep();
    expect(store.docs['parties/$id'], isNull, reason: 'really over now');
  });
}
