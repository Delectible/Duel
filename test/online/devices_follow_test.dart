import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/cash_service.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/session/seats.dart';
import 'package:duel/games/crazy_eights/ui/eights_screen.dart';
import 'package:duel/games/poker/ui/cash_screen.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';
import 'social_fakes.dart';

/// Luca on two devices (the same player): his phone driven by its
/// services, his browser on screen. Online tables and party games follow
/// him from one to the other; leaving on one leaves on both; neither ever
/// sits him out while the other is playing.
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

  Future<(Phone, Phone)> open(WidgetTester tester) async {
    t = tester;
    usePhone(tester, phones['pixel9pro']!);
    srv = socialServer(seed: 4);
    final phone = Phone(srv, uid: 'luca', account: Account()..name = 'Luca');
    final browser = Phone(
      srv,
      uid: 'luca',
      account: Account()..name = 'Luca',
      label: 'Browser',
      platform: 'web',
    );
    phone.account.bonus('test', 4000);
    for (final p in [phone, browser]) {
      p.social.start();
      await run(() => p.social.hello(force: true));
    }
    await tester.pumpWidget(
      DuelApp(
        account: browser.account,
        setup: PlaySetup(party: browser.party),
        party: browser.party,
      ),
    );
    await wait(1500);
    return (phone, browser);
  }

  Future<void> close(List<Phone> phones) async {
    await t.pumpWidget(const SizedBox());
    for (final p in phones) {
      p.dispose();
    }
    await t.pump(const Duration(seconds: 6));
  }

  Map<String, Object?>? at() => (srv.store.docs['players/luca']?['at'] as Map?)?.cast<String, Object?>();

  testWidgets('cash table: sitting on the phone opens it in the browser; leaving there closes it here; '
      'the browser stepping away never sits the phone out', (tester) async {
    final (phone, browser) = await open(tester);
    // Home says the phone is on.
    expect(find.byKey(const Key('other devices')), findsOneWidget);
    expect(find.text('1 other device playing'), findsOneWidget);

    final cash = CashService(phone.party);
    await run(() => cash.sit(CashStake.kitchen, 600));
    expect(at(), containsPair('id', 'kitchen'));
    await wait(2500);
    expect(find.byType(CashScreen), findsOneWidget, reason: 'followed to the table');
    expect(Seats.table, 'cash:kitchen');
    expect(find.byKey(const Key('device note')), findsNothing, reason: 'only on launch');

    // The browser steps away (its tab hidden); the phone checks in: never
    // sat out.
    Absent.background(true, keep: true);
    await wait(12000);
    expect(Absent.now, isTrue);
    for (var i = 0; i < 6; i++) {
      await run(
        () => phone.party.backend.call('/v1/cash/kitchen/tick', {
          'here': true,
          'device': phone.party.device,
          'rules': cashRules,
        }),
      );
      await wait(5000);
      final seat = CashTableState.fromJson(srv.store.docs['cash/kitchen']!).people.single;
      expect(seat.away, isFalse, reason: 'the phone is here ($i)');
    }
    Absent.background(false, keep: true);
    await wait(1000);

    // The phone cashes out: the browser's table closes (no loop back).
    await run(() => cash.leave(CashStake.kitchen));
    await wait(3000);
    expect(at(), isNull);
    expect(find.byType(CashScreen), findsNothing);
    expect(find.textContaining('You left the table on your phone'), findsOneWidget);
    await wait(5000);
    expect(find.byType(CashScreen), findsNothing);

    // Back down on the phone, then cash out in the browser: both up.
    await run(() => cash.sit(CashStake.kitchen, 600));
    await wait(2500);
    expect(find.byType(CashScreen), findsOneWidget);
    await tester.tap(find.byKey(const Key('leave')));
    await wait();
    await tester.tap(find.byKey(const Key('cash out')));
    await wait(3000);
    expect(find.byType(CashScreen), findsNothing);
    expect(at(), isNull);
    final t1 = CashTableState.fromJson(srv.store.docs['cash/kitchen']!);
    expect(t1.people.where((s) => !s.leaving), isEmpty);
    await wait(5000);
    expect(find.byType(CashScreen), findsNothing, reason: 'nothing reopens it');
    expect(tester.takeException(), isNull);
    await close([phone, browser]);
  });

  testWidgets('launch: the phone is at a cash table; the browser opens it with a note', (tester) async {
    t = tester;
    usePhone(tester, phones['pixel9pro']!);
    srv = socialServer(seed: 4);
    final phone = Phone(srv, uid: 'luca', account: Account()..name = 'Luca');
    phone.account.bonus('test', 4000);
    phone.social.start();
    await run(() => phone.social.hello(force: true));
    await run(() => CashService(phone.party).sit(CashStake.kitchen, 600));
    // The phone's hello says where it is.
    final devices = (srv.store.docs['players/luca']!['devices']! as Map).cast<String, Object?>();
    await srv.store.transaction((tx) async {
      final p = (await tx.get('players/luca'))!;
      final d = (devices[phone.ids.installId]! as Map).cast<String, Object?>();
      tx.set('players/luca', {
        ...p,
        'devices': {
          ...devices,
          phone.ids.installId: {
            ...d,
            'doing': {'kind': 'cash', 'game': 'holdem', 'id': 'kitchen'},
          },
        },
      });
    });
    final browser = Phone(
      srv,
      uid: 'luca',
      account: Account()..name = 'Luca',
      label: 'Browser',
      platform: 'web',
    );
    browser.social.start();
    await tester.pumpWidget(
      DuelApp(
        account: browser.account,
        setup: PlaySetup(party: browser.party),
        party: browser.party,
      ),
    );
    await wait(3000);
    expect(find.byType(CashScreen), findsOneWidget);
    expect(find.byKey(const Key('device note')), findsOneWidget);
    expect(find.textContaining('Your phone has a cash game going'), findsOneWidget);
    await tester.tap(find.byKey(const Key('device note ok')));
    await wait();
    expect(find.byKey(const Key('device note')), findsNothing);
    expect(find.byType(CashScreen), findsOneWidget, reason: 'opened once');
    expect(tester.takeException(), isNull);
    await close([phone, browser]);
  });

  testWidgets('party game: joined and started on the phone, the browser follows; left on the phone, '
      'the browser goes home', (tester) async {
    final (phone, browser) = await open(tester);
    final sam = PartyService(srv.player('sam'), account: Account()..name = 'Sam');
    final kit = PartyService(srv.player('kit'), account: Account()..name = 'Kit');
    expect(await run(phone.party.create), isNull);
    await wait(1500);
    expect(browser.party.inParty, isTrue, reason: 'adopted at once, no hello needed');
    for (final p in [sam, kit]) {
      expect(await run(() => p.join(phone.party.code!)), isNull);
    }
    expect(await run(() => phone.party.start('crazy8')), isNull);
    await wait(2500);
    expect(find.byType(EightsScreen), findsOneWidget);

    // Left on the phone: the browser doesn't play on (no Rejoin card): home.
    expect(await run(phone.party.forfeit), isNull);
    await wait(2500);
    expect(find.byType(EightsScreen), findsNothing);
    expect(find.byKey(const Key('left game')), findsNothing);
    expect(find.textContaining('You left Crazy Eights on your phone'), findsOneWidget);
    await wait(5000);
    expect(find.byType(EightsScreen), findsNothing, reason: 'not reopened');
    expect(tester.takeException(), isNull);
    sam.dispose();
    kit.dispose();
    await close([phone, browser]);
  });
}
