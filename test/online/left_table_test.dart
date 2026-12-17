import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/bj_service.dart';
import 'package:duel/core/online/cash_service.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/games/blackjack/ui/bj_screen.dart';
import 'package:duel/games/poker/ui/cash_screen.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';
import 'social_fakes.dart';

/// Away from a shared table for over five minutes (the app closed, or in
/// the background): the referee stands you up, and the app says so rather
/// than reopening the table.
void main() {
  late FakeServer srv;
  late WidgetTester t;

  Future<void> wait([int ms = 300]) async {
    for (var i = 0; i < 6; i++) {
      unawaited(srv.publish());
      await t.pump(Duration(milliseconds: ms ~/ 6));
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

  Future<Phone> phone(WidgetTester tester) async {
    t = tester;
    usePhone(tester, phones['pixel9pro']!);
    srv = socialServer(seed: 6);
    final p = Phone(srv, uid: 'luca', account: Account()..name = 'Luca');
    p.account.bonus('test', 4000);
    p.social.start();
    await run(() => p.social.hello(force: true));
    return p;
  }

  Future<void> launch(Phone p) async {
    await t.pumpWidget(
      DuelApp(
        account: p.account,
        setup: PlaySetup(party: p.party),
        party: p.party,
      ),
    );
    await wait(2500);
  }

  Future<void> close(Phone p) async {
    await t.pumpWidget(const SizedBox());
    p.dispose();
    await t.pump(const Duration(seconds: 6));
  }

  testWidgets('cash: the app closed for days; next launch says you left, the table stays shut', (
    tester,
  ) async {
    final p = await phone(tester);
    await run(() => CashService(p.party).sit(CashStake.kitchen, 600));
    p.account.seatedAt = 'cash:kitchen';
    final balance = srv.store.docs['wallets/luca']!['balance']! as int;
    srv.now = srv.now.add(const Duration(days: 3));
    await launch(p);
    expect(find.byType(CashScreen), findsNothing, reason: 'not reopened');
    expect(find.byKey(const Key('left table')), findsOneWidget);
    expect(find.text('You left the cash table'), findsOneWidget);
    expect(find.textContaining('You were away for over 5 minutes'), findsOneWidget);
    expect(find.textContaining('went back to your balance'), findsOneWidget);
    expect(p.account.seatedAt, isNull);
    expect(srv.store.docs['wallets/luca']!['balance']! as int, greaterThan(balance));
    await tester.tap(find.byKey(const Key('left table ok')));
    await wait();
    expect(find.byKey(const Key('left table')), findsNothing);
    await close(p);
  });

  testWidgets('cash: back to the open app after over five minutes in the background: the table closes '
      'and says so', (tester) async {
    final p = await phone(tester);
    await run(() => CashService(p.party).sit(CashStake.kitchen, 600));
    p.account.seatedAt = 'cash:kitchen';
    await launch(p);
    expect(find.byType(CashScreen), findsOneWidget, reason: 'seated: reopened');
    Away.set(true);
    await wait(1000);
    srv.now = srv.now.add(const Duration(minutes: 6));
    await wait(1000);
    Away.set(false);
    // Its next check-in (the screen's own run on the wall clock).
    await run(() => CashService(p.party).tick(CashStake.kitchen));
    await wait(2000);
    expect(find.byType(CashScreen), findsNothing);
    expect(find.text('You left the cash table'), findsOneWidget);
    expect(p.account.seatedAt, isNull);
    await tester.tap(find.byKey(const Key('left table ok')));
    await wait();
    await close(p);
  });

  testWidgets('blackjack: the app closed a while; next launch says you left', (tester) async {
    final p = await phone(tester);
    await run(() => BjService(p.party).sit('main'));
    p.account.seatedAt = 'bj:main';
    srv.now = srv.now.add(const Duration(minutes: 6));
    await launch(p);
    expect(find.byType(BjScreen), findsNothing);
    expect(find.text('You left the Blackjack table'), findsOneWidget);
    expect(p.account.seatedAt, isNull);
    await tester.tap(find.byKey(const Key('left table ok')));
    await wait();
    await close(p);
  });
}
