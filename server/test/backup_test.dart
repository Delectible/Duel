import 'dart:convert';
import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shelf/shelf.dart' show Handler, Request;
import 'package:test/test.dart';

/// Backing a player up with Play Games or Game Center: turning it on,
/// having them back on a new phone, friends from Play Games, and the
/// checks with Google and Apple.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca'), sam = Player(uid: 'sam', name: 'Sam');
  const fresh = Player(uid: 'fresh', name: 'Player');
  late MemoryStore store;
  late Referee ref;
  late FakeGamesProof proof;
  late Handler handler;
  var now = DateTime.utc(2026, 12, 22, 12);

  Doc play(String who) => {'service': 'play', 'code': who};

  setUp(() async {
    now = DateTime.utc(2026, 12, 22, 12);
    store = MemoryStore();
    proof = FakeGamesProof();
    ref =
        Referee(
            Outbox(store, FakePusher(), clock: () => now),
            rng: Random(2),
            clock: () => now,
          )
          ..tokens = const FakeMinter()
          ..games = proof;
    handler = api(ref, const TrustingVerifier());
    for (final p in [luca, sam]) {
      await ref.hello(p, {'name': p.name, 'installId': 'phone-${p.uid}', 'version': '1.15.0'});
      await ref.wallet(p, carry: 100);
    }
  });

  Future<Doc> look(Player p, String who) => ref.gamesLook(p, play(who));
  Future<Doc> keep(Player p, String who) async => ref.gamesKeep(p, (await look(p, who))['ticket']! as String);
  Matcher refused(int status) => throwsA(isA<RefereeError>().having((e) => e.status, 'status', status));

  test('on, then a new phone has the player back with its own device', () async {
    final first = await look(luca, 'g-luca');
    expect(first.containsKey('player'), isFalse);
    final on = await ref.gamesKeep(luca, first['ticket']! as String);
    expect((store.docs['players/luca']!['games']! as Map)['play'], on['link']);
    expect(jsonEncode(store.docs), isNot(contains('g-luca')), reason: 'only a hash is kept');
    expect(((await look(luca, 'g-luca'))['player']! as Map)['mine'], isTrue);

    final seen = await look(fresh, 'g-luca');
    expect(seen['player'], {
      'name': 'Luca',
      'face': isA<Map<String, Object?>>(),
      'pips': store.docs['wallets/luca']!['balance'],
      'friends': 0,
      'mine': false,
    });
    final ticket = seen['ticket']! as String;
    final back = await ref.gamesClaim(
      fresh,
      ticket,
      installId: 'new',
      restoreKey: 'k' * 32,
      platform: 'android',
    );
    expect(FakeMinter.uidOf(back['token']! as String), 'luca');
    expect((store.docs['players/luca']!['devices']! as Map).keys, containsAll(['phone-luca', 'new']));
    // Used once.
    await expectLater(ref.gamesClaim(fresh, ticket, installId: 'new'), refused(409));
    // (And the key it brought works for a reinstall, as after linking.)
    expect((await ref.restore(fresh, 'luca', 'k' * 32))['uid'], 'luca');
  });

  test('a ticket is only for whoever showed who they are, and runs out', () async {
    await keep(luca, 'g-luca');
    final ticket = (await look(fresh, 'g-luca'))['ticket']! as String;
    await expectLater(ref.gamesClaim(sam, ticket, installId: 'x'), refused(409));
    await expectLater(ref.gamesKeep(sam, ticket), refused(409));
    await expectLater(ref.gamesClaim(fresh, 'a/b', installId: 'x'), refused(409));
    now = now.add(const Duration(minutes: 11));
    await expectLater(ref.gamesClaim(fresh, ticket, installId: 'x'), refused(409));
  });

  test('a forged proof is refused, and guessing is stopped', () async {
    for (var i = 0; i < Players.maxGuesses; i++) {
      await expectLater(look(fresh, 'forged'), refused(403));
    }
    await expectLater(look(fresh, 'g-luca'), refused(429));
  });

  test('two players, one person: they pick, and pips are never added up', () async {
    await keep(luca, 'g');
    final pips = store.docs['wallets/sam']!['balance'];
    final seen = await look(sam, 'g');
    expect((seen['player']! as Map)['name'], 'Luca');
    await ref.gamesKeep(sam, seen['ticket']! as String);
    expect(store.docs['wallets/sam']!['balance'], pips);
    expect(store.docs['players/luca']!.containsKey('games'), isFalse);
    expect(store.docs['wallets/luca'], isNotNull, reason: 'the other player stays as it was');
    expect(((await look(fresh, 'g'))['player']! as Map)['name'], 'Sam');
  });

  test('another Google account takes the place of the first; off drops it', () async {
    await keep(luca, 'one');
    await keep(luca, 'two');
    expect((await look(fresh, 'one')).containsKey('player'), isFalse);
    expect((await look(fresh, 'two')).containsKey('player'), isTrue);
    // Play Games and Game Center side by side.
    final apple = await ref.gamesLook(luca, {'service': 'gc', 'id': 'two'});
    await ref.gamesKeep(luca, apple['ticket']! as String);
    expect(store.docs.keys.where((k) => k.startsWith('backups/')), hasLength(2));
    await ref.gamesOff(luca);
    expect(store.docs.keys.where((k) => k.startsWith('backups/')), isEmpty);
    expect(store.docs['players/luca']!.containsKey('games'), isFalse);
  });

  test('deleting your data deletes the backup too', () async {
    await keep(luca, 'g');
    await ref.deleteMe(luca);
    expect(store.docs.keys.where((k) => k.startsWith('backups/')), isEmpty);
    expect((await look(fresh, 'g')).containsKey('player'), isFalse);
  });

  test('friends: those backed up, not blocked, not already added; added with the ticket', () async {
    const eve = Player(uid: 'eve', name: 'Eve');
    await ref.hello(eve, {'name': 'Eve', 'installId': 'phone-eve', 'version': '1.15.0'});
    await keep(luca, 'g-luca');
    await keep(sam, 'g-sam');
    await keep(eve, 'g-eve');
    await ref.block(eve, 'luca', on: true);
    proof.friendsOf['g-luca'] = ['g-sam', 'g-eve', 'g-stranger'];
    final r = await ref.gamesFriends(luca, play('g-luca'));
    expect([for (final f in r['friends']! as List) (f as Map)['name']], ['Sam']);
    final ticket = r['ticket']! as String;
    await expectLater(ref.addFriend(luca, uid: 'eve', ticket: ticket), refused(403));
    await expectLater(ref.addFriend(eve, uid: 'sam', ticket: ticket), refused(409));
    await ref.addFriend(luca, uid: 'sam', ticket: ticket);
    expect((store.docs['friends/luca']!['list']! as Map).keys, ['sam']);
    expect((await ref.gamesFriends(luca, play('g-luca')))['friends'], isEmpty);
  });

  test('over HTTP, and off until it is set up', () async {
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

    final (_, seen) = await post('/v1/games/look', {'proof': play('g')});
    expect((await post('/v1/games/keep', {'ticket': seen['ticket']})).$1, 200);
    expect((await post('/v1/games/friends', {'proof': play('g')})).$2['friends'], isEmpty);
    expect((await post('/v1/games/off', {})).$1, 200);
    expect((await post('/v1/games/look', {})).$1, 400);
    ref.games = const NoGamesProof();
    expect((await post('/v1/games/look', {'proof': play('g')})).$1, 503);
  });

  group('asking Google', () {
    LiveGamesProof live(Future<http.Response> Function(http.Request) answer) => LiveGamesProof(
      playAppId: '123',
      playClientId: 'client',
      playClientSecret: 'secret',
      client: MockClient(answer),
    );

    test("the code becomes a token, the token says who; friends when they're asked for", () async {
      final asked = <String>[];
      final p = live((q) async {
        asked.add('${q.method} ${q.url}');
        if (q.url.host == 'oauth2.googleapis.com') {
          expect(q.bodyFields['code'], 'abc');
          return http.Response('{"access_token":"tok"}', 200);
        }
        expect(q.headers['authorization'], 'Bearer tok');
        if (q.url.path.endsWith('/applications/123/verify')) return http.Response('{"player_id":"p1"}', 200);
        final page = q.url.queryParameters['pageToken'];
        return http.Response(
          page == null
              ? '{"items":[{"playerId":"f1"}],"nextPageToken":"n"}'
              : '{"items":[{"playerId":"f2"}]}',
          200,
        );
      });
      final who = await p.check(play('abc'));
      expect((who!.id, who.friends), ('p1', null));
      expect(asked, hasLength(2));
      expect((await p.check(play('abc'), friends: true))!.friends, ['f1', 'f2']);
    });

    test('a used code is nobody; Google down is an error, not a no', () async {
      final used = live((_) async => http.Response('{"error":"invalid_grant"}', 400));
      expect(await used.check(play('abc')), isNull);
      await expectLater(live((_) async => http.Response('', 503)).check(play('abc')), throwsStateError);
      ref.games = live((_) async => http.Response('', 503));
      await expectLater(look(luca, 'abc'), refused(502));
    });

    test('nothing set up: off', () {
      final p = LiveGamesProof.fromEnv(const {});
      expect([p.has('play'), p.has('gc')], [false, false]);
    });
  });

  group("Apple's signature", () {
    // Made with a throwaway key: "T:_abc" + "com.dingo.duel" + the time + salt.
    const at = 1797940800000;
    const cert =
        'MIIDCzCCAfOgAwIBAgIUNIobmmlkHm0NkKNEG8FheUP52vEwDQYJKoZIhvcNAQELBQAwFDESMBAGA1UEAwwJRHVlbCB0ZXN0'
        'MCAXDTI2MTIyMjE4NDIzMFoYDzIxMjYxMTI4MTg0MjMwWjAUMRIwEAYDVQQDDAlEdWVsIHRlc3QwggEiMA0GCSqGSIb3DQEB'
        'AQUAA4IBDwAwggEKAoIBAQDUf8CP28tU//n+ynKfBA82ueyxsbDakqIaAdnYQSvldi20k5kPiMwREZfxr+n/IhFTTPnBaQBU'
        'Wdah58umCOQ4v7bFWY9uoyUDsoG5QR7Bkvtk/uO5ui3J36PGcRmPU663pkJFWAy2hVEfRISZtKUtn90wxVAlnR4J5CDGFiRl'
        'zQ4Ztduqx0GlICH6qwuEa6mx5PXpJrRbSTNSjavg3lbP27ioFqs3UGSWvGYNSJZi7RJyCTenAcH+K0xX3ZL5SMjeFioZIrga'
        'Rcj2pZXEqxvnAYG3CFui6cCOBjHRRIqykon8Oa1UHS23L2MPHAZYUCfSQ55asWmA1bZ78pv8OiHLAgMBAAGjUzBRMB0GA1Ud'
        'DgQWBBQGAF+6B3yI2L6hP0KLIdmjxel1XDAfBgNVHSMEGDAWgBQGAF+6B3yI2L6hP0KLIdmjxel1XDAPBgNVHRMBAf8EBTAD'
        'AQH/MA0GCSqGSIb3DQEBCwUAA4IBAQAxPEJrePSMbuUzt9uhC5BEdd0iwuVgzzasQXgACnX2poqfo2DTwzmb+LuxPZwdFoIO'
        'lyvOER0NPiE3gAbtUKrJ3iKdg7F3YjnCky7GO+0M+ojZi3+LLHk4TeCt4fwcq7uAws2HjmTQM6+WJ+x+2Z68d3Ra9RHbD4ES'
        'dpqJPV1p6RcPpKRNj0gMXLXnneDILsCOPG05CB90xwy2SCiY3+OwN2QhwhXsgdIzQnieDGv6IBuRGXj/1RjcrMXktNRWnXFt'
        '/L+P5/zyx7OWvAVJlhA+slgC/kBXcQs39XcJVJ1SoQ8DlBdHh5u6KY48VFiaHsV9okgMgXMIgBGXllISm9s+';
    const signature =
        'ijHTMq4jIhPXm1wDUPo3rHUtfZOcMUQL52PGtUHvXh5bELVayGd5cEdGovIUcfUL+py3xOyRt+G43IMRKTC1oM/yYnHsZVpc'
        'jUKw5xKBEIPgNPL1oamxE1XK57v/+AU6XArblomt7a5Wq5SqBmqIU1xAdEujxCGVjRxFHy99W4WInZl4dUsz4jDsNIONzUuv'
        'bVockEiYhFwaNQXQoXR1Q3A4urJFwMj1UH4zCpiLBEcscnF14BnpUkSB7jecwIHB0DulwTk9nh+qsZr5S0ILE2SfJ5DYZkST'
        'HnyZ3rC4pSvntusN3QrGMac1AgI23dJLjAxSi2Y1cqMOT5AlR/nG+Q==';
    Doc signed([Doc more = const {}]) => {
      'service': 'gc',
      'id': 'T:_abc',
      'url': 'https://static.gc.apple.com/public-key/gc-prod-9.cer',
      'signature': signature,
      'salt': base64Encode([1, 2, 3, 4]),
      'at': at,
      ...more,
    };
    var fetched = 0;
    LiveGamesProof live({Duration later = Duration.zero}) => LiveGamesProof(
      gameCenter: true,
      clock: () => DateTime.fromMillisecondsSinceEpoch(at).add(later),
      client: MockClient((q) async {
        fetched++;
        return http.Response.bytes(base64Decode(cert), 200);
      }),
    );

    test("genuine: who they are, Apple's key fetched once", () async {
      fetched = 0;
      final p = live();
      expect((await p.check(signed()))!.id, 'T:_abc');
      expect((await p.check(signed()))!.service, 'gc');
      expect(fetched, 1);
    });

    test('someone else, another time, an old one or a key from elsewhere: refused', () async {
      expect(await live().check(signed({'id': 'T:_other'})), isNull);
      expect(await live().check(signed({'at': at + 1})), isNull);
      expect(await live(later: const Duration(minutes: 11)).check(signed()), isNull);
      fetched = 0;
      for (final url in [
        'https://apple.com.evil.example/k.cer',
        'http://static.gc.apple.com/k.cer',
        'https://evilapple.com/k.cer',
        'https://static.gc.apple.com@evil.example/k.cer',
      ]) {
        expect(await live().check(signed({'url': url})), isNull, reason: url);
      }
      expect(fetched, 0);
    });
  });
}
