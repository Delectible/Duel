import 'dart:convert';
import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// A suspension follows the device (1.13): a new player from a suspended
/// player's install is suspended too; lifting either lifts both.
void main() {
  late MemoryStore store;
  late Referee ref;
  late Handler handler;
  var now = DateTime.utc(2026, 12, 22, 12);

  setUp(() {
    now = DateTime.utc(2026, 12, 22, 12);
    store = _Counting();
    ref = Referee(store, rng: Random(1), clock: () => now);
    handler = api(ref, const TrustingVerifier());
  });
  tearDown(() => DeviceHold.on = true);

  Future<(int, Doc)> post(String path, String uid, [Doc body = const {}]) async {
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

  Future<void> hello(String uid, String install) async =>
      expect((await post('hello', uid, {'name': uid, 'installId': install, 'platform': 'android'})).$1, 200);

  Future<void> suspend(String uid, {int hours = 24}) =>
      ref.modSuspend(uid, hours: hours, by: 'mod', byName: 'Rae', reason: 'stalling');

  test(
    'a new player from a suspended device is suspended too, until the same time; others are not',
    () async {
      await hello('max', 'install-max-1');
      await hello('max', 'install-max-2');
      await hello('sam', 'install-sam-1');
      await suspend('max');
      final until = (ref.heldAgainst('max')['sus']! as Doc)['until'];
      expect((await post('parties', 'max', {'name': 'max'})).$1, 403);

      // Signed out and in again as someone new, on the second device.
      await hello('max2', 'install-max-2');
      final sus = ref.heldAgainst('max2')['sus']! as Doc;
      expect(sus['until'], until);
      expect(sus['from'], 'max');
      expect(sus['reason'], 'Same device as max');
      final (status, answer) = await post('parties', 'max2', {'name': 'max2'});
      expect(status, 403);
      expect(answer['suspended'], {'until': until});
      expect((store.docs['players/max2']!['held']! as Map)['play'], until, reason: 'their app says so');
      // And a third from that one's device chain is the same family.
      await hello('max3', 'install-max-2');
      expect((ref.heldAgainst('max3')['sus']! as Doc)['from'], 'max');

      expect(ref.heldAgainst('sam'), isEmpty);
      expect((await post('parties', 'sam', {'name': 'sam'})).$1, 200);
    },
  );

  test('lifting either lifts both', () async {
    await hello('max', 'install-max-1');
    await suspend('max', hours: 0);
    await hello('max2', 'install-max-1');
    expect(ref.heldAgainst('max2'), isNotEmpty);
    final r = await ref.modUnsuspend('max2');
    expect(r['also'], ['max']);
    expect(ref.heldAgainst('max'), isEmpty);
    expect(ref.heldAgainst('max2'), isEmpty);
    expect(store.docs['players/max']!.containsKey('held'), isFalse);
    expect(store.docs['players/max2']!.containsKey('held'), isFalse);
    // And nobody new inherits afterwards.
    await hello('max4', 'install-max-1');
    expect(ref.heldAgainst('max4'), isEmpty);

    await suspend('max', hours: 0);
    await hello('max5', 'install-max-1');
    await ref.modUnsuspend('max');
    expect(ref.heldAgainst('max5'), isEmpty);
  });

  test('a suspension that ran out holds no device', () async {
    await hello('max', 'install-max-1');
    await suspend('max', hours: 1);
    now = now.add(const Duration(hours: 2));
    await hello('max2', 'install-max-1');
    expect(ref.heldAgainst('max2'), isEmpty);
  });

  test("a suspended player's new device joins the list", () async {
    await hello('max', 'install-max-1');
    await suspend('max');
    await hello('max', 'install-max-9');
    await hello('max2', 'install-max-9');
    expect(ref.heldAgainst('max2'), isNotEmpty);
  });

  test(
    "an old app without an install id is never held by it; nor is a hello that costs nothing extra",
    () async {
      await post('hello', 'old', {'name': 'old'});
      await suspend('old');
      expect((ref.heldAgainst('old')['sus']! as Doc).containsKey('devices'), isFalse);
      await post('hello', 'other', {'name': 'other'});
      expect(ref.heldAgainst('other'), isEmpty);

      // An ordinary hello with a suspension somewhere: no more reads than without.
      await hello('sam', 'install-sam-1');
      final counting = store as _Counting;
      counting.reads = 0;
      await hello('sam', 'install-sam-1');
      final with1 = counting.reads;
      DeviceHold.on = false;
      counting.reads = 0;
      await hello('sam', 'install-sam-1');
      expect(with1, counting.reads);
    },
  );

  test('the switch off: per player only', () async {
    DeviceHold.on = false;
    await hello('max', 'install-max-1');
    await suspend('max');
    await hello('max2', 'install-max-1');
    expect(ref.heldAgainst('max2'), isEmpty);
  });
}

class _Counting extends MemoryStore {
  var reads = 0;

  @override
  Future<Doc?> get(String path) {
    reads++;
    return super.get(path);
  }

  @override
  Future<T> transaction<T>(Future<T> Function(Tx tx) body) =>
      super.transaction((tx) => body(_CountingTx(tx, this)));
}

class _CountingTx implements Tx {
  _CountingTx(this._tx, this._store);
  final Tx _tx;
  final _Counting _store;

  @override
  Future<Doc?> get(String path) {
    _store.reads++;
    return _tx.get(path);
  }

  @override
  void set(String path, Doc doc) => _tx.set(path, doc);

  @override
  void delete(String path) => _tx.delete(path);
}
