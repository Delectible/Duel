import 'dart:convert';
import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Players (hello, restore, moving phones), friends, invites and
/// notifications.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca');
  const sam = Player(uid: 'sam', name: 'Sam');
  const eve = Player(uid: 'eve', name: 'Eve');
  late MemoryStore memory;
  late FakePusher pusher;
  late Referee ref;
  var now = DateTime.utc(2026, 12, 15, 12);

  /// Writes so far (every set in a committed transaction).
  var writes = 0;

  setUp(() {
    memory = _CountingStore(() => writes++);
    pusher = FakePusher();
    now = DateTime.utc(2026, 12, 15, 12);
    writes = 0;
    ref = Referee(
      Outbox(memory, pusher, clock: () => now),
      rng: Random(3),
      clock: () => now,
    )..tokens = const FakeMinter();
  });

  Doc hello(
    String install, {
    String name = 'Luca',
    bool away = false,
    String? fcm,
    String? key,
    Doc? doing,
  }) => {
    'name': name,
    'face': {'color': 'gold'},
    'version': '1.7.0',
    'platform': 'android',
    'away': away,
    'doing': doing ?? {'kind': 'home'},
    'installId': install,
    'fcm': ?fcm,
    'restoreKey': ?key,
  };

  Future<void> sayHello(Player p, {String? install, bool away = false, String? fcm, Doc? doing}) async {
    final r = await ref.hello(
      p,
      hello(install ?? 'phone-${p.uid}', name: p.name, away: away, fcm: fcm, doing: doing),
    );
    expect(r['owner'], isTrue);
  }

  group('hello', () {
    test('makes the player, then writes only what changed (or a stale seen)', () async {
      final r = await ref.hello(luca, hello('phone-1', fcm: 'tok-1', key: 'k' * 32));
      expect(r['owner'], isTrue);
      final code = r['friendCode']! as String;
      expect(code, hasLength(7));
      final doc = memory.docs['players/luca']!;
      expect(doc['name'], 'Luca');
      expect(doc['face'], {'color': 'gold'});
      expect(doc['platform'], 'android');
      expect(doc['fcm'], 'tok-1');
      expect(doc['installId'], 'phone-1');
      expect(doc['restoreHash'], Players.hashKey('k' * 32));
      expect(doc['seen'], now.millisecondsSinceEpoch);
      expect(doc['doing'], {'kind': 'home'});
      expect(memory.docs['friendCodes/$code'], {'uid': 'luca'});

      // The same again a minute later: nothing written.
      final before = writes;
      now = now.add(const Duration(minutes: 1));
      expect((await ref.hello(luca, hello('phone-1')))['friendCode'], code);
      expect(writes, before);
      expect(memory.docs['players/luca']!['fcm'], 'tok-1', reason: 'a hello without a token keeps it');

      // Something changed: written.
      await ref.hello(luca, hello('phone-1', doing: {'kind': 'match', 'game': 'crazy8', 'id': 'm1'}));
      expect(writes, before + 1);
      expect(memory.docs['players/luca']!['doing'], {'kind': 'match', 'game': 'crazy8', 'id': 'm1'});
      expect(memory.docs['players/luca']!['seen'], now.millisecondsSinceEpoch);

      // Nothing changed but seen is getting old: written.
      now = now.add(Players.fresh);
      await ref.hello(luca, hello('phone-1', doing: {'kind': 'match', 'game': 'crazy8', 'id': 'm1'}));
      expect(writes, before + 2);

      // Junk is cleaned up.
      await ref.hello(luca, {
        ...hello('phone-1'),
        'platform': 'fridge',
        'doing': {'kind': 'hacking', 'game': 'x' * 200},
      });
      expect(memory.docs['players/luca']!['platform'], 'android');
      expect(memory.docs['players/luca']!['doing'], {'kind': 'home'});
    });

    test('over HTTP', () async {
      final handler = api(ref, const TrustingVerifier());
      final res = await handler(
        Request(
          'POST',
          Uri.parse('http://referee/v1/hello'),
          headers: {'authorization': 'Bearer luca'},
          body: jsonEncode(hello('phone-1')),
        ),
      );
      expect(res.statusCode, 200);
      final body = jsonDecode(await res.readAsString()) as Map;
      expect(body['owner'], isTrue);
      expect(body['friendCode'], hasLength(7));
    });
  });

  group('restore (reinstall)', () {
    test('the right key gets a token for the old uid; a wrong one is refused', () async {
      await ref.hello(luca, hello('phone-1', key: 'secret-key-0123456789'));
      final r = await ref.restore(const Player(uid: 'new-anon', name: 'x'), 'luca', 'secret-key-0123456789');
      expect(r['uid'], 'luca');
      expect(FakeMinter.uidOf(r['token']! as String), 'luca');

      await expectLater(
        ref.restore(const Player(uid: 'thief', name: 'x'), 'luca', 'wrong-key-0123456789'),
        throwsA(isA<RefereeError>().having((e) => e.status, 'status', 403)),
      );
      // No key kept: nothing to restore.
      await ref.hello(sam, hello('phone-2'));
      await expectLater(
        ref.restore(const Player(uid: 'thief', name: 'x'), 'sam', 'anything-at-all-123'),
        throwsA(isA<RefereeError>()),
      );
    });
  });

  group('moving to a new phone', () {
    test('code, claim, the new phone owns it, the old one hears it moved', () async {
      await ref.hello(luca, hello('old-phone', fcm: 'old-token', key: 'old-key-0123456789'));
      final data = jsonEncode({
        'name': 'Luca',
        'owned': ['hat.crown'],
      });
      final start = await ref.moveStart(luca, data);
      final code = start['code']! as String;
      expect(code, hasLength(8));
      expect(start['until'], now.add(Players.moveLife).millisecondsSinceEpoch);

      // The new phone (signed in anonymously as someone else) claims it.
      const fresh = Player(uid: 'fresh-anon', name: 'Player');
      final claim = await ref.moveClaim(
        fresh,
        code.toLowerCase(),
        installId: 'new-phone',
        restoreKey: 'new-key-0123456789',
      );
      expect(claim['uid'], 'luca');
      expect(FakeMinter.uidOf(claim['token']! as String), 'luca');
      expect(claim['data'], data);
      expect(memory.docs['transfers/$code'], isNull, reason: 'used once');
      final player = memory.docs['players/luca']!;
      expect(player['installId'], 'new-phone');
      expect(player['formerInstalls'], ['old-phone']);
      expect(player['fcm'], isNull, reason: 'the new phone sends its own');
      expect(player['restoreHash'], Players.hashKey('new-key-0123456789'));

      // The code can't be used twice.
      await expectLater(ref.moveClaim(eve, code), throwsA(isA<RefereeError>()));

      // The old phone's next hello: not yours any more (and nothing written).
      final w = writes;
      expect((await ref.hello(luca, hello('old-phone', fcm: 'old-token')))['owner'], isFalse);
      expect(writes, w);
      expect(memory.docs['players/luca']!['fcm'], isNull);
      // The new phone carries on as Luca.
      expect((await ref.hello(luca, hello('new-phone', fcm: 'new-token')))['owner'], isTrue);
      // The old key no longer restores.
      await expectLater(ref.restore(eve, 'luca', 'old-key-0123456789'), throwsA(isA<RefereeError>()));
      expect((await ref.restore(eve, 'luca', 'new-key-0123456789'))['uid'], 'luca');
    });

    test('codes run out after 10 minutes; a new code replaces the old', () async {
      await ref.hello(luca, hello('old-phone'));
      final first = (await ref.moveStart(luca, '{}'))['code']! as String;
      final second = (await ref.moveStart(luca, '{}'))['code']! as String;
      expect(memory.docs['transfers/$first'], isNull);
      now = now.add(const Duration(minutes: 11));
      await expectLater(
        ref.moveClaim(sam, second, installId: 'x'),
        throwsA(isA<RefereeError>().having((e) => e.status, 'status', 404)),
      );
    });

    test('wrong guesses are limited', () async {
      await ref.hello(luca, hello('old-phone'));
      final code = (await ref.moveStart(luca, '{}'))['code']! as String;
      for (var i = 0; i < Players.maxGuesses; i++) {
        await expectLater(ref.moveClaim(eve, 'ZZZZZZZZ'), throwsA(isA<RefereeError>()));
      }
      // Even the right code waits now.
      await expectLater(
        ref.moveClaim(eve, code, installId: 'eve-phone'),
        throwsA(isA<RefereeError>().having((e) => e.status, 'status', 429)),
      );
      // Later (the code has run out too by then: a new one).
      now = now.add(Players.guessWindow + const Duration(seconds: 1));
      final next = (await ref.moveStart(luca, '{}'))['code']! as String;
      expect((await ref.moveClaim(eve, next, installId: 'eve-phone'))['uid'], 'luca');
    });

    test('too big, or before the first hello', () async {
      await expectLater(ref.moveStart(sam, '{}'), throwsA(isA<RefereeError>()));
      await ref.hello(sam, hello('p'));
      await expectLater(
        ref.moveStart(sam, 'x' * (Players.maxMoveData + 1)),
        throwsA(isA<RefereeError>().having((e) => e.status, 'status', 413)),
      );
    });
  });

  group('friends', () {
    test('by code: mutual at once, and the other hears about it', () async {
      await sayHello(luca, fcm: 'luca-token');
      final samCode =
          (await ref.hello(sam, hello('sam-phone', name: 'Sam', fcm: 'sam-token')))['friendCode']! as String;
      final r = await ref.addFriend(luca, code: samCode.toLowerCase());
      expect((r['friend']! as Map)['uid'], 'sam');
      expect(((memory.docs['friends/luca']!['list']! as Map)['sam']! as Map)['name'], 'Sam');
      expect((memory.docs['friends/sam']!['list']! as Map).keys, ['luca']);
      expect(pusher.sent.single.token, 'sam-token');
      expect(pusher.sent.single.push.body, 'Luca added you as a friend');
      expect(pusher.sent.single.push.data['kind'], 'friend');

      // Again: nothing new, no second notification.
      expect((await ref.addFriend(luca, code: samCode))['already'], isTrue);
      expect(pusher.sent, hasLength(1));

      // Lists, with presence.
      final list = await ref.friendsOf(luca);
      final f = (list['friends']! as List).single as Map;
      expect(f['uid'], 'sam');
      expect(f['online'], isTrue);
      now = now.add(const Duration(minutes: 5));
      expect((((await ref.friendsOf(luca))['friends']! as List).single as Map)['online'], isFalse);

      await expectLater(ref.addFriend(luca, code: 'NOPE123'), throwsA(isA<RefereeError>()));
      final own = memory.docs['players/luca']!['friendCode']! as String;
      await expectLater(ref.addFriend(luca, code: own), throwsA(isA<RefereeError>()));

      await ref.removeFriend(sam, 'luca');
      expect((memory.docs['friends/luca']!['list']! as Map), isEmpty);
      expect((memory.docs['friends/sam']!['list']! as Map), isEmpty);
    });

    test('by uid: only with someone in your party (or game)', () async {
      await sayHello(luca);
      await sayHello(sam);
      await sayHello(eve);
      final party = await ref.createParty(luca);
      final id = party['id']! as String;
      await expectLater(ref.addFriend(luca, uid: 'sam', party: id), throwsA(isA<RefereeError>()));
      await ref.joinParty(sam, party['code']! as String);
      await ref.addFriend(luca, uid: 'sam', party: id);
      expect((memory.docs['friends/sam']!['list']! as Map).keys, ['luca']);
      await expectLater(ref.addFriend(luca, uid: 'eve', party: id), throwsA(isA<RefereeError>()));
      await expectLater(ref.addFriend(luca, uid: 'eve'), throwsA(isA<RefereeError>()));
      // Played in the same game.
      await ref.joinParty(eve, party['code']! as String);
      final match = await ref.startMatch(luca, id, 'crazy8');
      await ref.leaveParty(eve, id);
      await ref.addFriend(sam, uid: 'eve', match: match['id']! as String);
      expect((memory.docs['friends/eve']!['list']! as Map).keys, ['sam']);
    });

    test('invites need a friend, make a party if needed, and notify', () async {
      await sayHello(luca, fcm: 'luca-token');
      await sayHello(sam, fcm: 'sam-token');
      await sayHello(eve, fcm: 'eve-token');
      await expectLater(ref.invite(luca, 'sam'), throwsA(isA<RefereeError>()));
      final samCode = memory.docs['players/sam']!['friendCode']! as String;
      await ref.addFriend(luca, code: samCode);
      pusher.sent.clear();

      final r = await ref.invite(luca, 'sam');
      final party = r['party']! as Map;
      expect(party['members'], ['luca'], reason: 'a party made for the invite');
      final push = pusher.sent.single;
      expect(push.token, 'sam-token');
      expect(push.push.data, {'kind': 'invite', 'code': party['code'], 'party': party['id'], 'from': 'Luca'});

      // In a party already: that one.
      pusher.sent.clear();
      final again = await ref.invite(luca, 'sam', party: party['id']! as String);
      expect((again['party']! as Map)['id'], party['id']);
      // Sam joins; inviting again sends nothing.
      await ref.joinParty(sam, party['code']! as String);
      pusher.sent.clear();
      expect((await ref.invite(luca, 'sam', party: party['id']! as String))['already'], isTrue);
      expect(pusher.sent, isEmpty);
    });
  });

  group('game notifications', () {
    Future<Doc> partyOfTwo({bool samAway = true}) async {
      await sayHello(luca, fcm: 'luca-token', doing: {'kind': 'party'});
      await sayHello(sam, fcm: 'sam-token', away: samAway);
      final party = await ref.createParty(luca);
      await ref.joinParty(sam, party['code']! as String);
      return party;
    }

    test('a game starting reaches only who is away', () async {
      final party = await partyOfTwo();
      await ref.startMatch(luca, party['id']! as String, 'connect4');
      expect(pusher.sent.map((s) => s.token), ['sam-token']);
      expect(pusher.sent.single.push.data['kind'], 'start');
    });

    test('your turn: once per turn, only while away, never for bots', () async {
      final party = await partyOfTwo(samAway: false);
      var match = await ref.startMatch(luca, party['id']! as String, 'connect4');
      expect(pusher.sent, isEmpty, reason: 'both in the app');
      // Sam goes away. Luca moves (if it's Luca's turn first).
      await sayHello(sam, fcm: 'sam-token', away: true);
      final seats = (match['seats']! as List).cast<String>();
      Player turn() => seats[match['turn']! as int] == 'luca' ? luca : sam;
      if (turn() == sam) {
        // Sam's first turn: covered by the start (Sam was here then).
        await sayHello(sam, fcm: 'sam-token');
        match = await ref.move(sam, match['id']! as String, match['version']! as int, {'column': 3});
        await sayHello(sam, fcm: 'sam-token', away: true);
      }
      pusher.sent.clear();
      match = await ref.move(luca, match['id']! as String, match['version']! as int, {'column': 0});
      expect(pusher.sent.map((s) => (s.token, s.push.data['kind'])), [('sam-token', 'turn')]);
      // Sam's turn runs out and is played for them: Luca's turn, Luca is here.
      pusher.sent.clear();
      now = now.add(const Duration(minutes: 1));
      match = await ref.claimTimeout(luca, match['id']! as String);
      expect(pusher.sent, isEmpty);
      // Sam back in the app: Luca moves, no notification.
      await sayHello(sam, fcm: 'sam-token');
      match = await ref.move(luca, match['id']! as String, match['version']! as int, {'column': 1});
      expect(pusher.sent, isEmpty);
    });

    test('a token FCM refuses is dropped', () async {
      await sayHello(sam, fcm: 'dead-token', away: true);
      await sayHello(luca);
      pusher.bad.add('dead-token');
      await ref.addFriend(luca, code: memory.docs['players/sam']!['friendCode']! as String);
      expect(memory.docs['players/sam']!['fcm'], isNull);
    });

    test('bots get no notifications', () async {
      await sayHello(luca, fcm: 'luca-token', away: true);
      final party = await ref.createParty(luca);
      await ref.setBots(luca, party['id']! as String, [
        {'name': 'Bot', 'difficulty': 'easy'},
      ]);
      await ref.startMatch(luca, party['id']! as String, 'connect4');
      expect(pusher.sent.map((s) => s.token), ['luca-token']);
    });
  });
}

/// Counts committed writes.
class _CountingStore extends MemoryStore {
  _CountingStore(this.onWrite);
  final void Function() onWrite;

  @override
  Future<T> transaction<T>(Future<T> Function(Tx tx) body) =>
      super.transaction((tx) => body(_CountingTx(tx, onWrite)));
}

class _CountingTx implements Tx {
  _CountingTx(this.inner, this.onWrite);
  final Tx inner;
  final void Function() onWrite;

  @override
  Future<Doc?> get(String path) => inner.get(path);

  @override
  void set(String path, Doc doc) {
    if (path.startsWith('players/')) onWrite();
    inner.set(path, doc);
  }

  @override
  void delete(String path) => inner.delete(path);
}
