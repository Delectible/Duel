import 'dart:async';

import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/online/bj_service.dart';
import 'package:duel/core/online/cash_service.dart';
import 'package:duel/core/online/online_link.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/bank/ui/bank_controller.dart';
import 'package:duel/games/blackjack/ui/bj_controller.dart';
import 'package:duel/games/four_in_a_row/ui/online_row.dart';
import 'package:duel/games/goofspiel/ui/gops_controller.dart';
import 'package:duel/games/poker/ui/poker_controller.dart';
import 'package:duel/games/spades/ui/spades_screen.dart';
import 'package:duel_engine/blackjack/blackjack.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'stall_harness.dart';

/// A tap shows at once, whatever the line: on the slow line of the stall
/// harness (0.8 s for a call there and back, 0.3 s for a live document)
/// each surface's own action must change what the screen reads in the
/// same frame (before any time passes), settle on the referee's answer
/// without going back first, and be taken back if the referee says no.
/// The table of surfaces is in docs/dev/online.md ("A tap shows at once").
/// `--dart-define=STALL_REPORT=true` prints the times.
void main() {
  const say = bool.fromEnvironment('STALL_REPORT');
  void report(String s) {
    // ignore: avoid_print
    if (say) print(s);
  }

  tearDown(() => Away.set(false));

  void slow(Sim sim) => sim.srv
    ..lagAll = const Duration(milliseconds: 400)
    ..listenLagAll = const Duration(milliseconds: 300);

  /// [tap] changes what [shows] reads before any time passes.
  void atOnce(String what, void Function() tap, Object? Function() shows) {
    final before = '${shows()}';
    tap();
    final after = '${shows()}';
    expect(after, isNot(before), reason: '$what: the tap shows in the same frame');
    report('  $what: 0 ms  ($before -> $after)');
  }

  testWidgets('party choices (who picks, bots, a vote) show at once and are taken back if refused', (
    tester,
  ) async {
    final sim = Sim(tester);
    slow(sim);
    await sim.party(['luca', 'sam']);
    final luca = sim.phones['luca']!.party, sam = sim.phones['sam']!.party;
    report('Party choices (0.8 s calls, 0.3 s listeners): tap -> shown');

    // Who picks the games.
    var seen = <String>[];
    void note() => seen.add(luca.mode);
    atOnce('who picks', () => unawaited(luca.setMode('vote')), () => luca.mode);
    luca.addListener(note);
    expect(luca.sending('mode'), isTrue);
    await sim.wait(1500);
    luca.removeListener(note);
    expect(luca.mode, 'vote');
    expect(luca.sending('mode'), isFalse);
    expect(seen.toSet(), {'vote'}, reason: 'never back to the old choice on the way');
    expect(sam.mode, 'vote', reason: 'the others hear by their listener');

    // Refused: back as it was, with the referee's words for the screen.
    sim.srv.refuse['luca'] = 'mode';
    String? error;
    atOnce(
      'who picks (to be refused)',
      () => unawaited(luca.setMode('first').then((e) => error = e)),
      () => luca.mode,
    );
    await sim.wait(1500);
    expect(error, isNotNull);
    expect(luca.mode, 'vote', reason: 'taken back');

    // A vote.
    atOnce('a vote', () => unawaited(sam.vote('crazy8')), () => sam.myVote);
    expect(sam.myVote, 'crazy8');
    await sim.wait(1500);
    expect(sam.myVote, 'crazy8');
    expect(luca.votes['sam'], 'crazy8');
    sim.srv.refuse['sam'] = 'vote';
    atOnce('a vote (to be refused)', () => unawaited(sam.vote('gofish')), () => sam.myVote);
    await sim.wait(1500);
    expect(sam.myVote, 'crazy8', reason: 'taken back to the vote that stands');

    // Bots.
    expect(await sim.run(() => luca.setMode('host')), isNull);
    const bot = PartyBot(name: 'Bot0', look: Look.cap, difficulty: Difficulty.easy);
    seen = [];
    void noteBots() => seen.add('${luca.bots.length}');
    atOnce('a bot added', () => unawaited(luca.setBots([bot])), () => luca.bots.length);
    luca.addListener(noteBots);
    await sim.wait(1500);
    luca.removeListener(noteBots);
    expect(luca.bots.single.name, 'Bot0');
    expect(seen.toSet(), {'1'});
    expect(sam.bots.single.name, 'Bot0');
    await sim.dispose();
  });

  testWidgets('Rematch says it was asked at once, and Rematch again if refused', (tester) async {
    final sim = Sim(tester);
    slow(sim);
    await sim.party(['luca', 'sam']);
    await sim.start('connect4');
    // Played to the end (whoever wins).
    for (var t = 0; t < 240000 && sim.serverMatch!['status'] == 'live'; t += 50) {
      await sim.wait(50);
    }
    expect((sim.serverMatch!['result']! as Map)['reason'], anyOf('won', 'draw'));
    await sim.wait(1000);
    final sam = sim.phones['sam']!.party;
    String label() => sam.rematchButton(sam.match).label;
    expect(label(), 'Rematch');
    report('Rematch (0.8 s calls): tap -> shown');
    sim.srv.refuse['sam'] = 'rematch';
    atOnce('rematch (to be refused)', () => sam.rematchButton(sam.match).press!(), label);
    expect(label(), 'Waiting…');
    await sim.wait(1500);
    expect(label(), 'Rematch', reason: 'taken back');
    atOnce('rematch', () => sam.rematchButton(sam.match).press!(), label);
    await sim.wait(1500);
    expect(label(), 'Waiting…');
    expect((sim.serverMatch!['rematch']! as List), contains('sam'));
    await sim.dispose();
  });

  testWidgets('Four in a Row: your disc drops at once, stays through the answer, and comes out if refused', (
    tester,
  ) async {
    final sim = Sim(tester);
    slow(sim);
    await sim.party(['luca', 'sam']);
    await sim.start('connect4');
    for (final p in sim.phones.values) {
      p.plays = false;
    }
    final tables = {
      for (final p in sim.phones.values) p.uid: OnlineRowController(p.party, you: const Persona.you()),
    };
    final mover = tables.entries.firstWhere((e) => e.value.yourTurn);
    final other = tables.entries.firstWhere((e) => e.key != mover.key);
    final c = mover.value;
    int discs(OnlineRowController t) => t.game.moves.length;
    report('Four in a Row (0.8 s calls, 0.3 s listeners): tap -> shown');
    final seen = <int>[];
    void note() => seen.add(discs(c));
    c.addListener(note);
    final at = sim.ms;
    atOnce('your drop', () => c.drop(3), () => discs(c));
    int? otherAt;
    for (var t = 0; t < 3000; t += 50) {
      await sim.wait(50);
      if (otherAt == null && discs(other.value) == 1) otherAt = sim.ms - at;
    }
    c.removeListener(note);
    expect(seen.toSet(), {1}, reason: 'the disc never left the board on the way');
    report('  the other phone shows it after $otherAt ms');
    // The line there (0.4 s) and the live document (0.3 s), and no more.
    expect(otherAt, lessThanOrEqualTo(800));

    // The other's turn now: refused (the table had moved on).
    final c2 = other.value;
    expect(c2.yourTurn, isTrue);
    sim.srv.refuse[other.key] = 'move';
    atOnce('a drop (to be refused)', () => c2.drop(0), () => discs(c2));
    expect(discs(c2), 2);
    await sim.wait(2500);
    expect(discs(c2), 1, reason: 'taken back');
    expect(c2.yourTurn, isTrue);
    for (final t in tables.values) {
      t.dispose();
    }
    await sim.dispose();
  });

  testWidgets('Goofspiel and Bank!: a bid is down at once; a roll (the referee\'s dice) says so at once', (
    tester,
  ) async {
    final sim = Sim(tester);
    slow(sim);
    await sim.party(['luca', 'sam']);
    await sim.start('gops');
    for (final p in sim.phones.values) {
      p.plays = false;
    }
    final luca = sim.phones['luca']!;
    final g = GopsController(bots: 0, difficulty: Difficulty.normal, link: luca.link!, pace: 0.05);
    for (var t = 0; t < 5000 && !g.canBid; t += 50) {
      await sim.wait(50);
    }
    expect(g.canBid, isTrue);
    g.pick(g.game.hands[0].first);
    report('Goofspiel / Bank! (0.8 s calls): tap -> shown');
    atOnce('a bid', g.bid, () => g.yourBid);
    await sim.wait(1500);
    expect(g.yourBid, isNotNull);
    expect(((sim.serverMatch!['state']! as Map)['ready']! as List), isNotEmpty);
    g.dispose();
    await sim.dispose();

    final sim2 = Sim(tester);
    slow(sim2);
    await sim2.party(['luca', 'sam']);
    await sim2.start('bank', options: const {'rounds': 3});
    for (final p in sim2.phones.values) {
      p.plays = false;
    }
    final banks = [
      for (final p in sim2.phones.values)
        BankController(bots: 0, difficulty: Difficulty.normal, rounds: 3, link: p.link!, pace: 0.05),
    ];
    for (var t = 0; t < 5000 && !banks.any((b) => b.yourRoll); t += 50) {
      await sim2.wait(50);
    }
    final b = banks.firstWhere((b) => b.yourRoll);
    atOnce('a roll', b.roll, b.commentary);
    expect(b.commentary(), 'You roll…');
    expect(b.yourRoll, isFalse, reason: 'no second throw while the first is on its way');
    final at = sim2.ms;
    for (var t = 0; t < 5000 && !b.tumbling; t += 50) {
      await sim2.wait(50);
    }
    report('  the dice tumble after ${sim2.ms - at} ms (they are the referee\'s: its answer)');
    expect(sim2.ms - at, lessThanOrEqualTo(900));
    for (final b in banks) {
      b.dispose();
    }
    await sim2.dispose();
  });

  testWidgets('Spades: the partner picked lights up at once', (tester) async {
    final sim = Sim(tester);
    slow(sim);
    await sim.party(['luca', 'sam', 'kit', 'ada']);
    final host = sim.phones['luca']!;
    expect(await sim.run(() => host.party.start('spades')), isNull);
    await sim.wait(1500);
    final m = sim.serverMatch!;
    final picker = sim.phones.values.firstWhere((p) => p.party.seat == m['turn']);
    await tester.pumpWidget(
      MaterialApp(
        home: ListenableBuilder(
          listenable: picker.party,
          builder: (context, _) => picker.party.match?['turn'] == picker.party.seat
              ? PartnerPicker(party: picker.party)
              : const SizedBox(),
        ),
      ),
    );
    expect(find.byKey(const Key('pending')), findsNothing);
    await tester.tap(find.byKey(const Key('partner any')));
    // The very next frame.
    await tester.pump();
    expect(find.byKey(const Key('pending')), findsOneWidget);
    expect(tester.widget<ToonButton>(find.byKey(const Key('partner any'))).onPressed, isNull);
    await sim.wait(1500);
    expect(sim.serverMatch!['turn'], isNot(m['turn']), reason: 'the pick landed');
    await tester.pumpWidget(const SizedBox());
    await sim.dispose();
  });

  testWidgets('a blackjack table: your move shows as sent at once; a bet reads as in', (tester) async {
    final sim = Sim(tester);
    slow(sim);
    final p = sim.phone('luca');
    p.party.account.bonus('test', 5000);
    await sim.wait(1500);
    final service = BjService(p.party);
    final doc = await sim.run(() => service.sit('main'));
    final c = OnlineBjController(service: service, doc: doc, account: p.party.account, pace: 0.05);
    for (var t = 0; t < 20000 && !c.canDeal; t += 50) {
      await sim.wait(50);
    }
    report('Blackjack table (0.8 s calls): tap -> shown');
    atOnce('a bet', c.deal, c.commentary);
    expect(c.canDeal, isFalse);
    for (var t = 0; t < 40000 && !c.yourTurn; t += 50) {
      await sim.wait(50);
      if (c.canInsure) c.insure(false);
      if (c.canDeal) c.deal();
    }
    expect(c.yourTurn, isTrue);
    expect(c.sent, isNull);
    // (Whatever the loop above sent last has been answered.)
    await sim.wait(1000);
    // Refused first: the buttons come back as they were.
    sim.srv.refuse['luca'] = 'move';
    atOnce('a move (to be refused)', () => c.act(BjMove.stand), () => c.sent);
    await sim.wait(2500);
    expect(c.sent, isNull, reason: 'taken back');
    expect(c.yourTurn, isTrue);
    expect(c.moves, contains(BjMove.stand));
    final shown = c.round!.hands.length;
    atOnce('a move', () => c.act(BjMove.stand), () => c.sent);
    expect(c.sent, BjMove.stand);
    expect(c.moves, contains(BjMove.hit), reason: 'the row keeps its buttons (they wait)');
    await sim.wait(2500);
    expect(c.sent, isNull);
    expect(c.yourTurn, isFalse, reason: 'stood');
    expect(c.round!.hands.length, shown);
    c.dispose();
    await sim.dispose();
  });

  /// Two phones at the kitchen cash table.
  Future<(Sim, List<OnlineCashController>)> cash(WidgetTester tester) async {
    final sim = Sim(tester);
    slow(sim);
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
    return (sim, tables);
  }

  testWidgets('a cash table: your move plays at once; refused, the hand is shown again as it stands', (
    tester,
  ) async {
    final (sim, tables) = await cash(tester);
    Future<OnlineCashController> turn() async {
      for (var t = 0; t < 60000 && !tables.any((c) => c.yourTurn); t += 50) {
        await sim.wait(50);
        for (final c in tables) {
          if (c.waitingForYou) c.nextHand();
        }
      }
      return tables.firstWhere((c) => c.yourTurn);
    }

    report('Cash table (0.8 s calls, 0.3 s listeners): tap -> shown');
    var c = await turn();
    final uid = c.service.uid!;
    // Refused (as when the clock ran out under the tap): the fold shown
    // here never happened.
    sim.srv.refuse[uid] = 'move';
    atOnce('a fold (to be refused)', () => c.act(const Move.fold()), () => c.yourTurn);
    expect(c.yourTurn, isFalse);
    await sim.wait(3000);
    expect(c.trouble, isFalse, reason: 'a refusal is no lost connection');
    expect(c.yourTurn, isTrue, reason: 'the hand again as the referee has it: still your turn');
    expect(c.handPlayer(0)!.folded, isFalse);

    // Taken: stays played.
    atOnce('a fold', () => c.act(const Move.fold()), () => c.yourTurn);
    await sim.wait(3000);
    expect(c.yourTurn, isFalse);

    // Sitting out.
    c = tables.first;
    atOnce('sit out', () => unawaited(c.setSittingOut(true)), () => c.sittingOut);
    await sim.wait(1500);
    expect(c.sittingOut, isTrue);
    sim.srv.refuse[c.service.uid!] = 'sitout';
    atOnce('back in (to be refused)', () => unawaited(c.setSittingOut(false)), () => c.sittingOut);
    await sim.wait(1500);
    expect(c.sittingOut, isTrue, reason: 'taken back');
    for (final t in tables) {
      t.dispose();
    }
    await sim.dispose();
  });

  testWidgets('a cash table, a deaf listener: your cards come with the tick, and you play your own turns', (
    tester,
  ) async {
    final (sim, tables) = await cash(tester);
    final players = Timer.periodic(const Duration(milliseconds: 200), (_) {
      for (final c in tables) {
        // (A look at the cards first: two seconds.)
        if (c.yourTurn && (c.turnSecondsLeft ?? 30) <= 28) c.act(const Move.fold());
        if (c.waitingForYou) c.nextHand();
      }
    });
    await sim.wait(20000);
    // Luca's listeners stop without a word: the table's and his cards'.
    sim.srv.stalled.add('luca');
    final from = sim.ms;
    final seat = tables.first.mySeat;
    // How long after each hand reached the referee Luca had his cards.
    final waits = <int>[];
    int? no, dealtAt;
    for (var t = 0; t < 180000; t += 50) {
      await sim.wait(50);
      final hand = sim.srv.store.docs['cash/kitchen']!['hand'] as Map?;
      final n = hand?['no'] as int?;
      if (n != no) {
        no = n;
        dealtAt = hand != null && (hand['seats']! as List).contains(seat) ? sim.ms : null;
      }
      final h = tables.first.handPlayer(0);
      if (dealtAt != null && tables.first.shownHandNo == no && h != null && h.hole.length == 2) {
        waits.add(sim.ms - dealtAt);
        dealtAt = null;
      }
    }
    players.cancel();
    final lucaMoves = sim.srv.calls
        .where((c) => c.uid == 'luca' && c.path.endsWith('/move') && c.at.millisecondsSinceEpoch >= from)
        .length;
    final me = (sim.srv.store.docs['cash/kitchen']!['seats']! as List)[seat]! as Map;
    report(
      'Cash table, Luca\'s listener deaf, 3 min: he made $lucaMoves moves himself; '
      'cards in hand ${waits.isEmpty ? '-' : waits.reduce((a, b) => a > b ? a : b)} ms worst of ${waits.length} '
      'after the deal; calls ${sim.callsSince(from)}',
    );
    // (Before: none. His cards came only by their listener, so every turn
    // ran out and he was sat out.)
    expect(lucaMoves, greaterThan(5));
    expect(me['away'], isNot(true));
    expect(me['af'] ?? 0, lessThanOrEqualTo(1), reason: 'not folded for by the clock');
    expect(waits.length, greaterThan(5));
    // The tick that hears of the hand (every 5 s when deaf; at once when
    // this phone asked for the deal) brings the cards with it.
    expect(waits.reduce((a, b) => a > b ? a : b), lessThan(7000));
    for (final t in tables) {
      t.dispose();
    }
    await sim.dispose();
  });

  testWidgets('someone else\'s move needs no fetch: the listener brought it', (tester) async {
    final sim = Sim(tester);
    slow(sim);
    await sim.party(['luca', 'sam']);
    await sim.start('crazy8');
    final from = sim.ms;
    await sim.wait(60000);
    final calls = sim.callsSince(from);
    report('Crazy Eights, two people, a minute: ${sim.report('')}  calls: $calls');
    expect(calls['move'] ?? 0, greaterThan(10));
    expect(calls['get'] ?? 0, 0, reason: 'nothing fetched that the listener delivers');
    // The live document's 0.3 s and no more.
    expect(sim.worstSpread, lessThanOrEqualTo(350));
    await sim.dispose();
  });

  testWidgets('OnlineLink: a sent move counts as shown at once', (tester) async {
    final sim = Sim(tester);
    slow(sim);
    await sim.party(['luca', 'sam']);
    await sim.start('crazy8');
    for (final p in sim.phones.values) {
      p.plays = false;
    }
    final mover = sim.phones.values.firstWhere((p) => p.party.waitingOnYou);
    final OnlineLink link = mover.link!;
    final was = link.cursor;
    link.send(const {'kind': 'draw'});
    expect(link.cursor, was + 1);
    await sim.wait(1500);
    expect(link.caughtUp, isTrue);
    await sim.dispose();
  });
}
