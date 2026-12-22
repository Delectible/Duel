import 'dart:convert';
import 'dart:math';

import 'package:duel_engine/blackjack/bj_tables.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:duel_server/duel_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// The moderators' switches (`config/features`, 1.13): the shared tables
/// (open unless a moderator closes them), and the versions apps are told about.
void main() {
  const password = 'correct horse battery staple';
  late MemoryStore store;
  late Referee ref;
  late Handler handler;
  var now = DateTime.utc(2026, 12, 22, 12);

  setUp(() async {
    now = DateTime.utc(2026, 12, 22, 12);
    store = MemoryStore();
    final stats = ServerStats(clock: () => now);
    ref = Referee(CountingStore(store, stats), rng: Random(5), clock: () => now);
    final desk = ModDesk(
      referee: ref,
      browser: MemoryBrowser(store, stats: stats),
      stats: stats,
      passwordHash: PasswordHash.of(password, iterations: 50).toString(),
      clock: () => now,
      autoSweep: false,
    );
    handler = api(ref, const TrustingVerifier(), mod: desk);
  });

  Future<(int, Doc)> post(String path, String uid, [Doc body = const {}]) async {
    final res = await handler(
      Request(
        'POST',
        Uri.parse('http://referee/v1/$path'),
        headers: {'authorization': 'Bearer $uid'},
        body: jsonEncode({'name': uid, ...body}),
      ),
    );
    return (res.statusCode, (jsonDecode(await res.readAsString()) as Map).cast<String, Object?>());
  }

  Future<void> asMod() async {
    await post('hello', 'mod', {'installId': 'desk'});
    expect((await post('mod/register', 'mod', {'password': password, 'name': 'Mod'})).$1, 200);
  }

  test('open while nobody has said otherwise, and no version is forced', () async {
    expect(await ref.featuresForApps(), {'sharedTables': true});
    await post('hello', 'luca', {'installId': 'a'});
    expect((await post('cash', 'luca')).$2['shared'], isTrue);
  });

  test('closed: no shared tables in either lobby, no seat, nothing dealt', () async {
    await ref.setFeatures(sharedTables: false);
    await post('hello', 'luca', {'installId': 'a'});
    await post('wallet', 'luca', {'carry': 5000});
    final (s, cash) = await post('cash', 'luca');
    expect(s, 200);
    expect(cash['shared'], isFalse);
    expect(cash['tables'], isEmpty);
    final (_, bj) = await post('bj', 'luca');
    expect(bj['shared'], isFalse);
    expect(bj['tables'], isEmpty);
    final (sit, why) = await post('cash/kitchen/sit', 'luca', {'buyIn': 1000, 'rules': cashRules});
    expect(sit, 403);
    expect(why['error'], 'The shared tables are closed for now');
    expect((await post('bj/${bjTables.first.id}/sit', 'luca')).$1, 403);
    expect(store.docs.keys.where((k) => k.startsWith('cash/') || k.startsWith('bj/')), isEmpty);
    // Hello says so too.
    final (_, hello) = await post('hello', 'luca', {'installId': 'a'});
    expect((hello['features']! as Map)['sharedTables'], isFalse);
  });

  test("closed: a party's home table still works", () async {
    await ref.setFeatures(sharedTables: false);
    await post('hello', 'luca', {'installId': 'a'});
    final (_, party) = await post('parties', 'luca');
    final id = homeTableId(party['id']! as String);
    final (s, _) = await post('bj/$id/sit', 'luca', {'home': const <String, Object?>{}});
    expect(s, 200);
    final (_, lobby) = await post('bj', 'luca', {'party': party['id']});
    expect(lobby['shared'], isFalse);
    expect((lobby['tables']! as List).map((t) => (t as Map)['table']), [id]);
    expect(lobby['mine'], id);
  });

  test('a moderator opens them (logged), and closes them again; someone seated can still leave', () async {
    await asMod();
    await post('hello', 'luca', {'installId': 'a'});
    await post('wallet', 'luca', {'carry': 5000});
    await ref.setFeatures(sharedTables: false);
    expect((await post('mod/action', 'luca', {'kind': 'features', 'sharedTables': true})).$1, isNot(200));
    final (s, r) = await post('mod/action', 'mod', {'kind': 'features', 'sharedTables': true});
    expect(s, 200);
    expect(((r['features'] ?? (r['result'] as Map?)?['features'])! as Map)['sharedTables'], isTrue);
    expect(store.docs['config/features']!['sharedTables'], isTrue);
    expect(
      store.docs.entries.where((e) => e.key.startsWith('modlog/') && e.value['kind'] == 'features'),
      hasLength(1),
    );
    final (_, cash) = await post('cash', 'luca');
    expect(cash['shared'], isTrue);
    expect(cash['tables'], hasLength(CashStake.values.length));
    expect((await post('cash/kitchen/sit', 'luca', {'buyIn': 1000, 'rules': cashRules})).$1, 200);
    expect(((await post('bj', 'luca')).$2['tables']! as List).length, bjTables.length);

    await post('mod/action', 'mod', {'kind': 'features', 'sharedTables': false});
    final (_, closed) = await post('cash', 'luca');
    expect(closed['shared'], isFalse);
    expect(closed['mine'], 'kitchen');
    expect((closed['tables']! as List).single, containsPair('stake', 'kitchen'));
    expect((await post('cash/kitchen/leave', 'luca')).$1, 200);
    expect((await post('cash', 'luca')).$2['tables'], isEmpty);
  });

  test('versions: set, shown to apps, cleared; nonsense refused', () async {
    await asMod();
    expect((await post('mod/action', 'mod', {'kind': 'features', 'minVersion': 'two'})).$1, 400);
    await post('mod/action', 'mod', {'kind': 'features', 'minVersion': '2.0.0', 'latestVersion': '2.0.3'});
    await post('hello', 'luca', {'installId': 'a', 'version': '1.12.0'});
    final (s, hello) = await post('hello', 'luca', {'installId': 'a', 'version': '1.12.0'});
    expect(s, 200, reason: 'an old app is still answered');
    expect(hello['features'], {'sharedTables': true, 'minVersion': '2.0.0', 'latestVersion': '2.0.3'});
    await post('mod/action', 'mod', {'kind': 'features', 'minVersion': ''});
    expect(
      ((await post('hello', 'luca', {'installId': 'a'})).$2['features']! as Map).containsKey('minVersion'),
      isFalse,
    );
    expect((store.docs['config/features']!)['latestVersion'], '2.0.3');
  });

  test("another instance hears within a minute, at no read per call", () async {
    final other = Referee(store, rng: Random(1), clock: () => now);
    expect(await other.sharedTablesOn(), isTrue);
    await ref.setFeatures(sharedTables: false);
    expect(await other.sharedTablesOn(), isTrue);
    now = now.add(Features.featuresFresh);
    expect(await other.sharedTablesOn(), isFalse);
  });
}
