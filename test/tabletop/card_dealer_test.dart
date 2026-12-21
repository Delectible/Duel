import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/tabletop/tools/card_dealer.dart';
import 'package:duel/features/tabletop/tools/cards/card_bits.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

Future<void> settle(WidgetTester t, [int n = 30]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// Cards showing their faces inside [of].
Finder faces(Finder of) => find.descendant(
  of: of,
  matching: find.byWidgetPredicate((w) => w is TableCardView && w.faceUp && w.card != null),
);

Finder handCards() => find.byWidgetPredicate(
  (w) =>
      w is GestureDetector &&
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith('card '),
);

String hint(WidgetTester t) => t.widget<Text>(find.byKey(const Key('dealer hint'))).data!;

/// Taps a move under the hand (scrolled into view on a small phone).
Future<void> move(WidgetTester t, String id) async {
  await t.ensureVisible(find.byKey(Key('move $id')));
  await t.pump();
  await t.tap(find.byKey(Key('move $id')));
}

String title(WidgetTester t) => t.widget<Text>(find.byKey(const Key('hand title'))).data!;

void main() {
  final sizes = {...phones, 'laptop': desktops['laptop']!};
  for (final MapEntry(key: name, value: size) in sizes.entries) {
    testWidgets('one phone: Rummy passed round, peeking and playing ($name)', (tester) async {
      if (name == 'laptop') {
        useDesktop(tester, size);
      } else {
        usePhone(tester, size);
      }
      final account = Account()..name = 'Luca';
      await tester.pumpWidget(wrap(const CardDealer(), account));
      await settle(tester);
      // First the setup: who's playing, what game.
      expect(find.byKey(const Key('deck setup')), findsOneWidget);
      await shot(tester, 'dealer_setup_$name');
      await tester.ensureVisible(find.byKey(const Key('game rummy')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('game rummy')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('deal')));
      await settle(tester, 40);
      expect(find.byKey(const Key('deck setup')), findsNothing);
      expect(title(tester), 'Luca\'s cards · 7');
      expect(find.byKey(const Key('pile')), findsOneWidget);

      // Face down until Luca holds them.
      final hand = find.byKey(const Key('peek'));
      expect(handCards(), findsNWidgets(7));
      expect(faces(hand), findsNothing);
      expect(hint(tester), contains('hold your cards to peek'));
      final finger = await tester.startGesture(tester.getCenter(hand));
      await tester.pump();
      expect(faces(hand), findsNWidgets(7));
      await shot(tester, 'dealer_peek_$name');
      await finger.up();
      await tester.pump();
      expect(faces(hand), findsNothing);

      // Open: pick three, lay them down; pick one, discard it.
      await tester.tap(find.byKey(const Key('open hand')));
      await settle(tester, 4);
      expect(find.byKey(const Key('peek')), findsNothing);
      for (var i = 0; i < 3; i++) {
        await tapCard(tester, handCards().at(i));
        await tester.pump();
      }
      expect(hint(tester), startsWith('3 picked'));
      await settle(tester, 4);
      await shot(tester, 'dealer_picked_$name');
      await move(tester, 'show');
      await settle(tester, 10);
      expect(find.byKey(const Key('shown p0')), findsOneWidget);
      expect(title(tester), 'Luca\'s cards · 4');
      await tapCard(tester, handCards().first);
      await tester.pump();
      await move(tester, 'discard');
      await settle(tester, 10);
      expect(find.text('Pile · 2'), findsOneWidget);
      await shot(tester, 'dealer_played_$name');

      // The phone goes on: the next hand is covered.
      await tester.tap(find.byKey(const Key('next seat')));
      await settle(tester, 4);
      expect(title(tester), 'Player 2\'s cards · 7');
      expect(faces(find.byKey(const Key('peek'))), findsNothing);
      // Player 2 draws without looking.
      await move(tester, 'draw');
      await settle(tester, 10);
      expect(title(tester), 'Player 2\'s cards · 8');
      // Undo: the draw goes back.
      await tester.tap(find.byKey(const Key('dealer undo')));
      await settle(tester, 4);
      expect(title(tester), 'Player 2\'s cards · 7');
      await shot(tester, 'dealer_next_$name');

      // Leave and come back: the table's still there.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(wrap(const CardDealer(), account));
      await settle(tester);
      expect(find.byKey(const Key('deck setup')), findsNothing);
      expect(title(tester), 'Player 2\'s cards · 7');
      expect(tester.takeException(), isNull);
    });
  }

  for (final name in ['pixel9pro', 'small_land']) {
    testWidgets('one phone: Hold\'em, the flop, turn and river, then everyone shows ($name)', (tester) async {
      usePhone(tester, phones[name]!);
      await tester.pumpWidget(wrap(const CardDealer(), Account()..name = 'Luca'));
      await settle(tester);
      await tester.tap(find.byKey(const Key('deal')));
      await settle(tester, 40);
      expect(title(tester), 'Luca\'s cards · 2');
      expect(hint(tester), contains('hold your cards'));
      for (final (label, n) in [('Flop', 3), ('Turn', 4), ('River', 5)]) {
        expect(find.text(label), findsOneWidget);
        await tester.tap(find.byKey(const Key('dealer step')));
        await settle(tester, 20);
        expect(find.byKey(Key('board ${n - 1}')), findsOneWidget);
      }
      expect(find.byKey(const Key('dealer step')), findsNothing);
      expect(find.text('Away · 3'), findsOneWidget, reason: 'three burned');
      await shot(tester, 'dealer_holdem_$name');
      await tester.tap(find.byKey(const Key('dealer menu')));
      await settle(tester, 6);
      await tester.ensureVisible(find.text('Everyone shows their hand'));
      await settle(tester, 2);
      await tester.tap(find.text('Everyone shows their hand'));
      await settle(tester, 10);
      expect(find.byKey(const Key('shown p3')), findsOneWidget);
      await shot(tester, 'dealer_showdown_$name');
      await tester.tap(find.byKey(const Key('new hand')));
      await settle(tester, 40);
      expect(find.byKey(const Key('board 0')), findsNothing);
      expect(title(tester), 'Luca\'s cards · 2');
      expect(find.text('Flop'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('one phone: Blackjack shows totals, the house card turns up', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(wrap(const CardDealer(), Account()..name = 'Luca'));
    await settle(tester);
    await tester.ensureVisible(find.byKey(const Key('game blackjack')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('game blackjack')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('deal')));
    await settle(tester, 40);
    expect(find.textContaining('House · '), findsOneWidget);
    expect(find.textContaining('Luca · '), findsOneWidget);
    await move(tester, 'hit');
    await settle(tester, 10);
    await tester.tap(find.byKey(const Key('dealer step')));
    await settle(tester, 20);
    expect(find.textContaining('+'), findsNothing, reason: 'nothing face down now');
    await shot(tester, 'dealer_blackjack');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a party: the host deals, each phone sees only its own hand, the board on both', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final srv = FakeServer();
    final luca = PartyService(srv.player('luca'), account: Account()..name = 'Luca');
    final sam = PartyService(srv.player('sam'), account: Account()..name = 'Sam');
    Future<void> pump([int n = 10]) async {
      for (var i = 0; i < n; i++) {
        unawaited(srv.publish());
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> run(Future<void> Function() f) async {
      var done = false;
      unawaited(f().then((_) => done = true));
      for (var i = 0; i < 400 && !done; i++) {
        unawaited(srv.publish());
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(done, isTrue);
    }

    await run(luca.create);
    await run(() => sam.join(luca.code!));
    Widget phone(String key, PartyService p) => Expanded(
      child: KeyedSubtree(
        key: Key(key),
        child: wrap(const CardDealer(), p.account, party: p),
      ),
    );
    Finder on(String side, Finder f) => find.descendant(of: find.byKey(Key(side)), matching: f);
    String hintOn(String side) => tester.widget<Text>(on(side, find.byKey(const Key('dealer hint')))).data!;
    await tester.pumpWidget(
      RepaintBoundary(
        key: const Key('both'),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Row(children: [phone('host', luca), phone('guest', sam)]),
        ),
      ),
    );
    await pump(20);
    Future<void> both(String name) async {
      final dir = Platform.environment['SHOTS'];
      if (dir == null) return;
      final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('both')));
      final image = await box.toImage();
      final bytes = await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.png));
      Directory(dir).createSync(recursive: true);
      File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    }

    // The host sets up; the guest waits at the table.
    expect(on('host', find.byKey(const Key('deck setup'))), findsOneWidget);
    expect(on('guest', find.byKey(const Key('deck setup'))), findsNothing);
    expect(hintOn('guest'), 'Waiting for Luca to pick a game and deal');
    await both('dealer_party_setup');
    await tester.tap(on('host', find.byKey(const Key('deal'))));
    await pump(30);

    // Two cards each, face up on their own phone; never the other's.
    final hostCards = on('host', faces(find.byType(FannedHand)));
    final guestCards = on('guest', faces(find.byType(FannedHand)));
    expect(hostCards, findsNWidgets(2));
    expect(guestCards, findsNWidgets(2));
    Set<String> tokens(Finder f) => {for (final e in f.evaluate()) '${(e.widget as TableCardView).card}'};
    expect(tokens(hostCards).intersection(tokens(guestCards)), isEmpty);
    expect(on('guest', find.byKey(const Key('dealer step'))), findsNothing, reason: 'only the host deals');
    expect(hintOn('guest'), contains('Luca deals next: flop'));

    // The flop on both tables.
    await tester.tap(on('host', find.byKey(const Key('dealer step'))));
    await pump(20);
    expect(on('guest', find.byKey(const Key('board 2'))), findsOneWidget);
    expect(on('host', find.byKey(const Key('board 2'))), findsOneWidget);

    // Sam shows his hand: Luca sees it in front of him.
    final samHand = tokens(guestCards);
    await tester.tap(on('guest', find.byKey(const Key('move showHand'))));
    await pump(20);
    final shown = on('host', find.byKey(const Key('shown sam')));
    expect(shown, findsOneWidget);
    expect(tokens(faces(shown)), samHand);
    expect(on('guest', find.byKey(const Key('dealer undo'))), findsOneWidget);
    await both('dealer_party');

    // A new hand from the host: everything back, two each again.
    await tester.tap(on('host', find.byKey(const Key('new hand'))));
    await pump(30);
    expect(on('guest', faces(find.byType(FannedHand))), findsNWidgets(2));
    expect(on('host', find.byKey(const Key('shown sam'))), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await pump(4);
  });
}
