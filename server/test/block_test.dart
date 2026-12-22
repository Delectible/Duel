import 'dart:convert';
import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Blocking: what it stops on each route, and that the blocked player is
/// never told.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca'), sam = Player(uid: 'sam', name: 'Sam');
  const eve = Player(uid: 'eve', name: 'Eve');
  late MemoryStore store;
  late Referee ref;
  late Handler handler;
  final now = DateTime.utc(2026, 12, 22, 12);

  setUp(() async {
    store = MemoryStore();
    ref = Referee(
      Outbox(store, FakePusher(), clock: () => now),
      rng: Random(4),
      clock: () => now,
    );
    handler = api(ref, const TrustingVerifier());
    for (final p in [luca, sam, eve]) {
      await ref.hello(p, {'name': p.name, 'installId': 'phone-${p.uid}', 'version': '2.0.0'});
    }
  });

  Future<(int, Doc)> post(String path, String uid, [Doc body = const {}]) async {
    final res = await handler(
      Request(
        'POST',
        Uri.parse('http://referee$path'),
        headers: {'authorization': 'Bearer $uid'},
        body: jsonEncode({'name': uid, ...body}),
      ),
    );
    return (res.statusCode, (jsonDecode(await res.readAsString()) as Map).cast<String, Object?>());
  }

  String codeOf(String uid) => store.docs['players/$uid']!['friendCode']! as String;
  Map<Object?, Object?> friendsOf(String uid) => (store.docs['friends/$uid']?['list'] as Map?) ?? const {};

  test('block and unblock: the list, newest first, with the name the referee knows', () async {
    final (s, r) = await post('/v1/block', 'luca', {'uid': 'sam'});
    expect(s, 200);
    expect((r['blocked']! as List).single, containsPair('name', 'Sam'));
    await post('/v1/block', 'luca', {'uid': 'eve'});
    expect((store.docs['players/luca']!['blocked']! as Map).keys, ['sam', 'eve']);
    // A hello keeps it.
    await ref.hello(luca, {'name': 'Luca', 'installId': 'phone-luca', 'version': '2.0.0', 'away': true});
    expect((store.docs['players/luca']!['blocked']! as Map).keys, ['sam', 'eve']);
    final (_, off) = await post('/v1/block', 'luca', {'uid': 'sam', 'on': false});
    expect((off['blocked']! as List).map((b) => (b as Map)['uid']), ['eve']);
    expect((await post('/v1/block', 'luca', {'uid': 'luca'})).$1, 409);
    expect((await post('/v1/block', 'luca', {'uid': ''})).$1, 400);
  });

  test('the list is capped', () async {
    final full = {
      ...store.docs['players/luca']!,
      'blocked': {
        for (var i = 0; i < Blocks.maxBlocked; i++) 'u$i': {'name': 'P', 'at': i},
      },
    };
    await store.transaction((tx) async => tx.set('players/luca', full));
    final (s, r) = await post('/v1/block', 'luca', {'uid': 'sam'});
    expect(s, 409);
    expect(r['error'], contains('Unblock someone first'));
  });

  test('friends: the friendship ends, and neither can add the other', () async {
    await ref.addFriend(sam, code: codeOf('luca'));
    expect(friendsOf('luca').keys, ['sam']);
    await ref.block(luca, 'sam');
    expect(friendsOf('luca'), isEmpty);
    expect(friendsOf('sam'), isEmpty);
    // Sam isn't told why; Luca is told what to do.
    final (s, r) = await post('/v1/friends/add', 'sam', {'code': codeOf('luca')});
    expect(s, 403);
    expect(r['error'], "Couldn't add that player");
    final (s2, r2) = await post('/v1/friends/add', 'luca', {'code': codeOf('sam')});
    expect(s2, 409);
    expect(r2['error'], contains('Unblock'));
    // No friendship: no invite.
    expect((await post('/v1/invite', 'sam', {'to': 'luca'})).$1, isNot(200));
    expect(friendsOf('sam'), isEmpty);
    // Unblocked: fine again.
    await ref.block(luca, 'sam', on: false);
    expect((await post('/v1/friends/add', 'sam', {'code': codeOf('luca')})).$1, 200);
  });

  test("parties: neither joins the other's, with the same plain refusal", () async {
    await ref.block(luca, 'sam');
    final lucas = await ref.createParty(luca);
    final (s, r) = await post('/v1/parties/join', 'sam', {'code': lucas['code']});
    expect(s, 403);
    expect(r['error'], "Couldn't join that party");
    expect((store.docs['parties/${lucas['id']}']!['members']! as List), ['luca']);
    final sams = await ref.createParty(sam);
    final (s2, r2) = await post('/v1/parties/join', 'luca', {'code': sams['code']});
    expect(s2, 403);
    expect(r2['error'], "Couldn't join that party");
    // Anyone else still can, and a member coming back isn't checked again.
    expect((await post('/v1/parties/join', 'eve', {'code': lucas['code']})).$1, 200);
    expect((await post('/v1/parties/join', 'eve', {'code': lucas['code']})).$1, 200);
  });

  test('in a party together: a host puts them out, anyone else leaves', () async {
    final party = await ref.createParty(luca);
    await ref.joinParty(sam, party['code']! as String);
    await ref.joinParty(eve, party['code']! as String);
    final id = party['id']! as String;
    final r = await ref.block(luca, 'sam');
    expect(r['removed'], id);
    expect((store.docs['parties/$id']!['members']! as List), ['luca', 'eve']);
    final r2 = await ref.block(eve, 'luca');
    expect(r2['left'], id);
    expect((store.docs['parties/$id']!['members']! as List), ['luca']);
  });

  test("the blocked player's own document says nothing of it", () async {
    await ref.block(luca, 'sam');
    expect(jsonEncode(store.docs['players/sam']), isNot(contains('luca')));
    expect(jsonEncode(store.docs['friends/sam'] ?? {}), isNot(contains('luca')));
  });
}
