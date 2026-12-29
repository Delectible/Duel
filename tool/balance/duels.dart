/// One bot-only game of everything, for measuring one level against
/// another (tool/balance/extra.dart, and test/extra_hard_test.dart).
library;

import 'dart:math';

import 'package:duel_engine/bank/bank.dart';
import 'package:duel_engine/bank/bank_bot.dart';
import 'package:duel_engine/blackjack/bj_bot.dart';
import 'package:duel_engine/blackjack/blackjack.dart';
import 'package:duel_engine/blitz/blitz.dart' hide PassTurn;
import 'package:duel_engine/blitz/blitz_bot.dart';
import 'package:duel_engine/bs/bs.dart';
import 'package:duel_engine/bs/bs_bot.dart';
import 'package:duel_engine/crazy_eights/crazy_eights.dart';
import 'package:duel_engine/crazy_eights/eights_bot.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/farkle/farkle.dart';
import 'package:duel_engine/farkle/farkle_bot.dart';
import 'package:duel_engine/four_in_a_row/four_in_a_row.dart';
import 'package:duel_engine/go_fish/fish_bot.dart';
import 'package:duel_engine/go_fish/go_fish.dart';
import 'package:duel_engine/goofspiel/goofspiel.dart';
import 'package:duel_engine/goofspiel/gops_bot.dart';
import 'package:duel_engine/hearts/hearts.dart';
import 'package:duel_engine/hearts/hearts_bot.dart';
import 'package:duel_engine/liars/liars.dart';
import 'package:duel_engine/liars/liars_bot.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:duel_engine/mahjong/mahjong_bot.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel_engine/poker/reads.dart';
import 'package:duel_engine/poker/sit_and_go.dart';
import 'package:duel_engine/spades/spades.dart';
import 'package:duel_engine/spades/spades_bot.dart';
import 'package:duel_engine/sunk/sunk.dart';
import 'package:duel_engine/sunk/sunk_bot.dart';

/// How long seat 0's decisions take, in microseconds.
class Clock {
  static int n = 0, total = 0, worst = 0;
  static final _w = Stopwatch()..start();

  static void reset() => n = total = worst = 0;

  static T time<T>(int seat, T Function() f) {
    if (seat != 0) return f();
    final t = _w.elapsedMicroseconds;
    final r = f();
    final d = _w.elapsedMicroseconds - t;
    n++;
    total += d;
    worst = max(worst, d);
    return r;
  }
}

/// Told how each game went, step by step (mastery.dart counts the same
/// things as the app): what happened, the game, and who or what.
void Function(String step, Object game, [int? who, Object? what])? watch;

/// Plays one game with [levels] by seat, [first] starting: seat 0's share
/// of the win.
typedef DuelFn = double Function(List<Difficulty> levels, int first, Random rng);

/// Plays one game with [levels] by seat, [first] starting: everyone's place
/// (1 = first, ties share one), as the end card would give them.
typedef TableFn = List<int> Function(List<Difficulty> levels, int first, Random rng);

/// Places from scores (as the app's `placesFrom`): highest first, or lowest
/// with [low]; [winner] is first whatever the scores.
List<int> _places(List<int> scores, {bool low = false, int? winner}) => [
  for (var p = 0; p < scores.length; p++)
    p == winner
        ? 1
        : 1 +
              (winner == null ? 0 : 1) +
              [
                for (var q = 0; q < scores.length; q++)
                  if (q != p && q != winner && (low ? scores[q] < scores[p] : scores[q] > scores[p])) q,
              ].length,
];

/// Seat 0's share of a game's win.
DuelFn _duel(TableFn play) => (levels, first, rng) {
  final places = play(levels, first, rng);
  return places[0] == 1 ? 1 / places.where((x) => x == 1).length : 0;
};

/// The games measured by who finishes ahead of whom, by the app's id, each
/// as the app sets it up, with its usual table sizes (tool/balance/ratings.dart).
final Map<String, (TableFn, List<int>)> tables = {
  'spades': (_spades, const [2, 4]),
  'hearts': (_hearts, const [4]),
  'gofish': (_fish, const [2, 4]),
  'bs': (_bs, const [2, 4]),
  'crazy8': (_eights, const [2, 4]),
  'gops': (_gops, const [2, 3]),
  'blitz': (_blitz, const [2, 4]),
  'bank': (_bank, const [2, 4]),
  'farkle': ((l, f, r) => _farkle(l, f, r, target: 10000), const [2, 4]),
  'liars': (_liars, const [2, 4]),
  'sunk': (_sunk, const [2, 4]),
  'mahjong': ((l, f, r) => _mahjong(l, f, r, hands: 4), const [4]),
  'connect4': (_row, const [2]),
};

/// Every game, with the table sizes worth measuring.
final Map<String, (DuelFn, List<int>)> duels = {
  'row': (_duel(_row), const [2]),
  'bank': (_duel(_bank), const [2, 4]),
  'farkle': (_duel(_farkle), const [2, 4]),
  'goofspiel': (_duel(_gops), const [2, 3]),
  'blitz': (_duel(_blitz), const [2, 4]),
  'bs': (_duel(_bs), const [2, 4]),
  'liars': (_duel(_liars), const [2, 4]),
  'fish': (_duel(_fish), const [2, 4]),
  'eights': (_duel(_eights), const [2, 4]),
  'spades': (_spadesDuel, const [2, 4]),
  'hearts': (_duel(_hearts), const [3, 4]),
  'sunk': (_duel(_sunk), const [2, 4]),
  'mahjong': (_duel(_mahjong), const [4]),
  'holdem': (_holdem, const [2, 6]),
  'draw': (_draw, const [2, 5]),
  'blackjack': (_blackjack, const [2]),
};

List<int> _row(List<Difficulty> levels, int first, Random rng) {
  final g = FourInARow(first: first);
  final bots = [for (final (p, d) in levels.indexed) RowBot(difficulty: d, rng: rng, me: p)];
  while (!g.isOver) {
    final p = g.turn;
    g.drop(Clock.time(p, () => bots[p].decide(g)));
  }
  watch?.call('over', g);
  return [
    for (final p in [0, 1]) g.winner == null || g.winner == p ? 1 : 2,
  ];
}

List<int> _bank(List<Difficulty> levels, int first, Random rng) {
  final n = levels.length;
  final g = BankGame(players: n, rounds: 15, firstRoller: first);
  final bots = [
    for (var p = 0; p < n; p++)
      BankBot(me: p, style: BankStyle.values[rng.nextInt(3)], difficulty: levels[p], rng: rng),
  ];
  while (true) {
    final roller = g.roller;
    final roll = g.roll(1 + rng.nextInt(6), 1 + rng.nextInt(6));
    watch?.call('rolled', g, roller, roll);
    if (!g.roundOver) {
      final before = g.stillIn.length;
      for (final p in [...g.stillIn]..shuffle(rng)) {
        if (g.roundOver) break;
        if (g.canBank(p) && Clock.time(p, () => bots[p].wantsToBank(g))) {
          g.bankFor(p);
          watch?.call('banked', g, p);
        }
      }
      // Someone just banked: Extra Hard thinks again, as a player would.
      if (g.stillIn.length < before) {
        for (final p in [...g.stillIn]) {
          if (bots[p].thinksAgain && g.canBank(p) && bots[p].wantsToBank(g)) {
            g.bankFor(p);
            watch?.call('banked', g, p);
          }
        }
      }
    }
    if (g.roundOver) {
      if (g.isOver) break;
      g.nextRound();
    }
  }
  watch?.call('over', g);
  return _places(g.scores);
}

List<int> _farkle(List<Difficulty> levels, int first, Random rng, {int target = 5000}) {
  final n = levels.length;
  final g = FarkleGame(players: n, target: target, first: first);
  final bots = [
    for (var p = 0; p < n; p++)
      FarkleBot(me: p, difficulty: levels[p], style: FarkleStyle.values[rng.nextInt(3)], rng: rng),
  ];
  while (!g.isOver) {
    watch?.call('rolling', g);
    g.roll(g.rollFor(rng));
    if (g.farkled) {
      watch?.call('farkled', g);
      g.pass();
      continue;
    }
    final p = g.turn;
    final c = Clock.time(p, () => bots[p].decide(g));
    watch?.call('keeping', g, p, c.keep);
    g.keep(c.keep);
    if (!c.rollOn && g.canBank) {
      watch?.call('banking', g);
      g.bank();
    }
  }
  watch?.call('over', g);
  return _places(g.scores);
}

List<int> _gops(List<Difficulty> levels, int first, Random rng) {
  final n = levels.length;
  final g = Goofspiel(players: n, rng: rng);
  final bots = [for (var p = 0; p < n; p++) GopsBot(me: p, difficulty: levels[p], rng: rng)];
  while (!g.isOver) {
    final bids = [for (final (p, b) in bots.indexed) Clock.time(p, () => b.decide(g))];
    for (var p = 0; p < n; p++) {
      g.bid(p, bids[p]);
    }
  }
  watch?.call('over', g);
  return _places(g.scores);
}

List<int> _blitz(List<Difficulty> levels, int first, Random rng) {
  final g = Blitz(players: levels.length, rng: rng, first: first);
  final bots = [for (final d in levels) BlitzBot(difficulty: d, rng: rng)];
  while (!g.isOver) {
    final p = g.turn;
    g.apply(Clock.time(p, () => bots[p].decide(g, p)));
  }
  return [for (var p = 0; p < levels.length; p++) g.places[p] ?? levels.length];
}

List<int> _bs(List<Difficulty> levels, int first, Random rng) {
  final n = levels.length;
  final g = BsGame.deal(n, BsGame.shuffled(rng), first: first);
  final bots = [
    for (var p = 0; p < n; p++)
      BsBot(me: p, difficulty: levels[p], style: BsStyle.values[rng.nextInt(3)], rng: rng),
  ];
  var guard = 0;
  while (!g.isOver && guard++ < 3000) {
    if (g.phase == BsPhase.play) {
      final p = g.turn;
      g.play(p, Clock.time(p, () => bots[p].play(g)));
    } else {
      for (final p in g.waitingOn) {
        final yes = Clock.time(p, () => bots[p].call(g));
        if (g.phase != BsPhase.answer) break;
        g.answer(p, call: yes);
        if (g.phase != BsPhase.answer) break;
      }
    }
  }
  watch?.call('over', g);
  return _places([for (final h in g.hands) h.length], low: true, winner: g.winner);
}

List<int> _liars(List<Difficulty> levels, int first, Random rng) {
  final n = levels.length;
  final g = LiarsGame(players: n, first: first);
  final reads = LiarsReads(n);
  final bots = [
    for (var p = 0; p < n; p++)
      LiarsBot(
        me: p,
        difficulty: levels[p],
        style: LiarsStyle.values[rng.nextInt(3)],
        rng: rng,
        reads: reads,
      ),
  ];
  while (!g.isOver) {
    if (g.needsRoll) g.roll(g.rollFor(rng));
    final p = g.turn;
    final m = Clock.time(p, () => bots[p].decide(g));
    if (m.bid != null) {
      g.raise(p, m.bid!);
    } else {
      reads.saw(g.challenge(p, m.call!));
    }
  }
  watch?.call('over', g);
  return [for (var p = 0; p < n; p++) n - g.outOrder.indexOf(p)];
}

List<int> _fish(List<Difficulty> levels, int first, Random rng) {
  final n = levels.length;
  final g = GoFish(players: n, rng: rng, dealer: (first - 1) % n);
  final bots = [for (var p = 0; p < n; p++) FishBot(me: p, difficulty: levels[p], rng: rng)];
  while (!g.isOver) {
    final p = g.turn;
    if (g.mustFish) {
      g.fish(p);
    } else {
      final (target, rank) = Clock.time(p, () => bots[p].decide(g));
      g.ask(p, target, rank);
    }
  }
  return _places([for (final b in g.books) b.length]);
}

List<int> _eights(List<Difficulty> levels, int first, Random rng) {
  final n = levels.length;
  final g = CrazyEights(players: n, rng: rng, dealer: (first - 1) % n);
  final bots = [for (final d in levels) EightsBot(difficulty: d, rng: rng)];
  while (!g.isOver) {
    final p = g.turn;
    switch (Clock.time(p, () => bots[p].decide(g, p))) {
      case PlayCard(:final card, :final suit):
        g.play(p, card, chose: suit);
      case DrawCard():
        g.draw(p);
      case PassTurn():
        g.pass(p);
    }
  }
  return _places([for (final h in g.hands) h.length], low: true, winner: g.winner);
}

/// (A pair's win counts whole.)
double _spadesDuel(List<Difficulty> levels, int first, Random rng) =>
    _spades(levels, first, rng)[0] == 1 ? 1 : 0;

/// (Four players: partners play at the same level.)
List<int> _spades(List<Difficulty> levels, int first, Random rng) {
  final n = levels.length;
  final at = n == 4 ? [levels[0], levels[1], levels[0], levels[3]] : levels;
  final g = Spades(players: n, target: 250, rng: rng, dealer: (first - 1) % n);
  final bots = [for (final d in at) SpadesBot(difficulty: d, rng: rng)];
  while (!g.isOver && g.handNumber < 100) {
    final p = g.turn;
    switch (g.phase) {
      case SpadesPhase.bid:
        g.bid(p, Clock.time(p, () => bots[p].bid(g, p)));
      case SpadesPhase.play:
        g.play(p, Clock.time(p, () => bots[p].play(g, p)));
      case SpadesPhase.handOver:
        g.nextHand();
      case SpadesPhase.draw || SpadesPhase.gameOver:
        break;
    }
  }
  return [for (var p = 0; p < n; p++) g.team(p) == g.winner ? 1 : 2];
}

List<int> _hearts(List<Difficulty> levels, int first, Random rng) {
  final g = Hearts(players: levels.length, rng: rng, dealer: first);
  final bots = [for (final d in levels) HeartsBot(difficulty: d, rng: rng)];
  while (!g.isOver) {
    switch (g.phase) {
      case HeartsPhase.pass:
        g.swap([
          if (g.passBy != 0)
            for (final (p, b) in bots.indexed) Clock.time(p, () => b.pass(g, p)),
        ]);
      case HeartsPhase.play:
        final p = g.turn;
        g.play(p, Clock.time(p, () => bots[p].play(g, p)));
      case HeartsPhase.handOver:
        g.nextHand();
      case HeartsPhase.gameOver:
        break;
    }
  }
  return _places(g.scores, low: true);
}

List<int> _sunk(List<Difficulty> levels, int first, Random rng) {
  final n = levels.length;
  final g = SunkGame(players: n, sea: sunkDeck()..shuffle(rng), first: first)
    ..reshuffle = (c) => c.shuffle(rng);
  final bots = [
    for (var p = 0; p < n; p++)
      SunkBot(me: p, difficulty: levels[p], style: SunkStyle.values[rng.nextInt(3)], rng: rng),
  ];
  for (var guard = 0; guard < 5000 && !g.isOver; guard++) {
    sunkPlay(g, Clock.time(g.turn, () => bots[g.turn].decide(g)));
  }
  watch?.call('over', g);
  return _places(g.scores);
}

/// (One hand: a wall game counts a quarter each.)
List<int> _mahjong(List<Difficulty> levels, int first, Random rng, {int hands = 1}) {
  final bots = [for (final d in levels) MahjongBot(difficulty: d, rng: rng)];
  final g = Mahjong(
    seed: rng.nextInt(1 << 30),
    rules: MahjongRules(hands: hands),
  );
  while (!g.isOver) {
    final p = g.phase == MjPhase.turn ? g.turn : 1;
    Clock.time(p, () => botStep(g, bots));
  }
  return _places(g.scores);
}

double _holdem(List<Difficulty> levels, int first, Random rng) =>
    _poker(levels, first, rng, PokerVariant.holdem);
double _draw(List<Difficulty> levels, int first, Random rng) => _poker(levels, first, rng, PokerVariant.draw);

double _poker(List<Difficulty> levels, int first, Random rng, PokerVariant variant) {
  final n = levels.length;
  final g = SitAndGo(
    names: [for (var s = 0; s < n; s++) 'P$s'],
    config: SitAndGoConfig.forPlayers(n),
    rng: rng,
    button: first,
    variant: variant,
  );
  final deck = [...BotStyle.values]..shuffle(rng);
  final bots = [
    for (var s = 0; s < n; s++) PokerBot(style: deck[s % deck.length], difficulty: levels[s], rng: rng),
  ];
  final reads = TableReads(n);
  while (!g.isOver) {
    final h = g.startHand();
    reads.startHand(h, g.handSeats);
    while (h.result == null) {
      if (h.toAct == null) {
        h.nextStreet();
        continue;
      }
      final s = g.handSeats[h.toAct!];
      final m = Clock.time(s, () => bots[s].decide(h, reads: reads, seats: g.handSeats));
      reads.observe(h, g.handSeats, m);
      h.apply(m);
    }
    reads.endHand(h, g.handSeats, number: g.handsPlayed);
    g.finishHand();
  }
  return g.players[0].place == 1 ? 1 : 0;
}

/// Blackjack isn't against the others: 60 hands each at one table, the
/// one with more chips at the end wins.
double _blackjack(List<Difficulty> levels, int first, Random rng) {
  const rules = BjRules();
  final shoe = Shoe(rng, decks: rules.decks);
  final style = BjStyle.values[rng.nextInt(BjStyle.values.length)];
  final bots = [for (final d in levels) BjBot(style: style, difficulty: d, rng: rng)];
  final chips = [0, 0];
  for (var i = 0; i < 60; i++) {
    if (shoe.due) shoe.shuffle();
    final bets = [for (final b in bots) b.bet(min: 10, max: 100, chips: 1 << 20, trueCount: shoe.trueCount)];
    final r = BjRound(shoe: shoe, bets: bets, rules: rules);
    if (r.insuring) {
      r.insure({
        for (var p = 0; p < 2; p++)
          if (bots[p].insure(shoe.trueCount)) p,
      });
    }
    while (r.playing) {
      final p = r.turn!.$1;
      r.act(Clock.time(p, () => bots[p].decide(r.current, r.upCard, r.moves(), trueCount: shoe.trueCount)));
    }
    for (var p = 0; p < 2; p++) {
      chips[p] += r.net(p);
    }
  }
  return chips[0] > chips[1] ? 1 : (chips[0] == chips[1] ? 0.5 : 0);
}
