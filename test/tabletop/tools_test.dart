import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/tabletop/tabletop_screen.dart';
import 'package:duel/features/tabletop/tools/card_dealer.dart';
import 'package:duel/features/tabletop/tools/cards/card_bits.dart';
import 'package:duel/features/tabletop/tools/chip_bank.dart';
import 'package:duel/features/tabletop/tools/chip_table_view.dart';
import 'package:duel/core/web/desktop.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../online/fake_server.dart';
import '../screens.dart';

Widget wrap(Widget home, Account a) => AccountScope(
  account: a,
  child: PlaySetupScope(
    setup: PlaySetup(),
    child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
  ),
);

Future<void> settle(WidgetTester t, [int n = 30]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

Future<void> open(WidgetTester t, String key) async {
  await t.scrollUntilVisible(find.byKey(Key('tool $key')), 120, scrollable: find.byType(Scrollable).first);
  await t.tap(find.byKey(Key('tool $key')));
  await settle(t);
}

void main() {
  test('settle up: the fewest payments', () {
    final pays = settleUp({'A': 50, 'B': -30, 'C': -20, 'D': 0});
    expect(pays, [('B', 'A', 30), ('C', 'A', 20)]);
    expect(settleUp({'A': 10, 'B': 15, 'C': -25}), [('C', 'B', 15), ('C', 'A', 10)]);
  });

  testWidgets('who\'s first with a mouse: clicked spots stay, a click takes one away, then the pick', (
    tester,
  ) async {
    usePhone(tester, desktops['laptop']!);
    Desktop.debugHints = true;
    addTearDown(() => Desktop.debugHints = null);
    await tester.pumpWidget(wrap(const TabletopScreen(), Account()..name = 'Luca'));
    await settle(tester);
    await open(tester, 'first');
    expect(find.text('Everyone click a spot of their own'), findsOneWidget);
    expect(find.byIcon(Icons.mouse_rounded), findsOneWidget);
    final area = tester.getRect(find.byKey(const Key('touch area')));
    Offset at(double x, double y) => Offset(area.left + area.width * x, area.top + area.height * y);
    Future<void> click(Offset o) async {
      await tester.tapAt(o, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 300));
    }

    await click(at(0.2, 0.3));
    await click(at(0.5, 0.6));
    // Changed my mind: a click on the second takes it away. One spot alone
    // never picks.
    await click(at(0.52, 0.62));
    await settle(tester, 80);
    expect(find.byKey(const Key('turn again')), findsNothing);
    await click(at(0.8, 0.3));
    // A little longer than fingers: clicks take turns at the mouse.
    await settle(tester, 30);
    expect(find.byKey(const Key('turn again')), findsNothing);
    await settle(tester, 40);
    // Picked: nobody has a finger to lift, so Again.
    expect(find.byKey(const Key('turn again')), findsOneWidget);
    await shot(tester, 'tool_first_mouse');
    await tester.tap(find.byKey(const Key('turn again')), kind: PointerDeviceKind.mouse);
    await settle(tester, 4);
    expect(find.byKey(const Key('turn again')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('Tabletop tools open and work ($phone)', (tester) async {
      usePhone(tester, size);
      final account = Account()..name = 'Luca';
      await tester.pumpWidget(wrap(const TabletopScreen(), account));
      await settle(tester);
      await shot(tester, 'tools_$phone');

      // Who goes first: three fingers, held.
      await open(tester, 'first');
      final area = tester.getRect(find.byKey(const Key('touch area')));
      final fingers = [
        for (final (i, f) in [
          const Offset(0.3, 0.3),
          const Offset(0.7, 0.4),
          const Offset(0.5, 0.75),
        ].indexed)
          await tester.startGesture(
            Offset(area.left + area.width * f.dx, area.top + area.height * f.dy),
            pointer: 41 + i,
          ),
      ];
      await settle(tester, 50);
      await shot(tester, 'tool_first_$phone');
      for (final f in fingers) {
        await f.up();
      }
      await settle(tester, 4);

      // Order: the numbers stay after the fingers lift, until Again.
      await tester.tap(find.byKey(const Key('mode order')));
      await tester.pump();
      final again = [
        for (final (i, f) in [const Offset(0.3, 0.3), const Offset(0.7, 0.6)].indexed)
          await tester.startGesture(
            Offset(area.left + area.width * f.dx, area.top + area.height * f.dy),
            pointer: 61 + i,
          ),
      ];
      await settle(tester, 50);
      for (final f in again) {
        await f.up();
      }
      await settle(tester, 4);
      expect(find.byKey(const Key('turn again')), findsOneWidget);
      await shot(tester, 'tool_order_$phone');
      await tester.tap(find.byKey(const Key('turn again')));
      await settle(tester, 4);
      expect(find.byKey(const Key('turn again')), findsNothing);
      await tester.pageBack();
      await settle(tester);

      // Teams.
      await open(tester, 'teams');
      await tester.tap(find.byKey(const Key('make teams')));
      await settle(tester, 30);
      expect(find.textContaining('Team Red'), findsOneWidget);
      await shot(tester, 'tool_teams_$phone');
      await tester.pageBack();
      await settle(tester);

      // Dice: roll, keep one, roll again.
      await open(tester, 'dice');
      await tester.tap(find.byKey(const Key('more dice')));
      await tester.tap(find.byKey(const Key('more dice')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('roll')));
      await settle(tester, 40);
      await tester.tap(find.byKey(const Key('die 0')));
      await tester.pump();
      expect(find.byKey(const Key('kept 0')), findsOneWidget);
      await tester.tap(find.byKey(const Key('roll')));
      await settle(tester, 40);
      await shot(tester, 'tool_dice_$phone');
      await tester.pageBack();
      await settle(tester);

      // Card dealer, one phone: pick nothing (Hold'em), deal, peek.
      await open(tester, 'dealer');
      await tester.tap(find.byKey(const Key('deal')));
      await settle(tester, 40);
      final up = find.byWidgetPredicate((w) => w is TableCardView && w.faceUp && w.card != null);
      final hand = find.descendant(of: find.byKey(const Key('peek')), matching: up);
      expect(hand, findsNothing);
      final peek = await tester.startGesture(tester.getCenter(find.byKey(const Key('peek'))));
      await tester.pump();
      expect(hand, findsNWidgets(2));
      await shot(tester, 'tool_dealer_$phone');
      await peek.up();
      await tester.pump();
      expect(hand, findsNothing);
      await tester.pageBack();
      await settle(tester);

      // Chip bank: deal the chips, a bet goes in front of Luca.
      await open(tester, 'chips');
      await tester.tap(find.byKey(const Key('deal chips')));
      await settle(tester);
      expect(find.byType(SeatPanel), findsNWidgets(4));
      await tester.tap(find.byKey(const Key('chip Luca 25')));
      await settle(tester);
      await shot(tester, 'tool_chips_$phone');
      expect(find.byKey(const Key('bet Luca')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('card dealer with the party: hands stay on their own phones', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final srv = FakeServer();
    final luca = PartyService(srv.player('luca'), account: Account()..name = 'Luca');
    final sam = PartyService(srv.player('sam'), account: Account()..name = 'Sam');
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
    final host = DealerController.shared(luca);
    final guest = DealerController.shared(sam);
    Future<void> sync() async {
      for (var i = 0; i < 10; i++) {
        unawaited(srv.publish());
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await settle(tester);
    expect(
      await run(() => guest.apply({'op': 'deal', 'game': 'draw5'})),
      isFalse,
      reason: 'only the host deals',
    );
    expect(await run(() => host.apply({'op': 'deal', 'game': 'draw5'})), isTrue);
    await sync();
    final mine = host.hand(host.me), theirs = guest.hand(guest.me);
    expect(mine, hasLength(5));
    expect(theirs, hasLength(5));
    expect({...mine.map((c) => c.token)}.intersection({...theirs.map((c) => c.token)}), isEmpty);
    expect(host.hand(guest.me), isEmpty, reason: 'nobody sees another hand');
    final card = theirs.first.token;
    expect(
      await run(
        () => guest.apply({
          'op': 'discard',
          'cards': [card],
        }),
      ),
      isTrue,
    );
    await sync();
    expect(host.view.discard.last.token, card);
    await tester.pumpWidget(wrap(CardDealer(controller: guest), sam.account));
    await settle(tester);
    await shot(tester, 'tool_dealer_party');
    expect(tester.takeException(), isNull);
    host.dispose();
  });
}
