import 'dart:async';
import 'dart:math';

import 'package:duel/core/online/bj_service.dart';
import 'package:duel/core/online/reconnecting.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/games/blackjack/ui/bj_controller.dart';
import 'package:duel/games/poker/ui/tourney_party.dart';
import 'package:duel_engine/blackjack/blackjack.dart';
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
    await sim.wait(6000);
    expect(find.byKey(const Key('waiting on')), findsNothing, reason: 'not for an ordinary pause');
    await sim.wait(6000);
    expect(find.byKey(const Key('waiting on')), findsOneWidget);
    expect(find.textContaining('Waiting for ${other.uid}…'), findsOneWidget);
    final secs = int.parse((tester.widget(find.textContaining('Waiting for')) as Text).data!.split(' ').last);
    expect(secs, inInclusiveRange(28, 36));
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
    for (final c in tables) {
      c.dispose();
    }
    await sim.dispose();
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
