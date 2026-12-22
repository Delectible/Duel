import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:duel_engine/mahjong/mahjong_bot.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> t(String s) => parseTiles(s);
int one(String s) => parseTiles(s).single;

/// A hand's tiles from an instance of a line: all real tiles, no jokers.
List<int> natural(CardInstance i) => [for (final k in i.shown) tileOfKind(k)];

/// A game past the Charleston with the hands set by hand: [turn]'s turn,
/// holding 14, about to discard. Hands as [parseTiles] codes.
Mahjong rigged(List<String> hands, {int turn = 0, int dealer = 0}) {
  final g = Mahjong(
    seed: 1,
    firstDealer: dealer,
    rules: const MahjongRules(hands: 1, charleston: Charleston.none),
  );
  for (var p = 0; p < 4; p++) {
    g.concealed[p]
      ..clear()
      ..addAll(t(hands[p]));
    g.exposed[p].clear();
  }
  g.turn = turn;
  g.phase = MjPhase.turn;
  g.drawn = g.concealed[turn].last;
  return g;
}

/// A line of the card by id, and its first instance.
CardLine line(String id) => duelCard.byId[id]!;

/// Plays a whole game with bots in every seat.
Mahjong botGame(
  int seed, {
  int hands = 1,
  List<Difficulty>? levels,
  Charleston charleston = Charleston.full,
}) {
  final rng = Random(seed);
  final bots = [
    for (var p = 0; p < 4; p++) MahjongBot(difficulty: levels?[p] ?? Difficulty.normal, rng: rng),
  ];
  final g = Mahjong(
    seed: seed,
    rules: MahjongRules(hands: hands, charleston: charleston),
  );
  var steps = 0;
  while (!g.isOver) {
    expect(botStep(g, bots), isTrue, reason: 'stuck in game $seed at ${g.phase}');
    expect(g.tilesInPlay, mjSetSize, reason: 'game $seed, move ${g.moves.length}');
    expect(steps++ < 3000, isTrue, reason: 'game $seed never ends');
  }
  return g;
}

void main() {
  group('tiles', () {
    test('a full set is 152 tiles: 4 of each, 8 flowers, 8 jokers', () {
      final set = fullSet();
      expect(set.length, mjSetSize);
      final counts = countsOf(set);
      for (var k = 0; k < 34; k++) {
        expect(counts[k], 4, reason: kindName(k));
      }
      expect(counts[mjFlower], 8);
      expect(counts[mjJoker], 8);
      expect(set.toSet().length, mjTiles);
      for (var k = 0; k < mjKinds; k++) {
        expect(copiesOf(k), counts[k]);
      }
    });

    test('codes read and write', () {
      expect(t('123d'), [0, 1, 2]);
      expect(t('9b'), [17]);
      expect(t('1z5z7z'), [mjEast, mjRed, mjSoap]);
      expect(t('1f8f'), [34, 41]);
      expect(t('00j'), [mjJokerTile, mjJokerTile]);
      expect(tilesCode(t('312d 55z 9c 2f 0j')), '123d9c55z2f0j');
      expect(tileName(one('5d')), '5 Dot');
      expect(tileName(one('3b')), '3 Bam');
      expect(tileName(one('6z')), 'Green Dragon');
      expect(tileName(one('7z')), 'Soap');
      expect(tileName(one('3f')), 'Flower');
      expect(kindOf(one('3f')), mjFlower);
      expect(kindOf(mjJokerTile), mjJoker);
    });

    test('a rack sorts flowers, Bams, Craks, Dots, winds, dragons, jokers', () {
      expect(tilesCode(sortTiles(t('0j 5z 1z 4z 3d 2c 1b 2f'))), tilesCode(t('2f 1b 2c 3d 4z 1z 5z 0j')));
      expect(sortTiles(t('0j 5z 1z 4z 3d 2c 1b 2f')), [35, 9, 19, 2, mjNorth, mjEast, mjRed, mjJokerTile]);
    });
  });

  group('the card', () {
    test('is sane: 14 tiles a line, makeable from one set, no tile in two groups', () {
      expect(duelCard.problems(), isEmpty);
      expect(duelCard.lines.length, inInclusiveRange(40, 50));
      expect({for (final l in duelCard.lines) l.id}.length, duelCard.lines.length);
      for (final s in CardSection.values) {
        expect(duelCard.section(s), isNotEmpty, reason: s.title);
      }
    });

    test('has a spread of exposed and concealed lines, and values that fit', () {
      final concealed = duelCard.lines.where((l) => l.concealed).length;
      expect(concealed, inInclusiveRange(12, 22));
      for (final l in duelCard.lines) {
        expect(l.value, inInclusiveRange(25, 75), reason: l.id);
        // Only singles and pairs: always concealed, and the dearest.
        if (l.pairsOnly) {
          expect(l.concealed, isTrue, reason: l.id);
          expect(l.value, greaterThanOrEqualTo(50), reason: l.id);
        } else {
          expect(l.value, lessThan(50), reason: l.id);
        }
        // A quint needs a joker: it pays for it.
        if (l.groups.any((g) => g.same && g.size >= 5)) {
          expect(l.value, greaterThanOrEqualTo(40), reason: l.id);
        }
        expect(l.note.isNotEmpty || l.id == 'winds.1', isTrue, reason: l.id);
      }
    });

    test('the pattern language: suits, runs, dragons, zeros', () {
      // Three colours are three different suits, any three: 6 ways, by 9
      // numbers.
      final like = CardLine('t.1', CardSection.like, 'FF xxxxa xxxxb xxxxc', 25);
      expect(like.instances.length, 9, reason: 'the suits are alike here: 9 numbers');
      // A run of five in one suit: 5 starts by 3 suits.
      final run = CardLine('t.2', CardSection.runs, 'xxa yyya zzzza uuua vva', 25);
      expect(run.instances.length, 15);
      expect(run.printed(), ['11', '222', '3333', '444', '55']);
      expect(run.printed(5), ['55', '666', '7777', '888', '99']);
      // A dragon in a colour is that suit's own: Soap with Dots, Green
      // with Bams, Red with Craks.
      final own = CardLine('t.3', CardSection.evens, '2222a DDDa 8888b DDDb', 25);
      for (final i in own.instances) {
        final suit = i.needs.firstWhere((x) => x.kind < 27 && x.kind % 9 == 1).kind ~/ 9;
        expect(i.needOf(dragonOfSuit[suit]), 3, reason: '$i');
      }
      expect(dragonOfSuit, [mjSoap, mjGreen, mjRed]);
      // Any dragon: three ways. A zero is a Soap.
      final any = CardLine('t.4', CardSection.like, 'FF 111a 111b 111c DDD?', 25);
      expect(any.instances.length, 3);
      final year = CardLine('t.5', CardSection.year, 'FF 2027a 2222b 7777b', 25);
      expect(year.instances.length, 6);
      for (final i in year.instances) {
        expect(i.needOf(mjSoap), 1);
        expect(i.groupOf(mjSoap), isFalse);
      }
      // Limited numbers.
      final odd = CardLine('t.6', CardSection.odds, 'FF xxxxa xxxxb xxxxc', 25, only: {1, 3, 5, 7, 9});
      expect(odd.instances.length, 5);
      expect(() => CardLine('t.7', CardSection.odds, 'FF 1111', 25), throwsFormatException);
      expect(() => CardLine('t.8', CardSection.odds, 'FFa 1111a', 25), throwsFormatException);
    });

    test('every way of filling in every line is Mahjong', () {
      var n = 0;
      for (final l in duelCard.lines) {
        for (final i in l.instances) {
          final hand = natural(i);
          expect(hand.length, 14, reason: '$i');
          final counts = countsOf(hand);
          expect(i.distance(counts, const []), 0, reason: '$i');
          expect(i.completes(counts, const []), isTrue, reason: '$i');
          final made = duelCard.winning(counts, const []);
          expect(made, isNotNull, reason: '$i');
          expect(made!.line.value, greaterThanOrEqualTo(l.value), reason: '$i');
          n++;
        }
      }
      expect(n, duelCard.instances.length);
      expect(n, greaterThan(500));
    });

    test('one tile off is not Mahjong, whichever tile it is', () {
      for (final i in duelCard.instances) {
        final junk = [
          for (var k = 0; k < 34; k++)
            if (i.needOf(k) == 0) k,
        ];
        for (final x in i.needs) {
          final hand = natural(i)..remove(tileOfKind(x.kind));
          expect(i.distance(countsOf(hand), const []), 1, reason: '$i less a ${kindName(x.kind)}');
          expect(i.completes(countsOf(hand), const []), isFalse);
          // A stray tile in its place: 14 tiles, still one away.
          final wrong = [...hand, junk[(x.kind * 7) % junk.length]];
          expect(i.completes(countsOf(wrong), const []), isFalse, reason: '$i');
          expect(i.distance(countsOf(wrong), const []), 1);
          // One too many isn't Mahjong either.
          expect(i.completes(countsOf([...natural(i), junk.first]), const []), isFalse);
        }
      }
    });

    test('jokers fill groups of three or more, never a pair or a single', () {
      for (final i in duelCard.instances) {
        for (final x in i.needs) {
          final hand = natural(i)
            ..remove(tileOfKind(x.kind))
            ..add(mjJokerTile);
          final counts = countsOf(hand);
          if (x.group) {
            expect(i.completes(counts, const []), isTrue, reason: '$i: a joker in the ${kindName(x.kind)}s');
          } else {
            expect(i.completes(counts, const []), isFalse, reason: '$i: a joker for a ${kindName(x.kind)}');
            expect(i.distance(counts, const []), 1);
          }
        }
        // All jokers for every group: still that line (the pairs real).
        final hand = <int>[];
        var jokers = 0;
        for (final x in i.needs) {
          for (var n = 0; n < x.count; n++) {
            if (x.group && jokers < 8) {
              hand.add(mjJokerTile);
              jokers++;
            } else {
              hand.add(tileOfKind(x.kind));
            }
          }
        }
        expect(i.completes(countsOf(hand), const []), isTrue, reason: '$i with $jokers jokers');
      }
    });

    test('concealed lines refuse exposures; exposed lines take their own groups only', () {
      for (final i in duelCard.instances) {
        for (final x in i.needs.where((x) => x.group)) {
          final e = Exposure(x.kind, List.filled(x.count, tileOfKind(x.kind)));
          final rest = natural(i);
          for (var n = 0; n < x.count; n++) {
            rest.remove(tileOfKind(x.kind));
          }
          final counts = countsOf(rest);
          if (i.line.concealed) {
            expect(i.distance(counts, [e]), mjNever, reason: '$i');
            expect(i.completes(counts, [e]), isFalse);
          } else {
            expect(i.completes(counts, [e]), isTrue, reason: '$i exposing ${kindName(x.kind)}');
            // With a joker in the exposure too.
            final j = Exposure(x.kind, [...List.filled(x.count - 1, tileOfKind(x.kind)), mjJokerTile]);
            expect(i.completes(counts, [j]), isTrue);
            // The wrong size of group is a dead hand.
            final wrong = Exposure(x.kind, List.filled(x.count == 3 ? 4 : 3, tileOfKind(x.kind)));
            expect(i.distance(counts, [wrong]), mjNever, reason: '$i');
          }
        }
        // A group the line doesn't have at all.
        final stray = [
          for (var k = 0; k < 34; k++)
            if (i.needOf(k) == 0) k,
        ].first;
        expect(i.distance(countsOf(natural(i)), [Exposure(stray, List.filled(3, stray))]), mjNever);
        // A pair or single can't have been exposed.
        for (final x in i.needs.where((x) => !x.group)) {
          expect(i.fits([Exposure(x.kind, List.filled(x.count, tileOfKind(x.kind)))]), isFalse);
        }
      }
    });

    test('distance counts the tiles still needed, jokers and all', () {
      final rng = Random(5);
      for (final i in duelCard.instances) {
        final hand = natural(i)..shuffle(rng);
        final gone = 1 + rng.nextInt(6);
        final kept = hand.sublist(gone);
        expect(i.distance(countsOf(kept), const []), gone, reason: '$i');
        // Jokers held cover missing group tiles only.
        final removed = hand.sublist(0, gone);
        final groupTiles = removed.where((x) => i.groupOf(kindOf(x))).length;
        final withJokers = [...kept, mjJokerTile, mjJokerTile];
        expect(i.distance(countsOf(withJokers), const []), gone - min(2, groupTiles), reason: '$i');
      }
    });

    test('the best paying line is the one made', () {
      // A jokerless Singles & Pairs year hand.
      final i = line('pairs.6').instances.first;
      expect(duelCard.winning(countsOf(natural(i)), const [])!.line.id, 'pairs.6');
      expect(duelCard.winning(countsOf(t('123d 456d 789b 111c 55z')), const []), isNull);
    });

    test('closest: the nearest way to fill a line in', () {
      final l = line('like.1');
      final hand = t('12f 555d 55b 5c 1z 2z 3z 4z 9b');
      final (i, d) = duelCard.closest(l, countsOf(hand), const []);
      expect(i.n, 5);
      expect(d, 6);
      final ts = rankTargets(duelCard, countsOf(hand), const [], take: 3);
      expect(ts.first.distance, lessThanOrEqualTo(d));
    });
  });

  group('the deal and the Charleston', () {
    test('East holds 14, the others 13; the wall has the other 99', () {
      for (var seed = 0; seed < 20; seed++) {
        final g = Mahjong(seed: seed);
        for (var p = 0; p < 4; p++) {
          expect(g.concealed[p].length, p == g.dealer ? 14 : 13);
        }
        expect(g.wall.length, 99);
        expect(g.tilesInPlay, mjSetSize);
        expect(g.phase, MjPhase.passing);
        expect(g.dice.every((d) => d >= 1 && d <= 6), isTrue);
      }
    });

    test('right, across, left: three tiles each way', () {
      final g = Mahjong(seed: 3);
      List<List<int>> firstThree() => [
        for (var p = 0; p < 4; p++) g.concealed[p].where((x) => !isJoker(x)).take(3).toList(),
      ];
      for (final step in [1, 2, 3]) {
        final sent = firstThree();
        final before = [for (final c in g.concealed) c.length];
        expect(g.passTo(0), step);
        expect(g.passFrom(0), (4 - step) % 4);
        g.pass(sent);
        for (var p = 0; p < 4; p++) {
          expect(g.concealed[p].length, before[p]);
          expect(g.lastGot[(p + step) % 4], sent[p], reason: 'pass $step from $p');
        }
        expect(g.tilesInPlay, mjSetSize);
      }
      expect(g.phase, MjPhase.voting);
    });

    test('jokers can never be passed, nor tiles you don\'t hold, nor two on a plain pass', () {
      final g = Mahjong(seed: 3);
      final ok = [for (var p = 0; p < 4; p++) g.concealed[p].where((x) => !isJoker(x)).take(3).toList()];
      g.concealed[0].add(mjJokerTile);
      expect(
        () => g.pass([
          [mjJokerTile, ...ok[0].take(2)],
          ok[1],
          ok[2],
          ok[3],
        ]),
        throwsArgumentError,
      );
      expect(() => g.pass([ok[0].take(2).toList(), ok[1], ok[2], ok[3]]), throwsArgumentError);
      final missing = [for (var x = 0; x < 34; x++) x].firstWhere((x) => !g.concealed[1].contains(x));
      expect(
        () => g.pass([
          ok[0],
          [missing, ...ok[1].take(2)],
          ok[2],
          ok[3],
        ]),
        throwsArgumentError,
      );
      expect(g.moves, isEmpty);
    });

    test('a blind pass sends on tiles unseen: everyone still ends with what they had', () {
      final rng = Random(8);
      for (var seed = 0; seed < 60; seed++) {
        final g = Mahjong(seed: seed);
        List<int> some(int p, int n) => g.concealed[p].where((x) => !isJoker(x)).take(n).toList();
        g.pass([for (var p = 0; p < 4; p++) some(p, 3)]);
        g.pass([for (var p = 0; p < 4; p++) some(p, 3)]);
        expect(g.blindAllowed, isTrue);
        final own = [for (var p = 0; p < 4; p++) some(p, rng.nextInt(4))];
        final before = [for (final c in g.concealed) c.length];
        final had = [
          for (final c in g.concealed) [...c],
        ];
        g.pass(own);
        for (var p = 0; p < 4; p++) {
          expect(g.concealed[p].length, before[p], reason: 'seed $seed seat $p passed ${own[p].length}');
          // Nobody gets more than they gave of their own.
          expect(g.lastGot[p].length, lessThanOrEqualTo(3));
          expect(g.lastGot[p].length, greaterThanOrEqualTo(own[p].isEmpty ? 0 : 0));
          // What you kept is still yours.
          final kept = [...had[p]];
          for (final x in own[p]) {
            kept.remove(x);
          }
          final now = [...g.concealed[p]];
          for (final x in kept) {
            expect(now.remove(x), isTrue);
          }
        }
        expect(g.tilesInPlay, mjSetSize);
      }
    });

    test('a blind pass: your three go left, and the tiles you stole never reach your rack', () {
      final g = Mahjong(seed: 4);
      List<int> some(int p, int n) => g.concealed[p].where((x) => !isJoker(x)).take(n).toList();
      g.pass([for (var p = 0; p < 4; p++) some(p, 3)]);
      g.pass([for (var p = 0; p < 4; p++) some(p, 3)]);
      // The first left: seat 0 passes one of its own and two blind (from
      // what seat 1, on its right, passes it).
      final own = [some(0, 1), some(1, 3), some(2, 3), some(3, 3)];
      g.pass(own);
      // Seat 3 (on seat 0's left) gets seat 0's one and two of seat 1's.
      expect(g.lastGot[3], [...own[0], ...own[1].take(2)]);
      expect(g.lastGot[0], [own[1][2]]);
      expect(g.lastGot[1], own[2]);
      expect(g.lastGot[2], own[3]);
    });

    test('anyone can stop the second Charleston; the courtesy pass is the lower ask', () {
      final g = Mahjong(seed: 6);
      List<int> some(int p, int n) => g.concealed[p].where((x) => !isJoker(x)).take(n).toList();
      for (var i = 0; i < 3; i++) {
        g.pass([for (var p = 0; p < 4; p++) some(p, 3)]);
      }
      g.vote([true, true, false, true]);
      expect(g.phase, MjPhase.courtesy);
      g.courtesyWants([3, 0, 1, 2]);
      expect(g.courtesy, [1, 0]);
      expect(g.courtesyCount(0), 1);
      expect(g.courtesyCount(3), 0);
      expect(g.phase, MjPhase.courtesyPass);
      final mine = some(0, 1), theirs = some(2, 1);
      expect(() => g.courtesyTiles([some(0, 2), [], theirs, []]), throwsArgumentError);
      g.courtesyTiles([mine, [], theirs, []]);
      expect(g.lastGot[0], theirs);
      expect(g.lastGot[2], mine);
      expect(g.phase, MjPhase.turn);
      expect(g.turn, g.dealer);
      expect(g.concealed[g.dealer].length, 14);
      expect(g.tilesInPlay, mjSetSize);
    });

    test('nobody stops it: left, across, right, then the courtesy; nobody asking skips it', () {
      final g = Mahjong(seed: 7);
      List<int> some(int p, int n) => g.concealed[p].where((x) => !isJoker(x)).take(n).toList();
      for (var i = 0; i < 3; i++) {
        g.pass([for (var p = 0; p < 4; p++) some(p, 3)]);
      }
      g.vote([true, true, true, true]);
      expect(g.phase, MjPhase.passing);
      expect([g.passTo(0)], [3]);
      for (final to in [3, 2, 1]) {
        expect(g.passTo(0), to);
        g.pass([for (var p = 0; p < 4; p++) some(p, 3)]);
      }
      expect(g.phase, MjPhase.courtesy);
      g.courtesyWants([0, 3, 2, 0]);
      expect(g.phase, MjPhase.turn);
    });

    test('quick: the first Charleston only; none: straight to play', () {
      final q = Mahjong(seed: 2, rules: const MahjongRules(charleston: Charleston.quick));
      for (var i = 0; i < 3; i++) {
        q.pass([for (var p = 0; p < 4; p++) q.concealed[p].where((x) => !isJoker(x)).take(3).toList()]);
      }
      expect(q.phase, MjPhase.turn);
      expect(Mahjong(seed: 2, rules: const MahjongRules(charleston: Charleston.none)).phase, MjPhase.turn);
    });
  });

  group('play', () {
    // like.1: FF 5555 5555 5555 in three suits.
    const likeFives = '12f 5555d 555b 5555c';

    test('East discards first; then draw and discard round to the right', () {
      final g = Mahjong(seed: 9, rules: const MahjongRules(charleston: Charleston.none));
      final east = g.dealer;
      expect(g.turn, east);
      expect(g.drawn, isNull);
      g.discardTile(east, g.concealed[east].firstWhere((x) => !isJoker(x)));
      expect(g.phase, MjPhase.claims);
      g.resolve(const {});
      expect(g.turn, (east + 1) % 4);
      expect(g.drawn, isNotNull);
      expect(g.concealed[g.turn].length, 14);
      expect(g.wall.length, 98);
      expect(() => g.discardTile(east, g.concealed[east].first), throwsStateError);
    });

    test('a discard is called for a pung or kong and exposed; play goes on from the caller', () {
      final g = rigged([
        '12f 111d 222d 333d 9c 4z',
        '12f 555b 5555c 55d 78d',
        '1234567d 123456b',
        '1234567c 123456b',
      ]);
      g.discardTile(0, one('4z'));
      g.resolve(const {});
      // Seat 1 drew; put the 5 Dot out from seat 1 instead: rig seat 0.
      final h = rigged([
        '12f 111d 222d 333d 9c 5d',
        '12f 555b 5555c 55d 7d 8d',
        '1234567d 123456b',
        '1234567c 123456b',
      ]);
      h.discardTile(0, one('5d'));
      expect(h.claimOptions(1), contains(const MjCall.expose(3)));
      expect(h.claimOptions(1), isNot(contains(const MjCall.mahjong())));
      expect(h.claimOptions(2), isEmpty);
      h.resolve({1: const MjCall.expose(3)});
      expect(h.turn, 1);
      expect(h.phase, MjPhase.turn);
      expect(h.drawn, isNull, reason: 'no draw after a call');
      expect(h.exposed[1].single.kind, one('5d'));
      expect(h.exposed[1].single.size, 3);
      expect(h.concealed[1].length, 11);
      expect(h.discards, isEmpty, reason: 'the called tile left the table');
      expect(h.events.whereType<Called>().single.from, 0);
    });

    test('jokers help a call (naturals go down first); a pair can\'t be called', () {
      final g = rigged(['12f 111d 222d 333d 9c 5d', '12f 555b 5555c 5d 00j 7d 8d', '1234567d 123456b', '7c']);
      g.discardTile(0, one('5d'));
      // One real 5 Dot and two jokers: a pung, or a kong.
      expect(g.claimOptions(1), containsAll([const MjCall.expose(3), const MjCall.expose(4)]));
      g.resolve({1: const MjCall.expose(4)});
      final e = g.exposed[1].single;
      expect(e.tiles, [one('5d'), one('5d'), mjJokerTile, mjJokerTile]);
      expect(e.jokers, 2);
      expect(g.concealed[1].where(isJoker), isEmpty);

      // A flower pair wanted: the flower can't be called for it.
      final h = rigged(['1f 111d 222d 333d 9c 5d 1z 2z', '2f 5555b 5555c 5555d', '1234567d 123456b', '7c']);
      h.discardTile(0, one('1f'));
      expect(h.claimOptions(1), [const MjCall.mahjong()], reason: 'only for Mahjong');
      final k = rigged(['1f 111d 222d 333d 9c 5d 1z 2z', '2f 555b 5555c 5555d 7d', '1234567d 123456b', '7c']);
      k.discardTile(0, one('1f'));
      expect(k.claimOptions(1), isEmpty, reason: 'one flower and no joker: nothing to call for');
    });

    test('a discarded joker is dead', () {
      final g = rigged(['12f 111d 222d 333d 9c 0j', '12f 555b 5555c 555d 00j', '1234567d 123456b', '7c']);
      g.discardTile(0, mjJokerTile);
      for (var p = 1; p < 4; p++) {
        expect(g.claimOptions(p), isEmpty);
      }
      g.resolve({1: const MjCall.expose(3)});
      expect(g.turn, 1);
      expect(g.exposed[1], isEmpty);
      expect(g.discards, [mjJokerTile]);
    });

    test('calls that would leave a dead hand are refused', () {
      // 5 Dots exposed as a pung: only lines with a pung of 5 Dot are
      // left, so a kong of 1 Dot next to it fits no line with both.
      final g = rigged(['12f 111d 222d 333d 9c 2c', '12f 222c 9999b 88b 78d', '1234567d 123456b', '7c']);
      g.exposed[1].add(Exposure(one('5d'), t('555d')));
      g.concealed[1].removeRange(0, 3);
      g.discardTile(0, one('2c'));
      final sizes = g.exposeSizes(1, one('2c'));
      for (final s in sizes) {
        expect(
          duelCard.instances.any(
            (i) => i.fits([...g.exposed[1], Exposure(one('2c'), List.filled(s, one('2c')))]),
          ),
          isTrue,
        );
      }
      // The same group twice, never.
      g.exposed[1].add(Exposure(one('2c'), t('222c')));
      expect(g.exposeSizes(1, one('2c')), isEmpty);
      // A hand going for a concealed line can still call, as long as some
      // exposed line takes the group; a size no line has, never.
      final h = rigged(['12f 111d 222d 333d 9c 1z', '12f 1111z 0000j 5c', '1234567d 123456b', '7c']);
      h.discardTile(0, one('1z'));
      expect(h.exposeSizes(1, mjEast), [3], reason: 'East is only ever a pung on this card');
    });

    test('Mahjong beats an exposure; of two Mahjongs the next in turn takes it', () {
      final g = rigged(['12f 111d 222d 333d 9c 5b', '12f 55b 5555c 555d 78d', likeFives, likeFives]);
      g.discardTile(0, one('5b'));
      expect(g.claimOptions(1), contains(const MjCall.expose(3)));
      expect(g.claimOptions(2), contains(const MjCall.mahjong()));
      expect(
        g.winningClaim({1: const MjCall.expose(3), 2: const MjCall.mahjong(), 3: const MjCall.mahjong()}),
        (2, const MjCall.mahjong()),
      );
      expect(g.winningClaim({1: const MjCall.expose(3)}), (1, const MjCall.expose(3)));
      // Seat 3 alone: seat 3.
      expect(g.winningClaim({3: const MjCall.mahjong()})!.$1, 3);
      g.resolve({1: const MjCall.expose(3), 2: const MjCall.mahjong(), 3: const MjCall.mahjong()});
      expect(g.isOver, isTrue);
      final r = g.lastResult!;
      expect(r.winner, 2);
      expect(r.from, 0);
      expect(r.made!.line.id, 'like.1');
      // 30, jokerless so doubled: the discarder pays double again.
      expect(r.jokerless, isTrue);
      expect(r.payments, [-120, -60, 240, -60]);
      expect(g.scores, r.payments);
      expect(g.leaders, [2]);
    });

    test('self-drawn: everyone pays double; a joker in the hand: no jokerless bonus', () {
      final g = rigged(['12f 5555d 5555b 555c 0j', '1234567d 123456b', '1234567d 123456c', '7c']);
      expect(g.canDeclare(0), isTrue);
      expect(g.canDeclare(1), isFalse);
      g.declare(0);
      final r = g.lastResult!;
      expect(r.selfDrawn, isTrue);
      expect(r.jokerless, isFalse);
      expect(r.payments, [180, -60, -60, -60]);
      expect(() => rigged(['12f 5555d 5555b 555c 9d', '1d', '1d', '1d']).declare(0), throwsStateError);
    });

    test('Singles & Pairs pays its value: no jokerless doubling', () {
      final i = line('pairs.5').instances.first;
      final g = rigged([tilesCode(natural(i)), '1d', '1d', '1d']);
      g.declare(0);
      final r = g.lastResult!;
      expect(r.made!.line.id, 'pairs.5');
      expect(r.jokerless, isFalse);
      expect(r.payments, [360, -120, -120, -120]);
    });

    test('a concealed line: Mahjong on a discard is fine, with an exposure it is not', () {
      // like.3 (C): FF 555 555 555 DDD.
      final g = rigged(['1z 2z', '12f 555d 555b 555c 55z', '1d', '1d'], turn: 0);
      g.concealed[0].add(mjRed);
      g.discardTile(0, mjRed);
      expect(g.claimOptions(1), contains(const MjCall.mahjong()));
      g.resolve({1: const MjCall.mahjong()});
      expect(g.lastResult!.made!.line.id, 'like.3');
      expect(g.lastResult!.made!.line.concealed, isTrue);

      final h = rigged(['1z 2z', '12f 555b 555c 55z', '1d', '1d']);
      h.exposed[1].add(Exposure(one('5d'), t('555d')));
      h.concealed[0].add(mjRed);
      h.discardTile(0, mjRed);
      expect(h.claimOptions(1), isNot(contains(const MjCall.mahjong())));
    });

    test('joker exchange: your real tile for the joker in anyone\'s exposure', () {
      final g = rigged(['12f 5555d 555b 55c 9d 9c 5c', '1234567d 12345b', '1d', '1d']);
      g.exposed[1].add(Exposure(one('5c'), [one('5c'), one('5c'), mjJokerTile]));
      g.exposed[2].add(Exposure(one('9b'), [one('9b'), one('9b'), mjJokerTile]));
      expect(g.exchangeOptions(0), [(1, 0)]);
      expect(g.exchangeOptions(1), isEmpty, reason: 'only on your own turn');
      expect(() => g.exchange(0, 2, 0), throwsStateError);
      g.exchange(0, 1, 0);
      expect(g.exposed[1].single.tiles, [one('5c'), one('5c'), one('5c')]);
      expect(g.exposed[1].single.jokers, 0);
      expect(g.concealed[0].where(isJoker).length, 1);
      expect(g.concealed[0].length, 14);
      expect(g.phase, MjPhase.turn);
      expect(g.exchangeOptions(0), isEmpty);
      // Still to discard.
      g.discardTile(0, one('9d'));
      expect(g.phase, MjPhase.claims);
    });

    test('a joker taken that completes the hand is a self-drawn Mahjong', () {
      // FF 5555d 5555b 555c + a 9d to swap? No: holds 9b, swaps it for a
      // joker that finishes the craks.
      final g = rigged(['12f 5555d 5555b 555c 9b', '1d', '1d', '1d']);
      g.exposed[2].add(Exposure(one('9b'), [one('9b'), one('9b'), mjJokerTile]));
      expect(g.canDeclare(0), isFalse);
      g.exchange(0, 2, 0);
      expect(g.canDeclare(0), isTrue);
      g.declare(0);
      expect(g.lastResult!.selfDrawn, isTrue);
      expect(g.lastResult!.payments[0], 180);
    });

    test('the wall running out is a wall game: nobody pays', () {
      final g = rigged([
        '12f 111d 222d 333d 9c 4z',
        '1234567d 123456b',
        '1234567d 123456c',
        '1234567c 123456b',
      ]);
      g.wall.removeRange(1, g.wall.length);
      g.discardTile(0, one('4z'));
      g.resolve(const {});
      expect(g.phase, MjPhase.turn);
      g.discardTile(1, g.drawn!);
      g.resolve(const {});
      expect(g.isOver, isTrue);
      expect(g.lastResult!.wallGame, isTrue);
      expect(g.lastResult!.payments, [0, 0, 0, 0]);
      expect(g.events.last, isA<WallGame>());
      expect(g.leaders.length, 4);
    });

    test('four hands: East moves on each hand', () {
      final g = botGame(11, hands: 4, charleston: Charleston.quick);
      expect(g.results.length, 4);
      expect([for (final r in g.results) r.dealer], [for (var h = 0; h < 4; h++) (g.firstDealer + h) % 4]);
      expect(g.scores.reduce((a, b) => a + b), 0);
    });
  });

  group('saving', () {
    test('a game replays from its seed and moves, mid-Charleston and mid-play', () {
      final rng = Random(3);
      final bots = [for (var p = 0; p < 4; p++) MahjongBot(difficulty: Difficulty.normal, rng: rng)];
      final g = Mahjong(seed: 77, rules: const MahjongRules(hands: 2));
      for (final stop in [2, 5, 40, 200, 100000]) {
        while (!g.isOver && g.moves.length < stop) {
          botStep(g, bots);
        }
        final again = Mahjong(seed: 77, rules: const MahjongRules(hands: 2));
        for (final m in g.moves) {
          again.apply(m);
        }
        expect(again.phase, g.phase, reason: 'after ${g.moves.length} moves');
        expect(again.passNo, g.passNo);
        expect(again.wall, g.wall);
        expect(again.discards, g.discards);
        expect(again.scores, g.scores);
        for (var p = 0; p < 4; p++) {
          expect(again.concealed[p], g.concealed[p]);
          expect([for (final e in again.exposed[p]) e.tiles], [for (final e in g.exposed[p]) e.tiles]);
        }
      }
      expect(g.isOver, isTrue);
    });
  });

  group('bots', () {
    test('never pass a joker, pass three (fewer only blind), and keep what their line wants', () {
      for (var seed = 0; seed < 40; seed++) {
        final rng = Random(seed);
        final g = Mahjong(seed: seed);
        final bots = [for (var p = 0; p < 4; p++) MahjongBot(difficulty: Difficulty.values[p % 3], rng: rng)];
        while (g.phase == MjPhase.passing) {
          final tiles = [for (var p = 0; p < 4; p++) bots[p].passTiles(g, p)];
          for (var p = 0; p < 4; p++) {
            expect(tiles[p].any(isJoker), isFalse);
            if (!g.blindAllowed) expect(tiles[p].length, 3);
          }
          g.pass(tiles);
          if (g.phase == MjPhase.voting) g.vote([for (var p = 0; p < 4; p++) bots[p].goOn(g, p)]);
        }
      }
    });

    test('take Mahjong, call for their line, leave a concealed line alone', () {
      final rng = Random(1);
      final bot = MahjongBot(difficulty: Difficulty.hard, rng: rng);
      // One from like.1 on a 5 Bam: Mahjong.
      final g = rigged(['1z 2z 5b', '12f 5555d 555b 5555c', '1d', '1d']);
      g.discardTile(0, one('5b'));
      expect(bot.claim(g, 1), const MjCall.mahjong());
      // Two away: the 5 Bam is called for the kong.
      final h = rigged(['1z 2z 5b', '12f 5555d 55b 0j 555c 9d', '1d', '1d']);
      h.discardTile(0, one('5b'));
      expect(MahjongBot(difficulty: Difficulty.hard, rng: rng).claim(h, 1), const MjCall.expose(4));
      // Going for a concealed line: no call.
      final c = rigged(['1z 2z 5b', '11f 55d 55b 555c 555z 9d', '1d', '1d']);
      c.discardTile(0, one('5b'));
      final quiet = MahjongBot(difficulty: Difficulty.hard, rng: rng);
      expect(quiet.targets(c, 1).first.line.concealed, isTrue);
      expect(quiet.claim(c, 1), isNull);
    });

    test('throw what no line wants, and take a joker they can use', () {
      final rng = Random(2);
      final g = rigged(['12f 5555d 555b 555c 9d 1z 5c', '1d', '1d', '1d']);
      g.exposed[2].add(Exposure(mjEast, [mjEast, mjEast, mjJokerTile]));
      final bot = MahjongBot(difficulty: Difficulty.hard, rng: rng);
      expect(bot.turn(g, 0), {'k': 'j', 'p': 0, 's': 2, 'e': 0});
      g.exchange(0, 2, 0);
      expect(bot.turn(g, 0), {'k': 'd', 'p': 0, 't': one('9d')});
    });

    test(
      '2,400 bot games at every mix of levels: no deadlock, every tile accounted for, every Mahjong on the card',
      () {
        const games = 2400;
        var walls = 0, turns = 0, selfDrawn = 0, calls = 0, swaps = 0, jokerless = 0;
        final wins = <Difficulty, int>{}, seats = <Difficulty, int>{};
        final lines = <String, int>{};
        for (var seed = 0; seed < games; seed++) {
          // All Easy, all Normal, all Hard, then every seat order of a mix.
          final levels = switch (seed % 6) {
            0 => List.filled(4, Difficulty.easy),
            1 => List.filled(4, Difficulty.normal),
            2 => List.filled(4, Difficulty.hard),
            _ => [for (var p = 0; p < 4; p++) Difficulty.values[(seed + p) % 3]],
          };
          final g = botGame(seed, levels: levels, charleston: Charleston.values[(seed ~/ 6) % 2]);
          turns += g.events.whereType<Discarded>().length;
          calls += g.events.whereType<Called>().length;
          swaps += g.events.whereType<Exchanged>().length;
          for (final l in levels) {
            seats[l] = (seats[l] ?? 0) + 1;
          }
          final r = g.lastResult!;
          if (r.wallGame) {
            walls++;
            expect(g.wall, isEmpty);
            expect(r.payments, [0, 0, 0, 0]);
            continue;
          }
          // The hand shown is 14 tiles and matches the line it claims,
          // checked from scratch.
          final total = r.concealed.length + r.exposed.fold(0, (a, e) => a + e.size);
          expect(total, 14, reason: 'game $seed');
          final made = duelCard.winning(countsOf(r.concealed), r.exposed);
          expect(made, isNotNull, reason: 'game $seed');
          expect(made!.line.id, r.made!.line.id);
          expect(r.made!.completes(countsOf(r.concealed), r.exposed), isTrue);
          if (r.made!.line.concealed) expect(r.exposed, isEmpty, reason: 'game $seed');
          // Exposures hold no pairs, the right tiles, and only jokers besides.
          for (var p = 0; p < 4; p++) {
            for (final e in g.exposed[p]) {
              expect(e.size, greaterThanOrEqualTo(3));
              expect(e.tiles.every((x) => isJoker(x) || kindOf(x) == e.kind), isTrue);
            }
          }
          // Payments: zero sum, the value doubled as the rules say.
          expect(r.payments.reduce((a, b) => a + b), 0);
          final base = r.value * (r.jokerless ? 2 : 1);
          expect(r.payments[r.winner!], r.selfDrawn ? base * 6 : base * 4);
          if (r.from != null) expect(r.payments[r.from!], -base * 2);
          if (r.selfDrawn) selfDrawn++;
          if (r.jokerless) jokerless++;
          wins[levels[r.winner!]] = (wins[levels[r.winner!]] ?? 0) + 1;
          lines[r.made!.line.id] = (lines[r.made!.line.id] ?? 0) + 1;
        }
        final won = games - walls;
        final never = [
          for (final l in duelCard.lines)
            if (!lines.containsKey(l.id)) l.id,
        ];
        // ignore: avoid_print
        print(
          'Mahjong bots, $games hands: ${(100 * won / games).toStringAsFixed(1)}% won, '
          '${(100 * walls / games).toStringAsFixed(1)}% wall games, ${(turns / games).toStringAsFixed(1)} discards a '
          'hand, ${(100 * selfDrawn / won).toStringAsFixed(0)}% of wins self-drawn, $jokerless jokerless, '
          '${(calls / games).toStringAsFixed(2)} calls and ${(swaps / games).toStringAsFixed(2)} joker swaps a hand. '
          'Wins per seat: ${[for (final l in Difficulty.values) '${l.name} ${(100 * (wins[l] ?? 0) / seats[l]!).toStringAsFixed(1)}%'].join(', ')}. '
          'Lines won: ${lines.length} of ${duelCard.lines.length}; never: ${never.isEmpty ? 'none' : never.join(', ')}. '
          'Most: ${(lines.entries.toList()..sort((a, b) => b.value - a.value)).take(5).map((e) => '${e.key} ${e.value}').join(', ')}.',
        );
        // Wall games happen, but most hands are won.
        expect(walls / games, inInclusiveRange(0.08, 0.45));
        // Better bots win more.
        expect(
          wins[Difficulty.hard]! / seats[Difficulty.hard]!,
          greaterThan(wins[Difficulty.easy]! / seats[Difficulty.easy]!),
        );
        // Nearly the whole card gets won.
        expect(lines.length, greaterThanOrEqualTo(duelCard.lines.length - 6));
      },
      timeout: const Timeout(Duration(minutes: 8)),
    );
  });
}
