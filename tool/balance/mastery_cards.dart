// ignore_for_file: avoid_print
// How hard the mastery tasks of the card games and Mahjong are, measured:
// bots play, a bot sits in your seat. It needs Flutter (the notes do), so:
//
//   GAME=hearts ME=hard THEM=hard SEATS=4 GAMES=400 \
//     flutter test --no-pub tool/balance/mastery_cards.dart
//
// WALK=1: climbs all ten layers instead, and says how many games each took
// (Easy bots to layer 2, Normal to layer 5, Hard from there; ME plays).
// TRAITS=1: every trait's average and how often it's 1, 2, 3 or more.
import 'dart:io';
import 'dart:math';

import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/recap/mastery.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel/games/blitz/blitz_notes.dart';
import 'package:duel/games/crazy_eights/eights_notes.dart';
import 'package:duel/games/go_fish/fish_notes.dart';
import 'package:duel/games/hearts/hearts_notes.dart';
import 'package:duel/games/mahjong/mahjong_notes.dart';
import 'package:duel/games/spades/spades_notes.dart';
import 'package:duel_engine/blitz/blitz.dart' hide PassTurn;
import 'package:duel_engine/blitz/blitz_bot.dart';
import 'package:duel_engine/crazy_eights/crazy_eights.dart';
import 'package:duel_engine/crazy_eights/eights_bot.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/go_fish/fish_bot.dart';
import 'package:duel_engine/go_fish/go_fish.dart';
import 'package:duel_engine/hearts/hearts.dart';
import 'package:duel_engine/hearts/hearts_bot.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:duel_engine/mahjong/mahjong_bot.dart';
import 'package:duel_engine/spades/spades.dart';
import 'package:duel_engine/spades/spades_bot.dart';
import 'package:flutter_test/flutter_test.dart';

typedef Ended = ({GameNotes notes, List<Traits> traits, List<int> places, bool drawn});

final Map<String, (int, Ended Function(List<Difficulty> at, int first, Random rng))> played = {
  'spades': (4, _spades),
  'hearts': (4, _hearts),
  'gofish': (4, _fish),
  'crazy8': (4, _eights),
  'blitz': (4, _blitz),
  'mahjong': (4, _mahjong),
};

Ended _spades(List<Difficulty> at, int first, Random rng) {
  final n = at.length;
  final g = Spades(players: n, target: 250, rng: rng, dealer: (first - 1) % n);
  final bots = [for (final d in at) SpadesBot(difficulty: d, rng: rng)];
  while (!g.isOver) {
    final p = g.turn;
    switch (g.phase) {
      case SpadesPhase.bid:
        g.bid(p, bots[p].bid(g, p));
      case SpadesPhase.play:
        g.play(p, bots[p].play(g, p));
      case SpadesPhase.handOver:
        g.nextHand();
      case SpadesPhase.draw || SpadesPhase.gameOver:
        break;
    }
  }
  return (
    notes: const SpadesNotes(),
    traits: spadesTraits(g),
    places: [for (var p = 0; p < n; p++) g.team(p) == g.winner ? 1 : 2],
    drawn: false,
  );
}

Ended _hearts(List<Difficulty> at, int first, Random rng) {
  final g = Hearts(players: at.length, target: 50, rng: rng, dealer: first);
  final bots = [for (final d in at) HeartsBot(difficulty: d, rng: rng)];
  while (!g.isOver) {
    switch (g.phase) {
      case HeartsPhase.pass:
        g.swap([
          if (g.passBy != 0)
            for (final (p, b) in bots.indexed) b.pass(g, p),
        ]);
      case HeartsPhase.play:
        g.play(g.turn, bots[g.turn].play(g, g.turn));
      case HeartsPhase.handOver:
        g.nextHand();
      case HeartsPhase.gameOver:
        break;
    }
  }
  return (
    notes: const HeartsNotes(),
    traits: heartsTraits(g),
    places: placesFrom(g.scores, lowWins: true),
    drawn: g.winners!.length > 1,
  );
}

Ended _fish(List<Difficulty> at, int first, Random rng) {
  final n = at.length;
  final g = GoFish(players: n, rng: rng, dealer: (first - 1) % n);
  final bots = [for (var p = 0; p < n; p++) FishBot(me: p, difficulty: at[p], rng: rng)];
  while (!g.isOver) {
    final p = g.turn;
    if (g.mustFish) {
      g.fish(p);
    } else {
      final (target, rank) = bots[p].decide(g);
      g.ask(p, target, rank);
    }
  }
  return (
    notes: const FishNotes(),
    traits: fishTraits(g),
    places: placesFrom([for (final b in g.books) b.length]),
    drawn: false,
  );
}

Ended _eights(List<Difficulty> at, int first, Random rng) {
  final n = at.length;
  final g = CrazyEights(players: n, rng: rng, dealer: (first - 1) % n);
  final bots = [for (final d in at) EightsBot(difficulty: d, rng: rng)];
  while (!g.isOver) {
    final p = g.turn;
    switch (bots[p].decide(g, p)) {
      case PlayCard(:final card, :final suit):
        g.play(p, card, chose: suit);
      case DrawCard():
        g.draw(p);
      case PassTurn():
        g.pass(p);
    }
  }
  return (
    notes: const EightsNotes(),
    traits: eightsTraits(g),
    places: placesFrom([for (final h in g.hands) h.length], lowWins: true, winner: g.winner),
    drawn: false,
  );
}

Ended _blitz(List<Difficulty> at, int first, Random rng) {
  final g = Blitz(players: at.length, rng: rng, first: first);
  final bots = [for (final d in at) BlitzBot(difficulty: d, rng: rng)];
  while (!g.isOver) {
    g.apply(bots[g.turn].decide(g, g.turn));
  }
  return (
    notes: const BlitzNotes(),
    traits: blitzTraits(g),
    places: [for (var p = 0; p < at.length; p++) g.places[p] ?? at.length],
    drawn: false,
  );
}

Ended _mahjong(List<Difficulty> at, int first, Random rng) {
  final bots = [for (final d in at) MahjongBot(difficulty: d, rng: rng)];
  final g = Mahjong(
    seed: rng.nextInt(1 << 30),
    rules: MahjongRules(hands: int.parse(Platform.environment['HANDS'] ?? '4')),
  );
  while (!g.isOver) {
    botStep(g, bots);
  }
  return (
    notes: const MahjongNotes(),
    traits: mahjongTraits(g),
    places: placesFrom(g.scores),
    drawn: g.scores.every((s) => s == 0),
  );
}

GameRecap _recap(String id, List<Difficulty> at, int first, Random rng) {
  final e = played[id]!.$2(at, first, rng);
  return GameRecap(
    gameId: id,
    title: id,
    difficulty: at[1],
    notes: e.notes,
    drawn: e.drawn,
    players: [
      for (var p = 0; p < at.length; p++)
        RecapPlayer(
          who: Persona.bot('B$p', Look.cap),
          place: e.places[p],
          traits: e.traits[p],
          you: p == 0,
          bot: p != 0,
        ),
    ],
  );
}

List<Difficulty> _table(String id, int n, Difficulty me, Difficulty them) => [
  for (var p = 0; p < n; p++) p == 0 || (id == 'spades' && p == 2) ? me : them,
];

void main() {
  final env = Platform.environment;
  final ids = env['GAME']?.split(',') ?? played.keys.toList();
  Difficulty level(String key) => Difficulty.values.byName(env[key] ?? 'hard');
  final me = level('ME'), them = level('THEM'), games = int.parse(env['GAMES'] ?? '400');

  for (final id in ids) {
    final n = int.parse(env['SEATS'] ?? '${played[id]!.$1}');
    test(id, timeout: Timeout.none, () {
      final rng = Random(92);
      if (env['WALK'] != null) return _walk(id, n, me, games, rng);
      print('== $id: ${me.name} in your seat against ${them.name}, $n at the table, $games games');
      final all = [for (var i = 0; i < games; i++) _recap(id, _table(id, n, me, them), i % n, rng)];
      final record = PlayRecord();
      print('won ${(100 * all.where((g) => g.youWon).length / games).toStringAsFixed(1)}%');
      if (env['TRAITS'] != null) {
        for (final k in {for (final g in all) ...g.you!.traits.keys}) {
          final v = [for (final g in all) g.you!.traits[k] ?? 0];
          final won = [
            for (final g in all)
              if (g.youWon) g.you!.traits[k] ?? 0,
          ];
          String at(int least) =>
              '${(100 * v.where((x) => x >= least).length / games).toStringAsFixed(1)}%'.padLeft(7);
          String low(int most) =>
              '${(100 * won.where((x) => x <= most).length / games).toStringAsFixed(1)}%'.padLeft(7);
          print(
            '  ${k.padRight(14)} avg ${(v.reduce((a, b) => a + b) / games).toStringAsFixed(2).padLeft(6)}  '
            '1+${at(1)} 2+${at(2)} 3+${at(3)} 4+${at(4)} 5+${at(5)} 7+${at(7)} 10+${at(10)} 20+${at(20)} '
            '50+${at(50)} 100+${at(100)} | won with 0${low(0)} <=1${low(1)} <=2${low(2)}',
          );
        }
        return;
      }
      for (final (i, layer) in all.first.notes!.mastery.indexed) {
        for (final t in layer) {
          final sum = all.fold(0, (s, g) => s + min(t.need, t.count(g, record)));
          final p = sum / games;
          // Runs: how long until [need] of them in a row.
          final take = t.inARow ? (p <= 0 ? double.infinity : (pow(p, -t.need) - 1) / (1 - p)) : t.need / p;
          print(
            '  ${'${i + 1}'.padLeft(2)}  ${t.text.padRight(64)} ${p.toStringAsFixed(3)} a game, '
            '${take.toStringAsFixed(1)} games',
          );
        }
      }
    });
  }
}

/// [climbs] times up the ten layers: the average games each took.
void _walk(String id, int n, Difficulty me, int climbs, Random rng) {
  final took = List.filled(Mastery.layers, 0), worst = List.filled(Mastery.layers, 0);
  for (var c = 0; c < climbs; c++) {
    final m = Mastery(), r = PlayRecord();
    var here = 0, i = 0;
    while (!m.complete && here < 2000) {
      final at = m.layer;
      final them = at < 2
          ? Difficulty.easy
          : at < 5
          ? Difficulty.normal
          : Difficulty.hard;
      final g = _recap(id, _table(id, n, me, them), i++ % n, rng);
      masteryAfter(m, g.notes!.mastery, g, r);
      here++;
      if (m.layer != at || here == 2000) {
        took[at] += here;
        worst[at] = max(worst[at], here);
        here = m.layer == at ? 2000 : 0;
      }
    }
  }
  final all = [for (final t in took) t / climbs];
  print(
    '== $id, ${me.name} climbing, $n at the table: games a layer '
    '${[for (final t in all) t.toStringAsFixed(1)].join('  ')}  (all: ${all.reduce((a, b) => a + b).round()}; '
    'longest ${worst.join(' ')})',
  );
}
