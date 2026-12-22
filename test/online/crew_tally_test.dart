import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/blocks.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/table/tally_line.dart';
import 'package:duel/features/party/party_screen.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';
import 'social_fakes.dart';

/// After the game and coming back (docs/dev/journeys.md, journeys 6 and
/// 7): the night's tally across a party's games, and the crew row that
/// gets the same people together again in one tap. Luca's device is on
/// screen; Sam (a friend) and Kit (met by a link, not a friend) are driven
/// by their services.
void main() {
  late FakeServer srv;
  late WidgetTester t;
  late Phone luca, sam, kit;
  late MemoryStore lucaStore;

  Future<void> wait([int ms = 300]) async {
    for (var i = 0; i < 4; i++) {
      unawaited(srv.publish());
      await t.pump(Duration(milliseconds: ms ~/ 4));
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

  Future<void> open(WidgetTester tester, Size size, {bool desktop = false}) async {
    t = tester;
    desktop ? useDesktop(tester, size) : usePhone(tester, size);
    srv = socialServer();
    lucaStore = MemoryStore();
    luca = Phone(srv, account: Account(store: lucaStore)..name = 'Luca');
    sam = Phone(srv, account: Account()..name = 'Sam');
    kit = Phone(srv, account: Account()..name = 'Kit');
    for (final p in [luca, sam, kit]) {
      p.social.start();
      await run(() => p.social.hello(force: true));
    }
    expect(await run(() => sam.social.friends.addByCode(luca.social.friendCode!)), isNull);
    await run(() => luca.social.friends.refresh());
    await tester.pumpWidget(
      DuelApp(
        account: luca.account,
        setup: PlaySetup(party: luca.party),
        party: luca.party,
      ),
    );
    await wait();
  }

  Future<void> close() async {
    await t.pumpWidget(const SizedBox());
    for (final p in [luca, sam, kit]) {
      p.dispose();
    }
    await t.pump(const Duration(seconds: 1));
  }

  for (final (name, size, desktop) in [
    ('small', phones['small']!, false),
    ('small_land', phones['small_land']!, false),
    ('laptop', desktops['laptop']!, true),
  ]) {
    testWidgets('$name: the crew from the last party is one tap from playing again', (tester) async {
      await open(tester, size, desktop: desktop);
      expect(find.byKey(const Key('crew')), findsNothing, reason: 'nobody yet');
      // An evening: Sam's party, Luca and Kit in it.
      expect(await run(() => sam.party.create()), isNull);
      expect(await run(() => luca.party.join(sam.party.code!)), isNull);
      expect(await run(() => kit.party.join(sam.party.code!)), isNull);
      await wait(600);
      expect(luca.account.crew.map((m) => m.name), unorderedEquals(['Sam', 'Kit']));
      expect(find.byKey(const Key('crew')), findsNothing, reason: 'not while in a party');
      // Kit goes early, then everyone: Kit is still one of the crew.
      expect(await run(() => kit.party.leave()), isNull);
      await wait(600);
      expect(await run(() => luca.party.leave()), isNull);
      expect(await run(() => sam.party.leave()), isNull);
      await wait(600);
      expect(luca.account.crew.map((m) => m.name), unorderedEquals(['Sam', 'Kit']));

      // Home, later: the row.
      expect(find.byKey(const Key('crew')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('crew names'))).data,
        anyOf('Sam and Kit', 'Kit and Sam'),
      );
      await shot(tester, 'j6_crew_row_$name');
      await tester.tap(find.byKey(const Key('crew go')));
      await wait(1500);
      // One tap: a party, Sam (a friend) invited, the party screen with
      // its link for Kit.
      expect(luca.party.inParty, isTrue);
      expect(luca.party.isHost, isTrue);
      await run(() => sam.social.friends.refresh());
      expect(sam.social.friends.invites.map((i) => i.party), [luca.party.partyId]);
      await run(() => kit.social.friends.refresh());
      expect(kit.social.friends.invites, isEmpty, reason: 'only friends are notified');
      expect(find.byType(PartyScreen), findsOneWidget);
      expect(find.textContaining('Invited Sam. Kit needs the link.'), findsOneWidget);
      expect(find.byKey(const Key('share link')), findsOneWidget);
      await shot(tester, 'j6_crew_dealt_in_$name');
      expect(tester.takeException(), isNull);
      await close();
    });
  }

  testWidgets('the crew row can be told to forget them, and survives a restart otherwise', (tester) async {
    await open(tester, phones['small']!);
    expect(await run(() => sam.party.create()), isNull);
    expect(await run(() => luca.party.join(sam.party.code!)), isNull);
    await wait(600);
    expect(await run(() => luca.party.leave()), isNull);
    await wait(600);
    // Saved with the account.
    final again = Account(store: lucaStore);
    expect(again.crew.single.name, 'Sam');
    await tester.tap(find.byKey(const Key('crew forget')));
    await wait();
    expect(find.byKey(const Key('crew')), findsNothing);
    expect(luca.account.crew, isEmpty);
    await close();
  });

  testWidgets('someone blocked since the last party is not asked back', (tester) async {
    await open(tester, phones['small']!);
    expect(await run(() => sam.party.create()), isNull);
    expect(await run(() => luca.party.join(sam.party.code!)), isNull);
    await wait(600);
    expect(await run(() => luca.party.leave()), isNull);
    await wait(600);
    expect(find.byKey(const Key('crew')), findsOneWidget);
    expect(await run(() => Blocks.of(luca.party)!.set(sam.party.uid!, on: true)), isNull);
    await wait();
    expect(find.byKey(const Key('crew')), findsNothing);
    await close();
  });

  testWidgets('the night’s tally: each finished game counts, in the lobby and on home', (tester) async {
    await open(tester, phones['small']!);
    expect(await run(() => luca.party.create()), isNull);
    expect(await run(() => sam.party.join(luca.party.code!)), isNull);
    await wait(600);
    expect(TallyLine.standings(luca.party), isEmpty);
    expect(find.byKey(const Key('tally')), findsNothing);
    // In the lobby with company: the QR is a tap away for the next arrival.
    Navigator.of(
      tester.element(find.byType(Scaffold).last),
    ).push(MaterialPageRoute<void>(builder: (_) => const PartyScreen()));
    await wait(900);
    expect(find.byKey(const Key('party qr')), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('show qr')));
    await tester.tap(find.byKey(const Key('show qr')));
    await wait();
    expect(find.byKey(const Key('party qr')), findsOneWidget);
    await shot(tester, 'j5_qr_with_company');
    // Game one: Sam walks out of a one-on-one, so it's Luca's.
    expect(await run(() => luca.party.start('connect4')), isNull);
    await wait(900);
    expect(await run(() => sam.party.forfeit()), isNull);
    await wait(900);
    expect(TallyLine.standings(luca.party), [('You', 1), ('Sam', 0)]);
    expect(TallyLine.standings(sam.party), [('Luca', 1), ('You', 0)]);
    // Under the end card, as it stands now.
    await wait(4000);
    expect(find.text('Tonight: You 1 · Sam 0'), findsOneWidget);
    await shot(tester, 'j6_tally_end_card');
    // Game two goes the other way.
    await tester.tap(find.byKey(const Key('over leave')));
    await wait(900);
    expect(await run(() => luca.party.start('connect4')), isNull);
    await wait(900);
    expect(await run(() => luca.party.forfeit()), isNull);
    await wait(900);
    expect(TallyLine.games(luca.party), 2);
    Navigator.of(tester.element(find.byType(Scaffold).last)).popUntil((r) => r.isFirst);
    await wait(900);
    expect(find.text('Tonight: You 1 · Sam 1'), findsOneWidget, reason: 'on home');
    await tester.ensureVisible(find.byKey(const Key('tally')));
    await shot(tester, 'j6_tally_home');
    // The next day it's a new night.
    final at = (luca.party.party!['tally'] as Map)['at'] as int;
    final later = DateTime.fromMillisecondsSinceEpoch(at).add(const Duration(hours: 9));
    expect(TallyLine.standings(luca.party, now: later), isEmpty);
    await close();
  });
}
