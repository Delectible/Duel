import 'dart:convert';
import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Players (hello, restore, moving phones), friends, invites and
/// notifications.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca', version: '1.15.0');
  const sam = Player(uid: 'sam', name: 'Sam', version: '1.15.0');
  const eve = Player(uid: 'eve', name: 'Eve', version: '1.15.0');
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

  /// [uid]'s device [install], as the referee keeps it.
  Doc device(String uid, String install) =>
      ((memory.docs['players/$uid']!['devices']! as Map)[install]! as Map).cast<String, Object?>();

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

  group('a test notification (1.15.0)', () {
    test('goes to the device that asked alone, though its app is open; a dead token is dropped', () async {
      await sayHello(luca, install: 'phone', fcm: 'tok-phone');
      await sayHello(luca, install: 'tablet', fcm: 'tok-tablet');
      expect(await ref.testPush(luca, installId: 'phone'), {'sent': 'ok'});
      expect([for (final s in pusher.sent) s.token], ['tok-phone']);
      expect(pusher.sent.single.push.data, {'kind': 'test'});
      expect(await ref.testPush(luca, installId: 'nobody'), {'sent': 'none'});
      pusher.bad.add('tok-phone');
      expect(await ref.testPush(luca, installId: 'phone'), {'sent': 'badToken'});
      expect(device('luca', 'phone')['fcm'], isNull);
      expect(device('luca', 'tablet')['fcm'], 'tok-tablet');
    });

    test('one at a time', () async {
      await sayHello(luca, install: 'phone', fcm: 'tok-phone');
      final first = ref.testPush(luca, installId: 'phone', after: 1);
      await expectLater(ref.testPush(luca, installId: 'phone'), throwsA(isA<RefereeError>()));
      expect(await first, {'sent': 'ok'});
      expect(pusher.sent, hasLength(1));
    });
  });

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
      expect(device('luca', 'phone-1')['fcm'], 'tok-1');
      expect(device('luca', 'phone-1')['restoreHash'], Players.hashKey('k' * 32));
      expect(device('luca', 'phone-1')['seen'], now.millisecondsSinceEpoch);
      expect(doc['seen'], now.millisecondsSinceEpoch);
      expect(doc['doing'], {'kind': 'home'});
      expect(memory.docs['friendCodes/$code'], {'uid': 'luca'});

      // The same again a minute later: nothing written.
      final before = writes;
      now = now.add(const Duration(minutes: 1));
      expect((await ref.hello(luca, hello('phone-1')))['friendCode'], code);
      expect(writes, before);
      expect(device('luca', 'phone-1')['fcm'], 'tok-1', reason: 'a hello without a token keeps it');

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
      expect((player['devices']! as Map).keys, ['new-phone']);
      expect(player['formerInstalls'], ['old-phone']);
      expect(device('luca', 'new-phone')['fcm'], isNull, reason: 'the new phone sends its own');
      expect(device('luca', 'new-phone')['restoreHash'], Players.hashKey('new-key-0123456789'));

      // The code can't be used twice.
      await expectLater(ref.moveClaim(eve, code), throwsA(isA<RefereeError>()));

      // The old phone's next hello: not yours any more (and nothing written).
      final w = writes;
      expect((await ref.hello(luca, hello('old-phone', fcm: 'old-token')))['owner'], isFalse);
      expect(writes, w);
      expect(Outbox.tokens(memory.docs['players/luca']), isEmpty);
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

  group('linked devices', () {
    Future<String> link(
      Player p,
      String install, {
      String platform = 'web',
      String? label,
      String? key,
    }) async {
      final code = (await ref.linkStart(p))['code']! as String;
      final r = await ref.linkClaim(
        Player(uid: 'anon-$install', name: 'Player'),
        code,
        installId: install,
        restoreKey: key,
        label: label,
        platform: platform,
      );
      expect(r['uid'], p.uid);
      expect(FakeMinter.uidOf(r['token']! as String), p.uid);
      return code;
    }

    test('an old single-phone player becomes one device on the next hello', () async {
      await memory.transaction((tx) async {
        tx.set('players/luca', {
          'name': 'Luca',
          'installId': 'old-phone',
          'fcm': 'tok',
          'restoreHash': Players.hashKey('k' * 20),
          'platform': 'ios',
          'seen': 5,
          'created': 1,
          'friendCode': 'ABCDEFG',
        });
      });
      expect(Outbox.tokens(memory.docs['players/luca']), {'tok'}, reason: 'before the hello too');
      await ref.hello(luca, {...hello('old-phone'), 'platform': 'ios'});
      final doc = memory.docs['players/luca']!;
      expect(doc.containsKey('installId'), isFalse);
      expect(doc.containsKey('fcm'), isFalse);
      expect(doc.containsKey('restoreHash'), isFalse);
      final d = device('luca', 'old-phone');
      expect(d['fcm'], 'tok');
      expect(d['platform'], 'ios');
      expect(d['added'], 1);
      expect(d['restoreHash'], Players.hashKey('k' * 20));
      expect((await ref.devices(luca, installId: 'old-phone'))['devices'], [
        {
          'id': 'old-phone',
          'label': 'iPhone',
          'platform': 'ios',
          'seen': now.millisecondsSinceEpoch,
          'added': 1,
          'away': false,
          'you': true,
        },
      ]);
    });

    test('a code links a second device; both stay this player', () async {
      await ref.hello(luca, hello('phone', fcm: 'phone-token'));
      await expectLater(ref.linkStart(sam), throwsA(isA<RefereeError>()), reason: 'no hello yet');
      final code = await link(luca, 'laptop', label: 'Browser', key: 'laptop-key-0123456789');
      expect(memory.docs['links/$code'], isNull, reason: 'used once');
      await expectLater(
        ref.linkClaim(eve, code, installId: 'eve'),
        throwsA(isA<RefereeError>().having((e) => e.status, 'status', 404)),
      );
      expect((await ref.hello(luca, hello('phone')))['owner'], isTrue);
      expect((await ref.hello(luca, {...hello('laptop'), 'platform': 'web'}))['owner'], isTrue);
      final list = ((await ref.devices(luca, installId: 'laptop'))['devices']! as List)
          .cast<Map<String, Object?>>();
      expect(list.map((d) => (d['id'], d['label'], d['you'])), {
        ('phone', 'Android phone', false),
        ('laptop', 'Browser', true),
      });
      // Either device's key restores the player.
      expect((await ref.restore(eve, 'luca', 'laptop-key-0123456789'))['uid'], 'luca');
      // A device can't claim its own player's code.
      final own = (await ref.linkStart(luca))['code']! as String;
      await expectLater(ref.linkClaim(luca, own, installId: 'phone'), throwsA(isA<RefereeError>()));
    });

    test('a new code replaces the last; codes run out; wrong guesses are limited', () async {
      await ref.hello(luca, hello('phone'));
      final first = (await ref.linkStart(luca))['code']! as String;
      final second = (await ref.linkStart(luca))['code']! as String;
      expect(memory.docs['links/$first'], isNull);
      expect(memory.docs['links/$second']!['expireAt'], isNotNull, reason: 'Firestore TTL');
      for (var i = 0; i < Players.maxGuesses; i++) {
        await expectLater(ref.linkClaim(eve, 'ZZZZZZZZ', installId: 'e'), throwsA(isA<RefereeError>()));
      }
      await expectLater(
        ref.linkClaim(eve, second, installId: 'e'),
        throwsA(isA<RefereeError>().having((e) => e.status, 'status', 429)),
      );
      now = now.add(const Duration(minutes: 11));
      await expectLater(
        ref.linkClaim(sam, second, installId: 's'),
        throwsA(isA<RefereeError>().having((e) => e.status, 'status', 404)),
      );
    });

    test("a 1.7 phone's move code works in the link box", () async {
      await ref.hello(luca, hello('old-phone'));
      final code = (await ref.moveStart(luca, '{"name":"Luca"}'))['code']! as String;
      final r = await ref.linkClaim(eve, code, installId: 'new-phone', restoreKey: 'new-key-0123456789');
      expect(r['uid'], 'luca');
      expect(r['moved'], isTrue);
      expect(r['data'], '{"name":"Luca"}');
      expect((await ref.hello(luca, hello('old-phone')))['owner'], isFalse);
    });

    test('removing a device: it hears so and starts afresh; the others carry on', () async {
      await ref.hello(luca, hello('phone'));
      await link(luca, 'laptop');
      final left = await ref.removeDevice(luca, 'laptop', installId: 'phone');
      expect((left['devices']! as List).map((d) => (d as Map)['id']), ['phone']);
      expect((await ref.hello(luca, hello('laptop')))['owner'], isFalse);
      expect((await ref.hello(luca, hello('phone')))['owner'], isTrue);
      await expectLater(ref.removeDevice(luca, 'laptop'), throwsA(isA<RefereeError>()));
      // Linked again later: it's back.
      await link(luca, 'laptop');
      expect((await ref.hello(luca, hello('laptop')))['owner'], isTrue);
      // Removing yourself is allowed.
      await ref.removeDevice(luca, 'phone', installId: 'phone');
      expect((await ref.hello(luca, hello('phone')))['owner'], isFalse);
    });

    test('at most eight devices: one more drops the one seen longest ago', () async {
      await ref.hello(luca, hello('d0'));
      for (var i = 1; i < Players.maxDevices; i++) {
        now = now.add(const Duration(minutes: 1));
        await link(luca, 'd$i');
      }
      now = now.add(const Duration(minutes: 1));
      await ref.hello(luca, hello('d0'));
      now = now.add(const Duration(minutes: 1));
      await link(luca, 'd8');
      final ids = (memory.docs['players/luca']!['devices']! as Map).keys.toSet();
      expect(ids, hasLength(Players.maxDevices));
      expect(ids, isNot(contains('d1')), reason: 'd0 said hello lately');
      expect(ids, containsAll(['d0', 'd8']));
      expect((await ref.hello(luca, hello('d1')))['owner'], isFalse);
    });

    test('a reinstall under a new install id replaces its old self', () async {
      await ref.hello(luca, hello('phone', key: 'phone-key-0123456789'));
      await link(luca, 'laptop');
      await ref.hello(luca, hello('phone-again', key: 'phone-key-0123456789'));
      expect((memory.docs['players/luca']!['devices']! as Map).keys.toSet(), {'laptop', 'phone-again'});
    });

    test('away only when every device is', () async {
      await ref.hello(luca, hello('phone'));
      await link(luca, 'laptop');
      await ref.hello(luca, hello('laptop'));
      await ref.hello(luca, hello('phone', away: true));
      var doc = memory.docs['players/luca']!;
      expect(doc['away'], isFalse, reason: 'the laptop is here');
      expect(Outbox.present(doc, now), isTrue);
      await ref.hello(luca, hello('laptop', away: true));
      doc = memory.docs['players/luca']!;
      expect(doc['away'], isTrue);
      expect(Outbox.present(doc, now), isFalse);
      // The laptop comes back, then goes quiet (closed without a word).
      await ref.hello(luca, hello('laptop'));
      expect(Outbox.present(memory.docs['players/luca'], now), isTrue);
      now = now.add(Outbox.presentFor);
      expect(Outbox.present(memory.docs['players/luca'], now), isFalse);
    });

    test('notifications go to every device; a dead token is dropped from its device only', () async {
      await ref.hello(luca, hello('phone', fcm: 'phone-token', away: true));
      await link(luca, 'tablet');
      await ref.hello(luca, hello('tablet', fcm: 'tablet-token', away: true));
      await sayHello(sam);
      pusher.bad.add('tablet-token');
      await ref.addFriend(sam, code: memory.docs['players/luca']!['friendCode']! as String);
      expect(pusher.sent.map((s) => s.token), ['phone-token']);
      expect(device('luca', 'tablet')['fcm'], isNull);
      expect(device('luca', 'phone')['fcm'], 'phone-token');

      // Your turn: only if no device is in the app.
      final party = await ref.createParty(sam);
      await ref.joinParty(luca, party['code']! as String);
      await ref.hello(luca, hello('tablet'));
      pusher.sent.clear();
      await ref.startMatch(sam, party['id']! as String, 'connect4');
      expect(pusher.sent, isEmpty, reason: 'Luca has the tablet open');
    });

    test('over HTTP', () async {
      final handler = api(ref, const TrustingVerifier());
      Future<(int, Doc)> post(String uid, String path, Doc body) async {
        final res = await handler(
          Request(
            'POST',
            Uri.parse('http://referee$path'),
            headers: {'authorization': 'Bearer $uid'},
            body: jsonEncode(body),
          ),
        );
        return (res.statusCode, (jsonDecode(await res.readAsString()) as Map).cast<String, Object?>());
      }

      expect((await post('luca', '/v1/hello', hello('phone'))).$1, 200);
      final (_, start) = await post('luca', '/v1/link/start', {});
      final (status, claim) = await post('anon', '/v1/link/claim', {
        'code': start['code'],
        'installId': 'laptop',
        'restoreKey': 'laptop-key-0123456789',
        'label': 'Browser',
        'platform': 'web',
      });
      expect(status, 200);
      expect(claim['uid'], 'luca');
      final (_, list) = await post('luca', '/v1/devices', {'installId': 'phone'});
      expect((list['devices'] as List).length, 2);
      final (_, after) = await post('luca', '/v1/devices/remove', {'id': 'laptop', 'installId': 'phone'});
      expect((after['devices'] as List).length, 1);
    });
  });

  group('profile', () {
    test('saved over the version read; a stale save gets the current one', () async {
      expect(await ref.profile(luca), {'version': 0});
      final first = await ref.saveProfile(luca, '{"name":"Luca"}', 0);
      expect(first['version'], 1);
      expect(memory.docs['profiles/luca'], {
        'data': '{"name":"Luca"}',
        'version': 1,
        'at': now.millisecondsSinceEpoch,
      });
      expect(memory.docs['profiles/luca']!.containsKey('expireAt'), isFalse, reason: 'kept for good');
      await ref.saveProfile(luca, '{"name":"Luca 2"}', 1);
      await expectLater(
        ref.saveProfile(luca, '{"name":"Stale"}', 1),
        throwsA(
          isA<RefereeError>()
              .having((e) => e.status, 'status', 409)
              .having((e) => e.extra?['data'], 'current', '{"name":"Luca 2"}'),
        ),
      );
      expect((await ref.profile(luca))['version'], 2);
      expect(await ref.profile(sam), {'version': 0}, reason: 'each their own');
      await expectLater(
        ref.saveProfile(luca, 'x' * (Profiles.maxData + 1), 2),
        throwsA(isA<RefereeError>().having((e) => e.status, 'status', 413)),
      );
    });

    test('over HTTP: 409 carries the current profile', () async {
      final handler = api(ref, const TrustingVerifier());
      Future<(int, Doc)> post(String path, Doc body) async {
        final res = await handler(
          Request(
            'POST',
            Uri.parse('http://referee$path'),
            headers: {'authorization': 'Bearer luca'},
            body: jsonEncode(body),
          ),
        );
        return (res.statusCode, (jsonDecode(await res.readAsString()) as Map).cast<String, Object?>());
      }

      expect((await post('/v1/profile', {'data': '{}', 'version': 0})).$1, 200);
      final (status, body) = await post('/v1/profile', {'data': '{"a":1}', 'version': 0});
      expect(status, 409);
      expect(body['version'], 1);
      expect(body['data'], '{}');
      expect(body['error'], isA<String>());
      expect((await post('/v1/profile/get', {})).$2['version'], 1);
      expect((await post('/v1/profile', {'data': 3})).$1, 400);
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
      final note = push.push.data['note'];
      expect(push.push.data, {
        'kind': 'invite',
        'code': party['code'],
        'party': party['id'],
        'from': 'Luca',
        'at': '${now.millisecondsSinceEpoch}',
        'note': note,
      });
      // The same note waits in Sam's inbox, for an app with no push.
      final inbox = memory.docs['inbox/sam']!;
      expect(inbox['note'], note);
      expect((inbox['data']! as Map)['kind'], 'invite');
      expect(inbox['expireAt'], isNotNull);

      // It waits in Sam's friends list.
      final waiting = (await ref.friendsOf(sam))['invites']! as List;
      expect([for (final i in waiting) (i as Map)['from']], ['Luca']);
      expect((waiting.single as Map)['code'], party['code']);

      // In a party already: that one. Asking again only reminds (the
      // inbox), no second notification.
      pusher.sent.clear();
      final before = memory.docs['inbox/sam']!['note'];
      final again = await ref.invite(luca, 'sam', party: party['id']! as String);
      expect((again['party']! as Map)['id'], party['id']);
      expect(again['reminded'], isTrue);
      expect(pusher.sent, isEmpty);
      expect(memory.docs['inbox/sam']!['note'], isNot(before), reason: 'a new reminder in the app');

      // Five minutes on it's gone from the list.
      now = now.add(const Duration(minutes: 6));
      expect((await ref.friendsOf(sam))['invites'], isEmpty);
      // Asked again into the same party: still no second notification.
      await ref.invite(luca, 'sam', party: party['id']! as String);
      expect(pusher.sent, isEmpty);
      expect(((await ref.friendsOf(sam))['invites']! as List).length, 1);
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

    test('a game starting reaches an app that died without a goodbye', () async {
      await ref.hello(luca, hello('phone', fcm: 'luca-token'));
      await ref.hello(sam, {...hello('phone', fcm: 'sam-token'), 'beat': 600});
      final party = await ref.createParty(luca);
      await ref.joinParty(sam, party['code']! as String);
      final code = party['id']! as String;
      now = now.add(const Duration(minutes: 5));
      expect(Outbox.present(memory.docs['players/sam'], now), isTrue, reason: 'friends still see Sam');
      await ref.hello(luca, hello('phone', fcm: 'luca-token'));
      pusher.sent.clear();
      await ref.startMatch(luca, code, 'connect4');
      expect(pusher.sent.map((s) => (s.token, s.push.data['kind'])), [('sam-token', 'start')]);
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
      // Sam's app says it's open, but the last turn ran out on it: nobody's
      // looking, so this turn is said all the same (1.13), without a note
      // in the inbox (an app that is open shows the game).
      await sayHello(sam, fcm: 'sam-token');
      final notes = memory.docs['inbox/sam'];
      match = await ref.move(luca, match['id']! as String, match['version']! as int, {'column': 1});
      expect(pusher.sent.map((s) => (s.token, s.push.data['kind'])), [('sam-token', 'turn')]);
      expect(memory.docs['inbox/sam'], notes);
      // Sam plays: here after all. The next turn is quiet again.
      pusher.sent.clear();
      match = await ref.move(sam, match['id']! as String, match['version']! as int, {'column': 2});
      match = await ref.move(luca, match['id']! as String, match['version']! as int, {'column': 1});
      expect(pusher.sent, isEmpty);
    });

    test(
      'your turn lasts as long as the turn, and takes the place of the last one for that party (1.13)',
      () async {
        final party = await partyOfTwo();
        var match = await ref.startMatch(luca, party['id']! as String, 'connect4');
        final start = pusher.sent.single.push;
        expect(start.tag, 'game-${party['id']}');
        expect(start.ttl, const Duration(minutes: 5));
        final seats = (match['seats']! as List).cast<String>();
        if (seats[match['turn']! as int] == 'sam') {
          match = await ref.move(sam, match['id']! as String, match['version']! as int, {'column': 3});
        }
        pusher.sent.clear();
        match = await ref.move(luca, match['id']! as String, match['version']! as int, {'column': 0});
        final turn = pusher.sent.single.push;
        expect(turn.tag, start.tag, reason: 'one notification per party on the phone');
        expect(turn.ttl, Duration(milliseconds: (match['deadline']! as int) - now.millisecondsSinceEpoch));
        expect(turn.ttl!.inSeconds, inInclusiveRange(20, 60));
        // As FCM gets it: at once on every platform, dropped once the turn is over.
        final m = FcmPusher.message('t', turn, now);
        final android = m['android']! as Map, apns = (m['apns']! as Map)['headers']! as Map;
        final web = (m['webpush']! as Map)['headers']! as Map;
        expect(android['priority'], 'HIGH');
        expect(android['ttl'], '${turn.ttl!.inSeconds}s');
        expect(android['collapse_key'], turn.tag);
        expect((android['notification']! as Map)['tag'], turn.tag);
        expect(apns['apns-priority'], '10');
        expect(apns['apns-collapse-id'], turn.tag);
        expect(apns['apns-expiration'], '${now.millisecondsSinceEpoch ~/ 1000 + turn.ttl!.inSeconds}');
        expect(web, {'Urgency': 'high', 'TTL': '${turn.ttl!.inSeconds}'});
        // One with no lifetime says nothing about it (FCM's own).
        final plain = FcmPusher.message('t', const Push(uid: 'sam', title: 'a', body: 'b'), now);
        expect((plain['android']! as Map).containsKey('ttl'), isFalse);
        expect(((plain['apns']! as Map)['headers']! as Map).containsKey('apns-expiration'), isFalse);
      },
    );

    test('"Your turn" switched off on a device: none there, the rest as before (1.13)', () async {
      await sayHello(luca, fcm: 'luca-token', doing: {'kind': 'party'});
      await ref.hello(sam, {
        ...hello('phone-sam', name: 'Sam', away: true, fcm: 'sam-token'),
        'mute': ['turn', 'invite'],
      });
      await ref.hello(sam, hello('tablet-sam', name: 'Sam', away: true, fcm: 'sam-tablet'));
      expect(device('sam', 'phone-sam')['mute'], ['turn'], reason: 'only what may be switched off');
      final party = await ref.createParty(luca);
      await ref.joinParty(sam, party['code']! as String);
      var match = await ref.startMatch(luca, party['id']! as String, 'connect4');
      expect(pusher.sent.map((s) => s.token).toSet(), {
        'sam-token',
        'sam-tablet',
      }, reason: 'the start still comes');
      final seats = (match['seats']! as List).cast<String>();
      if (seats[match['turn']! as int] == 'sam') {
        match = await ref.move(sam, match['id']! as String, match['version']! as int, {'column': 3});
      }
      pusher.sent.clear();
      match = await ref.move(luca, match['id']! as String, match['version']! as int, {'column': 0});
      expect(pusher.sent.map((s) => (s.token, s.push.data['kind'])), [('sam-tablet', 'turn')]);
      // Switched back on: the mark goes.
      await ref.hello(sam, hello('phone-sam', name: 'Sam', away: true, fcm: 'sam-token'));
      expect(device('sam', 'phone-sam').containsKey('mute'), isFalse);
    });

    test('a token FCM refuses is dropped', () async {
      await sayHello(sam, fcm: 'dead-token', away: true);
      await sayHello(luca);
      pusher.bad.add('dead-token');
      await ref.addFriend(luca, code: memory.docs['players/sam']!['friendCode']! as String);
      expect(device('sam', 'phone-sam')['fcm'], isNull);
    });

    test('asking for a rematch reaches the host if away; asks add up', () async {
      await sayHello(luca, fcm: 'luca-token', away: true);
      await sayHello(sam, fcm: 'sam-token');
      await sayHello(eve, fcm: 'eve-token');
      final party = await ref.createParty(luca);
      await ref.joinParty(sam, party['code']! as String);
      await ref.joinParty(eve, party['code']! as String);
      final m = await ref.startMatch(luca, party['id']! as String, 'crazy8');
      final id = m['id']! as String;
      await ref.endMatch(luca, id);
      pusher.sent.clear();
      await ref.rematch(sam, id);
      expect(pusher.sent.single.token, 'luca-token');
      expect(pusher.sent.single.push.body, 'Sam is asking for a rematch of Crazy Eights.');
      expect(pusher.sent.single.push.data['kind'], 'rematch');
      expect(pusher.sent.single.push.tag, 'rematch-$id', reason: 'the next ask replaces it');
      // Asking twice sends nothing new.
      pusher.sent.clear();
      await ref.rematch(sam, id);
      expect(pusher.sent, isEmpty);
      await ref.rematch(eve, id);
      expect(pusher.sent.single.push.body, 'Everyone is asking for a rematch of Crazy Eights.');
      // Luca in the app: the notice there does it, no notification.
      await sayHello(luca, fcm: 'luca-token');
      pusher.sent.clear();
      await ref.rematch(luca, id);
      expect(pusher.sent.where((s) => s.push.data['kind'] == 'rematch'), isEmpty);
    });

    test('ending the party tells the others in the app', () async {
      final party = await partyOfTwo();
      pusher.sent.clear();
      await ref.endParty(luca, party['id']! as String);
      expect(pusher.sent, isEmpty, reason: 'no notification for this');
      expect((memory.docs['inbox/sam']!['data']! as Map)['kind'], 'ended');
      expect(memory.docs['inbox/luca'], isNull);
      expect(memory.docs['players/sam']!['party'], isNull);
    });

    test('inviting a friend can start a party that votes', () async {
      await sayHello(luca);
      await sayHello(sam);
      await ref.addFriend(luca, code: memory.docs['players/sam']!['friendCode']! as String);
      final r = await ref.invite(luca, 'sam', mode: 'vote');
      expect((r['party']! as Map)['mode'], 'vote');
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
