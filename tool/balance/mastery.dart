/// How long each mastery task takes: bots play a game's table many times,
/// each finished game is counted as the app would, and every task is played
/// from the start again and again over those games.
///
///   flutter test tool/balance/mastery.dart --no-pub [--dart-define=GAME=bs,liars] [--dart-define=GAMES=400]
///
/// Columns: the games a new player (an Easy bot in your seat, against Easy
/// ones), a decent one (Normal, against Normal ones) and a good one (Hard,
/// against Hard ones, two players and then the full table) needs, on
/// average. Dashes: hardly ever or never. With --dart-define=TRAITS=true also
/// what one good game holds: each count's middle, best of 10, of 40, and most.
library;

import 'dart:math';

import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/recap/mastery.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel/games/bank/bank_notes.dart';
import 'package:duel/games/bs/bs_notes.dart';
import 'package:duel/games/farkle/farkle_notes.dart';
import 'package:duel/games/four_in_a_row/row_notes.dart';
import 'package:duel/games/goofspiel/gops_notes.dart';
import 'package:duel/games/liars/liars_notes.dart';
import 'package:duel/games/sunk/sunk_notes.dart';
import 'package:duel_engine/bank/bank.dart';
import 'package:duel_engine/bs/bs.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/farkle/farkle.dart';
import 'package:duel_engine/four_in_a_row/four_in_a_row.dart';
import 'package:duel_engine/goofspiel/goofspiel.dart';
import 'package:duel_engine/liars/liars.dart';
import 'package:duel_engine/sunk/sunk.dart';
import 'package:flutter_test/flutter_test.dart';

import 'duels.dart' as duels;

const _notes = <String, GameNotes>{
  'bs': BsNotes(),
  'liars': LiarsNotes(),
  'gops': GopsNotes(),
  'farkle': FarkleNotes(),
  'bank': BankNotes(),
  'sunk': SunkNotes(),
  'connect4': RowNotes(),
};

/// One game of [id] with everyone at [level], counted as the app counts it.
GameRecap _play(String id, int players, Difficulty level, int first, Random rng) {
  List<Traits>? traits;
  FarkleTally? farkle;
  BankTally? bank;
  duels.watch = (step, game, [who, what]) {
    switch (game) {
      case final FarkleGame g:
        final t = farkle ??= FarkleTally(g.players);
        switch (step) {
          case 'rolling':
            t.rolling(g);
          case 'farkled':
            t.farkled(g);
          case 'keeping':
            t.keeping(g, {...what! as Iterable<int>});
          case 'banking':
            t.banking(g);
          default:
            traits = t.finish(g);
        }
      case final BankGame g:
        final t = bank ??= BankTally(g.players);
        switch (step) {
          case 'rolled':
            t.rolled(g, who!, what! as BankRoll);
          case 'banked':
            t.banked(g, who!);
          default:
            traits = t.finish(g);
        }
      case final BsGame g:
        traits = bsTraits(g);
      case final LiarsGame g:
        traits = liarsTraits(g);
      case final Goofspiel g:
        traits = gopsTraits(g);
      case final SunkGame g:
        traits = sunkTraits(g);
      case final FourInARow g:
        traits = rowTraits(g, winner: g.winner);
    }
  };
  final places = duels.tables[id]!.$1(List.filled(players, level), first, rng);
  duels.watch = null;
  final look = Persona.bots(players, Random(1));
  return GameRecap(
    gameId: id,
    title: id,
    difficulty: level,
    drawn: places.where((x) => x == 1).length > 1,
    notes: _notes[id]!,
    players: [
      for (var p = 0; p < players; p++)
        RecapPlayer(who: look[p], place: places[p], line: '', traits: traits![p], you: p == 0, bot: p != 0),
    ],
  );
}

/// The games [t] takes on average, drawing from [pool].
double _games(MasteryTask t, List<GameRecap> pool, Random rng) {
  const tries = 300, most = 400;
  final record = PlayRecord();
  var sum = 0;
  for (var i = 0; i < tries; i++) {
    var had = 0, n = 0;
    while (had < t.need && n < most) {
      had = t.after(had, pool[rng.nextInt(pool.length)], record);
      n++;
    }
    sum += n;
    if (i == 30 && sum == 31 * most) return double.infinity;
  }
  return sum / tries;
}

void main() {
  const only = String.fromEnvironment('GAME');
  const games = int.fromEnvironment('GAMES', defaultValue: 400);
  for (final id in _notes.keys) {
    if (only.isNotEmpty && !only.split(',').contains(id)) continue;
    test('mastery of $id', () {
      final rng = Random(5);
      final sizes = duels.tables[id]!.$2;
      final pools = [
        for (final (level, n) in [
          (Difficulty.easy, sizes.first),
          (Difficulty.normal, sizes.first),
          (Difficulty.hard, sizes.first),
          if (sizes.length > 1) (Difficulty.hard, sizes.last),
        ])
          [
            for (var i = 0; i < games; i++) _play(id, n, level, i % n, rng),
            // (Two of the same bot can end up mirroring each other in
            // Goofspiel, tie after tie: no player does that.)
          ]..removeWhere((g) => id == 'gops' && (g.you!.traits['ties'] ?? 0) >= 7),
      ];
      final out = StringBuffer('== $id\n');
      for (final (i, layer) in _notes[id]!.mastery.indexed) {
        for (final t in layer) {
          final n = [
            for (final p in pools)
              switch (_games(t, p, rng)) {
                > 390 => '-',
                final x => x.toStringAsFixed(x < 10 ? 1 : 0),
              }.padLeft(5),
          ];
          out.writeln('${'${i + 1}'.padLeft(2)} ${n.join(' ')}  ${t.text}');
        }
      }
      if (const bool.fromEnvironment('TRAITS')) {
        for (final (i, p) in pools.skip(2).indexed) {
          final keys = {for (final g in p) ...g.you!.traits.keys}.toList()..sort();
          for (final k in keys) {
            final v = [for (final g in p) g.you!.traits[k] ?? 0]..sort();
            int at(double x) => v[(x * (v.length - 1)).floor()];
            out.writeln('n=${sizes[i]} ${k.padRight(12)} ${at(0.5)} ${at(0.9)} ${at(0.975)} ${v.last}');
          }
        }
      }
      // ignore: avoid_print
      print(out);
    }, timeout: Timeout.none);
  }
}
