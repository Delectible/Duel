import 'dart:async';
import 'dart:math';

import 'package:duel/core/online/bj_service.dart';
import 'package:duel/core/online/cash_service.dart';
import 'package:duel/core/online/reconnecting.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/games/blackjack/ui/bj_controller.dart';
import 'package:duel/games/poker/ui/poker_controller.dart';
import 'package:duel/games/poker/ui/tourney_party.dart';
import 'package:duel_engine/blackjack/blackjack.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'stall_harness.dart';

/// Online games on a slow line never hang: how long each wait takes from
/// "due" to "every phone shows it", with ceilings. The numbers print with
/// `--dart-define=STALL_REPORT=true` (see docs/dev/online.md, "Waits and
/// who moves them along").
void main() {
  const say = bool.fromEnvironment('STALL_REPORT');
  void report(String s) {
    // ignore: avoid_print
    if (say) print(s);
  }

  tearDown(() => Away.set(false));

  // 0.8 s for a call there and back, 0.3 s for a live document: a poor
  // mobile line.
  void slow(Sim sim) => sim.srv
    ..lagAll = const Duration(milliseconds: 400)
    ..listenLagAll = const Duration(milliseconds: 300);

  for (final game in ['crazy8', 'holdem']) {
    testWidgets('$game: a person who never moves is played for when their clock runs out', (tester) async {
      final sim = Sim(tester);
      slow(sim);
      await sim.party(['luca', 'sam'], bots: 1);
      sim.phones['sam']!.plays = false; // walked off with the game open
      await sim.start(game);
      await sim.wait(150000);
      report(sim.report('$game, Sam never moves (0.8 s calls, 0.3 s listeners)'));
      expect(sim.claimsOf(bot: false), greaterThan(0));
      // The clock's grace (1.5 s, for a move sent in its last second), the
      // call, and no more. (Was 7.8 s: each table kept its own clock, begun
      // when it first heard anything at all.)
      expect(sim.worstClaim(bot: false), lessThan(3000));
      expect(sim.worstSpread, lessThan(700));
      await sim.dispose();
    });
  }

  testWidgets('a table rebuilt, or an app reopened, mid-turn keeps the turn\'s clock', (tester) async {
    final sim = Sim(tester);
    slow(sim);
    await sim.party(['luca', 'sam', 'kit']);
    await sim.start('crazy8');
    // Sam and Kit put their phones down (in a pocket: nothing runs);
    // whoever's turn it is, only Luca's phone can move the game on.
    for (final uid in ['sam', 'kit']) {
      sim.phones[uid]!
        ..plays = false
        ..following = false
        ..party.hidden(sim.phones[uid]!);
      sim.phones[uid]!.link?.dispose();
      sim.phones[uid]!.link = null;
    }
    final luca = sim.phones['luca']!..plays = false;
    // 20 s into the first turn Luca's table is rebuilt; 20 s into the next
    // his app is closed and opened again.
    await sim.wait(20000);
    luca.reset();
    for (var t = 0; t < 60000 && sim.claims.isEmpty; t += 50) {
      await sim.wait(50);
    }
    expect(sim.claims, hasLength(1), reason: 'the first turn ran out and was claimed');
    await sim.wait(20000);
    await luca.relaunch();
    luca.plays = false;
    for (var t = 0; t < 60000 && sim.claims.length < 2; t += 50) {
      await sim.wait(50);
    }
    report(sim.report('Crazy Eights: table rebuilt, then app reopened, 20 s into a 45 s turn'));
    expect(sim.claims, hasLength(2));
    // Not 20 s late: the clock didn't start again with the table.
    expect(sim.worstClaim(bot: false), lessThan(4500));
    await sim.dispose();
  });

  testWidgets('Bank!: the bots roll when their wait is up', (tester) async {
    final sim = Sim(tester);
    slow(sim);
    await sim.party(['luca', 'sam'], bots: 2);
    await sim.start('bank', options: const {'rounds': 3});
    final from = sim.ms;
    await sim.wait(120000);
    report(sim.report('Bank! with two bots (0.8 s calls, 0.3 s listeners)'));
    report('  calls: ${sim.callsSince(from)}');
    expect(sim.claimsOf(bot: true), greaterThan(3));
    // Was 3.8 s on top of the wait: a bot's roll was claimed like a
    // person's clock (1.5 s grace, on the next one-second tick).
    expect(sim.worstClaim(bot: true), lessThan(1500));
    expect(sim.worstSpread, lessThan(700));
    await sim.dispose();
  });

  testWidgets('the referee asleep: the game moves once it wakes, once', (tester) async {
    final sim = Sim(tester);
    slow(sim);
    sim.srv.cold = const Duration(seconds: 6);
    await sim.party(['luca', 'sam'], bots: 2);
    await sim.start('bank', options: const {'rounds': 3});
    // The referee goes to sleep just as a bot's roll is being waited for.
    bool botsTurn() {
      final m = sim.serverMatch!;
      return (m['bots']! as List)[m['turn']! as int] != null;
    }

    for (var t = 0; t < 60000 && !botsTurn(); t += 50) {
      await sim.wait(50);
    }
    expect(botsTurn(), isTrue);
    sim.srv.sleep();
    final from = sim.ms;
    final before = sim.serverMatch!['version']! as int;
    for (var t = 0; t < 60000 && sim.serverMatch!['version'] == before; t += 50) {
      await sim.wait(50);
    }
    final woke = sim.ms - from;
    for (final p in sim.phones.values) {
      p.plays = false;
    }
    await sim.wait(1500);
    report('Bank!, the referee asleep (6 s to wake): moved on after $woke ms; calls ${sim.callsSince(from)}');
    // The wait left, the waking, the call: no time-out, no second round of
    // asking first.
    expect(woke, lessThan(10000));
    // Every call that raced the start is answered; the step is taken once
    // (the others are told there's still time and fetch the table).
    for (final p in sim.phones.values) {
      expect(p.party.match!['version'], sim.serverMatch!['version'], reason: '${p.uid} is in step');
      expect(p.party.trouble, isFalse);
    }
    await sim.dispose();
  });

  testWidgets('a phone whose listener has died still follows the game', (tester) async {
    final sim = Sim(tester);
    slow(sim);
    await sim.party(['luca', 'sam']);
    await sim.start('crazy8');
    sim.phones['sam']!.thinks = (2000, 25000);
    sim.phones['luca']!.think = 1500;
    await sim.wait(3000);
    sim.srv.stalled.add('luca');
    final from = sim.ms;
    sim.spreads.clear();
    await sim.wait(120000);
    report(sim.report('Crazy Eights, Luca\'s listener dead (Sam takes 2-25 s a turn)'));
    report('  calls: ${sim.callsSince(from)}');
    expect(sim.phones['luca']!.party.listenerDead, isTrue);
    // Was 16.8 s: the fetches thinned out to one every 20 s while quiet.
    // The first move missed can still take [PartyService.quietMost]; after
    // that the game is fetched every 2.5 s.
    expect(sim.worstSpread, lessThan(5000));
    // And when the listener comes back, the fetching stops.
    sim.srv.stalled.clear();
    await sim.wait(40000);
    expect(sim.phones['luca']!.party.listenerDead, isFalse);
    final calm = sim.ms;
    await sim.wait(60000);
    report('  alive again, a minute: ${sim.callsSince(calm)}');
    await sim.dispose();
  });

  testWidgets('a long wait on someone else says whose, and counts it down', (tester) async {
    final sim = Sim(tester);
    await sim.party(['luca', 'sam']);
    await sim.start('crazy8');
    for (final p in sim.phones.values) {
      p.plays = false;
    }
    final m = sim.serverMatch!;
    final waiting = sim.phones.values.firstWhere((p) => p.party.seat != m['turn']);
    final other = sim.phones.values.firstWhere((p) => p.party.seat == m['turn']);
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(children: [WaitingOn(party: waiting.party)]),
      ),
    );
    await sim.wait(3000);
    expect(find.byKey(const Key('waiting on')), findsNothing, reason: 'not for an ordinary pause');
    await sim.wait(4000);
    expect(find.byKey(const Key('waiting on')), findsOneWidget);
    expect(find.textContaining('Waiting for ${other.uid}…'), findsOneWidget);
    final secs = int.parse((tester.widget(find.textContaining('Waiting for')) as Text).data!.split(' ').last);
    expect(secs, inInclusiveRange(33, 41));
    final words = tester.widget<RichText>(
      find.descendant(of: find.byKey(const Key('waiting on')), matching: find.byType(RichText)).last,
    );
    expect(words.text.style?.decoration, TextDecoration.none, reason: 'no yellow underline');
    // The one whose turn it is isn't told to wait for themselves.
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(children: [WaitingOn(party: other.party)]),
      ),
    );
    await sim.wait(2000);
    expect(find.byKey(const Key('waiting on')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await sim.dispose();
  });

  testWidgets('a shared blackjack table: each step happens when it is due', (tester) async {
    final sim = Sim(tester);
    sim.srv
      ..lagAll = const Duration(milliseconds: 400)
      ..listenLagAll = const Duration(milliseconds: 300);
    final tables = <OnlineBjController>[];
    for (final uid in ['luca', 'sam']) {
      final p = sim.phone(uid);
      p.party.account.bonus('test', 5000);
      await sim.wait(1500);
      final service = BjService(p.party);
      final doc = await sim.run(() => service.sit('main'));
      tables.add(OnlineBjController(service: service, doc: doc, account: p.party.account));
    }
    // Luca bets and plays at once; Sam bets, then lets every turn run out.
    final players = Timer.periodic(const Duration(milliseconds: 200), (_) {
      for (final (i, c) in tables.indexed) {
        if (c.canDeal) c.deal();
        if (c.canInsure) c.insure(false);
        if (i == 0 && c.yourTurn) c.act(c.round!.current.total < 12 ? BjMove.hit : BjMove.stand);
      }
    });
    // When each step came due at the referee, and when it took it.
    final late = <String, List<int>>{};
    int? dueAt;
    String? dueWhat;
    Object? dueKey;
    final from = sim.ms;
    for (var t = 0; t < 180000; t += 50) {
      await sim.wait(50);
      final d = sim.srv.store.docs['bj/main']!;
      final key = '${d['phase']}|${d['no']}|${d['turnAt']}|${d['endedAt']}';
      if (key != dueKey) {
        if (dueAt != null && sim.ms >= dueAt) (late[dueWhat!] ??= []).add(sim.ms - dueAt);
        dueKey = key;
        final deadline = d['deadline'] as int?;
        dueWhat = '${d['phase']}';
        dueAt = d['phase'] == 'done' ? (d['endedAt']! as int) + 4000 : deadline;
      }
    }
    players.cancel();
    report('Blackjack table, two people (0.8 s calls, 0.3 s listeners): due -> the referee took the step');
    for (final e in late.entries) {
      report('  ${e.key}: worst ${e.value.reduce(max)} ms of ${e.value.length}');
    }
    report('  calls: ${sim.callsSince(from)}');
    // Was 2.7 s (up to 3 s by design): steps waited for the next check-in.
    expect(late['done']!.reduce(max), lessThan(1500));
    expect(late['playing']!.reduce(max), lessThan(1500));
    // Was 131 ticks: each phone asked every 3 s whatever was going on. Now
    // every 20 s, and when something's due.
    expect(sim.callsSince(from)['tick'] ?? 0, lessThan(70));
    for (final c in tables) {
      c.dispose();
    }
    await sim.dispose();
  });

  // --- Checking in less often (20 s, not 5 or 3): nothing waits longer -------

  /// Two phones at the kitchen cash table, folding when it's them. What
  /// [then] does with them, for [ms]; answers how late each step was taken
  /// (ms after it fell due, by what was due) and the calls made.
  Future<
    ({
      Map<String, List<int>> late,
      Map<String, int> calls,
      List<Map<Object?, Object?>?> seats,
      List<int> showUps,
    })
  >
  cashTable(
    WidgetTester tester, {
    int ms = 180000,
    void Function(Sim sim, List<OnlineCashController> tables)? then,
    int think = 0,
    bool older = false,
  }) async {
    final sim = Sim(tester);
    sim.srv
      ..older = older
      ..lagAll = const Duration(milliseconds: 400)
      ..listenLagAll = const Duration(milliseconds: 300);
    final tables = <OnlineCashController>[];
    for (final uid in ['luca', 'sam']) {
      final p = sim.phone(uid);
      p.party.account.bonus('test', 5000);
      await sim.wait(1500);
      final service = CashService(p.party);
      final doc = await sim.run(() => service.sit(CashStake.kitchen, 1000));
      tables.add(
        OnlineCashController.forTable(service, doc, you: p.party.account.persona, pace: 0.05, clock: sim.now)
          ..start(),
      );
    }
    final players = Timer.periodic(const Duration(milliseconds: 200), (_) {
      for (final c in tables) {
        // (Folding after [think] ms of looking at the cards.)
        if (c.yourTurn && 30000 - (c.turnSecondsLeft ?? 30) * 1000 >= think) c.act(const Move.fold());
        if (c.waitingForYou) c.nextHand();
      }
    });
    await sim.wait(20000);
    then?.call(sim, tables);
    final late = <String, List<int>>{};
    final showUps = <int>[];
    String? turnOf;
    var turnFrom = 0;
    int? dueAt;
    String? dueWhat;
    Object? dueKey;
    final from = sim.ms;
    for (var t = 0; t < ms; t += 50) {
      await sim.wait(50);
      final d = sim.srv.store.docs['cash/kitchen']!;
      final key = '${d['turnAt']}|${d['endedAt']}|${(d['hand'] as Map?)?['no']}';
      if (key != dueKey) {
        // A person's turn that lasted ten seconds or more: when their
        // phone first said it was there.
        if (turnOf != null && sim.ms - turnFrom >= 10000) {
          final first = sim.srv.calls
              .where((c) => c.uid == turnOf && c.path.endsWith('/tick'))
              .map((c) => c.at.millisecondsSinceEpoch)
              .where((at) => at >= turnFrom)
              .firstOrNull;
          showUps.add((first ?? sim.ms) - turnFrom);
        }
        final turn = d['turn'];
        final seat = turn is int && d['deadline'] != null ? (d['seats']! as List)[turn] : null;
        final id = seat is Map ? seat['id'] : null;
        turnOf = id is String && !id.startsWith('bot:') ? id : null;
        turnFrom = sim.ms;
        if (dueAt != null && sim.ms >= dueAt) (late[dueWhat!] ??= []).add(sim.ms - dueAt);
        dueKey = key;
        final deadline = d['deadline'] as int?;
        dueWhat = deadline != null ? 'turn' : 'next hand';
        dueAt = deadline ?? (d['endedAt'] is int ? (d['endedAt']! as int) + 2000 : null);
      }
    }
    players.cancel();
    final calls = sim.callsSince(from);
    final seats = [
      for (final uid in ['luca', 'sam'])
        (sim.srv.store.docs['cash/kitchen']!['seats']! as List)
            .whereType<Map<Object?, Object?>>()
            .where((x) => x['id'] == uid)
            .firstOrNull,
    ];
    for (final c in tables) {
      c.dispose();
    }
    await sim.dispose();
    return (late: late, calls: calls, seats: seats, showUps: showUps);
  }

  testWidgets('a shared cash table: hands follow on time, on a fraction of the calls', (tester) async {
    final r = await cashTable(tester);
    report('Cash table, two people, 3 min (0.8 s calls, 0.3 s listeners): due -> the referee took the step');
    for (final e in r.late.entries) {
      report('  ${e.key}: worst ${e.value.reduce(max)} ms of ${e.value.length}');
    }
    report('  calls: ${r.calls}');
    expect(r.late['next hand']!.length, greaterThan(5));
    // Each phone shows the hand out before it asks for the next (as ever).
    expect(r.late['next hand']!.reduce(max), lessThan(6000));
    // Nobody was sat out for checking in less often.
    for (final s in r.seats) {
      expect(s?['away'], isNot(true));
      expect(s?['out'], isNull);
    }
    // Was 74: both phones asked for each next hand. Now one does (the other
    // a second later, if the table hasn't moved).
    expect(r.calls['tick'] ?? 0, lessThan(60));
    // People who look at their cards for six seconds first (hands a table
    // really plays): was 77 (a check-in every 5 s from each phone,
    // whatever was going on); now one every 20 s, and a call when
    // something's due.
    final slow = await cashTable(tester, think: 6000);
    report(
      '  thinking 6 s: next hand worst ${slow.late['next hand']!.reduce(max)} ms of '
      '${slow.late['next hand']!.length}, calls ${slow.calls}',
    );
    expect(slow.late['next hand']!.reduce(max), lessThan(6000));
    for (final s in slow.seats) {
      expect(s?['away'], isNot(true));
    }
    expect(slow.calls['tick'] ?? 0, lessThan(60));
    // A referee that doesn't say it understands `beat` (an older one): the
    // old way, every 5 s.
    final old = await cashTable(tester, think: 6000, older: true);
    report('  thinking 6 s, an older referee: calls ${old.calls}');
    expect(old.calls['tick'] ?? 0, greaterThan(60));
    for (final s in old.seats) {
      expect(s?['away'], isNot(true));
    }
  });

  testWidgets('a shared cash table: a phone that dies is played for 15 s into its turn, and sat out', (
    tester,
  ) async {
    final r = await cashTable(
      tester,
      ms: 120000,
      // Sam's phone is gone (battery): nothing more from it.
      then: (sim, tables) => tables.removeAt(1).dispose(),
    );
    report(
      'Cash table, Sam\'s phone dies: ${r.late.map((k, v) => MapEntry(k, v.reduce(max)))}, calls ${r.calls}',
    );
    expect(r.seats[1]?['away'], isTrue, reason: 'sat out');
    expect(r.seats[0]?['away'], isNot(true));
    // No turn waited out its whole 30 s clock (so none is "late" at all).
    expect(r.late['turn'] ?? const [], isEmpty);
  });

  testWidgets('a shared cash table: taking 24 s over every turn is fine (the phone says it is still here)', (
    tester,
  ) async {
    final r = await cashTable(tester, think: 24000, ms: 600000);
    report(
      'Cash table, thinking 24 s, 10 min: ${r.late.map((k, v) => MapEntry(k, v.reduce(max)))}, calls ${r.calls}',
    );
    for (final s in r.seats) {
      expect(s?['away'], isNot(true));
      expect(s?['out'], isNull);
    }
    expect(r.calls['move'] ?? 0, greaterThan(4), reason: 'they played their turns themselves');
    // Five seconds into its turn each phone says it's there (the referee
    // gives it fifteen), not whenever its next check-in falls.
    report('  showed up after: ${r.showUps}');
    expect(r.showUps.length, greaterThan(4));
    expect(r.showUps.reduce(max), lessThan(8000));
  });

  testWidgets('a shared cash table, a deaf listener: back to asking every 5 s, never sat out', (
    tester,
  ) async {
    final r = await cashTable(tester, then: (sim, _) => sim.srv.stalled.add('luca'));
    report(
      'Cash table, Luca\'s listener deaf: ${r.late.map((k, v) => MapEntry(k, v.reduce(max)))}, calls ${r.calls}',
    );
    // (Luca's cards used to come by a listener only, so his turns ran
    // out; now a deaf phone's ticks bring them: `instant_test`. The table
    // goes on on time, and nobody's clock runs out.)
    expect(r.late['next hand']!.length, greaterThan(5));
    expect(r.late['next hand']!.reduce(max), lessThan(6000));
    expect(r.late['turn'] ?? const [], isEmpty);
  });

  testWidgets('the party tournament: what is due is dealt, played and settled on time', (tester) async {
    final sim = Sim(tester);
    sim.srv
      ..lagAll = const Duration(milliseconds: 400)
      ..listenLagAll = const Duration(milliseconds: 300);
    await sim.party(['luca', 'sam', 'kit']);
    final host = sim.phones['luca']!;
    expect(await sim.run(() => host.party.start('tourney', options: const {'field': 12})), isNull);
    await sim.wait(2000);
    final links = [
      for (final p in sim.phones.values)
        () {
          p.party.showing(p, 'tourney');
          return TourneyLink(p.party, you: const Persona.you());
        }(),
    ];
    final from = sim.ms;
    await sim.wait(120000);
    report(
      sim.report('Party tournament, three people sitting out, nine bots (0.8 s calls, 0.3 s listeners)'),
    );
    report('  calls: ${sim.callsSince(from)}');
    expect(sim.claimsOf(bot: true), greaterThan(5));
    // Was 2.9 s for a table opened a moment after the game began (its
    // clock started when the table opened).
    expect(sim.worstClaim(bot: true), lessThan(1500));
    for (final l in links) {
      l.dispose();
    }
    await sim.dispose();
  });
}
