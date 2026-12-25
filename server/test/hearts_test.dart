import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// Hearts online: three cards passed by everyone at once, in any order and
/// unseen until all are in; a fresh clock for whoever leads.
void main() {
  const people = [
    Player(uid: 'luca', name: 'Luca', version: '1.16.0'),
    Player(uid: 'sam', name: 'Sam', version: '1.16.0'),
    Player(uid: 'mia', name: 'Mia', version: '1.16.0'),
  ];
  Player who(Doc m, int seat) => people.firstWhere((p) => p.uid == (m['seats']! as List)[seat]);

  test('passing: any order, unseen, once; then the leader gets a full turn', () async {
    var now = DateTime.utc(2026);
    final ref = Referee(MemoryStore(), rng: Random(3), clock: () => now);
    final p = await ref.createParty(people[0]);
    for (final p in people) {
      await ref.wallet(p, carry: 10000);
    }
    for (final q in people.skip(1)) {
      await ref.joinParty(q, p['code']! as String);
    }
    await ref.setBots(people[0], p['id']! as String, const [
      {'name': 'Pip', 'look': 'cap', 'difficulty': 'hard'},
    ]);
    var m = await ref.startMatch(people[0], p['id']! as String, 'hearts');
    final id = m['id']! as String, v = m['version']! as int;
    Future<Doc> mine(int seat) async => (await ref.store.get('matches/$id/hands/${who(m, seat).uid}'))!;
    Map<Object?, Object?> state() => m['state']! as Map;
    Doc pass(List<Object?> hand, {int from = 0, int n = 1}) => {
      'kind': 'pass',
      'cards': hand.skip(from).take(3).toList(),
      'hand': n,
    };

    // The bot's are in already.
    expect(state()['ready'], hasLength(1));
    final first = m['turn']! as int;
    // The others go first, all on the version they have.
    final rest = [
      for (final (s, uid) in (m['seats']! as List).indexed)
        if (s != first && people.any((p) => p.uid == uid)) s,
    ];
    now = now.add(const Duration(seconds: 3));
    final clock = m['deadline'];
    for (final s in rest) {
      final hand = (await mine(s))['cards']! as List;
      m = await ref.move(who(m, s), id, v, pass(hand));
      expect(((await mine(s))['passed']! as List).single, hand.take(3).join(' '));
      await expectLater(ref.move(who(m, s), id, v, pass(hand, from: 3)), throwsA(isA<RefereeError>()));
    }
    expect(m['turn'], first);
    expect(m['deadline'], clock, reason: 'the last one still has only their own time');
    expect(state()['ready'], hasLength(3));
    expect(state()['moves'], isEmpty);
    expect(state().containsKey('picks'), isFalse);
    // Not theirs, not three, not this hand.
    final hand = (await mine(first))['cards']! as List, other = (await mine(rest[0]))['cards']! as List;
    for (final bad in [
      pass([hand[0], hand[1], other[0]]),
      pass([hand[0], hand[1]]),
      pass([hand[0], hand[0], hand[1]]),
      pass(hand, n: 2),
      {'kind': 'play', 'card': hand[0]},
    ]) {
      await expectLater(ref.move(who(m, first), id, v, bad), throwsA(isA<RefereeError>()));
    }
    now = now.add(const Duration(seconds: 5));
    m = await ref.move(who(m, first), id, v, pass(hand));
    final swap = (state()['moves']! as List).first as Map;
    expect(swap['kind'], 'swap');
    expect(swap.containsKey('cards'), isFalse, reason: 'who passed what stays between two people');
    expect(state()['ready'], isEmpty);
    expect(m['deadline'], isNot(clock));
    // Each has their 13 and the three that came.
    for (final s in [first, ...rest]) {
      expect((await mine(s))['cards'], hasLength(16));
    }
    await expectLater(ref.move(who(m, first), id, v, pass(hand)), throwsA(isA<RefereeError>()));
  });
}
