// ignore_for_file: avoid_print
// The two boss ladders, played by a Hard bot in your chair: how often it
// outlasts each boss (and wins the table), and what knowing the boss's
// habit is worth. `new` plays on the After Hours habit, `old` on the first
// ladder's (which should no longer pay after hours). Runs on two cores.
//
// `duel`: the two of you alone, 40 big blinds each every hand, for big
// blinds won per 100 hands (many more hands in the same time, so what a
// habit is worth shows).
//
// `plain`: only the rows that know nothing. `new` (with `duel`): only the
// After Hours habit, known and not.
//
//   dart run tool/poker/after_hours.dart [games or hands per row] [rung 0-4 or all] [draw] [duel] [plain] [new]
import 'dart:isolate';
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/hand_eval.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel_engine/poker/reads.dart';
import 'package:duel_engine/poker/sit_and_go.dart';

typedef BossRow = ({
  String name,
  BotStyle style,
  Quirk quirk,
  Difficulty level,
  double strength,
  int stack,
  double deference,
});

// (As lib/games/poker/ui/lounge_games.dart has them.)
const first = <BossRow>[
  (
    name: 'Lou',
    style: BotStyle.fish,
    quirk: Quirk.callsRivers,
    level: Difficulty.easy,
    strength: 1,
    stack: 2000,
    deference: 1,
  ),
  (
    name: 'Granny',
    style: BotStyle.rock,
    quirk: Quirk.trapsNeverBluffs,
    level: Difficulty.normal,
    strength: 0.9,
    stack: 1500,
    deference: 0.5,
  ),
  (
    name: 'Chaos',
    style: BotStyle.maniac,
    quirk: Quirk.raisesEverything,
    level: Difficulty.normal,
    strength: 0.8,
    stack: 1500,
    deference: 1,
  ),
  (
    name: 'Mime',
    style: BotStyle.shark,
    quirk: Quirk.noTells,
    level: Difficulty.hard,
    strength: 0.75,
    stack: 1500,
    deference: 1,
  ),
  (
    name: 'Madame',
    style: BotStyle.shark,
    quirk: Quirk.studiesYou,
    level: Difficulty.hard,
    strength: 0.65,
    stack: 1500,
    deference: 1,
  ),
];
const late = <BossRow>[
  (
    name: 'Lou',
    style: BotStyle.gambler,
    quirk: Quirk.foldsToBigBets,
    level: Difficulty.hard,
    strength: 0.95,
    stack: 1500,
    deference: 0.6,
  ),
  (
    name: 'Granny',
    style: BotStyle.rock,
    quirk: Quirk.bluffsQuietPots,
    level: Difficulty.hard,
    strength: 0.9,
    stack: 1500,
    deference: 0.6,
  ),
  (
    name: 'Chaos',
    style: BotStyle.grinder,
    quirk: Quirk.raisesLimpers,
    level: Difficulty.hard,
    strength: 0.9,
    stack: 1800,
    deference: 1,
  ),
  (
    name: 'Mime',
    style: BotStyle.shark,
    quirk: Quirk.overActs,
    level: Difficulty.extraHard,
    strength: 0.85,
    stack: 1800,
    deference: 1,
  ),
  (
    name: 'Madame',
    style: BotStyle.shark,
    quirk: Quirk.overAdjusts,
    level: Difficulty.extraHard,
    strength: 0.8,
    stack: 2100,
    deference: 1,
  ),
];
const company = [BotStyle.nit, BotStyle.rookie, BotStyle.fish, BotStyle.sheriff];

/// Boss.defer.
Move defer(double deference, Move m, PokerHand h, int? boss, Random rng) {
  final bossIn = boss != null && !h.players[boss].folded;
  if (!bossIn && h.players.where((p) => !p.folded).length <= 2) return m;
  final legal = h.legalMoves();
  if (m.kind == MoveKind.raise && rng.nextDouble() < (bossIn ? 0.8 : 0.4) * deference) {
    m = legal.canCheck ? const Move.check() : const Move.call();
  }
  final me = h.players[h.toAct!];
  if (bossIn &&
      m.kind == MoveKind.call &&
      h.players[boss].bet == h.currentBet &&
      legal.callAmount * 3 >= me.stack &&
      rng.nextDouble() < 0.65 * deference) {
    return const Move.fold();
  }
  return m;
}

/// [m] as someone who knows [quirk] would play it. [tempo]: how long the
/// boss took over its last move.
Move knowing(Quirk? quirk, Move m, PokerHand h, List<int> seats, TableReads reads, double tempo) {
  final you = h.toAct!, boss = seats.indexOf(2);
  if (quirk == null || boss < 0 || h.players[boss].folded) return m;
  final legal = h.legalMoves(), draw = h.variant == PokerVariant.draw;
  if (h.drawing) return m;
  final alone = h.players.where((p) => !p.folded).length == 2;
  final hole = h.players[you].hole;
  final last = h.street == Street.river, before = h.street == Street.preflop;
  final rank = draw ? drawRank(hole) : preflopRank(hole);
  final value = h.board.isEmpty && !draw ? null : evaluateHand([...hole, ...h.board]);
  final made = draw
      ? (value!.category.index >= HandCategory.twoPair.index
            ? 3
            : value.category == HandCategory.pair
            ? (value.ranks.first >= 11 ? 2 : 1)
            : 0)
      : before
      ? 0
      : switch (classify(hole, h.board)) {
          Made.air || Made.draw => 0,
          Made.weakPair => 1,
          Made.goodPair => 2,
          _ => 3,
        };
  final theirBet = !legal.canCheck && h.players[boss].bet == h.currentBet && h.currentBet > 0;
  Move to(num x) => legal.canRaise
      ? Move.raiseTo(x.round().clamp(legal.minRaiseTo, legal.maxRaiseTo))
      : (legal.canCheck ? const Move.check() : const Move.call());
  Move bet(double share) => to(h.currentBet + max(h.bigBlind, h.pot * share));
  bool put(ActionRecord a) =>
      a.label == ActionLabel.bet || a.label == ActionLabel.raise || a.label == ActionLabel.allIn;
  final mine = [
    for (final r in reads.history.reversed.take(3))
      [
        for (final a in r.actions)
          if (a.seat == 0) a,
      ],
  ];
  switch (quirk) {
    case Quirk.callsRivers:
      if (!last || !alone || !legal.canCheck) return m;
      return made >= 2 ? bet(1) : const Move.check();
    case Quirk.foldsToBigBets:
      if (!last || !alone || !legal.canCheck) return m;
      return made >= 2 ? bet(0.38) : (made == 0 ? bet(0.8) : m);
    case Quirk.trapsNeverBluffs:
      if (before || !alone) return m;
      if (theirBet) return made >= 3 ? m : const Move.fold();
      return legal.canCheck && made == 0 ? bet(0.6) : m;
    case Quirk.bluffsQuietPots:
      if (!last || !alone) return m;
      final quiet =
          draw ||
          !reads.actions.any((a) => a.street == Street.turn && (put(a) || a.label == ActionLabel.call));
      if (!quiet) return m;
      if (theirBet && reads.actionsOf(2).last.street == Street.river) {
        return made >= 1 || value!.ranks.first >= 12
            ? (m.kind == MoveKind.fold ? const Move.call() : m)
            : bet(0.8);
      }
      // First to act: let her have it. She checked: she has something.
      return legal.canCheck && made < 3 ? const Move.check() : m;
    case Quirk.raisesEverything:
      if (!before || !theirBet) return m;
      return rank < 0.3 ? to(h.currentBet * 3) : (rank < 0.55 ? const Move.call() : m);
    case Quirk.raisesLimpers:
      if (!before || h.players[you].stack < h.bigBlind * 10) return m;
      final raised = reads.actions.any((a) => a.street == Street.preflop && put(a));
      final toCome = !reads.actionsOf(2).any((a) => a.street == Street.preflop);
      if (!raised && toCome && rank < 0.5) return legal.canCheck ? const Move.check() : const Move.call();
      final limped = reads.actionsOf(0).any((a) => a.label == ActionLabel.call);
      if (theirBet && limped) return rank < 0.4 ? to(1 << 20) : (rank < 0.5 ? const Move.call() : m);
      return m;
    case Quirk.overActs:
      if (!theirBet) return m;
      if (tempo > 0.9) return (before ? rank < 0.05 : made >= 3) ? m : const Move.fold();
      return m.kind == MoveKind.fold && !before && made >= 1 ? const Move.call() : m;
    case Quirk.overAdjusts:
      if (mine.length < 3) return m;
      if (!mine.any((a) => a.any(put)) &&
          mine.where((a) => a.any((x) => x.label == ActionLabel.fold)).length >= 2) {
        if (before) return theirBet && rank < 0.6 ? to(h.currentBet * 3) : m;
        return alone && made < 2 ? (legal.canCheck ? bet(0.6) : to(h.currentBet * 2.6)) : m;
      }
      if (mine.where((a) => a.any(put)).length >= 2) {
        // She'll pay: raise bigger with good cards, bet every made hand,
        // and never bluff.
        if (before) return m.kind == MoveKind.raise && rank < 0.35 ? to(h.currentBet * 4) : m;
        if (!alone) return m;
        if (legal.canCheck) return made >= 2 ? bet(1) : (made == 1 && !last ? bet(0.6) : const Move.check());
        return m.kind == MoveKind.raise && made < 2 ? const Move.call() : m;
      }
      return m;
    case Quirk.noTells || Quirk.studiesYou:
      return m;
  }
}

/// [beat the boss, won the table, games, hands].
List<int> run(BossRow b, Difficulty others, Quirk? knows, int games, int seed, bool draw) {
  final rng = Random(seed);
  var beat = 0, won = 0, hands = 0;
  for (var d = 0; d < games; d++) {
    final deal = Random(rng.nextInt(1 << 30)), play = Random(rng.nextInt(1 << 30));
    final g = SitAndGo(
      names: const ['You', 'A', 'Boss', 'B'],
      config: SitAndGoConfig.forPlayers(4),
      rng: deal,
      button: deal.nextInt(4),
      variant: draw ? PokerVariant.draw : PokerVariant.holdem,
    );
    for (final p in g.players) {
      if (p.seat != 0) p.stack = p.seat == 2 ? b.stack : 1500 - (b.stack - 1500) ~/ 2;
    }
    final side = [
      for (final s in company)
        if (s != b.style) s,
    ]..shuffle(deal);
    final bots = [
      PokerBot(style: BotStyle.shark, difficulty: Difficulty.hard, rng: play),
      PokerBot(style: side[0], difficulty: others, rng: play),
      PokerBot(style: b.style, difficulty: b.level, rng: play, quirk: b.quirk, quirkStrength: b.strength),
      PokerBot(style: side[1], difficulty: others, rng: play),
    ];
    final reads = TableReads(4);
    // Until one of you is out.
    while (!g.isOver && g.players[0].place == null) {
      final h = g.startHand();
      reads.startHand(h, g.handSeats);
      var tempo = 0.4;
      while (h.result == null) {
        if (h.toAct == null) {
          h.nextStreet();
          continue;
        }
        final seat = g.handSeats[h.toAct!];
        final t = bots[seat].think(h, reads: reads, seats: g.handSeats);
        var m = t.move;
        if (seat == 2) {
          tempo = t.tempo;
        } else if (seat != 0) {
          final at = g.handSeats.indexOf(2);
          if (!h.drawing) m = defer(b.deference, m, h, at < 0 ? null : at, play);
        } else {
          m = knowing(knows, m, h, g.handSeats, reads, tempo);
        }
        reads.observe(h, g.handSeats, m);
        h.apply(m);
      }
      reads.endHand(h, g.handSeats, number: g.handsPlayed);
      g.finishHand();
    }
    final you = g.players[0].place ?? 1, them = g.players[2].place ?? 1;
    if (you < them || g.players[2].place != null && g.players[0].place == null) beat++;
    if (g.isOver && you == 1) won++;
    hands += g.handsPlayed;
  }
  return [beat, won, games, hands];
}

/// [big blinds won x 100, their squares, hands].
List<double> duel(BossRow b, Quirk? knows, int hands, int seed, bool draw) {
  final rng = Random(seed);
  var sum = 0.0, squares = 0.0;
  final you = PokerBot(style: BotStyle.shark, difficulty: Difficulty.hard, rng: rng);
  final boss = PokerBot(
    style: b.style,
    difficulty: b.level,
    rng: rng,
    quirk: b.quirk,
    quirkStrength: b.strength,
  );
  var reads = TableReads(3);
  // (Seat 1 stays empty, so the boss is seat 2 as at its table.)
  const seats = [0, 2];
  for (var n = 0; n < hands; n++) {
    if (n % 60 == 0) reads = TableReads(3);
    final h = PokerHand(
      players: [for (final s in seats) HandPlayer(seat: s, stack: 800)],
      button: n % 2,
      smallBlind: 10,
      bigBlind: 20,
      rng: rng,
      variant: draw ? PokerVariant.draw : PokerVariant.holdem,
    );
    reads.startHand(h, seats);
    var tempo = 0.4;
    while (h.result == null) {
      if (h.toAct == null) {
        h.nextStreet();
        continue;
      }
      final seat = seats[h.toAct!];
      final t = (seat == 0 ? you : boss).think(h, reads: reads, seats: seats);
      if (seat == 2) tempo = t.tempo;
      final m = seat == 0 ? knowing(knows, t.move, h, seats, reads, tempo) : t.move;
      reads.observe(h, seats, m);
      h.apply(m);
    }
    reads.endHand(h, seats, number: n);
    final x = (h.players[0].stack - 800) / 20;
    sum += x;
    squares += x * x;
  }
  return [sum, squares, hands.toDouble()];
}

Future<void> main(List<String> args) async {
  final games = args.isNotEmpty ? int.parse(args[0]) : 400;
  final only = args.length > 1 ? int.tryParse(args[1]) : null;
  final draw = args.contains('draw');
  if (args.contains('duel')) {
    for (var r = 0; r < 5; r++) {
      if (only != null && r != only) continue;
      final (a, b) = (first[r], late[r]);
      for (final (label, row, knows) in [
        ('first ladder, knows nothing', a, null),
        ('first ladder, knows it', a, a.quirk),
        ('after hours, knows nothing', b, null),
        ('after hours, knows the new', b, b.quirk),
        ('after hours, plays on the old', b, a.quirk),
      ]) {
        if (args.contains('new') && (row != b || knows == a.quirk)) continue;
        final parts = await Future.wait([
          for (var c = 0; c < 2; c++) Isolate.run(() => duel(row, knows, games ~/ 2, 100 * r + c, draw)),
        ]);
        final n = parts[0][2] + parts[1][2], mean = (parts[0][0] + parts[1][0]) / n;
        final sd = sqrt((parts[0][1] + parts[1][1]) / n - mean * mean);
        print(
          '${a.name.padRight(7)}${label.padRight(31)} ${(100 * mean).toStringAsFixed(1).padLeft(6)} bb/100'
          ' ±${(196 * sd / sqrt(n)).toStringAsFixed(1)}',
        );
      }
    }
    return;
  }
  Future<List<int>> cell(BossRow b, Difficulty others, Quirk? knows, int seed) async {
    final parts = await Future.wait([
      for (var c = 0; c < 2; c++) Isolate.run(() => run(b, others, knows, games ~/ 2, seed + c, draw)),
    ]);
    return [for (var k = 0; k < 4; k++) parts[0][k] + parts[1][k]];
  }

  String pc(List<int> r, int k) => '${(100 * r[k] / r[2]).toStringAsFixed(1).padLeft(5)}%';
  print('$games games a row (±${(98 / sqrt(games)).toStringAsFixed(1)}). beat = finished ahead of the boss');
  for (var r = 0; r < 5; r++) {
    if (only != null && r != only) continue;
    final (a, b) = (first[r], late[r]);
    for (final (label, row, others, knows) in [
      ('first ladder, knows nothing', a, Difficulty.easy, null),
      ('first ladder, knows it', a, Difficulty.easy, a.quirk),
      ('after hours, knows nothing', b, Difficulty.hard, null),
      ('after hours, knows the new', b, Difficulty.hard, b.quirk),
      ('after hours, plays on the old', b, Difficulty.hard, a.quirk),
    ]) {
      if (args.contains('plain') && knows != null) continue;
      final c = await cell(row, others, knows, 100 * r + 7);
      print(
        '${a.name.padRight(7)}${label.padRight(31)} beat ${pc(c, 0)}  won ${pc(c, 1)}'
        '  (${c[3] ~/ c[2]} hands)',
      );
    }
  }
}
