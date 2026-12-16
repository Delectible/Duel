import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// One player on two devices (a phone and a browser, linked): both at the
/// same table or game never fight over the seat, and `players/{uid}.at`
/// says where they sit so the other device can follow.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca'), sam = Player(uid: 'sam', name: 'Sam');
  late MemoryStore store;
  late Referee ref;
  late DateTime now;

  setUp(() async {
    store = MemoryStore();
    now = DateTime.utc(2026, 12, 16, 12);
    ref = Referee(store, rng: Random(9), clock: () => now);
    await ref.wallet(luca, carry: 5000);
    await ref.wallet(sam, carry: 5000);
    // Both of Luca's devices have said hello.
    await ref.hello(luca, {'installId': 'phone', 'platform': 'android'});
    await ref.hello(luca, {'installId': 'laptop', 'platform': 'web'});
  });

  Future<Map<String, Object?>?> at(String uid) async =>
      ((await store.get('players/$uid'))?['at'] as Map?)?.cast<String, Object?>();

  Map<Object?, Object?>? seatOf(Map<String, Object?> t, String uid) =>
      (t['seats']! as List).whereType<Map<Object?, Object?>>().where((s) => s['id'] == uid).firstOrNull;

  test('the phone plays, the browser steps away (hidden tab, "Are you still here?"): never sat out '
      'while the phone checks in; only once no device is here', () async {
    await ref.cashSit(luca, 'kitchen', 1000, checksIn: true);
    var t = await ref.cashSit(sam, 'kitchen', 1000, checksIn: true);
    for (var i = 0; i < 40; i++) {
      now = now.add(const Duration(seconds: 5));
      await ref.cashTick(luca, 'kitchen', here: true, device: 'phone');
      t = await ref.cashTick(luca, 'kitchen', away: true, device: 'laptop');
      await ref.cashTick(sam, 'kitchen', here: true);
      expect(seatOf(t, 'luca')?['away'], isNot(true), reason: 'the phone is here (round $i)');
      final turn = t['turn'] as int?;
      final who = turn == null ? null : ((t['seats']! as List)[turn] as Map?)?['id'];
      if (who != null) {
        final p = who == 'luca' ? luca : sam;
        t = await ref.cashMove(p, 'kitchen', t['version']! as int, {'kind': 'call'});
      }
    }
    expect(seatOf(t, 'luca')?['outSince'], isNull, reason: 'dealt in all along');
    // The phone goes too: now nobody's here.
    t = await ref.cashTick(luca, 'kitchen', away: true, device: 'phone');
    now = now.add(const Duration(seconds: 1));
    t = await ref.cashTick(sam, 'kitchen', here: true);
    final turn = t['turn'] as int?;
    if (turn != null && ((t['seats']! as List)[turn] as Map?)?['id'] == 'luca') {
      fail('a quiet seat is never waited on');
    }
  });

  test('at: noted on sitting down and getting up (cash and blackjack), only when it changes', () async {
    expect(await at('luca'), isNull);
    await ref.cashSit(luca, 'kitchen', 1000, checksIn: true);
    expect(await at('luca'), {'kind': 'cash', 'id': 'kitchen', 'name': 'the Kitchen Table'});
    final player = await store.get('players/luca');
    now = now.add(const Duration(seconds: 5));
    await ref.cashTick(luca, 'kitchen', here: true, device: 'phone');
    expect(await store.get('players/luca'), player, reason: 'a check-in writes nothing there');
    // Cash out mid-hand (or not): gone at once as far as the devices go.
    await ref.cashLeave(luca, 'kitchen');
    expect(await at('luca'), isNull);
    // And straight on to blackjack (a seat cashing out after the hand
    // doesn't hold you).
    await ref.bjSit(luca, 'main', checksIn: true);
    expect(await at('luca'), containsPair('kind', 'bj'));
    await ref.bjLeave(luca, 'main');
    expect(await at('luca'), isNull);
    // Sam never said hello: nothing to note (no player doc made up).
    await ref.cashSit(sam, 'kitchen', 1000);
    expect(await store.get('players/sam'), isNull);
  });

  test('a party game: the browser stepping away leaves the seat to the phone playing it', () async {
    final p = await ref.createParty(luca);
    await ref.joinParty(sam, p['code']! as String);
    var m = await ref.startMatch(luca, p['id']! as String, 'connect4');
    final mid = m['id']! as String;
    await ref.hello(luca, {
      'installId': 'phone',
      'platform': 'android',
      'doing': {'kind': 'match', 'game': 'connect4', 'id': mid},
    });
    await ref.hello(luca, {
      'installId': 'laptop',
      'platform': 'web',
      'away': true,
      'doing': {'kind': 'match', 'game': 'connect4', 'id': mid},
    });
    m = await ref.standAside(luca, mid, idle: true, device: 'laptop');
    expect(m['standIns'], isEmpty, reason: 'the phone is playing it: no bot');
    m = await ref.standAside(luca, mid, idle: true, device: 'phone');
    expect(m['standIns'], isNotEmpty, reason: 'no device playing it now');
  });

  test('leaving the party: players/{uid}.party goes (the other device stops following it)', () async {
    final p = await ref.createParty(luca);
    expect((await store.get('players/luca'))!['party'], p['id']);
    await ref.leaveParty(luca, p['id']! as String);
    expect((await store.get('players/luca'))!.containsKey('party'), isFalse);
  });
}
