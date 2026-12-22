import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/doing.dart';
import 'package:duel/core/online/join_link.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/away.dart';
import 'package:flutter_test/flutter_test.dart';

import 'stall_harness.dart';

/// The referee is awake before the first move: Cloud Run starts an
/// instance on the first request after a quiet spell (six seconds here),
/// so the app sends one that asks nothing (`GET /health`) as soon as going
/// online is likely, and now and then while a party or table is in front.
/// Measured on the stall harness's line; `--dart-define=STALL_REPORT=true`
/// prints the times (docs/dev/online.md, "The referee awake before the
/// first move").
void main() {
  const say = bool.fromEnvironment('STALL_REPORT');
  void report(String s) {
    // ignore: avoid_print
    if (say) print(s);
  }

  tearDown(() {
    Away.set(false);
    Doing.notifier.value = DoingNow.home;
    JoinLink.pending.value = null;
  });

  Sim line(WidgetTester tester) => Sim(tester)
    ..srv.lagAll = const Duration(milliseconds: 400)
    ..srv.listenLagAll = const Duration(milliseconds: 300)
    ..srv.cold = const Duration(seconds: 6)
    ..srv.sleepAfter = const Duration(minutes: 15);

  /// Two friends in a party, the apps left open on home for twenty
  /// minutes (the referee has nodded off). The host opens the party
  /// screen, looks for [looks] ms, starts Crazy Eights; whoever's first
  /// plays 0.8 s into their turn. Answers the ms from opening the party
  /// screen to that first move being the referee's.
  Future<int> firstMove(WidgetTester tester, {required bool pings, int looks = 3000}) async {
    final sim = line(tester);
    sim.srv.noPings = !pings;
    await sim.party(['luca', 'sam']);
    await sim.wait(20 * 60 * 1000, step: 1000);
    final at = sim.ms;
    Doing.notifier.value = const DoingNow('party');
    await sim.wait(looks);
    await sim.start('crazy8');
    for (var t = 0; t < 60000 && (sim.serverMatch!['version']! as int) < 2; t += 50) {
      await sim.wait(50);
    }
    final took = sim.ms - at;
    Doing.notifier.value = DoingNow.home;
    await sim.dispose();
    return took;
  }

  testWidgets('opening the party wakes the referee: the first move lands sooner by the time spent looking', (
    tester,
  ) async {
    final before = await firstMove(tester, pings: false);
    final after = await firstMove(tester, pings: true);
    final unhurried = await firstMove(tester, pings: true, looks: 8000);
    final unhurriedBefore = await firstMove(tester, pings: false, looks: 8000);
    report(
      'A 6 s wake, 0.8 s calls: party screen opened -> first move landed\n'
      '  Start tapped after 3 s: $before ms without the ping, $after ms with it\n'
      '  Start tapped after 8 s: $unhurriedBefore ms without, $unhurried ms with (the wake is over before the tap)',
    );
    // The wake ran while the host was looking at the party: those three
    // seconds come off (the rest of the six still shows).
    expect(before - after, inInclusiveRange(2800, 3300));
    // Looked for longer than the wake takes: none of it is waited for.
    expect(unhurriedBefore - unhurried, inInclusiveRange(5800, 6500));
  });

  testWidgets('a party in front stays awake between hellos; pings stop in the background', (tester) async {
    Future<({int start, int pings})> idle({required bool pings}) async {
      final sim = line(tester);
      sim.srv.noPings = !pings;
      await sim.party(['luca', 'sam']);
      Doing.notifier.value = const DoingNow('party');
      // (Social's two-minute heartbeat calls keepWarm; it's that timer.)
      final beat = Timer.periodic(const Duration(minutes: 2), (_) {
        for (final p in sim.phones.values) {
          p.party.keepWarm();
        }
      });
      final from = sim.srv.pings.length;
      await sim.wait(40 * 60 * 1000, step: 1000);
      final sent = sim.srv.pings.length - from;
      final at = sim.ms;
      final host = sim.phones.values.first;
      expect(await sim.run(() => host.party.start('crazy8')), isNull);
      final took = sim.ms - at;
      beat.cancel();
      Doing.notifier.value = DoingNow.home;
      await sim.dispose();
      return (start: took, pings: sent);
    }

    final before = await idle(pings: false);
    final after = await idle(pings: true);
    report(
      'A party screen in front for 40 min, then Start: ${before.start} ms without pings, '
      '${after.start} ms with (${after.pings} pings from two phones)',
    );
    expect(before.start, greaterThan(6000), reason: 'asleep: the start waited for the wake');
    expect(after.start, lessThan(1000), reason: 'awake');
    // One every six minutes a phone at most (the heartbeat after five
    // quiet minutes), and never one that keeps an awake referee company.
    expect(after.pings, inInclusiveRange(8, 16));
  });

  testWidgets(
    'when it pings: on opening, back in front, a link; never in the background, never a new player, '
    'never while the referee is answering anyway',
    (tester) async {
      final sim = line(tester);
      final luca = sim.phone('luca');
      await sim.wait(1000);
      expect(sim.srv.pings, hasLength(1), reason: 'the app opened');
      // Just answered: no more for a while, whatever opens.
      Doing.notifier.value = const DoingNow('party');
      luca.party.keepWarm();
      await sim.wait(1000);
      expect(sim.srv.pings, hasLength(1));
      // A real call counts as the referee being awake.
      await sim.wait(4 * 60 * 1000, step: 1000);
      expect(await sim.run(() => luca.party.create()), isNull);
      await sim.wait(4 * 60 * 1000, step: 1000);
      luca.party.keepWarm();
      await sim.wait(1000);
      expect(sim.srv.pings, hasLength(1), reason: 'heard from four minutes ago');
      // In the background: nothing, however long. Back: at once.
      Away.set(true);
      await sim.wait(30 * 60 * 1000, step: 1000);
      luca.party.keepWarm();
      await sim.wait(1000);
      expect(sim.srv.pings, hasLength(1));
      Away.set(false);
      await sim.wait(100);
      expect(sim.srv.pings.length, greaterThanOrEqualTo(1));
      await sim.wait(8000);
      final back = sim.srv.pings.length;
      expect(back, 2, reason: 'back in front');
      // Someone still on the welcome screen: never, until a link they tapped.
      final fresh = PartyService(sim.srv.player('new'), account: Account(), clock: sim.now);
      await sim.wait(1000);
      Doing.notifier.value = DoingNow.home;
      Doing.notifier.value = const DoingNow('party');
      fresh.keepWarm();
      await sim.wait(1000);
      expect(sim.srv.pings.where((p) => p.uid == 'new'), isEmpty);
      // (Its sign-in asked for its wallet a moment ago: the referee is
      // awake for now, link or no link.)
      await sim.wait(6 * 60 * 1000, step: 1000);
      fresh.keepWarm();
      await sim.wait(1000);
      expect(sim.srv.pings.where((p) => p.uid == 'new'), isEmpty);
      JoinLink.pending.value = 'ABC234';
      await sim.wait(1000);
      expect(sim.srv.pings.where((p) => p.uid == 'new'), hasLength(1));
      fresh.dispose();
      await sim.dispose();
    },
  );

  testWidgets('"Waking…" is said only once a wake has taken a second and a half', (tester) async {
    final sim = line(tester);
    final luca = sim.phone('luca');
    // The first ping, 0.8 s there and back: never said.
    final said = <bool>[];
    luca.party.addListener(() => said.add(luca.party.waking));
    await sim.wait(2000);
    expect(said.where((w) => w), isEmpty);
    expect(luca.party.waking, isFalse);
    // Asleep: said from 1.5 s in until it answers.
    await sim.wait(20 * 60 * 1000, step: 1000);
    Doing.notifier.value = const DoingNow('party');
    await sim.wait(1400);
    expect(luca.party.waking, isFalse);
    await sim.wait(200);
    expect(luca.party.waking, isTrue);
    expect(said.last, isTrue, reason: 'screens were told');
    await sim.wait(6000);
    expect(luca.party.waking, isFalse);
    expect(said.last, isFalse);
    await sim.dispose();
  });
}
