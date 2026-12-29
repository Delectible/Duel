// ignore_for_file: avoid_print
// "They study you": do the Extra Hard bots do better against a player whose
// habits they've seen before (packages/duel_engine/lib/study.dart), and is a
// player without habits left alone?
//
//   dart run tool/balance/study.dart <bs|liars|gops> [seconds] [players]
//   dart run tool/balance/study.dart usual     (how often good players call)
//
// Each player plays 20 games against Hard bots (the notes learn there), then
// the same deals against Extra Hard bots twice: once without the notes, once
// with them (which go on learning). The number is the player's share of the
// wins; what they'd be told is printed too.
import 'dart:isolate';
import 'dart:math';

import 'package:duel_engine/bs/bs.dart';
import 'package:duel_engine/bs/bs_bot.dart';
import 'package:duel_engine/bs/bs_study.dart';
import 'package:duel_engine/bs/bs_think.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/goofspiel/goofspiel.dart';
import 'package:duel_engine/goofspiel/gops_bot.dart';
import 'package:duel_engine/goofspiel/gops_study.dart';
import 'package:duel_engine/goofspiel/gops_think.dart';
import 'package:duel_engine/liars/liars.dart';
import 'package:duel_engine/liars/liars_bot.dart';
import 'package:duel_engine/liars/liars_study.dart';
import 'package:duel_engine/liars/liars_think.dart';
import 'package:duel_engine/study.dart';

/// Bots' thinking, to see that knowing more doesn't take longer.
final _clock = Stopwatch();
var _moves = 0;

T _timed<T>(T Function() f) {
  _clock.start();
  final r = f();
  _clock.stop();
  _moves++;
  return r;
}

typedef Game =
    (double, StudyNotes) Function(
      String habit,
      Difficulty d,
      int n,
      Random rng,
      StudyNotes? study,
      StudyNotes before,
    );

// --- BS -------------------------------------------------------------------------

const bsHabits = [
  'balanced',
  'bluffs when low',
  'never calls',
  'calls a lot',
  'big claims are lies',
  'never pads',
];

(double, StudyNotes) playBs(
  String habit,
  Difficulty d,
  int n,
  Random rng,
  StudyNotes? study,
  StudyNotes before,
) {
  final g = BsGame.deal(n, BsGame.shuffled(rng), first: rng.nextInt(n));
  final me = BsBot(me: 0, difficulty: Difficulty.hard, style: BsStyle.values[rng.nextInt(3)], rng: rng);
  final bots = [
    for (var p = 1; p < n; p++)
      BsBot(me: p, difficulty: d, style: BsStyle.values[rng.nextInt(3)], rng: rng, study: study),
  ];
  final watch = BsStudy();
  List<PlayingCard> mine() {
    final cards = me.play(g);
    if (g.ghostTurn) return cards;
    final hand = [for (final c in g.hands[0]) ?c];
    final junk = [
      for (final c in hand)
        if (c.rank != g.rank && !cards.contains(c)) c,
    ];
    final pads = switch (habit) {
      'bluffs when low' => hand.length <= 6 && junk.isNotEmpty,
      'big claims are lies' => junk.isNotEmpty && rng.nextDouble() < 0.6,
      _ => false,
    };
    if (pads && cards.length < 3) return [...cards, junk.first];
    if (habit == 'never pads') {
      final real = [
        for (final c in cards)
          if (c.rank == g.rank) c,
      ];
      return real.isNotEmpty ? real : [cards.first];
    }
    return cards;
  }

  for (var guard = 0; !g.isOver && guard < 3000; guard++) {
    if (g.phase == BsPhase.play) {
      final p = g.turn;
      g.play(p, p == 0 ? mine() : _timed(() => bots[p - 1].play(g)));
    } else {
      for (final p in g.waitingOn) {
        final yes = p == 0
            ? switch (habit) {
                'never calls' => false,
                'calls a lot' => me.call(g) || rng.nextDouble() < 0.2,
                _ => me.call(g),
              }
            : _timed(() => bots[p - 1].call(g));
        g.answer(p, call: yes);
      }
    }
    watch.follow(g);
  }
  return (g.winner == 0 ? 1 : 0, watch.learn(before));
}

// --- Liar's Dice ----------------------------------------------------------------

const liarsHabits = ['balanced', 'opens high', 'bids what they lack', 'never calls', 'calls early'];

(double, StudyNotes) playLiars(
  String habit,
  Difficulty d,
  int n,
  Random rng,
  StudyNotes? study,
  StudyNotes before,
) {
  final g = LiarsGame(players: n, first: rng.nextInt(n));
  final reads = LiarsReads(n);
  final me = LiarsBot(
    me: 0,
    difficulty: Difficulty.hard,
    style: LiarsStyle.values[rng.nextInt(3)],
    rng: rng,
    reads: reads,
  );
  final bots = [
    for (var p = 1; p < n; p++)
      LiarsBot(
        me: p,
        difficulty: d,
        style: LiarsStyle.values[rng.nextInt(3)],
        rng: rng,
        reads: reads,
        study: study,
      ),
  ];
  LiarsMove mine() {
    final m = me.decide(g);
    switch (habit) {
      case 'opens high' when g.bid == null:
        final b = LiarsBid((g.totalDice / 3).round() + 1, 2 + rng.nextInt(5));
        if (g.beats(b)) return LiarsMove.raise(b);
      case 'bids what they lack' when m.bid != null:
        final lack = [
          for (var f = 2; f <= 6; f++)
            if (g.mine(0, f) == 0) ?g.lowest(f),
        ];
        if (lack.isNotEmpty) return LiarsMove.raise(lack[rng.nextInt(lack.length)]);
      case 'never calls' when m.call != null && LiarsGame.atLeast(g.bid!.count, g.totalDice, 1 / 3) > 0.03:
        for (var f = 6; f >= 2; f--) {
          if (g.lowest(f) case final b?) return LiarsMove.raise(b);
        }
      case 'calls early' when g.bid != null && g.oddsFor(0, g.bid!) < 0.75:
        return LiarsMove.call(LiarsCall.liar);
    }
    return m;
  }

  while (!g.isOver) {
    if (g.needsRoll) g.roll(g.rollFor(rng));
    final p = g.turn, m = p == 0 ? mine() : _timed(() => bots[p - 1].decide(g));
    if (m.bid != null) {
      g.raise(p, m.bid!);
    } else {
      reads.saw(g.challenge(p, m.call!));
    }
  }
  return (g.winner == 0 ? 1 : 0, LiarsStudy.learn(before, g));
}

// --- Goofspiel --------------------------------------------------------------------

const gopsHabits = [
  'balanced',
  'a Hard bot',
  'matches the prize',
  'opens high',
  'overbids small ones',
  'plain',
];

(double, StudyNotes) playGops(
  String habit,
  Difficulty d,
  int n,
  Random rng,
  StudyNotes? study,
  StudyNotes before,
) {
  final g = Goofspiel(players: n, rng: rng);
  final me = GopsBot(
    me: 0,
    difficulty: Difficulty.hard,
    rng: rng,
    skill: const GopsSkill(noise: 0.2, cost: 0.9, temper: 2.5, reads: true),
  );
  final plain = GopsBot(me: 0, difficulty: Difficulty.easy, rng: rng, skill: const GopsSkill(noise: 0.25));
  final bots = [for (var p = 1; p < n; p++) GopsBot(me: p, difficulty: d, rng: rng, study: study)];
  int mine() {
    final hand = g.hands[0].toList()..sort();
    final q = GopsStudy.place(g.unseen, g.potWorth);
    switch (habit) {
      // Balanced: mixes it up the way the bots expect of anyone. (A Hard bot
      // always bids by the same odds, which is a habit too.)
      case 'balanced':
        final mix = GopsThink.guess(g, 0, hand, rng);
        var x = rng.nextDouble();
        for (final (i, w) in mix.indexed) {
          if ((x -= w) < 0) return hand[i];
        }
        return hand.last;
      case 'matches the prize':
        return hand[(q * (hand.length - 1)).round()];
      case 'opens high' when g.history.length < 3:
        return hand[max(0, hand.length - 1 - rng.nextInt(2))];
      case 'overbids small ones' when q < 0.45:
        return hand[((q + 0.4) * (hand.length - 1)).round()];
      case 'plain':
        return plain.decide(g);
    }
    return me.decide(g);
  }

  while (!g.isOver) {
    final bids = [for (var p = 0; p < n; p++) p == 0 ? mine() : _timed(() => bots[p - 1].decide(g))];
    for (final (p, b) in bids.indexed) {
      g.bid(p, b);
    }
  }
  final w = g.winners;
  return (w.contains(0) ? 1 / w.length : 0, GopsStudy.learn(before, g));
}

// --- The comparison ---------------------------------------------------------------

typedef Tally = ({
  int games,
  double cold,
  double known,
  double sq,
  double usCold,
  double usKnown,
  Map<String, int> words,
});

Tally compare(Game play, String habit, int n, int seconds, int seed) {
  // A third of the thinking: three times the games, much the same play.
  BsThink.budget ~/= 3;
  LiarsThink.budget ~/= 3;
  GopsThink.budget ~/= 3;
  final clock = Stopwatch()..start();
  var games = 0, cold = 0.0, known = 0.0, sq = 0.0, usCold = 0.0, usKnown = 0.0;
  final words = <String, int>{};
  // A new player every 20 games: 20 to learn from, 20 that count.
  for (var life = 0; clock.elapsed.inSeconds < seconds; life++) {
    var notes = StudyNotes();
    for (var i = 0; i < 20; i++) {
      notes = play(habit, Difficulty.hard, n, Random(seed + life * 1000 + i), null, notes).$2;
    }
    for (var i = 20; i < 40 && clock.elapsed.inSeconds < seconds; i++) {
      final deal = seed + life * 1000 + i;
      _clock.reset();
      _moves = 0;
      final a = play(habit, Difficulty.extraHard, n, Random(deal), null, notes).$1;
      usCold += _clock.elapsedMicroseconds / _moves;
      _clock.reset();
      _moves = 0;
      final (b, after) = play(habit, Difficulty.extraHard, n, Random(deal), notes, notes);
      usKnown += _clock.elapsedMicroseconds / _moves;
      notes = after;
      cold += a;
      known += b;
      sq += (a - b) * (a - b);
      games++;
    }
    final said = switch (play) {
      playBs => BsStudy.words(notes),
      playLiars => LiarsStudy.words(notes),
      _ => GopsStudy.words(notes),
    };
    words.update(said ?? '(nothing)', (x) => x + 1, ifAbsent: () => 1);
  }
  return (games: games, cold: cold, known: known, sq: sq, usCold: usCold, usKnown: usKnown, words: words);
}

Future<void> main(List<String> args) async {
  if (args.first == 'usual') return usual();
  final (play, habits) = switch (args.first) {
    'bs' => (playBs, bsHabits),
    'liars' => (playLiars, liarsHabits),
    _ => (playGops, gopsHabits),
  };
  final seconds = args.length > 1 ? int.parse(args[1]) : 20;
  final n = args.length > 2 ? int.parse(args[2]) : 2;
  for (final habit in habits) {
    final parts = await Future.wait([
      for (var c = 0; c < 2; c++) Isolate.run(() => compare(play, habit, n, seconds, 90000000 * (c + 1))),
    ]);
    double all(double Function(Tally t) of) => parts.fold(0, (s, t) => s + of(t));
    final games = all((t) => t.games.toDouble());
    final cold = all((t) => t.cold) / games, known = all((t) => t.known) / games;
    final error = 1.96 * sqrt(max(0, all((t) => t.sq) / games - pow(cold - known, 2)) / games);
    final words = <String, int>{};
    for (final t in parts) {
      t.words.forEach((k, v) => words.update(k, (x) => x + v, ifAbsent: () => v));
    }
    print(
      '${habit.padRight(20)} n=$n  wins ${(100 * cold).toStringAsFixed(1)}% → known ${(100 * known).toStringAsFixed(1)}%  '
      'change ${(100 * (known - cold)).toStringAsFixed(1)} ±${(100 * error).toStringAsFixed(1)}  '
      '(${games.round()} games; ${(all((t) => t.usCold) / games / 1000).toStringAsFixed(2)} → '
      '${(all((t) => t.usKnown) / games / 1000).toStringAsFixed(2)} ms a move)',
    );
    print('    $words');
  }
}

/// What a level-headed player does (Hard bots among themselves), for the
/// usual rates in the study files, and how far the counts of one are off 1.
void usual() {
  for (final n in [2, 4]) {
    var bs = StudyNotes(), liars = StudyNotes(), gops = StudyNotes();
    final sums = <String, Map<String, List<double>>>{'bs': {}, 'liars': {}};
    void add(String game, StudyNotes one) {
      one.counts.forEach((k, c) {
        final s = sums[game]!.putIfAbsent(k, () => [0, 0, 0]);
        for (var i = 0; i < 3; i++) {
          s[i] += c[i];
        }
      });
    }

    final rng = Random(3);
    final said = <String, int>{};
    for (var i = 0; i < 3000; i++) {
      bs = playBs('balanced', Difficulty.hard, n, rng, null, i % 20 == 0 ? StudyNotes() : bs).$2;
      liars = playLiars('balanced', Difficulty.hard, n, rng, null, i % 20 == 0 ? StudyNotes() : liars).$2;
      gops = playGops(
        'balanced',
        Difficulty.hard,
        min(n, 3),
        rng,
        null,
        i % 20 == 0 ? StudyNotes() : gops,
      ).$2;
      add('bs', playBs('balanced', Difficulty.hard, n, rng, null, StudyNotes()).$2);
      add('liars', playLiars('balanced', Difficulty.hard, n, rng, null, StudyNotes()).$2);
      if (i % 20 == 19) {
        for (final w in [
          'BS: ${BsStudy.words(bs)}',
          'Liar\'s: ${LiarsStudy.words(liars)}',
          'Goofspiel: ${GopsStudy.words(gops)}',
        ]) {
          said.update(w, (x) => x + 1, ifAbsent: () => 1);
        }
      }
    }
    sums.forEach((game, counts) {
      for (final MapEntry(key: k, value: c)
          in (counts.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))) {
        print(
          '$game n=$n ${k.padRight(12)} seen ${c[0].round()}  expected ${(c[1] / c[0]).toStringAsFixed(3)}  '
          'did ${(c[2] / c[0]).toStringAsFixed(3)}',
        );
      }
    });
    print('said of players without habits: $said');
  }
}
