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
}
