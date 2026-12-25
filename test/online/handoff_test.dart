import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/legal.dart';
import 'package:duel/core/online/handoff_link.dart';
import 'package:duel/core/online/screen_kind.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/features/friends/link_device.dart';
import 'package:duel/features/home/get_the_app.dart';
import 'package:duel/features/party/party_screen.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';
import 'social_fakes.dart';

/// Browser to app as the same player (docs/dev/journeys.md, journey 4):
/// Ana played in a browser and is in Sam's party; the app, new on her
/// phone, opens the browser's handoff link and is Ana, in that party.
void main() {
  late FakeServer srv;
  late WidgetTester t;
  late Phone browser, app, sam;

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

  /// Ana's browser in Sam's party; the app ([named]: someone already
  /// plays on it) on screen.
  Future<void> open(WidgetTester tester, {String? named, Size? size}) async {
    t = tester;
    usePhone(tester, size ?? phones['small']!);
    srv = socialServer();
    browser = Phone(srv, account: Account()..name = 'Ana', label: 'Browser', platform: 'web');
    sam = Phone(srv, account: Account()..name = 'Sam');
    app = Phone(srv, account: Account()..name = named ?? 'You');
    for (final p in [browser, sam, app]) {
      p.social.start();
      await run(() => p.social.hello(force: true));
    }
    expect(await run(() => sam.party.create()), isNull);
    expect(await run(() => browser.party.join(sam.party.code!)), isNull);
    await tester.pumpWidget(
      DuelApp(
        account: app.account,
        setup: PlaySetup(party: app.party),
        party: app.party,
        welcome: true,
      ),
    );
    await wait();
  }

  Future<void> close() async {
    await t.pumpWidget(const SizedBox());
    for (final p in [browser, sam, app]) {
      p.dispose();
    }
    await t.pump(const Duration(seconds: 1));
  }

  test('handoff links: the code from a path or a whole address', () {
    expect(HandoffLink.codeIn('/l/abcd2345'), 'ABCD2345');
    expect(HandoffLink.codeIn(HandoffLink.url('ABCD2345')), 'ABCD2345');
    for (final no in [null, '/', '/l/', '/l/ABC', '/j/ABCD23', '/l/ABCD2345/x', 'ABCD2345']) {
      expect(HandoffLink.codeIn(no), isNull, reason: '$no');
    }
    expect(HandoffLink.codeFrom('ABCD2345'), 'ABCD2345');
    expect(HandoffLink.codeFrom('https://duel.darkroomcamera.app/l/abcd2345'), 'ABCD2345');
    // An Android browser's button: the app, or Google Play.
    final intent = HandoffLink.intent('ABCD2345');
    expect(intent, startsWith('intent://duel.darkroomcamera.app/l/ABCD2345#Intent;scheme=https;'));
    expect(intent, contains('package=com.dingo.duel'));
    expect(intent, contains('browser_fallback_url=https%3A%2F%2Fplay.google.com'));
  });

  testWidgets('a new install opens the link: it is Ana, in Sam’s party, with nothing typed', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('first step')), findsOneWidget, reason: 'nobody yet');
    final link = await run(() => browser.social.linkOut());
    expect(HandoffLink.arrived(HandoffLink.url(link.code)), isTrue);
    await wait(2500);
    expect(HandoffLink.pending.value, isNull, reason: 'taken');
    expect(app.auth.currentUid, browser.auth.currentUid, reason: 'the same player');
    expect(app.account.name, 'Ana');
    // Once on each device, whoever it is: 18 or over.
    expect(find.byType(PartyScreen), findsNothing, reason: 'the question comes first');
    await tester.tap(find.byKey(const Key('intro ok')));
    await wait(1200);
    expect(find.text('Welcome to Duel'), findsNothing, reason: 'no name to give');
    expect(app.party.partyId, sam.party.partyId, reason: 'in the party the browser is in');
    expect(find.byType(PartyScreen), findsOneWidget);
    await shot(tester, 'j4_app_after_handoff');
    // Sam still sees one Ana.
    expect(sam.party.members.length, 2);

    // The code was good for that once.
    final devices = await run(() => app.social.devices());
    expect(devices.length, 2);
    expect(srv.store.docs['links/${link.code}'], isNull);
    await close();
  });

  testWidgets('the same code a second time, or after ten minutes: refused by the referee', (tester) async {
    await open(tester);
    final link = await run(() => browser.social.linkOut());
    final eve = Phone(srv);
    eve.social.start();
    srv.now = srv.now.add(const Duration(minutes: 11));
    expect(await run(() => eve.social.linkIn(link.code)), contains('Codes last 10 minutes'));
    final fresh = await run(() => browser.social.linkOut());
    expect(await run(() => app.social.linkIn(fresh.code)), isNull);
    expect(await run(() => eve.social.linkIn(fresh.code)), isNotNull, reason: 'used once');
    expect(eve.auth.currentUid, isNot(browser.auth.currentUid));
    eve.dispose();
    await close();
  });

  testWidgets('a phone someone already plays on asks before it changes hands', (tester) async {
    await open(tester, named: 'Kit');
    final mine = app.auth.currentUid;
    final link = await run(() => browser.social.linkOut());
    HandoffLink.arrived('/l/${link.code}');
    await wait(600);
    expect(find.text('Carry on here?'), findsOneWidget);
    await shot(tester, 'j4_app_asks_first');
    await tester.tap(find.byKey(const Key('stay')));
    await wait(600);
    expect(app.auth.currentUid, mine);
    expect(app.account.name, 'Kit');
    // The code is still good: they change their mind.
    HandoffLink.arrived('/l/${link.code}');
    await wait(600);
    await tester.tap(find.byKey(const Key('leave')));
    await wait(2500);
    expect(app.auth.currentUid, browser.auth.currentUid);
    expect(app.account.name, 'Ana');
    await close();
  });

  for (final (name, size, kind) in [
    ('small', phones['small']!, ScreenKind.phone),
    ('small_land', phones['small_land']!, ScreenKind.phone),
    ('laptop', desktops['laptop']!, ScreenKind.desktop),
  ]) {
    testWidgets('$name: the browser offers the app as the same player: a button, a QR, a code', (
      tester,
    ) async {
      t = tester;
      kind == ScreenKind.desktop ? useDesktop(tester, size) : usePhone(tester, size);
      ScreenKind.debugHere = kind;
      addTearDown(() => ScreenKind.debugHere = null);
      Legal.playPublic = true;
      addTearDown(() => Legal.playPublic = false);
      final opened = <String>[];
      final before = LinkCodeCard.open;
      LinkCodeCard.open = (url) async => opened.add(url);
      addTearDown(() => LinkCodeCard.open = before);
      srv = socialServer();
      browser = Phone(srv, account: Account()..name = 'Ana', label: 'Browser', platform: 'web');
      browser.social.start();
      await run(() => browser.social.hello(force: true));
      await tester.pumpWidget(
        DuelApp(
          account: browser.account,
          setup: PlaySetup(party: browser.party),
          party: browser.party,
        ),
      );
      await wait();
      // Home's line in the browser (shown there only: put on screen here).
      final home = tester.element(find.text('Pick a game'));
      unawaited(
        Navigator.of(home).push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: SafeArea(child: GetTheApp(web: true, onApple: false))),
          ),
        ),
      );
      await wait(600);
      expect(find.byKey(const Key('continue in app')), findsOneWidget);
      await shot(tester, 'j4_browser_line_$name');
      await tester.tap(find.byKey(const Key('continue in app go')));
      await wait(900);
      expect(find.byType(HandoffScreen), findsOneWidget);
      final code = tester.widget<Text>(find.byKey(const Key('link code'))).data!;
      expect(code.length, 8);
      expect(find.byKey(const Key('link qr')), findsOneWidget);
      expect(tester.widget<QrPicture>(find.byKey(const Key('link qr'))).text, HandoffLink.url(code));
      await shot(tester, 'j4_browser_handoff_$name');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      browser.dispose();
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('an Android phone’s browser: Open Duel sends the link that opens the app or the store', (
    tester,
  ) async {
    t = tester;
    usePhone(tester, phones['small']!);
    final opened = <String>[];
    final before = LinkCodeCard.open;
    LinkCodeCard.open = (url) async => opened.add(url);
    addTearDown(() => LinkCodeCard.open = before);
    srv = socialServer();
    browser = Phone(srv, account: Account()..name = 'Ana', label: 'Browser', platform: 'web');
    browser.social.start();
    await run(() => browser.social.hello(force: true));
    await tester.pumpWidget(
      DuelApp(
        account: browser.account,
        setup: PlaySetup(party: browser.party),
        party: browser.party,
      ),
    );
    await wait();
    unawaited(
      Navigator.of(tester.element(find.text('Pick a game'))).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(
            body: SafeArea(child: SingleChildScrollView(child: LinkCodeCard(start: true, appButton: true))),
          ),
        ),
      ),
    );
    await wait(900);
    final code = tester.widget<Text>(find.byKey(const Key('link code'))).data!;
    await tester.tap(find.byKey(const Key('link open app')));
    await wait();
    expect(opened, [HandoffLink.intent(code)]);
    await shot(tester, 'j4_browser_open_duel');
    await tester.pumpWidget(const SizedBox());
    browser.dispose();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the app’s Link it takes a pasted handoff link', (tester) async {
    await open(tester);
    final link = await run(() => browser.social.linkOut());
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': HandoffLink.url(link.code)};
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.tap(find.byKey(const Key('intro ok')));
    await wait();
    await tester.ensureVisible(find.byKey(const Key('welcome link go')));
    await tester.tap(find.byKey(const Key('welcome link go')));
    await wait(900);
    await tester.ensureVisible(find.byKey(const Key('link paste')));
    await tester.tap(find.byKey(const Key('link paste')));
    await wait(2500);
    expect(app.auth.currentUid, browser.auth.currentUid);
    expect(app.account.name, 'Ana');
    await close();
  });
}
