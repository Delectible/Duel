import 'dart:async';
import 'dart:io';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/account/achievements.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/games/games_config.dart';
import 'package:duel/core/games/store_achievements.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/friends/friends_screen.dart';
import 'package:duel/features/home/home_screen.dart';
import 'package:duel/features/settings/settings_screen.dart';
import 'package:duel/games/catalog.dart';
import 'package:duel/main.dart';
import 'package:duel_server/duel_server.dart' as ref;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../online/fake_server.dart';
import '../online/social_fakes.dart';
import '../screens.dart';

/// Play Games and Game Center: backing a player up, having it back,
/// achievements, and friends who play there too. (The checks with Google
/// and Apple themselves: server/test/backup_test.dart.)
void main() {
  late FakeServer srv;
  late WidgetTester t;
  final all = <Phone>[];

  Future<void> wait([int ms = 600]) async {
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

  void begin(WidgetTester tester) {
    t = tester;
    srv = socialServer();
    all.clear();
  }

  Future<Phone> phone(String? name, FakeHub? hub, {bool dark = false}) async {
    final account = Account()..theme = dark ? ThemeChoice.dark : ThemeChoice.light;
    if (name != null) account.name = name;
    account.setDeviceNote('age', 'yes');
    final p = Phone(srv, account: account, hub: hub);
    all.add(p);
    p.social.start();
    await run(() => p.social.hello(force: true));
    return p;
  }

  Future<void> show(Phone p, Size size, {bool welcome = false}) async {
    usePhone(t, size);
    await t.pumpWidget(
      DuelApp(
        account: p.account,
        setup: PlaySetup(party: p.party),
        party: p.party,
        welcome: welcome,
      ),
    );
    await wait();
  }

  Future<void> go(Widget screen) async {
    unawaited(
      Navigator.of(t.element(find.byType(HomeScreen))).push(MaterialPageRoute<void>(builder: (_) => screen)),
    );
    await wait();
  }

  Future<void> tap(String key) async {
    await t.ensureVisible(find.byKey(Key(key)));
    await t.pump();
    await t.tap(find.byKey(Key(key)));
    await wait();
  }

  Future<void> close() async {
    await t.pumpWidget(const SizedBox());
    for (final p in all) {
      p.dispose();
    }
    await t.pump(const Duration(seconds: 5));
  }

  /// A finished game, as the notebook keeps it.
  void played(Account a, String game, {bool won = false, int times = 1}) {
    final r = a.notebook.record(game)..played += times;
    if (won) r.won += times;
  }

  for (final dark in [false, true]) {
    final look = dark ? 'dark' : 'light';
    for (final MapEntry(key: size, value: px) in phones.entries) {
      testWidgets('$size $look: backed up in Settings, back on a new phone', (tester) async {
        addTearDown(() => Toon.dark = false);
        begin(tester);
        final hub = FakeHub('g-luca');
        final luca = await phone('Luca', hub, dark: dark);
        played(luca.account, 'bank', won: true, times: 5);
        await show(luca, px);
        await go(const SettingsScreen());
        await reveal(tester, find.byKey(const Key('back up')));
        expect(luca.social.gamer.on, isFalse);
        await tap('back up');
        expect(luca.social.gamer.on, isTrue);
        await reveal(tester, find.byKey(const Key('store achievements')));
        await shot(tester, 'backup_settings_${size}_$look');
        await wait(4000);
        expect(hub.unlocked, ['settling', 'first_win']);
        expect(luca.social.mine.backedUpWith('play'), isTrue, reason: "the player's own document says so");
        await tester.pumpWidget(const SizedBox());

        // A new phone, the same Google account: asked by name, one tap.
        final fresh = await phone(null, FakeHub('g-luca'), dark: dark);
        await show(fresh, px, welcome: true);
        await wait();
        expect(find.text('Welcome back, Luca?'), findsOneWidget);
        await shot(tester, 'backup_welcome_${size}_$look');
        await tap('take player back');
        await wait(1200);
        expect(fresh.party.uid, luca.party.uid);
        expect(fresh.account.name, 'Luca');
        expect(fresh.account.balance, luca.account.balance);
        expect(fresh.account.notebook.record('bank').won, 5);
        expect(fresh.social.gamer.on, isTrue);
        expect(find.byType(HomeScreen), findsOneWidget);
        await close();
      });
    }
  }

  testWidgets('a new player is not asked anything, and can look by hand', (tester) async {
    begin(tester);
    final p = await phone(null, FakeHub(null));
    await show(p, phones['small']!, welcome: true);
    expect(find.byKey(const Key('welcome back')), findsNothing);
    await tap('look for player');
    expect(find.textContaining("didn't sign you in"), findsOneWidget);
    p.hub!.signsIn = 'g-new';
    await tap('look for player');
    expect(find.textContaining('No Duel player is backed up'), findsOneWidget);
    await shot(tester, 'backup_look');
    await close();
  });

  testWidgets('Game Center is only asked on a tap', (tester) async {
    begin(tester);
    final old = await phone('Luca', FakeHub('T:1', apple: true));
    expect((await run(old.social.gamer.turnOn)).error, isNull);
    final p = await phone(null, FakeHub(null, apple: true, signsIn: 'T:1'));
    await show(p, phones['pixel9pro']!, welcome: true);
    expect(p.hub!.account, isNull);
    expect(find.text('Get my player back from Game Center'), findsOneWidget);
    await tap('look for player');
    expect(find.text('Welcome back, Luca?'), findsOneWidget);
    await close();
  });

  for (final keep in [true, false]) {
    testWidgets('another player there: ${keep ? 'this one kept' : 'that one taken back'}', (tester) async {
      begin(tester);
      final old = await phone('Luca', FakeHub('g'));
      await run(old.social.gamer.turnOn);
      final here = await phone('Lu', FakeHub('g'));
      final was = here.party.uid;
      final pips = (here.account.balance, old.account.balance);
      for (final MapEntry(key: size, value: px) in phones.entries) {
        await show(here, px);
        await go(const SettingsScreen());
        await reveal(tester, find.byKey(const Key('back up')));
        await tap('back up');
        expect(find.byKey(const Key('pick a player')), findsOneWidget);
        await shot(tester, 'backup_pick_$size');
        if (size == phones.keys.last) break;
        await tap('pick not now');
        expect(here.social.gamer.on, isFalse);
        await tester.pumpWidget(const SizedBox());
      }
      await tap(keep ? 'keep this player' : 'keep that player');
      await wait(1200);
      expect(here.party.uid, keep ? was : old.party.uid);
      expect(here.account.name, keep ? 'Lu' : 'Luca');
      expect(here.account.balance, keep ? pips.$1 : pips.$2, reason: 'never added together');
      expect(here.social.gamer.on, isTrue);
      expect(old.social.gamer.on, !keep);
      await close();
    });
  }

  testWidgets('off again, and starting afresh forgets it', (tester) async {
    begin(tester);
    final p = await phone('Luca', FakeHub('g'));
    await run(p.social.gamer.turnOn);
    await show(p, phones['pixel9pro']!);
    await go(const SettingsScreen());
    await reveal(tester, find.byKey(const Key('back up')));
    await tap('back up');
    await tap('stop backing up');
    expect(p.social.gamer.on, isFalse);
    expect(p.memory.who, isNull);
    await run(p.social.gamer.turnOn);
    expect(p.memory.who, 'g');
    expect(await run(p.social.deleteMe), isNull);
    expect(p.memory.who, isNull);
    expect(p.social.gamer.on, isFalse);
    expect(srv.store.docs.keys.where((k) => k.startsWith('backups/')), isEmpty);
    await close();
  });

  testWidgets('achievements: only to whoever backed up this player, each once', (tester) async {
    begin(tester);
    final hub = FakeHub('g');
    final p = await phone('Luca', hub);
    played(p.account, 'bank', times: 5);
    await run(p.social.gamer.sendAchievements);
    expect(hub.unlocked, isEmpty, reason: 'not backed up: nothing is told');
    await run(p.social.gamer.turnOn);
    await run(p.social.gamer.sendAchievements);
    expect(hub.unlocked, ['settling']);
    played(p.account, 'spades', won: true);
    hub.account = 'someone else';
    await run(p.social.gamer.sendAchievements);
    expect(hub.unlocked, ['settling']);
    hub.account = 'g';
    await run(p.social.gamer.sendAchievements);
    await run(p.social.gamer.sendAchievements);
    expect(hub.unlocked, ['settling', 'first_win']);
    await close();
  });

  testWidgets('home offers it once there is something to keep, once', (tester) async {
    begin(tester);
    final p = await phone('Luca', FakeHub('g'));
    await show(p, phones['small']!);
    expect(find.byKey(const Key('backup offer')), findsNothing);
    played(p.account, 'bank', times: 5);
    p.account.pokerOdds = !p.account.pokerOdds;
    await wait();
    expect(find.byKey(const Key('backup offer')), findsOneWidget);
    await shot(tester, 'backup_offer');
    await tap('backup offer go');
    await wait();
    expect(p.social.gamer.on, isTrue);
    expect(find.byKey(const Key('backup offer')), findsNothing);
    await close();
  });

  for (final MapEntry(key: size, value: px) in phones.entries) {
    testWidgets('$size: friends from Play Games', (tester) async {
      begin(tester);
      final luca = await phone('Luca', FakeHub('g-luca'));
      final sam = await phone('Sam', FakeHub('g-sam'));
      await run(sam.social.gamer.turnOn);
      (srv.referee.games as ref.FakeGamesProof).friendsOf['g-luca'] = ['g-sam', 'g-other'];
      await show(luca, px);
      await go(const FriendsScreen());
      await reveal(tester, find.byKey(const Key('find gamer friends')));
      await tap('find gamer friends');
      expect(find.byKey(const Key('found friends')), findsOneWidget);
      await shot(tester, 'backup_friends_$size');
      await tap('add found Sam');
      expect(luca.social.friends.list.map((f) => f.name), ['Sam']);
      expect(find.byKey(const Key('add found Sam')), findsNothing);
      Navigator.of(tester.element(find.byKey(const Key('found friends')))).pop();
      await wait();
      await tap('find gamer friends');
      expect(find.textContaining('Nobody new'), findsOneWidget);
      luca.hub!.friendsAllowed = false;
      await wait(5000);
      await tap('find gamer friends');
      expect(find.textContaining('needs your OK'), findsOneWidget);
      await close();
    });
  }

  testWidgets('no such service: nothing on any screen', (tester) async {
    begin(tester);
    final p = await phone('Luca', null);
    played(p.account, 'bank', times: 9);
    await show(p, const Size(412, 4000));
    expect(find.byKey(const Key('backup offer')), findsNothing);
    await go(const SettingsScreen());
    expect(find.byKey(const Key('back up')), findsNothing);
    Navigator.of(tester.element(find.byType(SettingsScreen))).pop();
    await wait();
    await go(const FriendsScreen());
    expect(find.byKey(const Key('find gamer friends')), findsNothing);
    await close();
  });

  group('the list for the stores', () {
    final list = StoreAchievement.all;

    test("fits both stores' rules", () {
      expect(list.length, inInclusiveRange(10, 100));
      expect({for (final a in list) a.id}, hasLength(list.length));
      expect({for (final a in list) a.title}, hasLength(list.length));
      expect({for (final a in list) a.text}, hasLength(list.length));
      expect({for (final a in list) a.icon}, hasLength(list.length));
      expect(list.fold(0, (n, a) => n + a.points), 1000);
      for (final a in list) {
        expect(a.points % 5 == 0 && a.points >= 5 && a.points <= 100, isTrue, reason: a.id);
        expect(a.title.length, lessThanOrEqualTo(100));
        expect(a.text.length, lessThanOrEqualTo(255));
        expect(a.title + a.text, isNot(contains(',')), reason: 'the import takes no commas');
        expect(RegExp(r'^[a-z0-9_]+$').hasMatch(a.id), isTrue);
      }
    });

    test('a new player has none; every one can be earned', () {
      expect(list.where((a) => a.earned(Account())), isEmpty);
      // An account that has done it all.
      final a = Account();
      for (final g in games) {
        for (final f in featsFor(g.id, g.name, g.notes)) {
          a.notebook.feats[f.id] = 1;
        }
        a.notebook.record(g.id)
          ..played = 20
          ..won = 20
          ..hardWins = 1;
      }
      a.notebook.streakDays = 7;
      Achievement.values.forEach(a.earn);
      a.notebook.people['bank'] = {
        'Sam': Acquaintance(const Persona(name: 'Sam', look: Look.headband, avatar: Avatar()))
          ..bot = false
          ..games = 1,
      };
      expect([
        for (final x in list)
          if (!x.earned(a)) x.id,
      ], isEmpty);
    });

    test("Android's numbers and Duel's agree", () {
      final xml = File('android/app/src/main/res/values/games.xml').readAsStringSync();
      expect(xml, contains('<bool name="play_games">${GamesConfig.playOn}</bool>'));
      const id = GamesConfig.playAppId;
      expect(xml, contains('translatable="false">${id == '' ? '0' : id}</string>'));
      if (GamesConfig.playOn) {
        expect(GamesConfig.playAchievements.keys, unorderedEquals([for (final a in list) a.id]));
      }
      final ios = File('ios/Runner/Runner.entitlements').readAsStringSync();
      expect(ios.contains('com.apple.developer.game-center'), GamesConfig.gameCenterOn);
    });
  });
}
