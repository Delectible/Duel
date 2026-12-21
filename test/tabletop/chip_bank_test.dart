import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/tabletop/tools/chip_bank.dart';
import 'package:duel/features/tabletop/tools/chip_table_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../online/fake_server.dart';
import '../screens.dart';

Widget wrap(Widget home, Account a, {PartyService? party}) => AccountScope(
  account: a,
  child: PlaySetupScope(
    setup: PlaySetup()..party = party,
    child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
  ),
);

Future<void> settle(WidgetTester t, [int n = 20]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// Seats never overlap each other or the middle.
void expectRoomy(WidgetTester tester) {
  final seats = find.byWidgetPredicate((w) => w is SeatPanel);
  final rects = [for (final e in seats.evaluate()) tester.getRect(find.byWidget(e.widget))];
  for (var i = 0; i < rects.length; i++) {
    for (var j = i + 1; j < rects.length; j++) {
      expect(
        rects[i].intersect(rects[j]).width.clamp(0, 1e9) * rects[i].intersect(rects[j]).height.clamp(0, 1e9) <
            4,
        isTrue,
        reason: 'seats $i and $j overlap: ${rects[i]} ${rects[j]}',
      );
    }
  }
  final pot = tester.getRect(find.byKey(const Key('chip hint')));
  for (final r in rects) {
    expect(r.overlaps(pot), isFalse, reason: 'a seat covers the middle: $r $pot');
  }
}

void main() {
  test('a chip given a new colour repaints (colours compared as colours)', () {
    // A release build has no Color.toString: compared as text, every pile
    // looked the same and a recoloured chip in the setup stayed as it was.
    final red = ChipPilePainter([(const Color(0xFFD32F2F), 3)], chipWidth: 44);
    expect(ChipPilePainter([(const Color(0xFF1976D2), 3)], chipWidth: 44).shouldRepaint(red), isTrue);
    expect(ChipPilePainter([(const Color(0xFFD32F2F), 3)], chipWidth: 44).shouldRepaint(red), isFalse);
    expect(ChipPilePainter([(const Color(0xFFD32F2F), 4)], chipWidth: 44).shouldRepaint(red), isTrue);
  });

  test('seats go round the table clockwise, all of them on screen', () {
    for (final size in [const Size(392, 700), const Size(900, 300), const Size(1400, 800)]) {
      for (var n = 1; n <= 10; n++) {
        for (final face in [true, false]) {
          final (slots, middle) = seatSlots(size, n, face: face);
          expect(slots, hasLength(n));
          for (final s in slots) {
            expect((Offset.zero & size).inflate(0.5).contains(s.rect.topLeft), isTrue, reason: '$size $n');
            expect(
              (Offset.zero & size).inflate(0.5).contains(s.rect.bottomRight),
              isTrue,
              reason: '$size $n',
            );
            expect(s.rect.overlaps(middle.deflate(1)), isFalse, reason: '$size $n $face');
          }
          // Seat 0 is at the bottom.
          expect(slots.first.rect.bottom, closeTo(size.height, 1));
        }
      }
    }
  });

  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('chip bank on one phone: bet, call, collect, split, undo ($phone)', (tester) async {
      usePhone(tester, size);
      final account = Account()..name = 'Luca';
      await tester.pumpWidget(wrap(const ChipBank(), account));
      await settle(tester);
      await shot(tester, 'chips_setup_$phone');
      // Casino chips, 1,000 each.
      await tester.tap(find.byKey(const Key('preset Casino')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('deal chips')));
      await settle(tester);
      expect(find.byType(SeatPanel), findsNWidgets(4));
      expect(find.byKey(const Key('stack Luca')), findsOneWidget);
      expectRoomy(tester);
      await shot(tester, 'chips_table_$phone');

      // Luca bets a green 25 by tapping it, Player 2 drags one in, then calls.
      await tester.tap(find.byKey(const Key('chip Luca 25')));
      await settle(tester, 4);
      final chip = tester.getCenter(find.byKey(const Key('chip Player 3 100')));
      final hint = tester.getCenter(find.byKey(const Key('chip hint')));
      final g = await tester.startGesture(chip);
      for (var i = 1; i <= 10; i++) {
        await g.moveTo(Offset.lerp(chip, hint, i / 10)!);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await settle(tester, 4);
      await tester.tap(find.byKey(const Key('call Player 2')));
      await settle(tester, 4);
      ChipsController c() => (tester.state(find.byType(ChipBank)) as dynamic).c as ChipsController;
      expect([for (final s in c().table!.seats) s.bet], [25, 100, 100, 0]);
      await shot(tester, 'chips_bets_$phone');

      await tester.tap(find.byKey(const Key('collect')));
      await settle(tester, 4);
      expect(c().table!.pot, 225);
      // Tap the pot, then two winners: they split it, the odd chip to the first.
      await tester.tap(find.byKey(const Key('pot')));
      await settle(tester, 4);
      await tester.tap(find.byKey(const Key('choose Luca')));
      await tester.tap(find.byKey(const Key('choose Player 2')));
      await tester.pump();
      await shot(tester, 'chips_paying_$phone');
      await tester.tap(find.byKey(const Key('pay')));
      await settle(tester, 8);
      expect([for (final s in c().table!.seats) s.stack], [1088, 1012, 900, 1000]);
      expect(c().table!.total, 4000);
      await shot(tester, 'chips_split_$phone');

      // Undo puts the pot back.
      await tester.tap(find.byKey(const Key('chip undo')));
      await settle(tester, 4);
      expect(c().table!.pot, 225);

      // A seat's menu: top up 500.
      await tester.tap(find.byKey(const Key('seat Player 3')));
      await settle(tester, 8);
      await shot(tester, 'chips_menu_$phone');
      await tester.tap(find.byKey(const Key('menu topup')));
      await settle(tester, 4);
      await tester.tap(find.byKey(const Key('topup 500')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('amount ok')));
      await tester.pump();
      await shot(tester, 'chips_topup_$phone');
      await tester.tap(find.byKey(const Key('amount ok')));
      await settle(tester, 8);
      expect(c().table!.seats[2].stack, 1400);
      expect(c().table!.seats[2].bought, 1500);
      expect(tester.takeException(), isNull);

      // Kept for next time.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(wrap(const ChipBank(), account));
      await settle(tester);
      expect(find.byType(SeatPanel), findsNWidgets(4));
      expect(find.text('1,400'), findsOneWidget);
    });
  }

  testWidgets('chip bank: eight players and a desktop window', (tester) async {
    for (final (name, size, phone) in [
      ('8_small', const Size(360, 740), true),
      ('8_small_land', const Size(740, 360), true),
      ('8_desktop', const Size(1366, 768), false),
    ]) {
      if (phone) {
        usePhone(tester, size);
      } else {
        useDesktop(tester, size);
      }
      final account = Account()..name = 'Luca';
      final t = ChipsController.local(account);
      await t.apply({
        'op': 'setup',
        'start': 1000,
        'players': ['Luca', 'Ana', 'Ben', 'Cat', 'Dan', 'Eve', 'Fox', 'Gus'],
      });
      await t.apply({'op': 'bet', 'p': 's1', 'n': 50});
      await t.apply({'op': 'button', 'p': 's0'});
      await tester.pumpWidget(wrap(ChipBank(controller: t), account));
      await settle(tester);
      expect(find.byType(SeatPanel), findsNWidgets(8));
      expectRoomy(tester);
      await shot(tester, 'chips_$name');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('chip bank with the party: everyone\'s phones, live', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final srv = FakeServer();
    final luca = PartyService(srv.player('luca'), account: Account()..name = 'Luca');
    final sam = PartyService(srv.player('sam'), account: Account()..name = 'Sam');
    Future<void> pump([int n = 10]) async {
      for (var i = 0; i < n; i++) {
        unawaited(srv.publish());
        await tester.pump(const Duration(milliseconds: 50));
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
      for (var i = 0; i < 400 && !done; i++) {
        unawaited(srv.publish());
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(done, isTrue);
      return result;
    }

    await run(luca.create);
    await run(() => sam.join(luca.code!));
    final host = ChipsController.shared(luca.account, luca);
    final guest = ChipsController.shared(sam.account, sam);
    await pump();
    expect(host.loaded, isTrue);
    expect(host.table, isNull);

    // Sam's phone: the setup, then the table with Sam at the bottom.
    sam.account.saveToolState('chips', {'party': true});
    await tester.pumpWidget(wrap(ChipBank(controller: guest), sam.account, party: sam));
    await pump();
    // Only the host (the banker) sets it up; Sam waits.
    expect(find.byKey(const Key('chip setup')), findsNothing);
    expect(find.text('Waiting for Luca to set up the chips'), findsOneWidget);
    expect(await run(() => guest.apply({'op': 'setup', 'start': 500})), isFalse);
    expect(await run(() => host.apply({'op': 'setup', 'start': 500})), isTrue);
    await pump(20);
    expect(guest.table!.seats.map((s) => s.name), ['Luca', 'Sam']);
    expect(host.table!.seats.map((s) => s.name), ['Luca', 'Sam']);
    final bottom = tester.getRect(find.byKey(const ValueKey('seat panel sam')));
    expect(bottom.bottom, greaterThan(tester.getRect(find.byKey(const ValueKey('seat panel luca'))).bottom));

    // Sam can't touch Luca's chips; his own go in from his phone.
    expect(guest.canMove(guest.table!.seatOf('luca')!), isFalse);
    await tester.tap(find.byKey(const Key('chip Sam 100')));
    await pump();
    expect(host.table!.seatOf('sam')!.bet, 100);

    // Both at once, and a lost answer resent: each counts once.
    srv.loseAnswers = 1;
    await run(
      () => Future.wait([
        host.apply({'op': 'bet', 'p': 'luca', 'n': 100}),
        guest.apply({'op': 'bet', 'p': 'sam', 'n': 5}),
      ]),
    );
    await pump(40);
    for (final c in [host, guest]) {
      expect(c.table!.seatOf('luca')!.bet, 100);
      expect(c.table!.seatOf('sam')!.bet, 105);
    }
    await shot(tester, 'chips_party');

    // Sam's phone drops; his bet waits, then is put back with a word.
    srv.cut.add('sam');
    expect(await run(() => guest.apply({'op': 'bet', 'p': 'sam', 'n': 5})), isFalse);
    srv.cut.remove('sam');
    await pump(20);
    expect(guest.table!.seatOf('sam')!.bet, 105);

    // Someone new joins the party: a seat on both phones.
    final ana = PartyService(srv.player('ana'), account: Account()..name = 'Ana');
    await run(() => ana.join(luca.code!));
    await pump(40);
    expect(host.table!.seats.map((s) => s.name), ['Luca', 'Sam', 'Ana']);
    expect(guest.table!.seats.map((s) => s.name), ['Luca', 'Sam', 'Ana']);

    // Luca wins it from his phone; Sam's phone sees it.
    expect(await run(() => host.apply({'op': 'win', 'p': 'luca'})), isTrue);
    await pump();
    expect(guest.table!.seatOf('luca')!.stack, 500 - 100 + 205);
    await shot(tester, 'chips_party_after');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    host.dispose();
    ana.dispose();
  });
}
