import 'dart:io';
import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

/// The moderator's lists and counts on real Firestore (the local
/// emulator): `firebase emulators:exec --only firestore "dart test"` in
/// firebase/. The same queries as [MemoryBrowser] answers in the other tests.
void main() {
  final host = Platform.environment['FIRESTORE_EMULATOR_HOST'];
  final skip = host == null ? 'needs the Firestore emulator (FIRESTORE_EMULATOR_HOST)' : false;

  test('list, order, page, filter (times too), find by id, count', () async {
    final client = _Owner();
    final store = FirestoreStore(client, projectId: 'demo-duel', emulatorHost: host);
    final browser = FirestoreBrowser(client, projectId: 'demo-duel', emulatorHost: host);
    final memory = MemoryStore();
    final local = MemoryBrowser(memory);
    final base = DateTime.utc(2026, 12, 1);
    final run = DateTime.now().microsecondsSinceEpoch;
    final col = 'browse$run';
    for (final s in [store, memory]) {
      await s.transaction((tx) async {
        for (var i = 0; i < 7; i++) {
          tx.set('$col/u$i', {
            'name': 'P$i',
            'seen': 1000 + i,
            'status': i.isEven ? 'live' : 'over',
            'expireAt': base.add(Duration(days: i)),
          });
        }
      });
    }
    for (final b in [browser, local]) {
      final page1 = await b.list(DocQuery(col, orderBy: 'seen', descending: true, limit: 3));
      expect([for (final f in page1) f.id], ['u6', 'u5', 'u4']);
      final page2 = await b.list(
        DocQuery(
          col,
          orderBy: 'seen',
          descending: true,
          limit: 3,
          after: (page1.last.doc['seen'], page1.last.id),
        ),
      );
      expect([for (final f in page2) f.id], ['u3', 'u2', 'u1']);
      final live = await b.list(DocQuery(col, where: const [('status', '==', 'live')]));
      expect([for (final f in live) f.id], ['u0', 'u2', 'u4', 'u6']);
      final old = await b.list(
        DocQuery(col, where: [('expireAt', '<', base.add(const Duration(days: 2)))], orderBy: 'expireAt'),
      );
      expect([for (final f in old) f.id], ['u0', 'u1']);
      final byId = await b.list(DocQuery(col, where: const [('__id__', '>=', 'u5'), ('__id__', '<', 'u5')]));
      expect([for (final f in byId) f.id], ['u5']);
      final byName = await b.list(
        DocQuery(col, where: const [('name', '>=', 'P3'), ('name', '<', 'P3')], orderBy: 'name'),
      );
      expect(byName.single.doc['seen'], 1003);
      expect(await b.count(DocQuery(col)), 7);
      expect(await b.count(DocQuery(col, where: const [('seen', '>=', 1005)])), 2);
      expect(await b.count(DocQuery(col, where: [('expireAt', '<', base.add(const Duration(days: 3)))])), 3);
    }
  }, skip: skip);

  test('the moderator desk on Firestore: tables, clearing lingering games, the log', () async {
    final client = _Owner();
    final store = FirestoreStore(client, projectId: 'demo-duel', emulatorHost: host);
    var now = DateTime.now().toUtc().subtract(const Duration(days: 3));
    final ref = Referee(store, rng: Random(), clock: () => now);
    final desk = ModDesk(
      referee: ref,
      browser: FirestoreBrowser(client, projectId: 'demo-duel', emulatorHost: host),
      passwordHash: PasswordHash.of('pw', iterations: 5).toString(),
      clock: () => now,
    );
    final run = DateTime.now().microsecondsSinceEpoch;
    final luca = Player(uid: 'l$run', name: 'Luca'), sam = Player(uid: 's$run', name: 'Sam');
    final party = await ref.createParty(luca);
    await ref.joinParty(sam, party['code']! as String);
    for (final p in [luca, sam]) {
      await ref.wallet(p, carry: 500);
    }
    final m = await ref.startMatch(luca, party['id']! as String, 'connect4', stake: 20);
    now = now.add(const Duration(hours: 30));
    await desk.register('mod$run', {'password': 'pw', 'name': 'Mo'});
    final tables = await desk.tablesTab(hours: 24);
    final mine = (tables['parties']! as List).cast<Map<Object?, Object?>>().where(
      (p) => p['id'] == party['id'],
    );
    expect(mine.single['lingering'], isTrue);
    expect(mine.single['live'], 'connect4');
    expect(tables['lingeringParties'], greaterThanOrEqualTo(1));
    now = now.add(const Duration(minutes: 1));
    final cleared = await desk.action('mod$run', {'name': 'Mo'}, {'kind': 'clearLingering', 'hours': 24});
    expect(cleared['games'], greaterThanOrEqualTo(1));
    expect((await store.get('matches/${m['id']}'))!['status'], 'over');
    expect(await store.get('parties/${party['id']}'), isNull);
    expect((await store.get('wallets/${luca.uid}'))!['balance'], 500);
    final admin = await desk.adminTab();
    expect(((admin['log']! as List).first as Map)['kind'], 'clearLingering');
  }, skip: skip);
}

class _Owner extends http.BaseClient {
  final _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers['authorization'] = 'Bearer owner';
    return _inner.send(request);
  }
}
