import 'dart:async';
import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/cards/card_view.dart';
import 'package:duel/core/online/online_link.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/features/party/lobby.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/go_fish/go_fish.dart' as fish;
import 'package:duel_server/duel_server.dart' as server;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// Watching the party's game live: Luca (host) and Sam start a game, Kit
/// joins the party after it started, taps Watch on home and sees the
/// moves arrive from the host's chair: nothing to play, nobody's cards
/// face up, nothing sent to the referee about the game. Once it's over
/// Kit sees who won, and is seated in the next one.
void main() {
  late FakeServer srv;
  late WidgetTester t;

  Future<void> wait([int ms = 300]) async {
    final step = ms ~/ 6;
    for (var i = 0; i < 6; i++) {
      srv.now = srv.now.add(Duration(milliseconds: step));
      unawaited(srv.publish());
      await t.pump(Duration(milliseconds: step));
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
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(done, isTrue);
    return result;
  }

  /// Every card shown face up on Kit's screen (the game's route: home's
  /// tiles below have card art of their own).
  Set<String> faceUp() => {
    for (final v in t.widgetList<CardView>(find.byType(CardView)))
      if (v.faceUp && v.card != null) '${v.card}',
  };

  /// Kit watches [game] to the end, then plays the next one. [hidden]:
  /// the cards nobody but their holder may see, from the referee's full
  /// state. [watchable]: the table itself (else the live card).
  Future<void> watch(
    String game, {
    String phone = 'small',
    int bots = 0,
    Map<String, Object?> options = const {},
    Set<String> Function(Map<String, Object?> secret)? hidden,
    bool watchable = true,
    bool full = false,
  }) async {
    usePhone(t, phones[phone]!);
    srv = FakeServer(seed: 7);
    final luca = PartyService(srv.player('luca'), account: Account()..name = 'Luca', clock: () => srv.now);
    final sam = PartyService(srv.player('sam'), account: Account()..name = 'Sam', clock: () => srv.now);
    final kitAccount = Account()..name = 'Kit';
    final calls = <String>[];
    final kit = PartyService(_Recording(srv, 'kit', calls), account: kitAccount, clock: () => srv.now);
    expect(await run(luca.create), isNull);
    expect(await run(() => sam.join(luca.code!)), isNull);
    if (bots > 0) {
      await run(
        () => luca.setBots([
          for (var b = 0; b < bots; b++) PartyBot(name: 'Bot$b', look: Look.cap, difficulty: Difficulty.easy),
        ]),
      );
    }
    expect(await run(() => luca.start(game, options: options)), isNull);
    final id = luca.match!['id']! as String;
    expect(await run(() => kit.join(luca.code!)), isNull);
    await t.pumpWidget(
      DuelApp(
        account: kitAccount,
        setup: PlaySetup(party: kit)..mode = PlayMode.friends,
        party: kit,
      ),
    );
    await wait(900);
    // Kit reads the match now (the party may), unseated: watching.
    expect(kit.watching, isTrue);
    expect(kit.seat, -1);
    final stats = kitAccount.stats(game).played;
    final watchButton = find.byKey(const Key('home watch'));
    await t.ensureVisible(watchButton);
    await wait();
    await shot(t, 'w_${game}_home_$phone');
    await t.tap(watchButton);
    await wait(1500);
    expect(find.byKey(Key(watchable ? 'watching' : 'watch card')), findsOneWidget);
    await shot(t, 'w_${game}_start_$phone');

    // The people's turns: what an Easy bot would do, sent as them.
    final rng = Random(1);
    var shown = false;
    for (var step = 0; step < 4000 && luca.match!['status'] == 'live'; step++) {
      final m = (await run(() => srv.store.get('matches/$id')))!;
      final turn = m['turn'] as int?;
      if (turn == null || m['status'] != 'live') break;
      final uid = '${(m['seats']! as List)[turn]}';
      final secret = (await run(() => srv.store.get('secrets/$id')))!['state']! as Map<String, Object?>;
      final move = server.onlineGames[game]!.autoMove(secret, turn, rng);
      await run(() => srv.referee.move(server.Player(uid: uid, name: uid), id, m['version']! as int, move));
      final settle = step % 12 == 11;
      await wait(500);
      // Now and then Kit's table catches up (it shows every move in turn,
      // so it runs behind), then a moment for the last one.
      for (var i = 0; settle && i < 60 && !OnlineLink.open.every((l) => l.caughtUp); i++) {
        await wait(1000);
      }
      if (settle) await wait(2500);
      expect(t.takeException(), isNull);
      // Kit never has anyone's private hand (the host's included).
      expect(kit.mine, isNull);
      if (settle && hidden != null) {
        // Caught up: no hidden card is face up anywhere on Kit's screen.
        final now = (await run(() => srv.store.get('secrets/$id')))!['state']! as Map<String, Object?>;
        final secretCards = hidden(now);
        // (All played out, if that was the last card of the game.)
        final live = (await run(() => srv.store.get('matches/$id')))!['status'] == 'live';
        if (live) expect(secretCards, isNotEmpty);
        expect(faceUp().intersection(secretCards), isEmpty, reason: 'step $step');
        if (!shown) {
          shown = true;
          await shot(t, 'w_${game}_mid_$phone');
        }
      }
    }
    expect(luca.match!['status'], 'over');
    // Who won shows once Kit's table has caught up with the last moves.
    final over = find.byKey(Key(watchable ? 'watch over' : 'watch card'));
    for (var i = 0; i < 30 && over.evaluate().isEmpty; i++) {
      await wait(1500);
    }
    expect(t.takeException(), isNull);
    expect(over, findsOneWidget);
    await shot(t, 'w_${game}_over_$phone');
    // Nothing about the game went to the referee from Kit (a fetch at most).
    expect(calls.where((c) => c.startsWith('/v1/matches/') && !c.endsWith('/get')), isEmpty);
    expect(kitAccount.stats(game).played, stats, reason: 'watching records nothing');

    // The next game: Kit's in it (a full table: Sam goes).
    if (full) expect(await run(sam.leave), isNull);
    expect(await run(() => luca.start(game, options: options)), isNull);
    await wait(2500);
    expect(kit.inGame, isTrue);
    expect(find.byKey(const Key('watching')), findsNothing);
    expect(find.byKey(const Key('watch over')), findsNothing);
    expect(t.takeException(), isNull);
    await shot(t, 'w_${game}_next_$phone');
    await t.pumpWidget(const SizedBox());
  }

  testWidgets('the party’s Now playing: Watch opens the table', (tester) async {
    t = tester;
    usePhone(tester, phones['small']!);
    srv = FakeServer(seed: 7);
    final luca = PartyService(srv.player('luca'), account: Account()..name = 'Luca', clock: () => srv.now);
    final sam = PartyService(srv.player('sam'), account: Account()..name = 'Sam', clock: () => srv.now);
    final kitAccount = Account()..name = 'Kit';
    final kit = PartyService(srv.player('kit'), account: kitAccount, clock: () => srv.now);
    expect(await run(luca.create), isNull);
    expect(await run(() => sam.join(luca.code!)), isNull);
    expect(await run(() => luca.start('farkle')), isNull);
    expect(await run(() => kit.join(luca.code!)), isNull);
    await tester.pumpWidget(
      AccountScope(
        account: kitAccount,
        child: MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: kit,
              builder: (_, _) => ListView(children: [NowPlaying(party: kit)]),
            ),
          ),
        ),
      ),
    );
    await wait(900);
    expect(find.textContaining('are playing: watch it live. You’re in the next game.'), findsOneWidget);
    expect(find.byKey(const Key('back to game')), findsNothing);
    await shot(tester, 'w_now_playing');
    await tester.tap(find.byKey(const Key('watch game')));
    await wait(1500);
    expect(find.byKey(const Key('watching')), findsOneWidget);
    expect(kit.onScreen, isTrue);
    expect(find.byKey(const Key('roll')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final phone in const ['small', 'small_land']) {
    testWidgets('$phone: Four in a Row: joined mid-game, watches it live, plays the next', (tester) async {
      t = tester;
      await watch('connect4', phone: phone, full: true);
    }, timeout: const Timeout(Duration(minutes: 3)));
  }

  testWidgets('Farkle: the dice roll for every seat, nothing to tap', (tester) async {
    t = tester;
    await watch('farkle', phone: 'small_land', bots: 1, options: {'target': 1000});
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('Bank!: every roll and bank shows, no BANK! to tap', (tester) async {
    t = tester;
    await watch('bank', options: {'rounds': 2});
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('Goofspiel: bids stay face down until they turn over', (tester) async {
    t = tester;
    await watch('gops', phone: 'small_land', bots: 1, full: true);
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('Sunk: every dive shows, nothing to tap', (tester) async {
    t = tester;
    await watch('sunk', bots: 1, options: {'rounds': 1});
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('Liar’s Dice: the host’s cup stays down until a call', (tester) async {
    t = tester;
    await watch('liars', phone: 'small_land', bots: 1);
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('Blitz: hands and face-down castle cards stay down', (tester) async {
    t = tester;
    await watch(
      'blitz',
      phone: 'small_land',
      bots: 1,
      hidden: (secret) {
        final g = (server.onlineGames['blitz']! as server.BlitzGame).replay(secret)!;
        return {
          for (final h in g.hands) ...h.map((c) => '$c'),
          for (final castle in g.castles)
            for (final c in castle)
              if (!c.faceUp) '${c.card}',
          ...g.drawPile.map((c) => '$c'),
        };
      },
    );
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('Go Fish: every hand face down; asks, catches and books show', (tester) async {
    t = tester;
    await watch(
      'gofish',
      bots: 1,
      hidden: (secret) {
        final g = (server.onlineGames['gofish']! as server.FishGame).replay(secret)!;
        // Cards handed over, or fished for luck, were shown to the table.
        final shown = {
          for (final e in g.events)
            ...switch (e) {
              fish.Asked(:final cards) => cards.map((c) => '$c'),
              fish.Fished(:final card, lucky: true) => ['$card'],
              _ => const <String>[],
            },
        };
        return {for (final h in g.hands) ...h.map((c) => '$c'), ...g.pond.map((c) => '$c')}.difference(shown);
      },
    );
  }, timeout: const Timeout(Duration(minutes: 3)));

  for (final (phone, bots) in const [('small', 0), ('small_land', 2)]) {
    testWidgets('$phone: Spades with ${bots + 2}: every hand face down, the host’s too', (tester) async {
      t = tester;
      await watch(
        'spades',
        phone: phone,
        bots: bots,
        options: const {'target': 150},
        full: true,
        hidden: (secret) {
          final g = (server.onlineGames['spades']! as server.SpadesGame).replay(secret)!;
          return {for (final h in g.hands) ...h.map((c) => '$c'), ...g.stock.map((c) => '$c')};
        },
      );
    }, timeout: const Timeout(Duration(minutes: 4)));
  }

  for (final (phone, bots) in const [('small', 1), ('small_land', 2)]) {
    testWidgets('$phone: Hearts with ${bots + 2}: every hand face down, the host’s and passes too', (
      tester,
    ) async {
      t = tester;
      await watch(
        'hearts',
        phone: phone,
        bots: bots,
        options: const {'target': 50},
        full: true,
        hidden: (secret) {
          final g = (server.onlineGames['hearts']! as server.HeartsGame).replay(secret)!;
          return {for (final h in g.hands) ...h.map((c) => '$c')};
        },
      );
    }, timeout: const Timeout(Duration(minutes: 4)));
  }

  for (final phone in const ['small', 'small_land']) {
    testWidgets('$phone: Crazy Eights: every hand face down, the host’s too', (tester) async {
      t = tester;
      await watch(
        'crazy8',
        phone: phone,
        bots: 1,
        hidden: (secret) {
          final g = (server.onlineGames['crazy8']! as server.EightsGame).replay(secret)!;
          return {for (final h in g.hands) ...h.map((c) => '$c'), ...g.drawPile.map((c) => '$c')};
        },
      );
    }, timeout: const Timeout(Duration(minutes: 3)));
  }
}

/// Kit's backend, noting every call to the referee.
class _Recording extends FakeBackend {
  _Recording(super.server, super.uid, this.calls);

  final List<String> calls;

  @override
  Future<Doc> call(String path, [Doc body = const {}]) {
    calls.add(path);
    return super.call(path, body);
  }
}
