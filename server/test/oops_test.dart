import 'dart:convert';
import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// The error beacon (1.13): the same error is one document with a count,
/// nothing says who sent it, the limits hold, and the referee's own
/// errors land beside the apps'.
void main() {
  late MemoryStore store;
  late Referee ref;
  late Handler handler;
  var now = DateTime.utc(2026, 12, 22, 12);

  setUp(() {
    now = DateTime.utc(2026, 12, 22, 12);
    store = MemoryStore();
    ref = Referee(store, rng: Random(1), clock: () => now);
    handler = api(ref, const TrustingVerifier());
  });

  Doc report({
    String error = 'Null check operator used on a null value',
    int line = 41,
    String v = '1.13.0',
  }) => {
    'error': error,
    'stack':
        '#0 TableView.build (package:duel/games/poker/ui/table_view.dart:$line:9)\n#1 StatelessElement.build',
    'version': v,
    'build': '88',
    'platform': 'android',
    'screen': 'phone',
    'log': ['12:00:01 screen: poker', '12:00:02 ERROR Null check'],
    'name': 'Luca',
  };

  Future<(int, Doc)> post(String path, String uid, Doc body) async {
    final res = await handler(
      Request(
        'POST',
        Uri.parse('http://referee/v1/$path'),
        headers: {'authorization': 'Bearer $uid'},
        body: jsonEncode(body),
      ),
    );
    return (res.statusCode, (jsonDecode(await res.readAsString()) as Map).cast<String, Object?>());
  }

  Iterable<Doc> kept() => [
    for (final e in store.docs.entries)
      if (e.key.startsWith('oops/')) e.value,
  ];

  test('the same error from two devices and two builds is one document; who sent it is not kept', () async {
    expect((await post('oops', 'luca', report())).$1, 200);
    now = now.add(const Duration(minutes: 5));
    // Another build: the line numbers moved.
    await post('oops', 'sam', report(line: 57, v: '1.13.1'));
    final doc = kept().single;
    expect(doc['count'], 2);
    expect(doc['source'], 'app');
    expect(doc['versions'], {'1.13.0': 1, '1.13.1': 1});
    expect(doc['platforms'], {'android': 2});
    expect(doc['log'], hasLength(2));
    expect(doc['last'], now.millisecondsSinceEpoch);
    expect(DateTime.parse(doc['expireAt']! as String).difference(now), Oopses.life);
    final all = jsonEncode(store.docs);
    expect(all, isNot(contains('luca')));
    expect(all, isNot(contains('Luca')));
    expect(all, isNot(contains('sam')));
    // A different error is its own.
    await post('oops', 'sam', report(error: 'RangeError (index): Invalid value: 7'));
    expect(kept(), hasLength(2));
  });

  test('long fields are trimmed; an empty report is refused', () async {
    await post('oops', 'luca', {
      ...report(error: 'x' * 5000),
      'stack': 'y' * 50000,
      'log': [for (var i = 0; i < 400; i++) 'z' * 1000],
    });
    final doc = kept().single;
    expect((doc['error']! as String).length, Oopses.maxError);
    expect((doc['stack']! as String).length, Oopses.maxStack);
    expect((doc['log']! as List).length, Oopses.maxLog);
    expect((await post('oops', 'luca', {'stack': 'only'})).$1, 400);
  });

  test('a device over its hour: answered calmly, nothing written; the next hour is open', () async {
    for (var i = 0; i < Oopses.perUidHour; i++) {
      await post('oops', 'luca', report(error: 'Error $i here'));
    }
    final before = kept().fold<int>(0, (n, d) => n + (d['count']! as int));
    final (s, r) = await post('oops', 'luca', report(error: 'One more'));
    expect(s, 200);
    expect(r, {'ok': true, 'limited': true});
    expect(kept().fold<int>(0, (n, d) => n + (d['count']! as int)), before);
    // Someone else still can.
    expect((await post('oops', 'sam', report())).$2, {'ok': true});
    now = now.add(const Duration(hours: 1, minutes: 1));
    expect((await post('oops', 'luca', report())).$2, {'ok': true});
  });

  test("the referee's own unexpected error is counted too, and a broken store can't make it loop", () async {
    final broken = api(Referee(_Broken(store), rng: Random(1), clock: () => now), const TrustingVerifier());
    final res = await broken(
      Request(
        'POST',
        Uri.parse('http://referee/v1/parties'),
        headers: {'authorization': 'Bearer luca'},
        body: '{}',
      ),
    );
    expect(res.statusCode, 500);
    await Future<void>.delayed(Duration.zero);
    final doc = kept().single;
    expect(doc['source'], 'server');
    expect(doc['error'], contains('boom'));
    expect(doc['screens'], {'POST v1/parties': 1});
    // Twenty more: the same document, and never more than the hour allows.
    for (var i = 0; i < 20; i++) {
      await broken(
        Request(
          'POST',
          Uri.parse('http://referee/v1/parties'),
          headers: {'authorization': 'Bearer luca'},
          body: '{}',
        ),
      );
    }
    await Future<void>.delayed(Duration.zero);
    expect(kept().single['count'], Oopses.perUidHour);
  });
}

/// A store whose party writes blow up (everything else works).
class _Broken implements Store {
  _Broken(this._inner);
  final Store _inner;

  @override
  Future<Doc?> get(String path) => _inner.get(path);

  @override
  Future<T> transaction<T>(Future<T> Function(Tx tx) body) => _inner.transaction((tx) => body(_BrokenTx(tx)));
}

class _BrokenTx implements Tx {
  _BrokenTx(this._tx);
  final Tx _tx;

  @override
  Future<Doc?> get(String path) => _tx.get(path);

  @override
  void set(String path, Doc doc) =>
      path.startsWith('parties/') ? throw StateError('boom') : _tx.set(path, doc);

  @override
  void delete(String path) => _tx.delete(path);
}
