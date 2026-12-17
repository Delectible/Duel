import 'dart:math';

import 'package:duel_engine/poker/cash.dart';
import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// Gone from a shared table for five minutes (no check-in or move from any
/// of your devices): stood up whenever the table is next touched (chips
/// back), and your own first call after that finds you gone, with a note.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca');
  late MemoryStore store;
  late Referee ref;
  var now = DateTime.utc(2026, 12, 1, 12);

  setUp(() async {
    store = MemoryStore();
    now = DateTime.utc(2026, 12, 1, 12);
    ref = Referee(store, rng: Random(5), clock: () => now);
    await ref.wallet(luca, carry: 5000);
  });

  Future<int> balance() async => (await store.get('wallets/luca'))!['balance']! as int;
  bool cashSeated(Map<String, Object?> t) => CashTableState.fromJson(t).people.any((s) => s.id == 'luca');
  bool bjSeated(Map<String, Object?> t) => (t['seats']! as List).any((s) => (s as Map?)?['id'] == 'luca');
  Map<Object?, Object?>? note(Map<String, Object?> t) => (t['idle'] as Map?)?['luca'] as Map?;

  /// Luca plays at the kitchen table from [device] for [time], checking in
  /// every 5 s and folding when it's him.
  Future<Map<String, Object?>> playCash(Duration time, {String? device}) async {
    var t = (await store.get('cash/kitchen'))!;
    final end = now.add(time);
    while (now.isBefore(end)) {
      final turn = t['turn'] as int?;
      if (turn != null && ((t['seats']! as List)[turn] as Map?)?['id'] == 'luca') {
        t = await ref.cashMove(luca, 'kitchen', t['version']! as int, {'kind': 'fold'});
        continue;
      }
      now = now.add(const Duration(seconds: 5));
      t = await ref.cashTick(luca, 'kitchen', here: true, device: device);
    }
    return t;
  }

  group('cash', () {
    test('the app closed, back days later: its first check-in finds you stood up, chips back', () async {
      await ref.cashSit(luca, 'kitchen', 1000, checksIn: true);
      await playCash(const Duration(seconds: 20));
      expect(await balance(), 4000);
      // Nobody touches the table for three days (nothing runs meanwhile).
      final before = await store.get('cash/kitchen');
      now = now.add(const Duration(days: 3));
      expect(await store.get('cash/kitchen'), before);
      final t = await ref.cashTick(luca, 'kitchen', here: true, device: 'phone');
      expect(cashSeated(t), isFalse, reason: 'never sat back down');
      expect(await balance(), greaterThan(4000), reason: 'chips back');
      expect(note(t)?['chips'], (await balance()) - 4000);
      expect((await ref.cashLobby(luca))['mine'], isNull);
      // Sitting down again forgets the note.
      final again = await ref.cashSit(luca, 'kitchen', 1000, checksIn: true);
      expect(note(again), isNull);
    });

    test('the lobby, a move or sitting out after five minutes gone: stood up, not checked back in', () async {
      await ref.cashSit(luca, 'kitchen', 1000, checksIn: true);
      final t0 = await playCash(const Duration(seconds: 10));
      now = now.add(const Duration(minutes: 4));
      expect((await ref.cashLobby(luca))['mine'], 'kitchen', reason: 'four minutes: still seated');
      now = now.add(const Duration(minutes: 2));
      final t = await ref
          .cashSitOut(luca, 'kitchen', true)
          .catchError((Object _) async => (await store.get('cash/kitchen'))!);
      expect(t0['version'], isNot(t['version']));
      expect(cashSeated(t) && !CashTableState.fromJson(t).people.first.leaving, isFalse);
      expect(note(t), isNotNull);
      expect((await ref.cashLobby(luca))['mine'], isNull);
    });

    test('another of your devices still there keeps the seat', () async {
      await ref.cashSit(luca, 'kitchen', 1000, checksIn: true);
      await ref.cashTick(luca, 'kitchen', here: true, device: 'phone');
      // The phone goes quiet; the laptop plays on for ten minutes.
      var t = await playCash(const Duration(minutes: 10), device: 'laptop');
      expect(cashSeated(t), isTrue);
      t = await ref.cashTick(luca, 'kitchen', here: true, device: 'phone');
      expect(cashSeated(t), isTrue);
      expect(note(t), isNull);
    });

    test('nobody looks: the hourly sweep stands them up', () async {
      await ref.cashSit(luca, 'kitchen', 1000, checksIn: true);
      await playCash(const Duration(seconds: 10));
      now = now.add(const Duration(minutes: 6));
      expect(await ref.tidyCashTables(), 1);
      final t = (await store.get('cash/kitchen'))!;
      expect(cashSeated(t), isFalse);
      expect(await balance(), greaterThan(4000));
      expect(await ref.tidyCashTables(), 0, reason: 'nobody at a table: nothing written');
    });
  });

  group('blackjack', () {
    test('the app closed, back days later: its first check-in finds you stood up', () async {
      await ref.bjSit(luca, 'main', checksIn: true);
      await ref.bjTick(luca, 'main', here: true);
      now = now.add(const Duration(days: 3));
      final t = await ref.bjTick(luca, 'main', here: true);
      expect(bjSeated(t), isFalse);
      expect(note(t), isNotNull);
      expect((await ref.bjLobby(luca))['mine'], isNull);
      final again = await ref.bjSit(luca, 'main', checksIn: true);
      expect(note(again), isNull);
    });

    test('a bet after five minutes gone: stood up, not checked back in', () async {
      var t = await ref.bjSit(luca, 'main', checksIn: true);
      now = now.add(const Duration(minutes: 6));
      t = await ref.bjBet(luca, 'main', 50).catchError((Object _) async => (await store.get('bj/main'))!);
      expect(bjSeated(t), isFalse);
      expect(note(t), isNotNull);
    });

    test('another of your devices still there keeps the seat', () async {
      var t = await ref.bjSit(luca, 'main', checksIn: true);
      await ref.bjTick(luca, 'main', here: true, device: 'phone');
      for (var i = 0; i < 120; i++) {
        now = now.add(const Duration(seconds: 5));
        t = await ref.bjTick(luca, 'main', here: true, device: 'laptop');
        if (t['phase'] == 'betting' && !((t['wants'] as Map?) ?? const {}).values.isNotEmpty) {
          t = await ref.bjBet(luca, 'main', 50);
        }
        if (t['phase'] == 'insurance') t = await ref.bjInsure(luca, 'main', false);
        final seat = (t['seats']! as List).indexWhere((s) => (s as Map?)?['id'] == 'luca');
        if (t['phase'] == 'playing' && t['turn'] == seat) {
          t = await ref.bjMove(luca, 'main', t['version']! as int, 'stand');
        }
      }
      expect(bjSeated(t), isTrue);
      t = await ref.bjTick(luca, 'main', here: true, device: 'phone');
      expect(bjSeated(t), isTrue);
    });

    test('nobody looks: the hourly sweep stands them up', () async {
      await ref.bjSit(luca, 'main', checksIn: true);
      now = now.add(const Duration(minutes: 6));
      expect(await ref.tidyBjTables(), 1);
      expect(bjSeated((await store.get('bj/main'))!), isFalse);
    });
  });
}
