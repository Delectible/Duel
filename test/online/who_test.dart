import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/identity.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_server/duel_server.dart' as server;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';
import 'social_fakes.dart';

/// Made-up players, robots and convincing ones, through the real app, the
/// real hello and the real moderators' desk: how sure is each of being a
/// person ("Real player confidence", 0..1)?
void main() {
  late FakeServer srv;
  late server.ModDesk desk;
  // One device each, the same every time they open the app.
  final ids = <String, MemoryIdentityStore>{};

  setUp(() {
    ids.clear();
    srv = FakeServer();
    desk = server.ModDesk(
      referee: srv.referee,
      browser: server.MemoryBrowser(srv.store),
      clock: () => srv.now,
    );
  });

  /// [a]'s phone says hello as [uid], as the app does.
  Future<void> hello(String uid, Account a) async {
    a.name = uid;
    final phone = Phone(srv, uid: uid, account: a, ids: ids[uid] ??= MemoryIdentityStore());
    await phone.social.hello(force: true);
    phone.dispose();
  }

  /// What the moderator sees of [uid] three days after they were last here.
  Future<({double sure, String who, String why})> seen(String uid) async {
    final was = srv.now;
    srv.now = was.add(const Duration(days: 3));
    final p = (await desk.playerDetail(uid))['player']! as Map;
    srv.now = was;
    final r = (sure: p['confidence']! as double, who: '${p['who']}', why: (p['signs']! as List).join(' '));
    // ignore: avoid_print
    print('  ${uid.padRight(26)} ${r.sure.toStringAsFixed(2)}  ${r.who.padRight(5)} ${r.why}');
    return r;
  }

  /// The app opened on [account], with taps timed by the test's clock.
  Future<void> open(WidgetTester tester, Account account) async {
    usePhone(tester, phones['pixel9pro']!);
    account.firstOpenToday(tester.binding.clock.now());
    await tester.pumpWidget(DuelApp(account: account, welcome: true));
    await tester.pumpAndSettle();
    IdleWatch.onInput = () => account.touched(tester.binding.clock.now());
  }

  Future<void> welcome(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('intro ok')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('welcome name')), 'Alex');
    await tester.pump();
    await tester.tap(find.byKey(const Key('welcome go')));
    await tester.pumpAndSettle();
  }

  // A store's test robot: it gets past the name, then taps anywhere, once a
  // second, for five minutes.
  for (final seed in [1, 2, 3, 4, 5, 6]) {
    testWidgets('robot $seed, tapping at random in the real app: likely a bot', (tester) async {
      final account = Account(store: MemoryStore());
      await open(tester, account);
      await welcome(tester);
      final rng = Random(seed);
      final size = tester.view.physicalSize / tester.view.devicePixelRatio;
      for (var i = 0; i < 300; i++) {
        await tester.tapAt(Offset(rng.nextDouble() * size.width, rng.nextDouble() * size.height));
        for (var f = 0; f < 4; f++) {
          await tester.pump(const Duration(milliseconds: 250));
        }
        // Stuck behind a dead end: the robot presses back.
        if (i % 40 == 39) await tester.binding.handlePopRoute();
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
      await tester.runAsync(() async {
        await hello('robot $seed', account);
        srv.now = srv.now.add(const Duration(minutes: 5));
        await hello('robot $seed', account);
        final r = await seen('robot $seed');
        expect(r.sure, lessThan(server.Who.likely));
        expect(r.who, 'bot');
        // Earning a pip counts as being a person (`Who.earned`).
        // ignore: avoid_print
        print('  (${account.balance} pips)');
        expect(account.balance, lessThanOrEqualTo(server.Referee.startingBalance));
      });
    });
  }

  // Someone who picks Four in a Row and plays it for a while.
  testWidgets('a person playing Four in a Row in the real app for a quarter of an hour: real', (
    tester,
  ) async {
    final account = Account(store: MemoryStore());
    await open(tester, account);
    await welcome(tester);
    await tester.tap(find.byKey(const Key('first connect4')));
    final rng = Random(5);
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    for (var i = 0; i < 300; i++) {
      final again = find.textContaining('Play again');
      if (again.evaluate().isNotEmpty) {
        await tester.tap(again.first, warnIfMissed: false);
      } else {
        await tester.tapAt(Offset(size.width * (.1 + .8 * rng.nextDouble()), size.height * .5));
      }
      for (var f = 0; f < 6; f++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
    // ignore: avoid_print
    print('  (finished ${account.gamesPlayed} games)');
    await tester.runAsync(() async {
      await hello('four in a row fan', account);
      final r = await seen('four in a row fan');
      expect(r.sure, greaterThanOrEqualTo(server.Who.likely));
      expect(r.who, 'real');
    });
  });

  test('the number climbs as somebody shows themselves, and robots stay down', () async {
    final day = DateTime(2026, 12, 25, 12);
    void play(Account a, {required int minutes, int games = 0, int moves = 0, int stake = 0, int on = 0}) {
      final from = day.add(Duration(days: on));
      a.firstOpenToday(from);
      for (var m = 0; m < minutes; m++) {
        a.touched(from.add(Duration(minutes: m)));
      }
      for (var m = 0; m < moves; m++) {
        a.moved();
      }
      for (var g = 0; g < games; g++) {
        a.settle(
          gameId: 'gin',
          stake: a.placeStake(stake),
          outcome: Outcome.loss,
          opponents: 1,
          difficulty: Difficulty.easy,
        );
      }
    }

    Account fresh() => Account(store: MemoryStore());

    // Robots, from crude to crafty.
    final opened = fresh();
    play(opened, minutes: 1);
    await hello('opened it, gone', opened);
    final crude = await seen('opened it, gone');

    final fiddler = fresh();
    play(fiddler, minutes: 6, moves: 40);
    fiddler
      ..sound = false
      ..theme = ThemeChoice.dark
      ..haptics = false;
    await hello('flips switches 6 min', fiddler);
    final flips = await seen('flips switches 6 min');

    final crafty = fresh();
    play(crafty, minutes: 5, games: 1, moves: 60, stake: 10);
    crafty.sound = false;
    await hello('stakes and ends a game', crafty);
    final close = await seen('stakes and ends a game');

    expect(crude.sure, lessThan(.1));
    expect(flips.sure, greaterThan(crude.sure));
    expect(close.sure, greaterThan(flips.sure));
    for (final r in [crude, flips, close]) {
      expect(r.sure, lessThan(server.Who.likely));
      expect(r.who, 'bot');
    }

    // One person, step by step: each thing they do moves it up.
    final sam = fresh();
    final climb = <double>[];
    Future<void> step(String did) async {
      await hello('Sam', sam);
      // ignore: avoid_print
      print('  Sam $did:');
      climb.add((await seen('Sam')).sure);
    }

    play(sam, minutes: 3);
    await step('looks around');
    play(sam, minutes: 8, games: 1, moves: 30);
    await step('finishes a game');
    play(sam, minutes: 15, games: 2, moves: 30, stake: 20);
    await step('two more, with a stake');
    srv.now = srv.now.add(const Duration(days: 1));
    play(sam, minutes: 10, games: 1, on: 1);
    await step('comes back the next day');
    await srv.store.transaction(
      (tx) async => tx.set('friends/Sam', {
        'list': {'Kai': true},
      }),
    );
    await step('adds a friend');
    for (var i = 1; i < climb.length; i++) {
      expect(climb[i], greaterThan(climb[i - 1]), reason: 'step $i');
    }
    expect(climb[1], lessThan(server.Who.likely));
    expect(climb[2], greaterThanOrEqualTo(server.Who.likely));
    expect(climb.last, greaterThan(.95));

    // Real ones who don't play much: a friend, or another day, is enough.
    final quiet = fresh();
    play(quiet, minutes: 2);
    await hello('quiet friend', quiet);
    await srv.store.transaction(
      (tx) async => tx.set('friends/quiet friend', {
        'list': {'Sam': true},
      }),
    );
    expect((await seen('quiet friend')).who, 'real');
  });
}
