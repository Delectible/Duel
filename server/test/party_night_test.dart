import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// The night's tally on the party doc, and the peek an invite link gets.
void main() {
  const sam = Player(uid: 'sam', name: 'Sam', version: '2.0.0');
  const ana = Player(uid: 'ana', name: 'Ana', version: '2.0.0');
  const eve = Player(uid: 'eve', name: 'Eve', version: '2.0.0');
  final people = {sam.uid: sam, ana.uid: ana};

  late MemoryStore store;
  late Referee ref;
  var now = DateTime.utc(2026, 12, 22, 20);

  setUp(() {
    now = DateTime.utc(2026, 12, 22, 20);
    store = MemoryStore();
    ref = Referee(store, rng: Random(7), clock: () => now);
  });

  Future<Doc> party() async {
    final p = await ref.createParty(sam);
    return ref.joinParty(ana, p['code']! as String);
  }

  /// Plays [game] to its end with what an easy bot would do each turn.
  Future<Doc> playOut(String partyId, String game) async {
    var m = await ref.startMatch(sam, partyId, game);
    final rng = Random(3);
    while (m['status'] == 'live') {
      final id = m['id']! as String;
      final secret = (await store.get('secrets/$id'))!['state']! as Map<String, Object?>;
      final seat = m['turn']! as int;
      final mover = people[(m['seats']! as List)[seat]]!;
      m = await ref.move(mover, id, m['version']! as int, onlineGames[game]!.autoMove(secret, seat, rng));
    }
    return m;
  }

  test('each game the party finishes goes on the tally, with the write that ends it', () async {
    final p = await party();
    final id = p['id']! as String;
    expect((await store.get('parties/$id'))!['tally'], isNull);

    final first = await playOut(id, 'connect4');
    final winner = (first['result']! as Map)['winner'];
    var tally = (await store.get('parties/$id'))!['tally']! as Map;
    expect(tally['games'], 1);
    if (winner is int) {
      expect(tally['wins'], {(first['seats']! as List)[winner]: 1});
      expect((tally['last']! as Map)['game'], 'connect4');
    } else {
      expect(tally['wins'], isEmpty, reason: 'a draw is a game nobody won');
    }

    // A second game adds to it.
    await playOut(id, 'connect4');
    tally = (await store.get('parties/$id'))!['tally']! as Map;
    expect(tally['games'], 2);
    expect((tally['wins']! as Map).values.fold<int>(0, (a, b) => a + (b! as int)), lessThanOrEqualTo(2));
  });

  test('a game the host ends is not a game played', () async {
    final p = await party();
    final id = p['id']! as String;
    final m = await ref.startMatch(sam, id, 'connect4');
    await ref.endMatch(sam, m['id']! as String);
    expect((await store.get('parties/$id'))!['tally'], isNull);
  });

  test('walking out of a one-on-one hands the other the win', () async {
    final p = await party();
    final id = p['id']! as String;
    final m = await ref.startMatch(sam, id, 'connect4');
    await ref.forfeit(ana, m['id']! as String);
    final tally = (await store.get('parties/$id'))!['tally']! as Map;
    expect(tally['wins'], {'sam': 1});
  });

  test('bots share one line', () async {
    final p = await ref.createParty(sam);
    final id = p['id']! as String;
    await ref.setBots(sam, id, [
      {'name': 'Pip', 'look': 'cap', 'difficulty': 'hard'},
    ]);
    var m = await ref.startMatch(sam, id, 'connect4');
    final rng = Random(5);
    while (m['status'] == 'live') {
      final mid = m['id']! as String;
      final secret = (await store.get('secrets/$mid'))!['state']! as Map<String, Object?>;
      final move = onlineGames['connect4']!.autoMove(secret, m['turn']! as int, rng);
      m = await ref.move(sam, mid, m['version']! as int, move);
    }
    final tally = (await store.get('parties/$id'))!['tally']! as Map;
    final winner = (m['result']! as Map)['winner'];
    expect(tally['wins'], winner == (m['seats']! as List).indexOf('sam') ? {'sam': 1} : {'bots': 1});
  });

  test('a party picked up the next day starts a new night', () async {
    final p = await party();
    final id = p['id']! as String;
    final m = await ref.startMatch(sam, id, 'connect4');
    await ref.forfeit(ana, m['id']! as String);
    now = now.add(const Duration(hours: 20));
    final next = await ref.startMatch(sam, id, 'connect4');
    await ref.forfeit(sam, next['id']! as String);
    final tally = (await store.get('parties/$id'))!['tally']! as Map;
    expect(tally['games'], 1);
    expect(tally['wins'], {'ana': 1});
  });

  test('a peek says whose party a code leads to, and no more', () async {
    final p = await party();
    final code = p['code']! as String;
    var peek = await ref.peekParty(eve, code.toLowerCase());
    expect(peek, {'host': 'Sam', 'face': anything, 'size': 2, 'full': false});
    await ref.startMatch(sam, p['id']! as String, 'gops');
    peek = await ref.peekParty(eve, code);
    expect(peek['game'], 'gops');
    expect((await store.get('parties/${p['id']}'))!['members'], [
      'sam',
      'ana',
    ], reason: 'looking is not joining');
    await expectLater(ref.peekParty(eve, 'ZZZZZZ'), throwsA(isA<RefereeError>()));
    await ref.endParty(sam, p['id']! as String);
    await expectLater(ref.peekParty(eve, code), throwsA(isA<RefereeError>()));
  });
}
