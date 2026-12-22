import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// One error spreading (1.14) buzzes the moderators: past twenty in an
/// hour, once per error every six hours, three a day in all.
void main() {
  late MemoryStore store;
  late FakePusher pusher;
  var now = DateTime.utc(2026, 12, 22, 12);

  Referee instance() => Referee(
    Outbox(store, pusher, clock: () => now),
    rng: Random(1),
    clock: () => now,
  )..lister = MemoryBrowser(store);

  late Referee ref;
  setUp(() async {
    now = DateTime.utc(2026, 12, 22, 12);
    store = MemoryStore();
    pusher = FakePusher();
    ref = instance();
    for (final uid in ['rae', 'kit']) {
      await ref.hello(Player(uid: uid, name: uid), {'installId': 'i-$uid', 'name': uid, 'fcm': 'token-$uid'});
      await store.transaction((tx) async => tx.set('mods/$uid', {'since': 1, 'name': uid}));
    }
  });
  tearDown(() {
    ErrorPing.on = true;
    ModPing.on = true;
  });

  var device = 0;
  Future<void> report(String error, int times, {Duration every = Duration.zero, Referee? at}) async {
    for (var i = 0; i < times; i++) {
      now = now.add(every);
      await (at ?? ref).oops(Player(uid: 'd${device++}', name: ''), {'error': error, 'stack': '#0 a'});
    }
  }

  List<Push> sent() => [
    for (final s in pusher.sent)
      if (s.push.data['kind'] == 'oops') s.push,
  ];

  test('twenty is quiet; the next tells every moderator once, saying what and never who', () async {
    await report('Null check operator', 20);
    expect(sent(), isEmpty);
    await report('Null check operator', 1);
    expect(sent().map((p) => p.uid), unorderedEquals(['rae', 'kit']));
    expect(sent().first.body, contains('Null check operator'));
    await report('Null check operator', 60);
    expect(sent(), hasLength(2), reason: 'once per error');
  });

  test('twenty-one over two hours is not twenty-one in one', () async {
    await report('Slow drip', 40, every: const Duration(minutes: 4));
    expect(sent(), isEmpty);
  });

  test('the same error again only after six hours, whichever instance hears it', () async {
    await report('Boom', 21);
    now = now.add(const Duration(hours: 5));
    final other = instance();
    await report('Boom', 25, at: other);
    expect(sent(), hasLength(2));
    now = now.add(const Duration(hours: 2));
    await report('Boom', 21, at: other);
    expect(sent(), hasLength(4));
  });

  test('three a day over all errors, then quiet until the day has passed', () async {
    for (final e in ['Ash', 'Birch', 'Cedar', 'Dogwood']) {
      await report(e, 21);
      now = now.add(const Duration(hours: 1));
    }
    expect({for (final p in sent()) p.tag}, hasLength(3));
    expect(sent(), hasLength(6));
    now = now.add(const Duration(hours: 24));
    await report('Dogwood', 21);
    expect({for (final p in sent()) p.tag}, hasLength(4));
  });

  test("the referee's own error, over and over: counted in full, written a few times, and told", () async {
    var writes = 0;
    ref = Referee(
      _Counting(Outbox(store, pusher, clock: () => now), () => writes++),
      rng: Random(1),
      clock: () => now,
    )..lister = MemoryBrowser(store);
    for (var i = 0; i < 1024; i++) {
      await ref.oopsServer(StateError('no element'), StackTrace.fromString('#0 move'), 'POST v1/x');
    }
    final doc = store.docs.entries.singleWhere((e) => e.key.startsWith('oops/')).value;
    expect(doc['count'], 1024);
    expect((doc['platforms']! as Map)['referee'], 1024);
    expect(writes, lessThanOrEqualTo(12));
    expect(sent(), hasLength(2));
  });

  test('its own switch: report notices off leaves this on, and the other way round', () async {
    ModPing.on = false;
    await report('Boom', 21);
    expect(sent(), hasLength(2));
    ErrorPing.on = false;
    await report('Bang', 30);
    expect(sent(), hasLength(2));
  });
}

/// Counts transactions.
class _Counting implements Store {
  _Counting(this._inner, this._one);
  final Store _inner;
  final void Function() _one;

  @override
  Future<Doc?> get(String path) => _inner.get(path);

  @override
  Future<T> transaction<T>(Future<T> Function(Tx tx) body) {
    _one();
    return _inner.transaction(body);
  }
}
