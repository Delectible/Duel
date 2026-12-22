import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/join_link.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/features/party/party_screen.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'online/fake_server.dart';
import 'online/social_fakes.dart';
import 'screens.dart';

/// The journeys in docs/dev/journeys.md, walked as a player would: a
/// first-timer opening an invite link, on each kind of screen. Ana's
/// device is on screen; Sam (the host) and Mia are driven by their
/// services. `SHOTS=dir` saves each step.
void main() {
  late FakeServer srv;
  late WidgetTester t;
  late Phone ana, sam, mia;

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

  Future<void> open(WidgetTester tester, {bool named = false}) async {
    t = tester;
    srv = socialServer();
    ana = Phone(srv, account: Account()..name = named ? 'Ana' : 'You');
    sam = Phone(srv, account: Account()..name = 'Sam');
    mia = Phone(srv, account: Account()..name = 'Mia');
    for (final p in [ana, sam, mia]) {
      p.social.start();
      await run(() => p.social.hello(force: true));
    }
    await tester.pumpWidget(
      DuelApp(
        account: ana.account,
        setup: PlaySetup(party: ana.party),
        party: ana.party,
        welcome: true,
      ),
    );
    await wait();
  }

  Future<void> close() async {
    await t.pumpWidget(const SizedBox());
    for (final p in [ana, sam, mia]) {
      p.dispose();
    }
    await t.pump(const Duration(seconds: 1));
  }

  /// 18 or over, the step before a name.
  Future<void> adult(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const Key('intro ok')));
    await tester.tap(find.byKey(const Key('intro ok')));
    await wait();
    expect(find.byKey(const Key('invite hello')), findsOneWidget, reason: 'still says whose party');
  }

  final sizes = {
    'small': phones['small']!,
    'pixel9pro': phones['pixel9pro']!,
    'small_land': phones['small_land']!,
    'laptop': desktops['laptop']!,
  };

  for (final MapEntry(key: device, value: size) in sizes.entries) {
    void use(WidgetTester tester) => device == 'laptop' ? useDesktop(tester, size) : usePhone(tester, size);

    testWidgets('$device: a first-timer opens an invite to Goofspiel', (tester) async {
      use(tester);
      await open(tester);
      expect(await run(() => sam.party.create()), isNull);
      JoinLink.arrived('/j/${sam.party.code!}');
      await wait(600);
      // Before a name: whose party the link leads to.
      expect(find.byKey(const Key('invite hello')), findsOneWidget);
      expect(find.text('Sam dealt you in'), findsOneWidget);
      await shot(tester, 'j1_${device}_0_age');
      await adult(tester);
      await shot(tester, 'j1_${device}_1_first_run');
      expect(find.text('Join Sam’s party'), findsOneWidget, reason: 'the button says where it leads');
      await tester.enterText(find.byKey(const Key('welcome name')), 'Ana');
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('welcome go')));
      await tester.tap(find.byKey(const Key('welcome go')));
      await wait(1500);
      expect(ana.party.partyId, sam.party.partyId);
      expect(find.byType(PartyScreen), findsOneWidget);
      expect(find.byKey(const Key('arrival')), findsOneWidget);
      expect(find.text('You’re in Sam’s party'), findsOneWidget);
      await shot(tester, 'j1_${device}_2_in_the_party');
      expect(await run(() => sam.party.start('gops')), isNull);
      await wait(1500);
      await shot(tester, 'j1_${device}_3_game_starts');
      expect(ana.party.inGame, isTrue);
      // Never played it: where the rules are, taking no taps.
      expect(find.byKey(const Key('first game hint')), findsOneWidget);
      expect(find.textContaining('New to Goofspiel'), findsOneWidget);
      await tester.pump(const Duration(seconds: 8));
      expect(find.byKey(const Key('first game hint')), findsNothing, reason: 'gone by itself');
      await close();
    });

    testWidgets('$device: the game was already on when the link was opened', (tester) async {
      use(tester);
      await open(tester);
      expect(await run(() => sam.party.create()), isNull);
      expect(await run(() => mia.party.join(sam.party.code!)), isNull);
      expect(await run(() => sam.party.start('gops')), isNull);
      JoinLink.arrived('/j/${sam.party.code!}');
      await wait(600);
      expect(find.textContaining('Goofspiel is on'), findsOneWidget);
      await shot(tester, 'j1_${device}_4a_first_run_game_on');
      await adult(tester);
      await tester.enterText(find.byKey(const Key('welcome name')), 'Ana');
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('welcome go')));
      await tester.tap(find.byKey(const Key('welcome go')));
      await wait(2000);
      expect(ana.party.partyId, sam.party.partyId);
      // No lobby, no Watch button: the table, watching.
      expect(ana.party.watching, isTrue);
      expect(ana.party.onScreen, isTrue, reason: 'the game is on screen');
      expect(find.byType(PartyScreen, skipOffstage: false), findsOneWidget, reason: 'one step back');
      await shot(tester, 'j1_${device}_4_joined_mid_game');
      await close();
    });
  }
}
