import 'dart:convert';
import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// "Delete my data": everything kept against the player goes, their other
/// devices are told, and nothing brings the player back.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca'), sam = Player(uid: 'sam', name: 'Sam');
  late MemoryStore store;
  late Referee ref;
  late Handler handler;
  late FakeEraser eraser;
  var now = DateTime.utc(2026, 12, 22, 12);

  Doc hello(Player p, String install) => {'name': p.name, 'installId': install, 'version': '2.0.0'};

  setUp(() async {
    now = DateTime.utc(2026, 12, 22, 12);
    store = MemoryStore();
    eraser = FakeEraser();
    ref =
        Referee(
            Outbox(store, FakePusher(), clock: () => now),
            rng: Random(2),
            clock: () => now,
          )
          ..tokens = const FakeMinter()
          ..lister = MemoryBrowser(store)
          ..eraser = eraser;
    handler = api(ref, const TrustingVerifier());
    for (final p in [luca, sam]) {
      await ref.hello(p, {...hello(p, 'phone-${p.uid}'), 'fcm': 'token-${p.uid}', 'restoreKey': 'k' * 32});
      await ref.wallet(p, carry: 100);
    }
  });

  Future<(int, Doc)> post(String path, String uid, [Doc body = const {}]) async {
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

  /// Every document that names [uid]: in its path or anywhere inside.
  List<String> naming(String uid) => [
    for (final e in store.docs.entries)
      if (!e.key.startsWith('deleted/') && (e.key.contains(uid) || jsonEncode(e.value).contains(uid))) e.key,
  ];

  test('everything kept against the player goes, and the friend loses them too', () async {
    final code = store.docs['players/luca']!['friendCode']! as String;
    await ref.addFriend(sam, code: code);
    await ref.saveProfile(luca, '{"name":"Luca"}', 0);
    final party = await ref.createParty(luca);
    await ref.joinParty(sam, party['code']! as String);
    await ref.report(sam, {
      'uid': 'luca',
      'reason': 'name',
      'where': {'kind': 'party', 'id': party['id']},
    });
    await ref.report(luca, {
      'uid': 'sam',
      'reason': 'play',
      'where': {'kind': 'party', 'id': party['id']},
    });
    await ref.linkStart(luca);
    expect(naming('luca').length, greaterThan(6));

    final (status, r) = await post('/v1/me/delete', 'luca');
    expect(status, 200);
    expect(r['deleted'], isTrue);
    expect(r['reports'], 2);
    expect(naming('luca'), isEmpty, reason: 'nothing left but the marker');
    expect(store.docs['deleted/luca']!.keys.toSet(), {'at', 'expireAt'});
    expect(store.docs.keys.where((k) => k.startsWith('friendCodes/')), hasLength(1));
    expect(store.docs.keys.where((k) => k.startsWith('links/')), isEmpty);
    // Sam's still there, alone in the party, with no friends.
    expect((store.docs['parties/${party['id']}']!['members']! as List), ['sam']);
    expect((store.docs['friends/sam']!['list']! as Map), isEmpty);
    expect(store.docs['wallets/sam'], isNotNull);
    expect(eraser.erased, ['luca']);
    // Twice is fine.
    expect((await post('/v1/me/delete', 'luca')).$1, 200);
  });

  test('another device of theirs is told to start afresh, and can make nothing again', () async {
    await ref.hello(luca, hello(luca, 'laptop'));
    await post('/v1/me/delete', 'luca');
    final (status, r) = await post('/v1/hello', 'luca', hello(luca, 'laptop'));
    expect(status, 200);
    expect(r['owner'], isFalse);
    expect(r['deleted'], isTrue);
    expect(store.docs['players/luca'], isNull);
    final (w, _) = await post('/v1/wallet', 'luca', {'carry': 5000, 'id': 'a', 'delta': 0});
    expect(w, 410);
    expect(store.docs['wallets/luca'], isNull);
    final (p, _) = await post('/v1/profile', 'luca', {'data': '{}', 'version': 0});
    expect(p, 410);
    expect(store.docs['profiles/luca'], isNull);
    // A reinstall with the old key doesn't get the player back either.
    final (s, body) = await post('/v1/restore', 'anon7', {'uid': 'luca', 'key': 'k' * 32});
    expect(s, 410);
    expect(body['deleted'], isTrue);
  });

  test('a brand-new player is not mistaken for a deleted one; the marker has an end', () async {
    final r = await ref.hello(const Player(uid: 'new', name: 'New'), hello(sam, 'tablet'));
    expect(r['owner'], isTrue);
    await ref.deleteMe(luca);
    final at = DateTime.parse(store.docs['deleted/luca']!['expireAt']! as String);
    expect(at.difference(now), Deletion.tombLife);
  });

  test('at a shared table: chips come back before the wallet goes', () async {
    await ref.wallet(luca, id: 'x', delta: 5000);
    final table = await ref.cashSit(luca, 'kitchen', 500);
    expect((table['seats']! as List).any((s) => s is Map && s['id'] == 'luca'), isTrue);
    await ref.deleteMe(luca);
    final seats = (store.docs['cash/kitchen']!['seats']! as List).whereType<Map<Object?, Object?>>();
    expect(seats.where((s) => s['id'] == 'luca' && s['leaving'] != true), isEmpty);
    expect(store.docs['wallets/luca'], isNull);
  });

  test('a suspension outlives the delete, without the name', () async {
    await ref.modSuspend('luca', hours: 24, by: 'mod', byName: 'Mod', reason: 'testing');
    await ref.modResetName('luca', days: 7, by: 'mod', byName: 'Mod');
    await ref.deleteMe(luca);
    final entry = (store.docs['config/moderation']!['players']! as Map)['luca']! as Map;
    expect(entry.keys, ['sus']);
    expect((entry['sus'] as Map).containsKey('who'), isFalse);
    expect(jsonEncode(store.docs['config/moderation']), isNot(contains('Luca')));
  });
}
