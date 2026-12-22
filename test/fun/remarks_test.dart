import 'dart:async';
import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/sound/sound.dart';
import 'package:duel/core/table/arrival.dart';
import 'package:duel/core/table/table_bits.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/party/party_screen.dart';
import 'package:duel/games/bs/ui/bs_controller.dart';
import 'package:duel/games/go_fish/ui/fish_screen.dart';
import 'package:duel/games/liars/ui/liars_controller.dart';
import 'package:duel/games/poker/ui/poker_controller.dart';
import 'package:duel/games/poker/ui/table_talk.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../mahjong/mahjong_screen_test.dart' as mj;
import '../online/fake_server.dart';
import '../screens.dart';

/// What bots say, in the games themselves; and a friend arriving in the
/// party screen itself.
void main() {
  for (final (phone, size, few) in [
    for (final p in phones.entries) (p.key, p.value, false),
    ('small', phones['small']!, true),
    ('laptop', desktops['laptop']!, false),
  ]) {
    testWidgets('Mahjong on $phone${few ? ', early' : ''}: take a bot’s joker and it says so', (t) async {
      usePhone(t, size);
      await t.pumpWidget(mj.app(seed: 5, pace: 1));
      await mj.open(t);
      await t.pump(const Duration(seconds: 8));
      final c = mj.controllerOf(t);
      mj.setMidGame(c);
      final g = c.game;
      g.concealed[0]
        ..clear()
        ..addAll(parseTiles('12f 8d 2b'));
      g.drawn = g.concealed[0].last;
      if (few) {
        g.discards.length = 5;
        g.discardedBy.length = 5;
      }
      c.refresh(stage: c.stage);
      await t.pump();
      final (seat, i) = c.swaps.first;
      String? heard;
      c
        ..addListener(() => heard ??= c.speech[seat])
        ..exchange(seat, i);
      await t.pump();
      expect(heard, isIn(['I was using that.', 'That joker had a home.']));
      await t.pump(const Duration(milliseconds: 450));
      // Clear of every tile thrown: the last row ends with the newest.
      // On its side a full table has no room, and nothing is said.
      final said = find.textContaining(heard!);
      if (!phone.endsWith('_land')) expect(said, findsOneWidget);
      if (said.evaluate().isNotEmpty) {
        final bubble = find.ancestor(of: said, matching: find.byType(SpeechBubble));
        final at = t.getRect(bubble), last = t.getRect(find.byKey(const Key('newest')));
        // Under them on a phone; a laptop has felt to spare by the seat.
        phone == 'laptop'
            ? expect(at.overlaps(last), isFalse)
            : expect(at.top, greaterThanOrEqualTo(last.bottom - 1));
      }
      await shot(t, 'mahjong_joker_$phone${few ? '_early' : ''}');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });
  }

  test('every voice has its rarer lines', () {
    for (final s in BotStyle.values) {
      for (final talk in [Talk.caught, Talk.comeback]) {
        expect({for (var i = 0; i < 20; i++) talkLine(s, talk, Random(i))}, hasLength(2));
      }
    }
  });

  testWidgets("Hold'em: a called bluff is owned up to, only once its cards are up", (t) async {
    final caught = {
      for (final s in BotStyle.values)
        for (var i = 0; i < 20; i++) talkLine(s, Talk.caught, Random(i)),
    };
    var said = 0;
    for (var seed = 0; seed < 14 && said < 2; seed++) {
      final c = PokerController(bots: 5, difficulty: Difficulty.normal, rng: Random(seed), pace: 0.02)
        ..start();
      final ids = <int>{};
      void listen() {
        for (final MapEntry(key: seat, value: s) in c.talk.entries) {
          if (!caught.contains(s.text) || !ids.add(s.id)) continue;
          said++;
          final r = c.hand!.result!;
          expectSync(r.showdown, isTrue);
          expectSync(r.shown.keys.map((i) => c.game.handSeats[i]), contains(seat));
        }
      }

      c.addListener(listen);
      for (var i = 0; i < 30000 && c.phase != TablePhase.finished; i++) {
        if (c.phase == TablePhase.shuffle) {
          c
            ..shuffleDeck()
            ..deal();
        }
        if (c.waitingForYou) c.nextHand();
        if (c.yourTurn) c.act(c.hand!.legalMoves().canCheck ? const Move.check() : const Move.call());
        await t.pump(const Duration(milliseconds: 20));
      }
      c.dispose();
    }
    expect(said, greaterThan(0));
    await t.pump(const Duration(seconds: 30));
  });

  testWidgets("Liar's Dice and BS: the new lines are true when they're said", (t) async {
    final heard = <String>{};
    for (var seed = 0; seed < 10; seed++) {
      final c = LiarsController(bots: 3, difficulty: Difficulty.easy, rng: Random(seed), pace: 0.01);
      c.addListener(() {
        for (final s in c.speech.values) {
          final r = c.game.reveal;
          if (s == 'To the die.') expectSync(r!.found, r.bid.count);
          if (s == 'Not even close.') expectSync(r!.found, lessThanOrEqualTo(r.bid.count - 3));
          if (s == 'Beaten by one die.') expectSync(c.game.counts[c.game.winner!], 1);
          heard.add(s);
        }
      });
      for (var i = 0; i < 20000 && c.phase != LiarsPhase.over; i++) {
        await t.pump(const Duration(milliseconds: 10));
        if (c.yourTurn) c.pickOk && c.pickCount < c.game.totalDice ~/ 2 ? c.bid() : c.callLiar();
      }
      c.dispose();
    }
    expect(heard, containsAll(['To the die.', 'Not even close.']));

    final claims = <int>[];
    for (var seed = 0; seed < 14; seed++) {
      final c = BsController(bots: 4, difficulty: Difficulty.easy, rng: Random(seed), pace: 0.01);
      String? last;
      c.addListener(() {
        for (final s in c.speech.values) {
          if (s != last && (s == 'Greedy.' || s == 'You had me at two.')) {
            last = s;
            claims.add(c.reveal!.play.count);
            expectSync(c.reveal!.lied, isTrue);
            expectSync(c.verdict, isTrue);
          }
        }
      });
      for (var i = 0; i < 30000 && c.stage != BsStage.over; i++) {
        await t.pump(const Duration(milliseconds: 10));
        if (c.canAnswer) i.isEven ? c.callBs() : c.believe();
        if (c.canPlaySelected) c.playSelected();
      }
      c.dispose();
    }
    expect(claims, isNotEmpty);
    expect(claims.every((n) => n >= 3), isTrue);
    await t.pump(const Duration(seconds: 30));
  });

  for (final phone in ['small', 'small_land', 'pixel9pro']) {
    testWidgets('Go Fish on $phone: a remark by the table, and the pond', (t) async {
      usePhone(t, phones[phone]!);
      await t.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: Toon.theme(),
          home: const FishScreen(bots: 3, difficulty: Difficulty.normal, seed: 3),
        ),
      );
      await t.pump(const Duration(seconds: 2));
      await t.pump(const Duration(milliseconds: 400));
      await t.tapAt(t.getCenter(find.byKey(const Key('pond'))));
      await t.pump();
      await t.pump(const Duration(milliseconds: 260));
      await shot(t, 'pond_$phone');
      expect(find.byType(FishScreen), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });
  }

  for (final phone in ['small', 'small_land']) {
    testWidgets('$phone: friends join while you look at the party', (t) async {
      usePhone(t, phones[phone]!);
      Sound.debugLog = [];
      Haptics.debugLog = [];
      addTearDown(() {
        Sound.debugLog = null;
        Haptics.debugLog = null;
      });
      final srv = FakeServer(seed: 2);
      Future<void> wait([int ms = 300]) async {
        for (var i = 0; i < ms ~/ 20; i++) {
          unawaited(srv.publish());
          await t.pump(const Duration(milliseconds: 20));
        }
      }

      Future<void> run(Future<String?> Function() f) async {
        var done = false;
        unawaited(
          f().then((e) {
            expectSync(e, isNull);
            done = true;
          }),
        );
        for (var i = 0; i < 200 && !done; i++) {
          unawaited(srv.publish());
          await t.pump(const Duration(milliseconds: 20));
        }
        expect(done, isTrue);
      }

      PartyService player(String id, String name) =>
          PartyService(srv.player(id), account: Account()..name = name);
      final account = Account()..name = 'Luca';
      final luca = PartyService(srv.player('luca'), account: account);
      final sam = player('sam', 'Sam'), kit = player('kit', 'Kit');
      await t.pumpWidget(
        DuelApp(
          account: account,
          setup: PlaySetup(party: luca),
          party: luca,
        ),
      );
      await run(luca.create);
      await run(() => sam.join(luca.code!));
      await wait();
      unawaited(
        t
            .state<NavigatorState>(find.byType(Navigator).first)
            .push(MaterialPageRoute<void>(builder: (_) => const PartyScreen())),
      );
      await wait(1200);
      expect(find.byType(Arrives), findsNWidgets(2));
      expect(Sound.debugLog, isNot(contains(Sfx.arrive)), reason: 'Sam was here already');
      Haptics.debugLog!.clear();
      final before = srv.calls.length;
      await run(() => kit.join(luca.code!));
      for (var i = 0; i < 100 && find.byType(Arrives).evaluate().length < 3; i++) {
        await wait(20);
      }
      await wait(100);
      await shot(t, 'arrives_$phone');
      await wait(900);
      expect(Sound.debugLog!.where((s) => s == Sfx.arrive), hasLength(1));
      expect(Haptics.debugLog, ['tick']);
      expect(
        srv.calls.skip(before).where((c) => c.uid == 'luca').map((c) => c.path),
        isEmpty,
        reason: 'the greeting asks nothing of the server',
      );
      await shot(t, 'arrived_$phone');
      for (final p in [luca, sam, kit]) {
        p.dispose();
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });
  }
}
