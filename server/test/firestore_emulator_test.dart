import 'dart:io';
import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

/// The referee on real Firestore (the local emulator):
/// `firebase emulators:exec --only firestore "dart test"` in firebase/.
void main() {
  final host = Platform.environment['FIRESTORE_EMULATOR_HOST'];
  final skip = host == null ? 'needs the Firestore emulator (FIRESTORE_EMULATOR_HOST)' : false;

  test('a whole game of Four in a Row on Firestore, with racing moves', () async {
    final store = FirestoreStore(_Owner(), projectId: 'demo-duel', emulatorHost: host);
    final ref = Referee(store, rng: Random(3));
    const luca = Player(uid: 'luca', name: 'Luca'), sam = Player(uid: 'sam', name: 'Sam');
    final party = await ref.createParty(luca);
    for (final p in [luca, sam]) {
      await ref.wallet(p, carry: 10000);
    }
    await ref.joinParty(sam, party['code']! as String);
    var m = await ref.startMatch(luca, party['id']! as String, 'connect4');
    final id = m['id']! as String;
    Player turn() => (m['seats']! as List)[m['turn']! as int] == 'luca' ? luca : sam;

    // The same move sent twice at once: exactly one lands.
    final tries = await Future.wait([
      for (var i = 0; i < 2; i++)
        ref.move(turn(), id, 1, {'column': 3}).then<Object>((x) => x, onError: (Object e) => e),
    ]);
    expect(tries.whereType<RefereeError>(), hasLength(1));
    m = (await store.get('matches/$id'))!;
    expect((m['state']! as Map)['moves'], [3]);

    for (final col in [0, 3, 0, 3, 0, 3]) {
      m = await ref.move(turn(), id, m['version']! as int, {'column': col});
    }
    expect(m['status'], 'over');
    expect((await store.get('matches/$id'))!['result'], isNotNull);
  }, skip: skip);

  test("Hold'em on Firestore: two friends, two bots, every kind of move", () async {
    final store = FirestoreStore(_Owner(), projectId: 'demo-duel', emulatorHost: host);
    var now = DateTime.now().toUtc();
    final ref = Referee(store, rng: Random(5), clock: () => now);
    final rng = Random(11);
    const luca = Player(uid: 'luca', name: 'Luca'), sam = Player(uid: 'sam', name: 'Sam');
    final party = await ref.createParty(luca);
    for (final p in [luca, sam]) {
      await ref.wallet(p, carry: 10000);
    }
    await ref.joinParty(sam, party['code']! as String);
    await ref.setBots(luca, party['id']! as String, [
      {'name': 'Pip', 'look': 'cap', 'difficulty': 'easy'},
      {'name': 'Finn', 'look': 'fin', 'difficulty': 'hard'},
    ]);
    var m = await ref.startMatch(luca, party['id']! as String, 'holdem', stake: 10);
    final id = m['id']! as String;
    for (var i = 0; i < 400 && m['status'] == 'live'; i++) {
      final p = (m['seats']! as List)[m['turn']! as int] == 'luca' ? luca : sam;
      final move = switch (rng.nextInt(8)) {
        0 => {'kind': 'fold'},
        1 || 2 => {'kind': 'check'},
        3 || 4 || 5 => {'kind': 'call'},
        _ => {'kind': 'raise', 'amount': rng.nextInt(600) + 1},
      };
      try {
        m = await ref.move(p, id, m['version']! as int, move);
      } on RefereeError {
        m = await ref
            .move(p, id, m['version']! as int, {'kind': 'check'})
            .catchError((Object _) => ref.move(p, id, m['version']! as int, {'kind': 'call'}));
      }
      now = now.add(const Duration(seconds: 2));
    }
    expect(m['status'], 'over');
    // Both ask for a rematch: a new table starts.
    await ref.rematch(luca, id);
    final over = await ref.rematch(sam, id);
    expect(over['next'], isA<String>());
    expect((await store.get('matches/${over['next']}'))!['status'], 'live');
  }, skip: skip);

  test('leaving, a bot sitting in and coming back, on Firestore', () async {
    final store = FirestoreStore(_Owner(), projectId: 'demo-duel', emulatorHost: host);
    final ref = Referee(store, rng: Random(7));
    const luca = Player(uid: 'luca', name: 'Luca'),
        sam = Player(uid: 'sam', name: 'Sam'),
        kit = Player(uid: 'kit', name: 'Kit');
    final party = await ref.createParty(luca);
    for (final p in [luca, sam]) {
      await ref.wallet(p, carry: 10000);
    }
    await ref.joinParty(sam, party['code']! as String);
    await ref.joinParty(kit, party['code']! as String);
    final id = (await ref.startMatch(luca, party['id']! as String, 'holdem'))['id']! as String;
    var m = await ref.forfeit(sam, id);
    expect((m['paused']! as Map)['decider'], 'luca');
    m = await ref.decide(luca, id, 'bot');
    expect((m['standIns']! as Map).length, 1);
    m = await ref.rejoin(sam, id);
    expect(m['standIns'], isEmpty);
    expect((await store.get('matches/$id'))!['left'], isEmpty);
    m = await ref.endMatch(luca, id);
    expect((await store.get('matches/$id'))!['result'], containsPair('reason', 'ended'));
  }, skip: skip);

  test('a cash table on Firestore: the lobby, sitting down, hands, cashing out', () async {
    final store = FirestoreStore(_Owner(), projectId: 'demo-duel', emulatorHost: host);
    var now = DateTime.now().toUtc();
    final ref = Referee(store, rng: Random(9), clock: () => now);
    const luca = Player(uid: 'cash-luca', name: 'Luca');
    await ref.wallet(luca, carry: 3000);
    final lobby = await ref.cashLobby(luca);
    expect(lobby['tables'], hasLength(4));
    var t = await ref.cashSit(luca, 'kitchen', 1000);
    for (var i = 0; i < 60; i++) {
      final turn = t['turn'] as int?;
      if (turn != null && ((t['seats']! as List)[turn] as Map)['id'] == luca.uid) {
        t = await ref.cashMove(luca, 'kitchen', t['version']! as int, {'kind': i.isEven ? 'call' : 'fold'});
      } else {
        now = now.add(const Duration(minutes: 1));
        t = await ref.cashTick(luca, 'kitchen');
      }
    }
    expect((await store.get('cash/kitchen'))!['hands'], greaterThan(1));
    await ref.cashLeave(luca, 'kitchen');
    for (var i = 0; i < 20; i++) {
      now = now.add(const Duration(minutes: 1));
      t = await ref.cashTick(luca, 'kitchen');
    }
    final seats = ((await store.get('cash/kitchen'))!['seats']! as List).whereType<Map<Object?, Object?>>();
    expect(seats.any((s) => s['id'] == luca.uid), isFalse);
    expect((await store.get('wallets/${luca.uid}'))!['balance'], isA<int>());
  }, skip: skip);

  group('round trips', () {
    late _Owner client;
    late FirestoreStore store;
    final id = 'trips-${DateTime.now().microsecondsSinceEpoch}';

    setUp(() {
      client = _Owner();
      store = FirestoreStore(client, projectId: 'demo-duel', emulatorHost: host);
    });

    test('reads asked for together travel as one request, which also starts the transaction', () async {
      await store.transaction((tx) async {
        tx.set('trips/$id-a', {'n': 1});
        tx.set('trips/$id-b', {'n': 2});
      });
      expect(client.calls, ['commit'], reason: 'nothing read: one plain write');
      client.calls.clear();
      final sum = await store.transaction((tx) async {
        final docs = await Future.wait([
          tx.get('trips/$id-a'),
          tx.get('trips/$id-b'),
          tx.get('trips/$id-none'),
        ]);
        expect(docs.last, isNull);
        final n = (docs[0]!['n']! as int) + (docs[1]!['n']! as int);
        tx.set('trips/$id-a', {'n': n});
        return n;
      });
      expect(sum, 3);
      expect(client.calls, ['batchGet', 'commit']);
      expect((await store.get('trips/$id-a'))!['n'], 3);
    }, skip: skip);

    test('a document read twice is fetched once, and each read is its own copy', () async {
      await store.transaction(
        (tx) async => tx.set('trips/$id-c', {
          'list': [1, 2],
        }),
      );
      client.calls.clear();
      await store.transaction((tx) async {
        final first = (await tx.get('trips/$id-c'))!;
        (first['list']! as List).add(3);
        final again = (await tx.get('trips/$id-c'))!;
        expect(again['list'], [1, 2]);
        // Later reads join the transaction the first one started.
        expect(await tx.get('trips/$id-none'), isNull);
        // What it wrote is what it reads back.
        tx.set('trips/$id-c', {
          'list': [9],
        });
        expect((await tx.get('trips/$id-c'))!['list'], [9]);
      });
      expect(client.calls, ['batchGet', 'batchGet', 'commit']);
    }, skip: skip);

    test('a call that only looks still lets go of what it read; one that fails rolls back', () async {
      await store.transaction((tx) async => tx.set('trips/$id-d', {'n': 0}));
      client.calls.clear();
      expect(await store.transaction((tx) async => (await tx.get('trips/$id-d'))!['n']), 0);
      expect(client.calls, ['batchGet', 'commit']);
      client.calls.clear();
      await expectLater(
        store.transaction((tx) async {
          await tx.get('trips/$id-d');
          throw const RefereeError(409, 'no');
        }),
        throwsA(isA<RefereeError>()),
      );
      expect(client.calls, ['batchGet', 'rollback']);
      // Nothing is left locked: the next write goes straight through.
      final sw = Stopwatch()..start();
      await store.transaction((tx) async {
        final d = (await tx.get('trips/$id-d'))!;
        tx.set('trips/$id-d', {'n': (d['n']! as int) + 1});
      });
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
      // Nothing asked of Firestore at all: no request.
      client.calls.clear();
      await store.transaction((tx) async {});
      expect(client.calls, isEmpty);
    }, skip: skip);

    test('twenty calls adding to one counter at once all count', () async {
      await store.transaction((tx) async => tx.set('trips/$id-e', {'n': 0}));
      await Future.wait([
        for (var i = 0; i < 20; i++)
          store.transaction((tx) async {
            final d = (await tx.get('trips/$id-e'))!;
            tx.set('trips/$id-e', {'n': (d['n']! as int) + 1});
          }),
      ]);
      expect((await store.get('trips/$id-e'))!['n'], 20);
    }, skip: skip);
  });
}

/// The emulator's full-access token.
class _Owner extends http.BaseClient {
  final _inner = http.Client();

  /// What was asked of Firestore, in order (`batchGet`, `commit`…).
  final calls = <String>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final last = request.url.pathSegments.last;
    calls.add(last.contains(':') ? last.split(':').last : 'get');
    request.headers['authorization'] = 'Bearer owner';
    return _inner.send(request);
  }
}
