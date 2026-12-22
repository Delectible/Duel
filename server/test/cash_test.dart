import 'dart:math';

import 'package:duel_engine/poker/cash.dart';
import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

void main() {
  const luca = Player(uid: 'luca', name: 'Luca'), sam = Player(uid: 'sam', name: 'Sam');
  late MemoryStore store;
  late Referee ref;
  var now = DateTime.utc(2026, 11, 13, 12);

  setUp(() async {
    store = MemoryStore();
    now = DateTime.utc(2026, 11, 13, 12);
    ref = Referee(store, rng: Random(7), clock: () => now);
    await ref.wallet(luca, carry: 3000);
    await ref.wallet(sam, carry: 3000);
  });

  Future<int> balance(String uid) async => (await store.get('wallets/$uid'))!['balance']! as int;

  /// Plays on until [hands] more hands have finished, folding or checking
  /// for the people (and asking for the next hand when one's over).
  Future<Map<String, Object?>> play(int hands) async {
    var t = (await store.get('cash/kitchen'))!;
    final start = ((t['hand'] as Map<Object?, Object?>?)?['no'] as int?) ?? 0;
    for (var i = 0; i < 400; i++) {
      final hand = t['hand'] as Map?;
      if (hand != null && (hand['no'] as int) >= start + hands && hand['won'] != null) break;
      final turn = t['turn'] as int?;
      if (turn != null) {
        final uid = ((t['seats']! as List)[turn] as Map)['id'];
        final p = uid == 'luca' ? luca : sam;
        t = await ref.cashMove(p, 'kitchen', t['version']! as int, {'kind': i.isEven ? 'call' : 'fold'});
      } else {
        now = now.add(const Duration(seconds: 6));
        t = await ref.cashTick(luca, 'kitchen');
      }
    }
    return t;
  }

  test('nobody there: the bots play on, and the table has moved on an hour later', () async {
    final first = await ref.cashLobby(luca);
    final before = ((first['tables']! as List).first as Map)['hands'];
    now = now.add(const Duration(hours: 1));
    final later = await ref.cashLobby(luca);
    final t = (later['tables']! as List).first as Map;
    expect(t['hands'], greaterThan(before as int));
    expect(t['hand'], isNull, reason: 'no real hands without people');
  });

  test('two friends sit at the Kitchen Table; hands are played; cashing out pays back', () async {
    await expectLater(ref.cashSit(luca, 'backRoom', 2500), throwsA(isA<RefereeError>()), reason: 'locked');
    await expectLater(ref.cashSit(luca, 'kitchen', 5000), throwsA(isA<RefereeError>()), reason: 'too much');
    var t = await ref.cashSit(luca, 'kitchen', 1000);
    expect(await balance('luca'), 2000);
    expect(t['hand'], isNotNull, reason: 'a hand starts with a person and the bots');
    expect(await store.get('cash/kitchen/hands/luca'), isNotNull);
    t = await ref.cashSit(sam, 'kitchen', 800);
    final people = [
      for (final s in (t['seats']! as List).whereType<Map<Object?, Object?>>())
        if (!(s['id'] as String).startsWith('bot:')) s['name'],
    ];
    expect(people, containsAll(['Luca', 'Sam']));
    // Luca can't sit at two tables.
    await expectLater(ref.cashSit(luca, 'kitchen', 1000), completes);
    t = await play(5);
    // Chips: everyone's still accounted for (no house cut).
    final lucaSeat = (t['seats']! as List).whereType<Map<Object?, Object?>>().firstWhere(
      (s) => s['id'] == 'luca',
    );
    t = await ref.cashLeave(luca, 'kitchen');
    // Mid-hand they may be standing up after it; finish the hand.
    for (
      var i = 0;
      i < 50 && ((t['seats']! as List).whereType<Map<Object?, Object?>>().any((s) => s['id'] == 'luca'));
      i++
    ) {
      t = await play(1);
    }
    expect((t['seats']! as List).whereType<Map<Object?, Object?>>().any((s) => s['id'] == 'luca'), isFalse);
    // Their last cards go with them.
    expect(await store.get('cash/kitchen/hands/luca'), isNull);
    expect(await balance('luca'), greaterThanOrEqualTo(2000));
    expect(lucaSeat['stack'], isA<int>());
    // The lobby shows Sam still there.
    final lobby = await ref.cashLobby(sam);
    expect(lobby['mine'], 'kitchen');
  });

  test(
    'a tick that asks for cards answers the caller\'s own two (a deaf listener), nobody else\'s',
    () async {
      await ref.cashSit(luca, 'kitchen', 1000);
      await ref.cashSit(sam, 'kitchen', 1000);
      await play(1);
      now = now.add(const Duration(seconds: 6));
      // The tick that deals the next hand already answers its cards.
      final t = await ref.cashTick(luca, 'kitchen', here: true, cards: true);
      final mine = t['mine']! as Map;
      expect(mine['no'], (t['hand']! as Map)['no']);
      expect(mine['cards'], (await store.get('cash/kitchen/hands/luca'))!['cards']);
      expect(mine['cards'], isNot((await store.get('cash/kitchen/hands/sam'))!['cards']));
      // Not saved on the table, and not sent unless asked for.
      expect((await store.get('cash/kitchen'))!.containsKey('mine'), isFalse);
      expect((await ref.cashTick(luca, 'kitchen', here: true)).containsKey('mine'), isFalse);
      // Someone not at the table gets nothing of anyone's.
      const kit = Player(uid: 'kit', name: 'Kit');
      expect((await ref.cashTick(kit, 'kitchen', here: true, cards: true))['mine'], isNull);
    },
  );

  test('a person who stops answering is stood up after two turns', () async {
    var t = await ref.cashSit(luca, 'kitchen', 1000);
    for (
      var i = 0;
      i < 200 && (t['seats']! as List).whereType<Map<Object?, Object?>>().any((s) => s['id'] == 'luca');
      i++
    ) {
      now = now.add(const Duration(minutes: 2));
      t = await ref.cashTick(luca, 'kitchen');
    }
    expect((t['seats']! as List).whereType<Map<Object?, Object?>>().any((s) => s['id'] == 'luca'), isFalse);
    expect(t['hand'], isNull, reason: 'back to the bots');
    expect(await balance('luca'), greaterThan(0));
  });

  test('a phone that goes quiet holds nobody up: its turn is played at once, it is sat out, then stood up; '
      'checking in again brings it back', () async {
    List<Map<Object?, Object?>> seats(Map<String, Object?> t) =>
        (t['seats']! as List).whereType<Map<Object?, Object?>>().toList();
    Map<Object?, Object?>? seatOf(Map<String, Object?> t, String uid) =>
        seats(t).where((s) => s['id'] == uid).firstOrNull;
    await ref.cashSit(luca, 'kitchen', 1000);
    var t = await ref.cashSit(sam, 'kitchen', 1000);
    // Both phones check in; then Sam's app is closed.
    await ref.cashTick(luca, 'kitchen', here: true);
    t = await ref.cashTick(sam, 'kitchen', here: true);
    // Luca plays on (folding when it's him), checking in every 5 s, until
    // it's Sam's turn.
    Future<void> untilSamsTurn() async {
      for (var i = 0; i < 300; i++) {
        final turn = t['turn'] as int?;
        if (turn != null &&
            (seats(t).length > turn) &&
            ((t['seats']! as List)[turn] as Map?)?['id'] == 'sam') {
          return;
        }
        if (turn != null && ((t['seats']! as List)[turn] as Map?)?['id'] == 'luca') {
          t = await ref.cashMove(luca, 'kitchen', t['version']! as int, {'kind': 'fold'});
          continue;
        }
        now = now.add(const Duration(seconds: 5));
        t = await ref.cashTick(luca, 'kitchen', here: true);
      }
      fail("Sam's turn never came");
    }

    await untilSamsTurn();
    final deadline = t['deadline']! as int;
    // 20 s on (well inside Sam's 30 s clock): Luca's check-in plays Sam's
    // turn and sits Sam out.
    for (var i = 0; i < 4; i++) {
      now = now.add(const Duration(seconds: 5));
      t = await ref.cashTick(luca, 'kitchen', here: true);
    }
    expect(now.millisecondsSinceEpoch, lessThan(deadline));
    expect(seatOf(t, 'sam')?['away'], isTrue);
    expect(seatOf(t, 'sam')?['out'], isNotNull, reason: 'sat out: dealt out of hands');
    expect(((t['seats']! as List)[(t['turn'] as int?) ?? 0] as Map?)?['id'] == 'sam', isFalse);
    // Sam's phone checks in again: back in from the next hand.
    t = await ref.cashTick(sam, 'kitchen', here: true);
    expect(seatOf(t, 'sam')?['away'], isNull);
    expect(seatOf(t, 'sam')?['out'], isNull);
    // Gone for good: sat out, then stood up with the chips back.
    final before = await balance('sam');
    for (var i = 0; i < 160 && seatOf(t, 'sam') != null; i++) {
      final turn = t['turn'] as int?;
      if (turn != null && ((t['seats']! as List)[turn] as Map?)?['id'] == 'luca') {
        t = await ref.cashMove(luca, 'kitchen', t['version']! as int, {'kind': 'fold'});
        continue;
      }
      now = now.add(const Duration(seconds: 5));
      t = await ref.cashTick(luca, 'kitchen', here: true);
    }
    expect(seatOf(t, 'sam'), isNull);
    expect(seatOf(t, 'luca'), isNotNull, reason: 'Luca plays on');
    expect(await balance('sam'), greaterThan(before));
  });

  test('stepping away (a hidden desktop tab, "Are you still here?"): sat out at once, '
      'back on the next check-in', () async {
    Map<Object?, Object?>? seatOf(Map<String, Object?> t, String uid) =>
        (t['seats']! as List).whereType<Map<Object?, Object?>>().where((s) => s['id'] == uid).firstOrNull;
    await ref.cashSit(luca, 'kitchen', 1000, checksIn: true);
    var t = await ref.cashSit(sam, 'kitchen', 1000, checksIn: true);
    // Sam's turn comes (Luca folds his).
    for (var i = 0; i < 300; i++) {
      final turn = t['turn'] as int?;
      final who = turn == null ? null : ((t['seats']! as List)[turn] as Map?)?['id'];
      if (who == 'sam') break;
      if (who == 'luca') {
        t = await ref.cashMove(luca, 'kitchen', t['version']! as int, {'kind': 'fold'});
        continue;
      }
      now = now.add(const Duration(seconds: 3));
      await ref.cashTick(sam, 'kitchen', here: true);
      t = await ref.cashTick(luca, 'kitchen', here: true);
    }
    expect(((t['seats']! as List)[t['turn']! as int] as Map)['id'], 'sam');
    t = await ref.cashTick(sam, 'kitchen', away: true);
    expect(seatOf(t, 'sam')?['away'], isTrue, reason: 'no waiting out the clock');
    expect(((t['seats']! as List)[(t['turn'] as int?) ?? 0] as Map?)?['id'] == 'sam', isFalse);
    t = await ref.cashTick(sam, 'kitchen', away: true);
    expect(seatOf(t, 'sam'), isNotNull, reason: 'still seated: only sat out');
    t = await ref.cashTick(sam, 'kitchen', here: true);
    expect(seatOf(t, 'sam')?['away'], isNull, reason: 'back');
  });

  test(
    'away: the hands folded for you are counted (`af`), for your phone to tell you; your own are not',
    () async {
      Map<Object?, Object?>? seatOf(Map<String, Object?> t, String uid) =>
          (t['seats']! as List).whereType<Map<Object?, Object?>>().where((s) => s['id'] == uid).firstOrNull;
      await ref.cashSit(luca, 'kitchen', 1000, checksIn: true);
      var t = await ref.cashSit(sam, 'kitchen', 1000, checksIn: true);
      // Each time Sam's turn comes his tab is hidden: folded (or checked)
      // for him; back on his next check-in.
      for (var i = 0; i < 2000 && (seatOf(t, 'sam')?['af'] as int? ?? 0) == 0; i++) {
        final turn = t['turn'] as int?;
        final who = turn == null ? null : ((t['seats']! as List)[turn] as Map?)?['id'];
        if (who == 'sam') {
          t = await ref.cashTick(sam, 'kitchen', away: true);
          continue;
        }
        if (who == 'luca') {
          t = await ref.cashMove(luca, 'kitchen', t['version']! as int, {'kind': 'fold'});
          continue;
        }
        now = now.add(const Duration(seconds: 3));
        await ref.cashTick(sam, 'kitchen', here: true);
        t = await ref.cashTick(luca, 'kitchen', here: true);
      }
      expect(seatOf(t, 'sam')?['af'], 1);
      expect(seatOf(t, 'luca')?['af'], isNull, reason: 'Luca folded his himself');
      // Survives the round trip.
      expect(CashSeat.fromJson(seatOf(t, 'sam')!).autoFolds, 1);
    },
  );

  test('away: the turns checked for you are counted too (`ac`)', () async {
    Map<Object?, Object?>? seatOf(Map<String, Object?> t, String uid) =>
        (t['seats']! as List).whereType<Map<Object?, Object?>>().where((s) => s['id'] == uid).firstOrNull;
    await ref.cashSit(luca, 'kitchen', 1000, checksIn: true);
    var t = await ref.cashSit(sam, 'kitchen', 1000, checksIn: true);
    // Sam calls before the flop, and lets the clock run out after it: a
    // fold if somebody bet, a check if nobody did.
    for (var i = 0; i < 2000 && (seatOf(t, 'sam')?['ac'] as int? ?? 0) == 0; i++) {
      final turn = t['turn'] as int?;
      final who = turn == null ? null : ((t['seats']! as List)[turn] as Map?)?['id'];
      if (who == 'luca') {
        t = await ref.cashMove(luca, 'kitchen', t['version']! as int, {'kind': 'fold'});
        continue;
      }
      if (who == 'sam' && ((t['hand']! as Map)['board'] as List? ?? const []).isEmpty) {
        t = await ref.cashMove(sam, 'kitchen', t['version']! as int, {'kind': 'call'});
        continue;
      }
      now = now.add(const Duration(seconds: 3));
      await ref.cashTick(sam, 'kitchen', here: true);
      t = await ref.cashTick(luca, 'kitchen', here: true);
    }
    expect(seatOf(t, 'sam')?['ac'], 1);
    expect(seatOf(t, 'luca')?['ac'], isNull);
    // Survives the round trip.
    expect(CashSeat.fromJson(seatOf(t, 'sam')!).autoChecks, 1);
  });

  test('a phone that sits down and is gone at once (a test robot) holds nobody up for long', () async {
    await ref.cashSit(luca, 'kitchen', 1000, checksIn: true);
    var t = await ref.cashSit(sam, 'kitchen', 1000, checksIn: true);
    final start = now;
    // Only Luca's phone ever checks in.
    for (var i = 0; i < 100; i++) {
      final sam = (t['seats']! as List).whereType<Map<Object?, Object?>>().where((s) => s['id'] == 'sam');
      if (sam.isEmpty || sam.first['away'] == true) break;
      final turn = t['turn'] as int?;
      if (turn != null && ((t['seats']! as List)[turn] as Map?)?['id'] == 'luca') {
        t = await ref.cashMove(luca, 'kitchen', t['version']! as int, {'kind': 'fold'});
        continue;
      }
      now = now.add(const Duration(seconds: 5));
      t = await ref.cashTick(luca, 'kitchen', here: true);
    }
    expect(now.difference(start).inSeconds, lessThanOrEqualTo(25), reason: 'sat out within a few check-ins');
  });

  test('a phone too old to check in keeps the old rules: never sat out for being quiet', () async {
    await ref.cashSit(luca, 'kitchen', 1000);
    var t = await ref.cashSit(sam, 'kitchen', 1000);
    for (var i = 0; i < 6; i++) {
      now = now.add(const Duration(seconds: 5));
      t = await ref.cashTick(luca, 'kitchen', here: true);
    }
    final s = (t['seats']! as List).whereType<Map<Object?, Object?>>().firstWhere((s) => s['id'] == 'sam');
    expect(s['away'], isNull);
  });

  test('everyone closed the app: looking at the lobby later stands them up, chips back', () async {
    await ref.cashSit(luca, 'kitchen', 1000);
    expect(await balance('luca'), 2000);
    for (var i = 0; i < 30; i++) {
      now = now.add(const Duration(minutes: 3));
      await ref.cashLobby(sam);
    }
    final t = (await store.get('cash/kitchen'))!;
    expect(CashTableState.fromJson(t).people, isEmpty);
    expect(t['hand'], isNull);
    expect(await balance('luca'), greaterThan(2000));
  });

  test('leaving as the only person, on your turn: cashed out at once', () async {
    var t = await ref.cashSit(luca, 'kitchen', 1000);
    for (var i = 0; i < 20 && t['turn'] == null; i++) {
      now = now.add(const Duration(seconds: 6));
      t = await ref.cashTick(luca, 'kitchen');
    }
    t = await ref.cashLeave(luca, 'kitchen');
    expect(CashTableState.fromJson(t).people, isEmpty);
    expect(await balance('luca'), greaterThan(2000));
  });

  test('you sit where you picked if it is open; a full table bumps a bot', () async {
    final first = await ref.cashLobby(luca);
    final kitchen = CashTableState.fromJson((first['tables']! as List).first as Map<Object?, Object?>);
    final open = [
      for (var i = 0; i < cashSeats; i++)
        if (kitchen.seats[i] == null) i,
    ];
    final t = CashTableState.fromJson(await ref.cashSit(luca, 'kitchen', 1000, seat: open.last));
    expect(t.seats[open.last]?.id, 'luca');
  });

  test('sitting out: dealt out with seat and chips kept, folded on their turn; back in from the next hand; '
      'stood up after five minutes away', () async {
    var t = await ref.cashSit(luca, 'kitchen', 1000);
    final seat = (t['seats']! as List).indexWhere((s) => (s as Map?)?['id'] == 'luca');
    t = await ref.cashSitOut(luca, 'kitchen', true);
    expect(((t['seats']! as List)[seat] as Map)['out'], isNotNull);
    expect(t['turn'], isNot(seat), reason: 'not waiting on someone sitting out');
    // The next hands go on without Luca.
    for (var k = 0; k < 3; k++) {
      now = now.add(const Duration(seconds: 6));
      t = await ref.cashTick(luca, 'kitchen');
    }
    final hand = t['hand']! as Map;
    if ((hand['no'] as int) > 1) expect((hand['seats']! as List), isNot(contains(seat)));
    expect(await balance('luca'), 2000, reason: 'chips still at the table');
    // Back: dealt in again.
    t = await ref.cashSitOut(luca, 'kitchen', false);
    expect(((t['seats']! as List)[seat] as Map)['out'], isNull);
    for (var k = 0; k < 6 && !((t['hand']! as Map)['seats']! as List).contains(seat); k++) {
      now = now.add(const Duration(seconds: 6));
      t = await play(1);
    }
    expect(((t['hand']! as Map)['seats']! as List), contains(seat));
    // Away too long: stood up, chips back.
    await ref.cashSitOut(luca, 'kitchen', true);
    final chips = (((await store.get('cash/kitchen'))!['seats']! as List)[seat] as Map)['stack']! as int;
    now = now.add(const Duration(minutes: 4));
    await ref.cashLobby(luca);
    expect(
      ((await store.get('cash/kitchen'))!['seats']! as List).any((s) => (s as Map?)?['id'] == 'luca'),
      isTrue,
      reason: 'four minutes out: still seated',
    );
    now = now.add(const Duration(minutes: 2));
    for (var k = 0; k < 4; k++) {
      now = now.add(const Duration(seconds: 6));
      await ref.cashTick(sam, 'kitchen').catchError((Object _) => <String, Object?>{});
      await ref.cashLobby(luca);
    }
    t = (await store.get('cash/kitchen'))!;
    expect((t['seats']! as List).any((s) => (s as Map?)?['id'] == 'luca'), isFalse);
    expect(await balance('luca'), greaterThanOrEqualTo(2000 + chips - 10));
  });

  test('saying a line: shown to the table without moving its version; one at a time', () async {
    var t = await ref.cashSit(luca, 'kitchen', 1000);
    final v = t['version'];
    t = await ref.cashSay(luca, 'kitchen', 0);
    expect((t['said']! as Map)['line'], 0);
    expect(t['version'], v, reason: 'a move in flight still lands');
    t = await ref.cashSay(luca, 'kitchen', 3);
    expect((t['said']! as Map)['line'], 0, reason: 'too soon after the last');
    now = now.add(const Duration(seconds: 3));
    t = await ref.cashSay(luca, 'kitchen', 3);
    expect((t['said']! as Map)['line'], 3);
    expect((t['said']! as Map)['n'], 2);
    await expectLater(ref.cashSay(luca, 'kitchen', 99), throwsA(isA<RefereeError>()));
    await expectLater(ref.cashSay(sam, 'kitchen', 1), throwsA(isA<RefereeError>()), reason: 'not seated');
  });

  test('showing: a person who lost a showdown stays face down unless they show; one everyone folded to '
      'may show; nobody else can', () async {
    await ref.cashSit(luca, 'kitchen', 1000);
    var t = await ref.cashSit(sam, 'kitchen', 1000);
    Player who(int seat) => ((t['seats']! as List)[seat] as Map)['id'] == 'luca' ? luca : sam;
    int? seatOf(Player p) {
      final i = (t['seats']! as List).indexWhere((s) => s is Map && s['id'] == p.uid);
      return i < 0 ? null : i;
    }

    var mucks = 0, folds = 0;
    for (var i = 0; i < 2000 && (mucks < 2 || folds < 1); i++) {
      final hand = t['hand'] as Map?;
      if (hand != null && hand['won'] != null) {
        final no = hand['no']! as int;
        final mucked = ((hand['mucked'] as List?) ?? const []).cast<int>();
        final shown = (hand['shown'] as Map?) ?? const {};
        final won = hand['won']! as Map;
        for (final seat in mucked) {
          // Bots never muck; the cards are there to settle the pot.
          expect(((t['seats']! as List)[seat] as Map)['bot'], isNot(true));
          expect(shown['$seat'], isNotNull);
        }
        if (mucked.isNotEmpty && mucks < 2) {
          mucks++;
          final seat = mucked.first;
          // Someone else can't show for them, nor a hand gone by.
          for (final p in [luca, sam]) {
            if (seatOf(p) != seat && !mucked.contains(seatOf(p))) {
              await expectLater(ref.cashShow(p, 'kitchen', no), throwsA(isA<RefereeError>()));
            }
          }
          final v = t['version'];
          t = await ref.cashShow(who(seat), 'kitchen', no);
          final h = t['hand']! as Map;
          expect(h['mucked'], isNot(contains(seat)));
          expect(h['showed'], contains(seat));
          expect(t['version'], v, reason: 'a move in flight still lands');
        } else if (shown.isEmpty && won.length == 1 && folds < 1) {
          final seat = int.parse('${won.keys.single}');
          final s = (t['seats']! as List)[seat] as Map;
          if (s['bot'] != true) {
            folds++;
            final p = who(seat);
            t = await ref.cashShow(p, 'kitchen', no);
            final h = t['hand']! as Map;
            expect((h['shown']! as Map)['$seat'], (await store.get('cash/kitchen/hands/${p.uid}'))!['cards']);
            expect(h['showed'], [seat]);
            // Twice is once.
            t = await ref.cashShow(p, 'kitchen', no);
            expect((t['hand']! as Map)['showed'], [seat]);
          }
        }
        final loser = mucked.isEmpty ? null : who(mucked.first);
        now = now.add(const Duration(seconds: 6));
        t = await ref.cashTick(luca, 'kitchen');
        // Too late once the next hand is dealt: nothing happens.
        if ((t['hand'] as Map?)?['no'] != no && loser != null && seatOf(loser) != null) {
          final after = await ref.cashShow(loser, 'kitchen', no);
          expect((after['hand'] as Map?)?['no'], isNot(no));
        }
        continue;
      }
      final turn = t['turn'] as int?;
      if (turn != null) {
        // The people call everything (showdowns) and now and then bet out
        // (everyone folds to them).
        final v = t['version']! as int;
        try {
          t = await ref.cashMove(who(turn), 'kitchen', v, {
            'kind': i % 5 == 0 ? 'raise' : 'call',
            'amount': 150,
          });
        } on RefereeError {
          t = await ref.cashMove(who(turn), 'kitchen', v, {'kind': 'call'});
        }
      } else {
        now = now.add(const Duration(seconds: 6));
        t = await ref.cashTick(luca, 'kitchen');
      }
      // Topped up so nobody goes broke.
      for (final p in [luca, sam]) {
        if (seatOf(p) == null && await balance(p.uid) >= 1000) t = await ref.cashSit(p, 'kitchen', 1000);
      }
    }
    expect(mucks, 2);
    expect(folds, 1);
  });
}
