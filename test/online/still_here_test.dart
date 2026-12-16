import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/cash_service.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/web/desktop.dart';
import 'package:duel/games/four_in_a_row/ui/row_screen.dart';
import 'package:duel/games/poker/ui/poker_controller.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// A desktop browser keeps playing while Duel's tab is hidden; after 10 s
/// a bot holds your seat until you're back. "Are you still here?" after a
/// minute of an online game waiting on you: a bot at once, until "I'm
/// here". Four in a Row with Luca, on Sam's phone.
void main() {
  late FakeServer srv;
  late WidgetTester t;

  Future<void> wait([int ms = 300]) async {
    for (var i = 0; i < 6; i++) {
      unawaited(srv.publish());
      await t.pump(Duration(milliseconds: ms ~/ 6));
    }
  }

  /// [seconds] go by, a second at a time.
  Future<void> seconds(int seconds) async {
    for (var i = 0; i < seconds; i++) {
      unawaited(srv.publish());
      await t.pump(const Duration(seconds: 1));
    }
  }

  Future<T> run<T>(Future<T> Function() f) async {
    late T result;
    var done = false;
    unawaited(
      f().then((v) {
        result = v;
        done = true;
      }),
    );
    for (var i = 0; i < 200 && !done; i++) {
      unawaited(srv.publish());
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(done, isTrue);
    return result;
  }

  /// Sam's phone (the app) and Luca's (a service, never away), playing
  /// Four in a Row.
  Future<(PartyService, PartyService)> game(WidgetTester tester, {bool keep = true}) async {
    t = tester;
    usePhone(tester, phones['pixel9pro']!);
    Desktop.debugBrowser = true;
    srv = FakeServer(seed: 2);
    final sam = Account()
      ..name = 'Sam'
      ..keepPlaying = keep;
    final luca = PartyService(
      srv.player('luca'),
      account: Account()..name = 'Luca',
      absent: ValueNotifier(false),
    );
    final samP = PartyService(srv.player('sam'), account: sam);
    await tester.pumpWidget(
      DuelApp(
        account: sam,
        setup: PlaySetup(party: samP),
        party: samP,
      ),
    );
    await wait();
    expect(await run(luca.create), isNull);
    expect(await run(() => samP.join(luca.code!)), isNull);
    expect(await run(() => luca.start('connect4')), isNull);
    await wait(1500);
    expect(find.byType(RowScreen), findsOneWidget);
    return (luca, samP);
  }

  Object? standIn(PartyService p) => (p.match!['standIns'] as Map?)?['${p.seat}'];

  void lifecycle(AppLifecycleState s) => t.binding.handleAppLifecycleStateChanged(s);

  tearDown(() {
    Desktop.debugBrowser = null;
    Absent.reset();
    Away.set(false);
  });

  testWidgets('keep playing on: hidden 5 s, still seated and nothing quiet; 11 s, a bot holds the seat; '
      'back, the seat is yours again', (tester) async {
    final (_, sam) = await game(tester);
    lifecycle(AppLifecycleState.inactive);
    lifecycle(AppLifecycleState.hidden);
    await seconds(5);
    expect(Away.now, isFalse, reason: 'music, sounds and timers carry on');
    expect(Absent.now, isFalse);
    expect(standIn(sam), isNull);
    await seconds(6);
    expect(Away.now, isFalse);
    expect(Absent.now, isTrue);
    expect(standIn(sam), containsPair('away', isA<int>()), reason: 'a bot holds the seat');
    lifecycle(AppLifecycleState.inactive);
    lifecycle(AppLifecycleState.resumed);
    await wait(1500);
    expect(Absent.now, isFalse);
    expect(standIn(sam), isNull, reason: 'back in the seat, no question asked');
    expect(find.byKey(const Key('still here')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keep playing off: hidden is quiet as ever, and no bot comes for it', (tester) async {
    final (_, sam) = await game(tester, keep: false);
    lifecycle(AppLifecycleState.inactive);
    lifecycle(AppLifecycleState.hidden);
    await seconds(11);
    expect(Away.now, isTrue);
    expect(Absent.now, isFalse);
    expect(standIn(sam), isNull);
    lifecycle(AppLifecycleState.inactive);
    lifecycle(AppLifecycleState.resumed);
    await wait();
    expect(Away.now, isFalse);
  });

  testWidgets('a minute of your turns without a tap: Are you still here? and a bot at once; '
      "I'm here takes the seat back; waiting on Luca never counts", (tester) async {
    final (luca, sam) = await game(tester);
    if (luca.match!['turn'] == luca.seat) {
      expect(await run(() => luca.move({'column': 0})), isNull);
      await wait();
    }
    expect(sam.waitingOnYou, isTrue);
    // A tap halfway: the count starts again.
    await seconds(40);
    await tester.tapAt(const Offset(5, 400));
    await seconds(40);
    expect(find.byKey(const Key('still here')), findsNothing);
    await seconds(21);
    expect(find.byKey(const Key('still here')), findsOneWidget);
    await wait(1500);
    await shot(tester, 'still_here');
    expect(standIn(sam), containsPair('away', isA<int>()), reason: 'a bot plays for Sam');
    expect(sam.match!['turn'], luca.seat, reason: 'and has played his turn');
    await tester.tap(find.byKey(const Key('still here')));
    await wait(1500);
    expect(find.byKey(const Key('still here')), findsNothing);
    expect(standIn(sam), isNull, reason: 'the seat back');
    // Luca thinks for two minutes: nobody asks Sam anything.
    await seconds(120);
    expect(find.byKey(const Key('still here')), findsNothing);
    expect(IdleWatch.owed, Duration.zero);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cash table: your turn counts; stepping away sits you out at once (turn played), '
      "I'm here and you're back", (tester) async {
    t = tester;
    usePhone(tester, phones['small']!);
    srv = FakeServer(seed: 5);
    final account = Account()..name = 'Luca';
    account.bonus('test', 2900);
    final service = CashService(PartyService(srv.player('luca'), account: account));
    Future<void> tick([int ms = 400]) async {
      for (var i = 0; i < 4; i++) {
        srv.now = srv.now.add(Duration(milliseconds: ms ~/ 4));
        unawaited(srv.publish());
        await tester.pump(Duration(milliseconds: ms ~/ 4));
      }
    }

    Future<Map<Object?, Object?>?> mySeat() async {
      final doc = await run(() => srv.store.get('cash/kitchen'));
      return (doc!['seats']! as List)
          .whereType<Map<Object?, Object?>>()
          .where((s) => s['id'] == 'luca')
          .firstOrNull;
    }

    await tick(1500);
    final doc = await run(() => service.sit(CashStake.kitchen, 1000));
    final c = OnlineCashController.forTable(
      service,
      doc,
      you: account.persona,
      pace: 0.05,
      clock: () => srv.now,
    );
    c.start();
    for (var i = 0; i < 600 && !c.yourTurn; i++) {
      await tick(200);
      if (c.waitingForYou) c.nextHand();
    }
    expect(c.yourTurn, isTrue);
    await tick(1200);
    expect(IdleWatch.expecting, isTrue, reason: 'the table waits on you');
    Absent.setIdle(true);
    await tick(1200);
    expect((await mySeat())?['away'], isTrue, reason: 'sat out at once');
    expect(c.yourTurn, isFalse, reason: 'your turn was played for you');
    expect(IdleWatch.expecting, isFalse);
    Absent.setIdle(false);
    await tick(1200);
    expect((await mySeat())?['away'], isNull, reason: 'back');
    c.dispose();
    await tester.pumpWidget(const SizedBox());
  });
}
