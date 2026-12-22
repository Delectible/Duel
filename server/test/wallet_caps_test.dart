import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// The bounds on what a phone may report about its own pips (1.13):
/// honest play is untouched, anything over is cut to the bound and marked.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca');
  late MemoryStore store;
  late Referee ref;
  var now = DateTime.utc(2026, 12, 22, 12);
  var n = 0;

  setUp(() {
    now = DateTime.utc(2026, 12, 22, 12);
    store = MemoryStore();
    ref = Referee(store, rng: Random(1), clock: () => now);
    n = 0;
  });
  tearDown(() => WalletCaps.enforce = true);

  Future<int> report(int delta) async =>
      (await ref.wallet(luca, id: 'r${n++}', delta: delta))['balance']! as int;
  Doc wallet() => store.docs['wallets/luca']!;

  test('a first carry: what a phone could have, kept; more, cut and marked', () async {
    expect((await ref.wallet(luca, carry: 45100))['balance'], 45100);
    expect(WalletCaps.flagOf(wallet()), isNull);
    const sam = Player(uid: 'sam', name: 'Sam');
    expect((await ref.wallet(sam, carry: 9999999))['balance'], WalletCaps.maxFirstCarry);
    final flag = WalletCaps.flagOf(store.docs['wallets/sam'])!;
    expect(flag['kind'], 'carry');
    expect(flag['asked'], 9999999);
    expect(flag['given'], WalletCaps.maxFirstCarry);
    // Debt carries too, within the same size.
    const eve = Player(uid: 'eve', name: 'Eve');
    expect((await ref.wallet(eve, carry: -40))['balance'], -40);
  });

  test('a wallet from before the bounds keeps its balance, whatever it is', () async {
    await store.transaction(
      (tx) async => tx.set('wallets/luca', {'balance': 7500000, 'applied': <String>[]}),
    );
    expect(await report(-100), 7499900);
    expect(await report(2000), 7501900);
    expect(WalletCaps.flagOf(wallet()), isNull);
    // A carry sent again changes nothing (only a wallet's making takes one).
    expect((await ref.wallet(luca, carry: 5, id: 'again', delta: 0))['balance'], 7501900);
  });

  test('honest play is never cut: all-in against five Hard bots, a Main Event, a day of hands', () async {
    await ref.wallet(luca, carry: 100);
    // All in (the stake leaves first), then stake back + 8.75x.
    expect(await report(-100), 0);
    expect(await report(100 + 875), 975);
    // The same again at 975, staked and paid in one report.
    expect(await report(8531), 9506);
    // The Main Event: 5,000 in, 45,000 for first.
    expect(await report(-5000), 4506);
    expect(await report(45000), 49506);
    // A big blackjack round: four doubled hands at 10,000.
    expect(await report(80000), 129506);
    // Two hundred ordinary results through the day.
    for (var i = 0; i < 200; i++) {
      now = now.add(const Duration(minutes: 3));
      await report(i.isEven ? 300 : -250);
    }
    expect(wallet()['balance'], 129506 + 100 * 50);
    expect(WalletCaps.flagOf(wallet()), isNull);
    // Losses are never bounded.
    expect(await report(-9000000), 134506 - 9000000);
  });

  test('a stake put down before midnight pays out after it', () async {
    await ref.wallet(luca, carry: 100000);
    now = DateTime.utc(2026, 12, 23, 23, 59);
    await report(-100000);
    now = DateTime.utc(2026, 12, 24, 0, 1);
    expect(await report(975000), 975000);
    expect(WalletCaps.flagOf(wallet()), isNull);
  });

  test('one report over what a single result can be: cut to it, marked, never an error', () async {
    await ref.wallet(luca, carry: 100);
    expect(await report(10000000), 100 + WalletCaps.gainFloor);
    final flag = WalletCaps.flagOf(wallet())!;
    expect(flag['kind'], 'report');
    expect(flag['asked'], 10000000);
    expect(flag['given'], WalletCaps.gainFloor);
    expect(flag['n'], 1);
    // The report counts as applied: the phone takes the referee's balance.
    expect((wallet()['applied']! as List), contains('r0'));
  });

  test('a day of reports each under the limit: cut at the day’s bound, open again tomorrow', () async {
    await ref.wallet(luca, carry: 100);
    var balance = 100;
    for (var i = 0; i < 12; i++) {
      now = now.add(const Duration(minutes: 5));
      balance = await report(90000);
    }
    expect(balance, 100 + WalletCaps.dayFloor);
    expect(WalletCaps.flagOf(wallet())!['kind'], 'day');
    expect(await report(50), balance, reason: 'nothing more today');
    expect(await report(-500), balance - 500, reason: 'losing still counts');
    now = now.add(const Duration(days: 1));
    expect(await report(50), balance - 450);
  });

  test('too many reports in a minute: left for later, not lost and not refused', () async {
    await ref.wallet(luca, carry: 1000);
    for (var i = 0; i < WalletCaps.reportsPerMinute; i++) {
      await report(1);
    }
    final w = await ref.wallet(luca, id: 'late', delta: 7);
    expect(w['balance'], 1000 + WalletCaps.reportsPerMinute);
    expect((w['applied']! as List), isNot(contains('late')));
    now = now.add(const Duration(minutes: 1));
    expect((await ref.wallet(luca, id: 'late', delta: 7))['balance'], 1007 + WalletCaps.reportsPerMinute);
  });

  test('the switch off: as before 1.13', () async {
    WalletCaps.enforce = false;
    expect((await ref.wallet(luca, carry: 5000000))['balance'], 5000000);
    expect(await report(9000000), 14000000);
  });
}
