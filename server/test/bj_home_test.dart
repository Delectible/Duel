import 'dart:math';

import 'package:duel_engine/blackjack/bj_tables.dart';
import 'package:duel_engine/blackjack/blackjack.dart';
import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// A party's home table: play chips, the party's own, set up by whoever
/// sits down first.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca'),
      sam = Player(uid: 'sam', name: 'Sam'),
      kim = Player(uid: 'kim', name: 'Kim');
  late MemoryStore store;
  late Referee ref;
  late String table;
  var now = DateTime.utc(2026, 12, 20, 12);

  setUp(() async {
    store = MemoryStore();
    now = DateTime.utc(2026, 12, 20, 12);
    ref = Referee(store, rng: Random(5), clock: () => now);
    for (final p in [luca, sam, kim]) {
      await ref.wallet(p, carry: 300);
    }
    final party = await ref.createParty(luca);
    await ref.joinParty(sam, party['code']! as String);
    table = homeTableId(party['id']! as String);
  });

  Future<int> balance(String uid) async => (await store.get('wallets/$uid'))!['balance']! as int;
  List<Map<Object?, Object?>?> seats(Map<String, Object?> t) => [
    for (final s in t['seats']! as List) s as Map?,
  ];
  int? seatOf(Map<String, Object?> t, String uid) {
    final i = seats(t).indexWhere((s) => s?['id'] == uid);
    return i < 0 ? null : i;
  }

  int stack(Map<String, Object?> t, String uid) => (t['stacks']! as Map)[uid]! as int;

  /// Plays rounds until [rounds] are over: [bet] each, hit under 12.
  Future<Map<String, Object?>> play(List<Player> people, int rounds, {int bet = 50}) async {
    var t = (await store.get('bj/$table'))!;
    final counted = <int>{};
    for (var i = 0; i < 3000 && counted.length < rounds; i++) {
      final no = t['no'] as int? ?? 0;
      if (t['phase'] == 'done') counted.add(no);
      switch (t['phase']) {
        case 'betting':
          final wants = (t['wants'] as Map?) ?? const {};
          final p = people.where((p) => !wants.containsKey('${seatOf(t, p.uid)}')).firstOrNull;
          if (p == null) {
            now = now.add(const Duration(seconds: 20));
            t = await ref.bjTick(luca, table);
          } else {
            t = await ref.bjBet(p, table, min(bet, stack(t, p.uid)));
          }
        case 'insurance':
          for (final p in people) {
            if (t['phase'] == 'insurance') t = await ref.bjInsure(p, table, true);
          }
        case 'playing':
          final uid = seats(t)[t['turn']! as int]!['id'];
          final p = people.firstWhere((p) => p.uid == uid);
          final cards = (t['cards']! as List).whereType<String>().length;
          t = await ref
              .bjMove(p, table, t['version']! as int, cards.isOdd ? 'double' : 'stand')
              .catchError((_) => ref.bjMove(p, table, t['version']! as int, 'stand'));
        default:
          now = now.add(const Duration(seconds: 5));
          t = await ref.bjTick(luca, table);
      }
    }
    expect(counted.length, greaterThanOrEqualTo(rounds));
    return t;
  }

  test('the first to sit sets it up; no bots; chips move, pips never do', () async {
    final lobby = await ref.bjLobby(luca, party: homeTableParty(table));
    expect(lobby.containsKey('home'), isTrue, reason: 'this referee has home tables');
    expect(lobby['home'], isNull, reason: 'not set up yet');
    var t = await ref.bjSit(
      luca,
      table,
      home: const HomeSetup(stack: 500, min: 25, max: 250, rules: BjRules(surrender: true)).toJson(),
    );
    expect(seats(t).nonNulls.where((s) => s['bot'] == true), isEmpty, reason: 'no bots at home');
    expect(stack(t, 'luca'), 500);
    expect(BjTable.ofDoc(t)!.max, 250);
    // Sam joins it as it is, whatever he asks for.
    t = await ref.bjSit(sam, table, home: const HomeSetup(stack: 5000).toJson());
    expect(stack(t, 'sam'), 500);
    expect(BjTable.ofDoc(t)!.stack, 500);
    // (Small bets, few rounds: whatever the cards, nobody can run out.)
    t = await play([luca, sam], 6, bet: 25);
    expect(await balance('luca'), 300, reason: 'play chips: the wallet never moves');
    expect(await balance('sam'), 300);
    expect(stack(t, 'luca'), isNot(500));
    // Bets are play chips: the table's limits, never more than you have.
    final lobby2 = await ref.bjLobby(sam, party: homeTableParty(table));
    expect((lobby2['home']! as Map)['table'], table);
    expect(lobby2['mine'], table);
  });

  test('only the party sits there; a refill tops you up between hands', () async {
    await ref.bjSit(luca, table);
    await expectLater(ref.bjSit(kim, table), throwsA(isA<RefereeError>()));
    expect(
      (await ref.bjLobby(kim, party: homeTableParty(table)))['home'],
      isNull,
      reason: "not Kim's party: not shown",
    );
    // Luca bets it all and loses (or not); either way a refill brings him
    // back to the stack once the hand's over.
    var t = (await store.get('bj/$table'))!;
    t = await ref.bjBet(luca, table, 100);
    expect(stack(t, 'luca'), 900, reason: 'the bet comes off the play chips at the deal');
    if (t['phase'] != 'done') {
      await expectLater(ref.bjRefill(luca, table), throwsA(isA<RefereeError>()), reason: 'not mid-hand');
    }
    t = await play([luca], 1);
    t = await ref.bjRefill(luca, table);
    expect(stack(t, 'luca'), greaterThanOrEqualTo(1000));
    expect(await balance('luca'), 300);
    await expectLater(ref.bjRefill(luca, 'main'), throwsA(isA<RefereeError>()), reason: 'pips tables never');
  });

  test('getting up keeps your chips for coming back; an empty table can be set up afresh', () async {
    await ref.bjSit(luca, table, home: const HomeSetup(stack: 1000).toJson());
    var t = await play([luca], 3);
    final left = stack(t, 'luca');
    await ref.bjLeave(luca, table);
    t = await ref.bjSit(luca, table);
    expect(stack(t, 'luca'), left, reason: 'back with what you had');
    await ref.bjLeave(luca, table);
    t = await ref.bjSit(luca, table, home: const HomeSetup(stack: 5000, min: 100, max: 1000).toJson());
    expect(stack(t, 'luca'), 5000, reason: 'a new setup: new stacks');
    expect(BjTable.ofDoc(t)!.min, 100);
    // A setup not on offer is never taken.
    await ref.bjLeave(luca, table);
    t = await ref.bjSit(luca, table, home: {'stack': 1000000, 'min': 1, 'max': 1000000});
    expect(BjTable.ofDoc(t)!.stack, 5000, reason: 'kept as it was');
  });

  test('one seat at a time: a home seat is found, even from the casino tables', () async {
    await ref.hello(luca, {'installId': 'phone', 'platform': 'android', 'name': 'Luca'});
    await ref.bjSit(luca, table);
    expect((await store.get('players/luca'))!['at'], containsPair('id', table));
    await expectLater(
      ref.bjSit(luca, 'corner'),
      throwsA(isA<RefereeError>().having((e) => e.message, 'message', contains('home Blackjack table'))),
    );
    expect((await ref.cashLobby(luca))['elsewhere'], containsPair('id', table));
    // The lobby finds it from where you sit, with or without the party.
    expect((await ref.bjLobby(luca))['mine'], table);
    await ref.bjLeave(luca, table);
    expect((await store.get('players/luca'))!['at'], isNull);
    expect(seatOf(await ref.bjSit(luca, 'corner'), 'luca'), isNotNull);
  });

  test('a phone gone quiet is sat out, then stood up; its chips stay for later', () async {
    await ref.bjSit(luca, table);
    await ref.bjSit(sam, table);
    await ref.bjTick(luca, table, here: true);
    await ref.bjTick(sam, table, here: true);
    var t = (await store.get('bj/$table'))!;
    for (var i = 0; i < 70; i++) {
      now = now.add(const Duration(seconds: 5));
      t = await ref.bjTick(luca, table, here: true);
      if (t['phase'] == 'betting' &&
          !((t['wants'] as Map?) ?? const {}).containsKey('${seatOf(t, 'luca')}')) {
        t = await ref.bjBet(luca, table, 10);
      }
      if (t['phase'] == 'insurance') t = await ref.bjInsure(luca, table, false);
      if (t['phase'] == 'playing' && t['turn'] == seatOf(t, 'luca')) {
        t = await ref.bjMove(luca, table, t['version']! as int, 'stand');
      }
    }
    expect(seatOf(t, 'sam'), isNull, reason: 'gone for good');
    expect(stack(t, 'sam'), 1000, reason: 'his chips wait for him');
    expect((t['idle']! as Map).containsKey('sam'), isTrue);
  });
}
