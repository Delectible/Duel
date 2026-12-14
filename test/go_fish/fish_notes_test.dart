import 'dart:math';

import 'package:duel/games/go_fish/fish_notes.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/go_fish/fish_bot.dart';
import 'package:duel_engine/go_fish/go_fish.dart';
import 'package:flutter_test/flutter_test.dart';

GoFish rigged(List<String> hands, {String pond = ''}) {
  final g = GoFish(players: hands.length, rng: Random(1), dealer: hands.length - 1);
  for (var p = 0; p < hands.length; p++) {
    g.hands[p]
      ..clear()
      ..addAll(PlayingCard.parseAll(hands[p]));
    g.books[p].clear();
  }
  g.pond
    ..clear()
    ..addAll(PlayingCard.parseAll(pond));
  g.events.clear();
  g.turn = 0;
  return g;
}

void main() {
  test('traits: catches, misses, asks for a rank someone asked for, asks twice', () {
    final g = rigged(['7h 2c 5s', '7c 7d 9s 2d', '9h 3c 5d'], pond: 'Kd Qs Jh 4c');
    g.ask(0, 1, 7); // caught two
    g.ask(0, 2, 2); // go fish
    g.fish(0);
    g.ask(1, 2, 9); // caught one
    g.ask(1, 0, 2); // you asked for 2s: you hold one
    g.ask(1, 2, 2); // they just said they had none
    final t = fishTraits(g);
    expect([t[0]['asks'], t[0]['catches'], t[0]['caught'], t[0]['misses']], [2, 1, 2, 1]);
    expect([t[1]['asks'], t[1]['reads'], t[1]['readHits'], t[1]['deadAsks']], [3, 1, 1, 1]);
    expect(t[2]['gave'], 1);
    expect(t[0]['bigAsks'], 2, reason: 'asked the biggest hand both times');
    final tips = const FishNotes().tips(t[1], players: 3, won: false).map((c) => c.title);
    expect(tips, containsAll(['Good memory', 'Don\'t ask twice']));
  });

  test('a whole game: every player has traits, notes and tips read them', () {
    final rng = Random(4);
    final g = GoFish(players: 3, rng: rng);
    final bots = [for (var p = 0; p < 3; p++) FishBot(me: p, difficulty: Difficulty.hard, rng: rng)];
    while (!g.isOver) {
      if (g.mustFish) {
        g.fish(g.turn);
      } else {
        final (target, rank) = bots[g.turn].decide(g);
        g.ask(g.turn, target, rank);
      }
    }
    final t = fishTraits(g);
    expect(t.fold(0, (s, p) => s + p['books']!), 13);
    expect(t.where((p) => p['wins'] == 1), isNotEmpty);
    final asks = t.fold(0, (s, p) => s + (p['asks'] ?? 0));
    expect(asks, g.events.whereType<Asked>().length);
    for (final p in t) {
      expect(const FishNotes().notes(p, players: 3), isA<List<String>>());
    }
  });
}
