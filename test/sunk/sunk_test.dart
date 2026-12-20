import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/sunk/sunk.dart';
import 'package:duel_engine/sunk/sunk_bot.dart';
import 'package:flutter_test/flutter_test.dart';

SunkCard t(int v) => SunkCard(SunkKind.treasure, v);
const air = SunkCard(SunkKind.air), boo = SunkCard(SunkKind.boo);

/// [top] first off the sea (the first card is the drift).
SunkGame game(List<SunkCard> top, {int players = 2, int rounds = sunkRounds}) =>
    SunkGame(players: players, sea: [...top.reversed], rounds: rounds)..begin();

List<int> bag(SunkGame g, int p) => [for (final c in g.bags[p]) c.value];

/// Bot games: [levels] per seat, seat [first] starts.
SunkGame botGame(List<Difficulty> levels, Random rng, {int first = 0}) {
  final n = levels.length;
  final g = SunkGame(players: n, sea: sunkDeck()..shuffle(rng), first: first)
    ..reshuffle = (c) => c.shuffle(rng);
  final bots = [
    for (var p = 0; p < n; p++)
      SunkBot(me: p, difficulty: levels[p], style: SunkStyle.values[rng.nextInt(3)], rng: rng),
  ];
  for (var k = 0; k < 5000 && !g.isOver; k++) {
    sunkPlay(g, bots[g.turn].decide(g));
  }
  expect(g.isOver, isTrue);
  return g;
}

/// Seat 0 at [strong] against [weak]: its share of the wins (ties split).
double share(Difficulty strong, Difficulty weak, int players, int games, int seed) {
  final rng = Random(seed);
  var w = 0.0;
  for (var i = 0; i < games; i++) {
    final g = botGame([strong, for (var p = 1; p < players; p++) weak], rng, first: i % players);
    if (g.winners.contains(0)) w += 1 / g.winners.length;
  }
  return w / games;
}

void main() {
  test('the sea: one 1, two 2s … eight 8s, 3 Spare Air, 3 Captain Boo', () {
    final deck = sunkDeck();
    expect(deck, hasLength(36 + 6));
    for (var v = 1; v <= sunkTop; v++) {
      expect(deck.where((c) => c == t(v)), hasLength(v));
    }
    // Unshuffled, Captain Boo's on top: he never stays face up.
    final g = SunkGame(players: 3, sea: deck)..begin();
    expect(g.drift, air);
    expect(g.discard, [boo, boo, boo]);
    expect(g.seaSize, 38);
    expect(g.left['t8'], 8);
    expect(g.left['boo'], 0);
  });

  test('keep the new card or the drift; the other is the drift now', () {
    final g = game([t(3), t(5), t(6)]);
    expect(g.drift, t(3));
    g.dive(0); // a 5: both fit, so 0 chooses
    expect(g.offer, t(5));
    expect(g.turn, 0);
    expect(() => g.dive(0), throwsStateError);
    expect(() => g.surface(0), throwsStateError);
    g.pick(0, fromDrift: true);
    expect(bag(g, 0), [3]);
    expect(g.drift, t(5));
    expect(g.turn, 1);
    g.dive(1); // a 6
    g.pick(1, fromDrift: false);
    expect(bag(g, 1), [6]);
    expect(g.drift, t(5), reason: 'the drift stays when the new card is kept');
    expect(g.left['t5'], 0);
  });

  test('only one fits: it\'s kept without asking; neither: you sink', () {
    final g = game([t(4), t(4), t(2), t(4), t(2)]);
    g.dive(0); // a second 4: same as the drift, kept at once
    expect(g.offer, isNull);
    expect(bag(g, 0), [4]);
    expect(g.drift, t(4));
    g.dive(1); // a 2: 1 picks the 2, leaving the 4
    g.pick(1, fromDrift: false);
    g.dive(0); // a 4: neither the 4 nor the drift's 4 fits
    expect(g.state[0], SunkState.busted);
    expect(g.events.whereType<SunkBusted>().single.lost, 4);
    expect(g.drift, t(4), reason: 'the new card is the drift; the old one sinks');
    expect(g.turn, 1);
    expect(g.bustChance(1), greaterThanOrEqualTo(0));
    // 1 holds a 2; the drift (a 4) fits, so a dive can't sink them.
    expect(g.bustChance(1), 0);
    g.dive(1); // a 2: only the drift fits
    expect(bag(g, 1), [2, 4]);
    expect(g.drift, t(2));
  });

  test('Spare Air: kept instead of a treasure, it saves you once', () {
    final g = game([air, t(5), t(5), t(5)]);
    g.dive(0); // a 5 or the air: take the air
    g.pick(0, fromDrift: true);
    expect(g.air[0], 1);
    expect(g.drift, t(5));
    g.dive(1); // a 5: kept (only it and the drift fit, both 5s)
    expect(bag(g, 1), [5]);
    g.dive(0); // a 5, drift a 5: 0 keeps one
    expect(bag(g, 0), [5]);
    expect(g.air[0], 1);
    g.surface(1);
    // 0 holds a 5 and the air; the sea's dry but for the wreck.
    expect(g.bustChance(0), 0);
  });

  test('Captain Boo: everyone else still under flips one they must keep, then you flip again', () {
    final g = game([t(1), t(2), t(3), boo, t(3), t(8), t(6)], players: 3);
    g.dive(0); // a 2: keep it
    g.pick(0, fromDrift: false);
    g.dive(1); // a 3: keep it
    g.pick(1, fromDrift: false);
    g.dive(2); // Boo! 0 flips a 3 (kept), 1 flips an 8 (kept); 2 flips a 6
    final scare = g.events.whereType<SunkBoo>().single;
    expect(scare.victims, [0, 1]);
    expect(bag(g, 0), [2, 3]);
    expect(bag(g, 1), [3, 8]);
    expect(g.offer, t(6), reason: 'the 6 or the drift\'s 1');
    g.pick(2, fromDrift: true);
    expect(bag(g, 2), [1]);
  });

  test('a fright can sink you', () {
    final g = game([t(1), t(2), boo, t(2), t(5)]);
    g.dive(0); // a 2
    g.pick(0, fromDrift: false);
    g.dive(1); // Boo: 0 flips a 2 and sinks; 1 flips a 5
    expect(g.state[0], SunkState.busted);
    expect(g.events.whereType<SunkBusted>().single.scared, isTrue);
    expect(g.offer, t(5));
  });

  test('six different treasures: up at once, with the bonus', () {
    final g = game([t(1), t(2), t(3), t(4), t(5), t(6), t(7)], players: 2);
    g.surface(1 - 1); // 0 comes straight up with nothing
    // Everyone else is up: round 2 starts with 1.
    expect(g.round, 1);
    expect(g.turn, 1);
    for (var i = 0; i < 6; i++) {
      g.dive(1);
      if (g.offer != null) g.pick(1, fromDrift: false);
    }
    final up = g.events.whereType<SunkSurfaced>().last;
    expect(up.haul, isTrue);
    expect(g.scores[1], 2 + 3 + 4 + 5 + 6 + 7 + sunkHaulBonus);
  });

  test('rounds: the next player starts; after the last, the most wins', () {
    final g = game([t(3), t(5), t(7), t(2), t(6), t(4)], rounds: 2);
    g.dive(0);
    g.pick(0, fromDrift: false); // 0: 5
    g.surface(1);
    g.surface(0);
    expect(g.round, 2);
    expect(g.turn, 1);
    expect(g.scores, [5, 0]);
    g.dive(1); // a 7
    g.pick(1, fromDrift: false);
    g.surface(0);
    g.surface(1);
    expect(g.isOver, isTrue);
    expect(g.winners, [1]);
    expect(() => g.dive(1), throwsStateError);
  });

  test('the sea runs dry: the wreck is shuffled back in, and the count with it', () {
    final g = game([t(1), t(2), t(3)])..reshuffle = (c) => c.shuffle(Random(1));
    g.dive(0);
    g.pick(0, fromDrift: false); // 0: 2
    g.dive(1);
    g.pick(1, fromDrift: false); // 1: 3
    g.surface(0);
    g.surface(1);
    expect(g.seaSize, 0);
    expect(g.discard, hasLength(2));
    g.dive(1); // round 2: the 2 and the 3 come back
    expect(g.events.whereType<SunkReshuffled>(), hasLength(1));
    expect(g.seaSize + g.discard.length, 1);
  });

  test('a phone replaying from the cards turned up sees the same table', () {
    final rng = Random(4);
    final sea = sunkDeck()..shuffle(rng);
    final server = SunkGame(players: 4, sea: sea, first: 2)..reshuffle = (c) => c.shuffle(Random(9));
    server.begin();
    final bots = [
      for (var p = 0; p < 4; p++) SunkBot(me: p, difficulty: Difficulty.hard, style: SunkStyle.steady),
    ];
    final moves = <SunkChoice>[];
    while (!server.isOver) {
      final c = bots[server.turn].decide(server);
      moves.add(c);
      sunkPlay(server, c);
    }
    var i = 0;
    final phone = SunkGame(players: 4, sea: const [], first: 2)
      ..source = (() => server.taken[i++])
      ..begin();
    for (final c in moves) {
      sunkPlay(phone, SunkChoice.fromJson(c.toJson()));
    }
    expect(phone.scores, server.scores);
    expect(phone.left, server.left);
    expect(phone.isOver, isTrue);
  });

  test('views follow every event', () {
    final g = SunkGame(players: 2, sea: sunkDeck()..shuffle(Random(2)), track: true)..begin();
    final b = SunkBot(me: 0, difficulty: Difficulty.normal, style: SunkStyle.steady, rng: Random(1));
    final b1 = SunkBot(me: 1, difficulty: Difficulty.normal, style: SunkStyle.steady, rng: Random(1));
    while (!g.isOver) {
      sunkPlay(g, (g.turn == 0 ? b : b1).decide(g));
    }
    expect(g.views, hasLength(g.events.length));
    expect(g.views.last.scores, g.scores);
  });

  // Balance, from tool/sunk/simulate.dart (4000 games each, 6 rounds):
  //   players   turns  sunk  banked  full hauls  first player (fair)
  //   2          66    12%   24.6     15%        47% (50%)
  //   3          96    16%   25.7     18%        33% (33%)
  //   4         123    20%   26.5     20%        26% (25%)
  //   6         166    27%   27.1     22%        17% (17%)
  // About half of all dives offer a real choice. Seat 0 alone at one level
  // against the rest: 2 players hard vs easy 96%, hard vs normal 73%,
  // normal vs easy 94%; 4 players (fair 25%) hard vs easy 87%, hard vs
  // normal 45%, normal vs easy 80%. Keeping the number with fewer twins
  // left (Hard) is most of that edge: "always the lower number" wins 61%
  // of two-player games against Normal, counting the sea 83%.
  test('bots finish every game; better bots win clearly more; the first seat isn\'t favoured', () {
    expect(share(Difficulty.hard, Difficulty.normal, 2, 400, 1), greaterThan(0.62));
    expect(share(Difficulty.hard, Difficulty.normal, 4, 400, 2), greaterThan(0.35));
    expect(share(Difficulty.normal, Difficulty.easy, 2, 400, 3), greaterThan(0.8));
    expect(share(Difficulty.hard, Difficulty.easy, 4, 400, 4), greaterThan(0.7));
    final rng = Random(5);
    var first = 0.0;
    const games = 900;
    for (var i = 0; i < games; i++) {
      final g = botGame(List.filled(3, Difficulty.normal), rng, first: i % 3);
      if (g.winners.contains(i % 3)) first += 1 / g.winners.length;
    }
    expect(first / games, closeTo(1 / 3, 0.06));
  });
}
