import 'dart:math';

import 'package:duel/core/table/banter.dart';
import 'package:duel/core/table/table_bits.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/go_fish/fish_banter.dart';
import 'package:duel/games/go_fish/ui/fish_controller.dart';
import 'package:duel/games/mahjong/mahjong_banter.dart';
import 'package:duel/games/spades/spades_banter.dart';
import 'package:duel/games/spades/ui/spades_controller.dart';
import 'package:duel/games/spades/ui/spades_screen.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/go_fish/go_fish.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:duel_engine/spades/spades.dart' hide Drew;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

PlayingCard c(String s) => PlayingCard.parse(s);

void main() {
  test('at most one word every few turns, and never the same one twice', () {
    final b = Banter(Random(1), gap: 5);
    const lines = ['a', 'b', 'c'];
    final said = {for (var turn = 0; turn < 60; turn++) turn: ?b.word(turn, lines)};
    expect(said.keys, [0, 5, 10]);
    expect(said.values.toSet(), lines.toSet());
  });

  group('Go Fish', () {
    test('a card fished in secret gets no word, whatever it was', () {
      for (final card in PlayingCard.fullDeck) {
        for (final p in [0, 1, 2]) {
          expect(fishMoment([Fished(p, card, lucky: false)], 0, players: 3), isNull);
        }
      }
    });

    test('your luck, a big haul, and coming from behind', () {
      expect(
        fishMoment([Fished(0, c('7h'), lucky: true)], 0, players: 3)!.lines,
        contains('The pond likes you.'),
      );
      final three = [c('7h'), c('7s'), c('7d')];
      expect(fishMoment([Asked(0, 1, 7, three)], 0, players: 3), isNotNull);
      expect(
        fishMoment([Asked(1, 0, 7, three)], 0, players: 3),
        isNull,
        reason: 'not when they do it to you',
      );
      final books = <FishEvent>[
        const Booked(1, 2),
        const Booked(1, 3),
        const Booked(0, 4),
        const Booked(0, 5),
        const Booked(0, 6),
      ];
      expect(fishMoment(books, 4, players: 3)!.lines, contains('You were losing a minute ago.'));
      expect(fishMoment(books, 3, players: 3)!.lines, contains('You were losing a minute ago.'));
      expect(
        fishMoment(books.sublist(0, 4), 3, players: 3)!.lines,
        isNot(contains('You were losing a minute ago.')),
      );
    });
  });

  group('Spades', () {
    TrickWon trick(int winner, List<String> cards) =>
        TrickWon(winner, [for (final (i, s) in cards.indexed) (i, c(s))], 1);

    test('a Nil lost, an Ace trumped; your partner is kind about yours', () {
      final t = trick(1, ['2h', 'Ah', '3h', '4h']);
      expect(trickMoment(t, bids: [3, 0, 3, 3], tricks: [0, 1, 0, 0])!.seat, 1);
      expect(
        trickMoment(t, bids: [3, 0, 3, 3], tricks: [0, 2, 0, 0]),
        isNull,
        reason: 'said once',
      );
      final mine = trick(0, ['Ah', '2h', '3h', '4h']);
      expect(trickMoment(mine, bids: [0, 3, 3, 3], tricks: [1, 0, 0, 0])!.seat, 2);
      expect(trickMoment(mine, bids: [0, 3], tricks: [1, 0]), isNull);
      final cut = TrickWon(0, [(3, c('Ah')), (0, c('2s')), (1, c('3h')), (2, c('4h'))], 1);
      expect(trickMoment(cut, bids: [3, 3, 3, 3], tricks: [1, 0, 0, 0])!.seat, 3);
      final own = TrickWon(1, [(3, c('Ah')), (0, c('2h')), (1, c('3s')), (2, c('4h'))], 1);
      expect(
        trickMoment(own, bids: [3, 3, 3, 3], tricks: [0, 1, 0, 0]),
        isNull,
        reason: 'their own side',
      );
    });

    test('a comeback is fifty behind to in front', () {
      HandScored h(int us, int them) => HandScored([
        for (final (t, s) in [us, them].indexed)
          TeamResult(
            team: t,
            bid: 0,
            tricks: 0,
            nils: const [],
            contractPoints: 0,
            bags: 0,
            bagPenalty: 0,
            total: 0,
            score: s,
          ),
      ]);
      expect(handMoment([h(0, 60), h(90, 60)], four: true), isNotNull);
      expect(handMoment([h(0, 40), h(90, 60)], four: true), isNull);
      expect(handMoment([h(0, 60), h(90, 60), h(120, 60)], four: true), isNull, reason: 'said already');
      expect(handMoment([h(60, 60)], four: true), isNull);
    });

    for (final bots in [1, 3]) {
      for (final MapEntry(key: phone, value: size) in {...phones, 'laptop': desktops['laptop']!}.entries) {
        testWidgets('$bots bots on $phone: a word never covers a card or a face', (t) async {
          usePhone(t, size);
          final s = _spades(bots);
          await t.pumpWidget(s.$1);
          final ctl = s.$2(t);
          var shown = 0, checked = 0, cards = 0;
          for (var i = 0; i < 9000 && checked < 26; i++) {
            await t.pump(const Duration(milliseconds: 40));
            if (ctl.yourDraw) ctl.draw(keep: true);
            if (ctl.yourBidTurn) ctl.bid();
            if (ctl.yourPlay) ctl.play(ctl.yourPlayable.first);
            if (ctl.stage != SpadesStage.trickDone || ctl.sweeping) continue;
            checked++;
            for (var p = 1; p <= bots; p++) {
              ctl.say(p, 'That one was meant to lose.');
              await t.pump();
              expect(ctl.stage, SpadesStage.trickDone);
              cards = max(
                cards,
                find.byWidgetPredicate((w) => '${w.runtimeType}' == '_Flying').evaluate().length,
              );
              if (find.byType(SpeechBubble).evaluate().isEmpty) continue;
              if (shown++ == 0) {
                await t.pump(const Duration(milliseconds: 450));
                await shot(t, 'spades_word_${bots}_$phone');
              }
              final bubble = t.getRect(find.byType(SpeechBubble)).deflate(2);
              for (final w in find.byKey(const Key('your tag')).evaluate()) {
                expect(bubble.overlaps(_rect(w)), isFalse);
              }
              for (final e in find.byWidgetPredicate(_covered).evaluate()) {
                expect(
                  bubble.overlaps(_rect(e).deflate(2)),
                  isFalse,
                  reason: '${e.widget} at ${_rect(e)}, $bubble',
                );
              }
            }
          }
          expect(cards, bots + 1, reason: 'the trick was on the table');
          expect(checked, greaterThan(3));
          expect(shown, greaterThan(0), reason: 'there is room for it');
        });
      }
    }
  });

  group('Mahjong', () {
    HandResult won({int? from, required List<int> pay}) =>
        HandResult(hand: 0, dealer: 0, winner: 0, from: from, payments: pay);

    test('only what happens face up gets a word', () {
      const s = [0, 0, 0, 0];
      expect(mahjongMoment(const Exchanged(0, 2, 5), scores: s)!.seat, 2);
      expect(mahjongMoment(const Exchanged(3, 2, 5), scores: s), isNull);
      expect(mahjongMoment(const Drew(0), scores: s), isNull);
      expect(mahjongMoment(const Drew(2), scores: s), isNull);
      expect(mahjongMoment(const Discarded(0, 42), scores: s), isNotNull);
      expect(mahjongMoment(const Discarded(0, 3), scores: s), isNull);
      expect(mahjongMoment(Won(0, won(from: 3, pay: [50, 0, 0, -50])), scores: [80, 0, 0, -80])!.seat, 3);
      expect(
        mahjongMoment(Won(0, won(from: 3, pay: [100, -25, -25, -50])), scores: [60, 10, 0, -10])!.lines,
        ['You were last a minute ago.'],
      );
    });
  });

  testWidgets('a whole game of Go Fish: the bots keep it rare, and never remark in the last word’s wake', (
    t,
  ) async {
    const words = [
      'You were losing a minute ago.',
      'When did that happen?',
      'That was quick.',
      'And another one gone.',
      'Of course it was in there.',
      'The pond likes you.',
      'Three at once. Steady on.',
      'That one hurt from here.',
    ];
    var total = 0, asks = 0;
    final gaps = <int>[];
    for (var seed = 0; seed < 12; seed++) {
      final f = FishController(bots: 3, difficulty: Difficulty.normal, rng: Random(seed), pace: 0.01);
      var last = -100;
      final seen = <String>{};
      f.addListener(() {
        for (final s in f.speech.values) {
          if (!words.contains(s) || !seen.add(s)) continue;
          final at = f.snapshot() == null ? 9999 : (f.snapshot()!['moves']! as List).length;
          gaps.add(at - last);
          last = at;
          total++;
        }
      });
      for (var i = 0; i < 40000 && f.phase != FishPhase.over; i++) {
        await t.pump(const Duration(milliseconds: 5));
        if (f.youMustFish) {
          f.fish();
        } else if (f.yourTurn) {
          if (f.selected == null) f.pick(f.game.askable(0).first);
          if (f.selected != null) f.askPlayer(f.game.targets(0).first);
        }
      }
      asks += f.game.events.whereType<Asked>().length;
      expect(f.phase, FishPhase.over);
      f.dispose();
    }
    debugPrint('Go Fish: $total words in $asks asks over 12 games');
    expect(gaps.every((g) => g >= 8), isTrue, reason: '$gaps');
    expect(total, greaterThan(3));
    expect(total, lessThan(asks ~/ 6));
  });
}

(Widget, SpadesController Function(WidgetTester)) _spades(int bots) => (
  MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: Toon.theme(),
    home: SpadesScreen(bots: bots, difficulty: Difficulty.normal, seed: 5),
  ),
  // ignore: avoid_dynamic_calls
  (t) => (t.state(find.byType(SpadesScreen)) as dynamic).controller as SpadesController,
);

bool _covered(Widget w) => '${w.runtimeType}' == 'CardView' || '${w.runtimeType}' == 'Face';

Rect _rect(Element e) {
  final b = e.renderObject! as RenderBox;
  return MatrixUtils.transformRect(b.getTransformTo(null), Offset.zero & b.size);
}
