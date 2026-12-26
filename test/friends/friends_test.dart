import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/join_link.dart';
import 'package:duel/core/online/push.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/session/seats.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/friends/friends_screen.dart';
import 'package:duel/features/friends/link_device.dart';
import 'package:duel/features/home/home_screen.dart';
import 'package:duel/features/party/party_screen.dart';
import 'package:duel/features/settings/settings_screen.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../online/fake_server.dart';
import '../online/social_fakes.dart';
import '../screens.dart';

/// Friends, notifications and linked devices on screen: Luca's phone is
/// the one showing, Sam's is driven by its services.
void main() {
  late FakeServer srv;
  late WidgetTester t;
  late Phone luca, sam;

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

  /// Luca's app on screen, Sam's phone online; [friends]: Sam has added
  /// Luca by code.
  Future<void> open(
    WidgetTester tester,
    Size size, {
    bool friends = true,
    bool dark = false,
    bool welcome = false,
  }) async {
    t = tester;
    usePhone(tester, size);
    srv = socialServer();
    final account = Account()..theme = dark ? ThemeChoice.dark : ThemeChoice.light;
    if (!welcome) account.name = 'Luca';
    // The step before the name (18 or over, the Terms): passed.
    account.setDeviceNote('age', 'yes');
    luca = Phone(srv, account: account);
    sam = Phone(srv, account: Account()..name = 'Sam');
    for (final p in [luca, sam]) {
      p.social.start();
      await run(() => p.social.hello(force: true));
    }
    if (friends) expect(await run(() => sam.social.friends.addByCode(luca.social.friendCode!)), isNull);
    await tester.pumpWidget(
      DuelApp(
        account: luca.account,
        setup: PlaySetup(party: luca.party),
        party: luca.party,
        welcome: welcome,
      ),
    );
    await wait();
  }

  Future<void> close() async {
    await t.pumpWidget(const SizedBox());
    luca.dispose();
    sam.dispose();
    await t.pump(const Duration(seconds: 1));
  }

  Future<void> go(Widget screen) async {
    unawaited(
      Navigator.of(t.element(find.byType(HomeScreen))).push(MaterialPageRoute<void>(builder: (_) => screen)),
    );
    await wait(600);
  }

  for (final dark in [false, true]) {
    final look = dark ? 'dark' : 'light';
    for (final MapEntry(key: phone, value: size) in phones.entries) {
      testWidgets('$phone $look: friends, linking devices, your devices', (tester) async {
        addTearDown(() => Toon.dark = false);
        await open(tester, size, dark: dark);
        expect(Toon.dark, dark);

        await go(const FriendsScreen());
        expect(find.byKey(const Key('friend Sam')), findsOneWidget);
        expect(find.byKey(const Key('online Sam true')), findsOneWidget);
        expect(find.text(luca.social.friendCode!), findsWidgets);
        await shot(tester, 'friends_${phone}_$look');
        Navigator.of(tester.element(find.byType(FriendsScreen))).pop();
        await wait(600);

        await go(const SettingsScreen());
        await tester.scrollUntilVisible(
          find.byKey(const Key('devices')),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await shot(tester, 'settings_devices_${phone}_$look');
        Navigator.of(tester.element(find.byType(SettingsScreen))).pop();
        await wait(600);

        await go(const LinkOutScreen());
        expect(find.byKey(const Key('link code')), findsOneWidget);
        await shot(tester, 'link_out_${phone}_$look');
        final code = (tester.widget(find.byKey(const Key('link code'))) as Text).data!;
        Navigator.of(tester.element(find.byType(LinkOutScreen))).pop();
        await wait(600);

        await go(const LinkInScreen());
        expect(find.byKey(const Key('link here')), findsOneWidget);
        await shot(tester, 'link_in_${phone}_$look');
        Navigator.of(tester.element(find.byType(LinkInScreen))).pop();
        await wait(600);

        // A tablet joins Luca: both are listed.
        final tablet = Phone(srv, label: 'Android tablet');
        tablet.social.start();
        await run(() => tablet.social.hello(force: true));
        expect(await run(() => tablet.social.linkIn(code)), isNull);
        await go(const DevicesScreen());
        expect(find.byKey(Key('device ${luca.ids.installId}')), findsOneWidget);
        expect(find.byKey(Key('device ${tablet.ids.installId}')), findsOneWidget);
        expect(find.text('Android phone (this one)'), findsOneWidget);
        expect(find.byKey(const Key('link code field')), findsOneWidget, reason: 'all on one screen');
        await tester.ensureVisible(find.byKey(const Key('link out')));
        await tester.tap(find.byKey(const Key('link out')));
        await wait(600);
        expect(find.byKey(const Key('link code')), findsOneWidget);
        await tester.ensureVisible(find.byKey(const Key('link copy')));
        await tester.tap(find.byKey(const Key('link copy')));
        await wait();
        expect(find.text('Code copied'), findsOneWidget);
        await shot(tester, 'devices_${phone}_$look');
        tablet.dispose();
        await close();
      });
    }
  }

  testWidgets('add by code, invite a friend, remove them', (tester) async {
    await open(tester, phones['small']!, friends: false);
    await go(const FriendsScreen());
    expect(find.byKey(const Key('friend Sam')), findsNothing);
    await tester.enterText(find.byKey(const Key('friend code field')), sam.social.friendCode!);
    await tester.tap(find.byKey(const Key('add friend')));
    await wait(600);
    expect(find.byKey(const Key('friend Sam')), findsOneWidget);
    await run(() => sam.social.friends.refresh());
    expect(sam.social.friends.list.map((f) => f.name), ['Luca'], reason: 'mutual');

    await tester.tap(find.byKey(const Key('invite Sam')));
    await wait(600);
    expect(find.byType(PartyScreen), findsOneWidget);
    expect(luca.party.inParty, isTrue, reason: 'inviting made a party');
    // Over to the party (a jump): back goes up to home, not back to Friends.
    expect(find.byType(FriendsScreen, skipOffstage: false), findsNothing);
    await tester.binding.handlePopRoute();
    await wait(600);

    await wait(1500);
    expect(find.byType(PartyScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
    await go(const FriendsScreen());
    await tester.tap(find.byKey(const Key('friend menu Sam')));
    await wait(600);
    await tester.tap(find.byKey(const Key('menu remove')));
    await wait(600);
    await tester.tap(find.byKey(const Key('confirm remove')));
    await wait(600);
    expect(find.byKey(const Key('friend Sam')), findsNothing);
    await close();
  });

  testWidgets('tapping an invite joins the party', (tester) async {
    await open(tester, phones['small']!);
    expect(await run(() => sam.social.friends.invite(luca.auth.currentUid!)), isNull);
    final data = {'kind': 'invite', 'code': sam.party.code!, 'party': sam.party.partyId!, 'from': 'Sam'};
    luca.push.tap(data);
    await wait(1200);
    expect(luca.party.partyId, sam.party.partyId);
    expect(find.byType(PartyScreen), findsOneWidget);
    await close();
  });

  testWidgets('an invite while in another party asks first', (tester) async {
    await open(tester, phones['pixel9pro_land']!);
    expect(await run(() => luca.party.create()), isNull);
    expect(await run(() => sam.social.friends.invite(luca.auth.currentUid!)), isNull);
    luca.push.tap({'kind': 'invite', 'code': sam.party.code!, 'party': sam.party.partyId!, 'from': 'Sam'});
    await wait(600);
    expect(find.text('Join Sam?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('leave and join')));
    await wait(1200);
    expect(luca.party.partyId, sam.party.partyId);
    expect(find.byType(PartyScreen), findsOneWidget);
    await close();
  });

  testWidgets('an invite while at a table or a bot game: asks, gets up, then joins', (tester) async {
    await open(tester, phones['small']!);
    expect(await run(() => sam.social.friends.invite(luca.auth.currentUid!)), isNull);
    var left = 0;
    final owner = Object();
    Seats.hold(
      owner,
      HeldSeat(name: 'your Crazy Eights game', cost: () => 'It counts as a loss.', leave: () async => left++),
    );
    addTearDown(() => Seats.release(owner));
    final data = {'kind': 'invite', 'code': sam.party.code!, 'party': sam.party.partyId!, 'from': 'Sam'};
    luca.push.tap(data);
    await wait(600);
    expect(find.text('Join Sam?'), findsOneWidget);
    expect(find.textContaining('You leave your Crazy Eights game'), findsOneWidget);
    // Stay: nothing changes.
    await tester.tap(find.byKey(const Key('stay')));
    await wait(600);
    expect(luca.party.inParty, isFalse);
    expect(left, 0);
    expect(Seats.current, isNotNull);
    // Join: up from the game first, then into the party.
    luca.push.tap(data);
    await wait(600);
    await tester.tap(find.byKey(const Key('leave')));
    await wait(1200);
    expect(left, 1);
    expect(Seats.current, isNull);
    expect(luca.party.partyId, sam.party.partyId);
    await close();
  });

  for (final dark in [false, true]) {
    for (final MapEntry(key: phone, value: size) in phones.entries) {
      testWidgets('$phone ${dark ? 'dark' : 'light'}: a new party shows its link as a QR', (tester) async {
        addTearDown(() => Toon.dark = false);
        await open(tester, size, dark: dark);
        expect(await run(() => luca.party.create()), isNull);
        await go(const PartyScreen());
        expect(find.byKey(const Key('party qr')), findsOneWidget);
        expect(find.byKey(const Key('share link')), findsOneWidget);
        await shot(tester, 'party_alone_${phone}_${dark ? 'dark' : 'light'}');
        await close();
      });
    }
  }

  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('$phone: Your party with no party: Quick invite, Join a party', (tester) async {
      await open(tester, size);
      // More friends than fit on a row; Luca invites Fay most (else last,
      // by name).
      final more = [
        for (final name in ['Ana', 'Ben', 'Cy', 'Dee', 'Eli', 'Fay'])
          Phone(srv, account: Account()..name = name),
      ];
      for (final p in more) {
        p.social.start();
        await run(() => p.social.hello(force: true));
        expect(await run(() => p.social.friends.addByCode(luca.social.friendCode!)), isNull);
      }
      final fay = more.last.auth.currentUid!;
      luca.account
        ..invitedFriend(fay)
        ..invitedFriend(fay);
      // "New friend" banners: out of the way.
      await wait(11000);
      await go(const PartyScreen());
      await wait(600);
      Future<void> see(Finder f) =>
          tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
      await see(find.text('Quick invite'));
      await tester.pump();
      await shot(tester, 'party_none_$phone');
      final tiles = find.descendant(of: find.byKey(const Key('quick invite')), matching: find.byType(Text));
      final names = [for (final t in tester.widgetList<Text>(tiles)) t.data];
      expect(names.first, 'Fay', reason: 'the one Luca invites most');
      expect(names.last, 'Others', reason: '7 friends: not all fit');
      expect(names.length, lessThan(8));
      await see(find.text('Got a code?'));
      expect(find.text('Join a party'), findsOneWidget);
      await shot(tester, 'party_none_join_$phone');

      // Inviting from here starts a party that picks games the chosen way.
      await tester.ensureVisible(find.byKey(const Key('mode vote')));
      await tester.tap(find.byKey(const Key('mode vote')));
      await wait();
      await tester.ensureVisible(find.byKey(const Key('quick Fay')));
      await tester.tap(find.byKey(const Key('quick Fay')));
      await wait(1200);
      expect(luca.party.inParty, isTrue);
      expect(luca.party.mode, 'vote');
      expect(luca.account.invitedCount(fay), 3);
      expect(find.textContaining('Invited Fay'), findsOneWidget);
      await wait(6000); // the note goes
      // In the party: the friends still to come, Others opens the rest.
      expect(find.text('Quick invite'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('party friends')));
      await tester.tap(find.byKey(const Key('party friends')));
      await wait(600);
      expect(find.byType(FriendsScreen), findsOneWidget);
      expect(find.byKey(const Key('friend code box')), findsOneWidget);
      await shot(tester, 'friends_in_party_$phone');
      for (final p in more) {
        p.dispose();
      }
      await close();
    });
  }

  testWidgets('a few friends: all of them, then Friends', (tester) async {
    await open(tester, phones['pixel9pro']!);
    await go(const PartyScreen());
    await wait(600);
    expect(find.byKey(const Key('quick Sam')), findsOneWidget);
    final label = tester.widget<Text>(
      find.descendant(of: find.byKey(const Key('party friends')), matching: find.byType(Text)),
    );
    expect(label.data, 'Friends');
    await close();
  });

  testWidgets('the host changes how games are picked, between games', (tester) async {
    await open(tester, phones['pixel9pro']!);
    expect(await run(() => luca.party.create()), isNull);
    expect(await run(() => sam.party.join(luca.party.code!)), isNull);
    await go(const PartyScreen());
    await wait(600);
    expect(find.text('Who picks the games?'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('party mode first')));
    await tester.tap(find.byKey(const Key('party mode first')));
    await wait(600);
    expect(luca.party.mode, 'first');
    expect(sam.party.mode, 'first', reason: 'everyone sees it');
    // A game on: it waits for the next one.
    expect(await run(() => sam.party.start('connect4')), isNull);
    await wait(600);
    expect(luca.party.playing, isTrue);
    final host = tester.widget<ToonButton>(find.byKey(const Key('party mode host'), skipOffstage: false));
    expect(host.onPressed, isNull);
    await close();
  });

  testWidgets('a join link (/j/CODE) joins that party', (tester) async {
    await open(tester, phones['small']!);
    expect(await run(() => sam.party.create()), isNull);
    expect(JoinLink.arrived('/j/${sam.party.code!.toLowerCase()}'), isTrue);
    await wait(1200);
    expect(JoinLink.pending.value, isNull, reason: 'taken');
    expect(luca.party.partyId, sam.party.partyId);
    expect(find.byType(PartyScreen), findsOneWidget);
    // The party's own link and QR, to send on.
    expect(find.byKey(const Key('share link')), findsOneWidget);
    await close();
  });

  testWidgets('a join link on a first open: name, then straight into the party', (tester) async {
    await open(tester, phones['small']!, friends: false, welcome: true);
    expect(await run(() => sam.party.create()), isNull);
    JoinLink.arrived('/j/${sam.party.code!}');
    await wait(600);
    expect(find.text('Welcome to Duel'), findsOneWidget, reason: 'the name first');
    expect(luca.party.inParty, isFalse);
    await tester.enterText(find.byKey(const Key('welcome name')), 'Ana');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('welcome go')));
    await tester.tap(find.byKey(const Key('welcome go')));
    await wait(1500);
    expect(luca.party.partyId, sam.party.partyId);
    expect(find.byType(PartyScreen), findsOneWidget);
    expect(find.byKey(const Key('leave and join')), findsNothing, reason: 'nothing to confirm');
    await close();
  });

  testWidgets('a join link while the party has a helper open: the name, then straight into it', (
    tester,
  ) async {
    await open(tester, phones['small']!, friends: false, welcome: true);
    expect(await run(() => sam.party.create()), isNull);
    expect(await run(() => sam.party.helperCall(kind: 'bank', panel: 'setup')), isNull);
    JoinLink.arrived('/j/${sam.party.code!}');
    await wait(600);
    await tester.enterText(find.byKey(const Key('welcome name')), 'Ana');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('welcome go')));
    await tester.tap(find.byKey(const Key('welcome go')));
    await wait(1500);
    expect(luca.party.partyId, sam.party.partyId);
    // In Bank! at the table, following Sam, not on the party screen.
    expect(find.text('Waiting for Sam to start'), findsOneWidget);
    expect(find.byType(PartyScreen), findsNothing);
    await shot(tester, 'join_link_helper');
    await close();
  });

  testWidgets('a friend link (/f/CODE) adds them and says so', (tester) async {
    await open(tester, phones['small']!);
    expect(FriendLink.arrived(FriendLink.url(sam.social.friendCode!)), isTrue);
    await wait(1200);
    expect(FriendLink.pending.value, isNull, reason: 'taken');
    expect(luca.social.friends.isFriend(sam.auth.currentUid!), isTrue);
    expect(find.textContaining('friends now'), findsOneWidget);
    await close();
  });

  testWidgets('a join link while in another party asks first', (tester) async {
    await open(tester, phones['pixel9pro']!);
    expect(await run(() => luca.party.create()), isNull);
    expect(await run(() => sam.party.create()), isNull);
    JoinLink.arrived('https://duel.dingodigital.app/j/${sam.party.code!}');
    await wait(600);
    expect(find.byKey(const Key('leave and join')), findsOneWidget);
    await tester.tap(find.byKey(const Key('stay in party')));
    await wait(600);
    expect(luca.party.partyId, isNot(sam.party.partyId));
    await close();
  });

  testWidgets('a notification while the app is open shows a banner with Join', (tester) async {
    await open(tester, phones['small']!);
    expect(await run(() => sam.social.friends.invite(luca.auth.currentUid!)), isNull);
    luca.push.arrive(
      PushNote(
        title: 'Sam invites you to play',
        body: 'Tap to join their party.',
        data: {'kind': 'invite', 'code': sam.party.code!, 'party': sam.party.partyId!, 'from': 'Sam'},
      ),
    );
    await wait();
    expect(find.byKey(const Key('push banner')), findsOneWidget);
    await shot(tester, 'push_banner');
    await tester.tap(find.byKey(const Key('banner open')));
    await wait(1200);
    expect(find.byKey(const Key('push banner')), findsNothing);
    expect(luca.party.partyId, sam.party.partyId);
    await close();
  });

  testWidgets('an invite with no push (the browser) still shows a banner with Join', (tester) async {
    await open(tester, phones['small']!);
    expect(await run(() => sam.social.friends.invite(luca.auth.currentUid!)), isNull);
    await wait();
    expect(find.byKey(const Key('push banner')), findsOneWidget);
    await tester.tap(find.byKey(const Key('banner open')));
    await wait(1200);
    expect(luca.party.partyId, sam.party.partyId);
    await close();
  });

  testWidgets('an invite waits in Friends with Join; asking again only reminds', (tester) async {
    await open(tester, phones['small']!);
    expect(await run(() => sam.social.friends.invite(luca.auth.currentUid!)), isNull);
    expect(sam.social.friends.reminded, isFalse);
    expect(await run(() => sam.social.friends.invite(luca.auth.currentUid!)), isNull);
    expect(sam.social.friends.reminded, isTrue, reason: 'same party: no second notification');
    await wait();
    await go(const FriendsScreen());
    expect(find.byKey(const Key('invite from Sam')), findsOneWidget);
    await shot(tester, 'friends_invite');
    await tester.tap(find.byKey(const Key('join Sam')));
    await wait(1200);
    expect(luca.party.partyId, sam.party.partyId);
    expect(find.byType(PartyScreen), findsOneWidget);
    await close();
  });

  testWidgets('an invite older than five minutes has run out', (tester) async {
    await open(tester, phones['small']!);
    expect(await run(() => sam.social.friends.invite(luca.auth.currentUid!)), isNull);
    final old = DateTime.now().subtract(const Duration(minutes: 6)).millisecondsSinceEpoch;
    luca.push.tap({
      'kind': 'invite',
      'code': sam.party.code!,
      'party': sam.party.partyId!,
      'from': 'Sam',
      'at': '$old',
    });
    await wait(600);
    expect(luca.party.partyId, isNot(sam.party.partyId));
    expect(find.textContaining('run out'), findsOneWidget);
    await close();
  });

  testWidgets("linking this phone to Sam's player; Sam's phone stays linked", (tester) async {
    await open(tester, phones['small']!);
    final samUid = sam.auth.currentUid!;
    sam.account.rivalResult('Bob', won: true);
    final (:code, until: _) = await run(() => sam.social.linkOut());
    await go(const LinkInScreen());
    await tester.enterText(find.byKey(const Key('link code field')), code);
    await tester.tap(find.byKey(const Key('link here')));
    await wait(1200);
    expect(luca.auth.currentUid, samUid);
    expect(luca.account.name, 'Sam');
    expect(luca.account.rivalRecord('Bob').wins, 1);
    expect(find.byType(LinkInScreen), findsNothing);
    expect(find.text('Welcome back, Sam!'), findsOneWidget);

    // Sam's phone carries on as Sam.
    await run(() => sam.social.hello(force: true));
    await wait();
    expect(sam.auth.currentUid, samUid);
    expect(sam.social.notice, isNull);
    await close();
  });

  testWidgets('removing a device, with a confirm; the removed one says so', (tester) async {
    await open(tester, phones['pixel9pro_land']!);
    final (:code, until: _) = await run(() => luca.social.linkOut());
    expect(await run(() => sam.social.linkIn(code)), isNull);
    await go(const DevicesScreen());
    final samDevice = Key('device ${sam.ids.installId}');
    expect(find.byKey(samDevice), findsOneWidget);
    await tester.tap(find.byKey(Key('remove device ${sam.ids.installId}')));
    await wait();
    await tester.tap(find.byKey(const Key('cancel remove device')));
    await wait();
    expect(find.byKey(samDevice), findsOneWidget);
    await tester.tap(find.byKey(Key('remove device ${sam.ids.installId}')));
    await wait();
    await tester.tap(find.byKey(const Key('confirm remove device')));
    await wait(600);
    expect(find.byKey(samDevice), findsNothing);
    final uid = luca.auth.currentUid;
    await run(() => sam.social.hello(force: true));
    expect(sam.auth.currentUid, isNot(uid));
    expect(sam.social.notice, contains('removed'));
    await close();
  });

  testWidgets('the device that was removed says so', (tester) async {
    await open(tester, phones['small']!);
    final (:code, until: _) = await run(() => luca.social.linkOut());
    expect(await run(() => sam.social.linkIn(code)), isNull);
    await run(() => sam.social.removeDevice(luca.ids.installId));
    await run(() => luca.social.hello(force: true));
    await wait(600);
    expect(find.byKey(const Key('notice ok')), findsOneWidget);
    expect(find.textContaining('removed from your player'), findsOneWidget);
    await shot(tester, 'removed_device');
    await tester.tap(find.byKey(const Key('notice ok')));
    await wait();
    expect(luca.account.name, 'You');
    await close();
  });

  for (final dark in [false, true]) {
    for (final MapEntry(key: phone, value: size) in phones.entries) {
      testWidgets('$phone ${dark ? 'dark' : 'light'}: first open, link it to the player on another device', (
        tester,
      ) async {
        addTearDown(() => Toon.dark = false);
        await open(tester, size, friends: false, dark: dark, welcome: true);
        expect(find.text('Welcome to Duel'), findsOneWidget);
        await tester.ensureVisible(find.byKey(const Key('welcome link go')));
        await tester.tap(find.byKey(const Key('welcome link go')));
        await wait(600);
        expect(find.byType(LinkInScreen), findsOneWidget);
        final (:code, until: _) = await run(() => sam.social.linkOut());
        await tester.enterText(find.byKey(const Key('link code field')), code);
        await tester.tap(find.byKey(const Key('link here')));
        await wait(1200);
        expect(luca.account.name, 'Sam');
        expect(find.text('Welcome to Duel'), findsNothing);
        expect(find.text('Pick a game'), findsOneWidget);
        await shot(tester, 'welcome_linked_${phone}_${dark ? 'dark' : 'light'}');
        await close();
      });
    }
  }
}
