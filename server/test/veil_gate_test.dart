import 'dart:math';

import 'package:duel_engine/poker/tournament.dart';
import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// Apps from before the card games kept the deck to themselves (1.14):
/// they're asked to update rather than shown a table they can't follow,
/// and games they were already in finish as they were.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca', version: '1.13.0');
  const sam = Player(uid: 'sam', name: 'Sam', version: '1.13.0');
  const newLuca = Player(uid: 'luca', name: 'Luca', version: '1.15.0');
  const newSam = Player(uid: 'sam', name: 'Sam', version: '1.15.0');
  const kim = Player(uid: 'kim', name: 'Kim', version: '1.13.0');
  const veiled = ['crazy8', 'gofish', 'spades', 'blitz'];

  late MemoryStore store;
  late Referee ref;
  late String id, code;

  Future<void> party(List<Player> people) async {
    store = MemoryStore();
    ref = Referee(store, rng: Random(3));
    final p = await ref.createParty(people.first);
    id = p['id']! as String;
    code = p['code']! as String;
    for (final x in people.skip(1)) {
      await ref.joinParty(x, code);
    }
  }

  Matcher refused(String says) => throwsA(
    isA<RefereeError>().having(
      (e) => e.message,
      'message',
      allOf(contains(says), matches(RegExp(r'1\.1[45]'))),
    ),
  );

  Future<void> put(String path, Doc doc) => store.transaction((tx) async => tx.set(path, doc));

  /// The match as a referee from before 1.14 would have left it: the seed
  /// in the state everyone reads, and no notes.
  Future<Doc> old(Doc m) async {
    final mid = m['id']! as String;
    final secret = store.docs['secrets/$mid']!;
    final state = {...secret['state']! as Doc}
      ..remove('v')
      ..remove('dealt')
      ..remove('open')
      ..['moves'] = <Doc>[];
    final game = onlineGames[m['game']]!;
    await put('secrets/$mid', {'state': state, 'hands': <String, Object?>{}});
    final match = {...store.docs['matches/$mid']!, 'state': game.public(state), 'turn': game.turn(state)};
    await put('matches/$mid', match);
    return match;
  }

  Future<Doc> playOut(Doc m, Map<String, Player> people) async {
    final mid = m['id']! as String;
    for (var i = 0; i < 4000 && m['status'] == 'live'; i++) {
      final seat = m['turn']! as int;
      final state = store.docs['secrets/$mid']!['state']! as Doc;
      m = await ref.move(
        people[(m['seats']! as List)[seat]]!,
        mid,
        m['version']! as int,
        onlineGames[m['game']]!.autoMove(state, seat, Random(i)),
      );
    }
    return m;
  }

  for (final game in veiled) {
    test('$game: an old app is asked to update, for this game only', () async {
      await party([newLuca, sam]);
      await expectLater(ref.startMatch(newLuca, id, game), refused('Sam needs the latest Duel'));
      await party([luca, sam]);
      await expectLater(ref.startMatch(luca, id, game), refused('Luca and Sam need'));
      expect((await ref.startMatch(luca, id, 'connect4'))['status'], 'live');
    });

    test('$game: a game from before finishes as it was; its rematch waits for the update', () async {
      await party([newLuca, newSam]);
      var m = await old(await ref.startMatch(newLuca, id, game));
      // (Both phones are still on the old app.)
      await put('parties/$id', {
        ...store.docs['parties/$id']!,
        'versions': {'luca': '1.13.0', 'sam': '1.13.0'},
      });
      expect((m['state']! as Map)['seed'], isA<int>(), reason: 'its phones replay it');
      m = await playOut(m, {'luca': luca, 'sam': sam});
      expect(m['status'], 'over');
      expect((m['state']! as Map)['seed'], isA<int>());
      final last = (((m['state']! as Map)['moves']! as List).last) as Map;
      expect(last.keys, isNot(contains('to')));
      final mid = m['id']! as String;
      await ref.rematch(luca, mid);
      await expectLater(ref.rematch(sam, mid), refused('Luca and Sam need'));
      await ref.checkParty(newLuca, id);
      await ref.checkParty(newSam, id);
      m = await ref.rematch(newSam, mid);
      final next = store.docs['matches/${m['next']}']!;
      expect((next['state']! as Map).containsKey('seed'), isFalse);
    });

    test('$game: an old app cannot join to watch one it cannot follow', () async {
      await party([newLuca, newSam]);
      final m = await ref.startMatch(newLuca, id, game);
      await expectLater(ref.joinParty(kim, code), refused('update from the store'));
      await ref.endMatch(newLuca, m['id']! as String);
      expect((await ref.joinParty(kim, code))['members'], contains('kim'));
    });
  }

  test('every shuffle is too big to guess', () async {
    for (final e in onlineGames.entries) {
      final state = e.value.start(e.value.minPlayers, Random(5), first: 0, humans: {0, 1});
      if (state['seed'] case final int seed) expect(seed, greaterThan(1 << 40), reason: e.key);
    }
    Referee(MemoryStore());
    expect(Tournament.seedOf(Random(5)), greaterThan(1 << 40));
  });
}
