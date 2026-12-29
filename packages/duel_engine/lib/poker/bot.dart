import 'dart:math';

import '../cards.dart';
import '../difficulty.dart';
import 'hand_eval.dart';
import 'poker_hand.dart';
import 'quick_eval.dart';
import 'reads.dart';

part 'draw_bot.dart';

/// What each level is good at. Pairs are (heads-up, full table), in between
/// for the rest: skill counts for more the more players there are to
/// outlast, so the levels sit closer together at a big table.
extension on Difficulty {
  /// Monte Carlo deals per decision: more = a sharper read of its hand.
  int get simulations => const [80, 220, 450, 800][index];

  /// How far off its read of its own hand can be (equity points).
  (double, double) get misread => const [(0.3, 0.2), (0.05, 0.05), (0.0, 0.0), (0.0, 0.0)][index];

  /// How much it reads opponents' bets (narrowing their likely hands) and
  /// learns from what it has seen this game: 0 not at all, 1 fully (even a
  /// beginner sees that a bet into five people means something).
  (double, double) get reading => const [(0.0, 0.4), (0.75, 0.75), (1.0, 1.0), (1.0, 1.0)][index];

  /// Leaks on top of the style: plays too many hands, calls too much.
  double get leak => const [0.10, 0.03, 0.0, 0.0][index];

  /// How much it plays its seat: fewer hands up front, more on the button,
  /// bluffs when it acts last (0: the same hands from anywhere).
  (double, double) get position => const [(0.0, 0.7), (0.85, 0.85), (1.0, 1.0), (1.0, 1.0)][index];

  /// How often it takes the lead with a good hand rather than checking and
  /// calling it (Easy bots are passive).
  (double, double) get initiative => const [(0.6, 0.85), (0.9, 0.9), (1.0, 1.0), (1.0, 1.0)][index];

  /// Extra pull to call with a draw, whatever the price.
  (double, double) get chases => const [(0.12, 0.05), (0.03, 0.03), (0.0, 0.0), (0.0, 0.0)][index];

  /// How much it plays the person rather than the cards: learns from what
  /// it sees even if its style doesn't care to, bets thinner for value
  /// against players who call too much and bluffs those who fold too much.
  (double, double) get exploits => const [(0.0, 0.0), (0.8, 0.2), (0.8, 0.8), (0.8, 0.8)][index];

  /// Plays the numbers whatever its style: short stacks by what a shove
  /// wins against the hands that call it, any bet size, no tells.
  bool get exact => this == Difficulty.extraHard;

  /// Reads hands line by line, on the board as it was at each bet.
  bool get sharpReads => sharp;

  /// Bets by what a bet would win: value when the hands that call are
  /// worse, a check when only better ones would.
  bool get plansBets => sharp;

  /// How far its style's habits lean towards solid play (a Hard fish is
  /// still a fish, just a better one) ...
  (double, double) get discipline => const [(0.0, 0.0), (0.15, 0.15), (0.75, 0.2), (1.0, 1.0)][index];

  /// ... or towards a loose, passive, sticky beginner's.
  (double, double) get sloppiness => const [(0.8, 0.0), (0.0, 0.0), (0.0, 0.0), (0.0, 0.0)][index];
}

/// Style habits, by [BotStyle]'s fields, for [_Spot.habit]: what a solid
/// player does, and what a loose, passive beginner does.
const _solid = (
  loose: -0.03,
  aggression: 0.55,
  bluff: 0.05,
  sticky: 0.0,
  cbet: 0.5,
  barrel: 0.3,
  checkRaise: 0.2,
  slowplay: 0.15,
  limps: 0.0,
  tiltProne: 0.0,
  suspicion: 0.05,
);
const _sloppy = (
  loose: 0.2,
  aggression: 0.25,
  bluff: 0.08,
  sticky: 0.45,
  cbet: 0.35,
  barrel: 0.15,
  checkRaise: 0.05,
  slowplay: 0.15,
  limps: 0.6,
  tiltProne: 0.7,
  suspicion: 0.15,
);

/// How a bot bets: sizes as fractions of the pot. "Honest" players bet big
/// with good hands and small with bluffs (a tell you can learn); balanced
/// ones size the same either way.
enum Sizing { honest, balanced, wild, tiny, trappy, big }

/// What a bot's thinking time gives away.
enum Tell {
  /// Snaps strong hands, agonises over bluffs.
  classic,

  /// Same pace whatever it holds.
  steady,

  /// No pattern.
  random,

  /// Always quick.
  fast,

  /// Hollywood: tanks with monsters, snaps bluffs.
  reverse,
}

/// How a bot plays.
enum BotStyle {
  /// Plays too many hands, calls too much, bets big when it's strong.
  rookie(
    'Rookie',
    loose: 0.10,
    aggression: 0.30,
    bluff: 0.05,
    sticky: 0.30,
    cbet: 0.35,
    barrel: 0.20,
    checkRaise: 0.05,
    slowplay: 0.10,
    tiltProne: 0.6,
    adapt: 0.2,
    suspicion: 0.0,
    bullying: 0.0,
    limps: 0.45,
    sizing: Sizing.honest,
    tell: Tell.classic,
  ),

  /// Tight: few hands, bets them hard, rarely bluffs.
  rock(
    'Rock',
    loose: -0.18,
    aggression: 0.55,
    bluff: 0.03,
    sticky: 0.0,
    cbet: 0.50,
    barrel: 0.25,
    checkRaise: 0.10,
    slowplay: 0.10,
    tiltProne: 0.2,
    adapt: 0.5,
    suspicion: -0.05,
    bullying: 0.0,
    limps: 0.0,
    sizing: Sizing.honest,
    tell: Tell.steady,
  ),

  /// Solid and aggressive, balanced, adapts to you.
  shark(
    'Shark',
    loose: 0.02,
    aggression: 0.70,
    bluff: 0.14,
    sticky: 0.0,
    cbet: 0.70,
    barrel: 0.45,
    checkRaise: 0.20,
    slowplay: 0.15,
    tiltProne: 0.1,
    adapt: 1.0,
    suspicion: 0.05,
    bullying: 0.3,
    limps: 0.0,
    sizing: Sizing.balanced,
    tell: Tell.random,
  ),

  /// Raises and bluffs a lot, overbets, tilts easily.
  maniac(
    'Maniac',
    loose: 0.22,
    aggression: 0.90,
    bluff: 0.30,
    sticky: 0.10,
    cbet: 0.90,
    barrel: 0.60,
    checkRaise: 0.25,
    slowplay: 0.02,
    tiltProne: 0.8,
    adapt: 0.3,
    suspicion: 0.10,
    bullying: 0.4,
    limps: 0.0,
    sizing: Sizing.wild,
    tell: Tell.fast,
  ),

  /// By the book: solid, balanced, never tilts.
  grinder(
    'Grinder',
    loose: 0.0,
    aggression: 0.60,
    bluff: 0.10,
    sticky: 0.0,
    cbet: 0.65,
    barrel: 0.40,
    checkRaise: 0.15,
    slowplay: 0.10,
    tiltProne: 0.0,
    adapt: 0.9,
    suspicion: 0.0,
    bullying: 0.1,
    limps: 0.0,
    sizing: Sizing.balanced,
    tell: Tell.steady,
  ),

  /// Limps, calls, chases every draw, rarely raises.
  fish(
    'Fish',
    loose: 0.30,
    aggression: 0.15,
    bluff: 0.04,
    sticky: 0.55,
    cbet: 0.25,
    barrel: 0.10,
    checkRaise: 0.02,
    slowplay: 0.05,
    tiltProne: 0.5,
    adapt: 0.1,
    suspicion: 0.10,
    bullying: 0.0,
    limps: 0.80,
    sizing: Sizing.tiny,
    tell: Tell.random,
  ),

  /// Slow-plays big hands and loves the check-raise.
  trapper(
    'Trapper',
    loose: -0.02,
    aggression: 0.40,
    bluff: 0.08,
    sticky: 0.05,
    cbet: 0.45,
    barrel: 0.30,
    checkRaise: 0.50,
    slowplay: 0.55,
    tiltProne: 0.3,
    adapt: 0.6,
    suspicion: 0.0,
    bullying: 0.1,
    limps: 0.0,
    sizing: Sizing.trappy,
    tell: Tell.reverse,
  ),

  /// Leans on short stacks and timid players with big bets.
  bully(
    'Bully',
    loose: 0.12,
    aggression: 0.80,
    bluff: 0.20,
    sticky: 0.0,
    cbet: 0.80,
    barrel: 0.55,
    checkRaise: 0.20,
    slowplay: 0.05,
    tiltProne: 0.4,
    adapt: 0.6,
    suspicion: 0.0,
    bullying: 1.0,
    limps: 0.0,
    sizing: Sizing.big,
    tell: Tell.fast,
  ),

  /// Thinks everyone's bluffing: calls you down light.
  sheriff(
    'Sheriff',
    loose: 0.08,
    aggression: 0.35,
    bluff: 0.06,
    sticky: 0.20,
    cbet: 0.50,
    barrel: 0.25,
    checkRaise: 0.10,
    slowplay: 0.10,
    tiltProne: 0.5,
    adapt: 0.5,
    suspicion: 0.30,
    bullying: 0.0,
    limps: 0.10,
    sizing: Sizing.honest,
    tell: Tell.classic,
  ),

  /// Folds almost everything; when it plays, it has it, and it rarely
  /// lets go.
  nit(
    'Nit',
    loose: -0.14,
    aggression: 0.45,
    bluff: 0.02,
    sticky: 0.05,
    cbet: 0.40,
    barrel: 0.20,
    checkRaise: 0.05,
    slowplay: 0.05,
    tiltProne: 0.2,
    adapt: 0.3,
    suspicion: 0.0,
    bullying: 0.0,
    limps: 0.0,
    sizing: Sizing.honest,
    tell: Tell.steady,
  ),

  /// Lives for big pots: plays small ones tight, then can't let a big one
  /// go.
  gambler(
    'Gambler',
    loose: 0.04,
    aggression: 0.70,
    bluff: 0.18,
    sticky: 0.30,
    cbet: 0.70,
    barrel: 0.60,
    checkRaise: 0.15,
    slowplay: 0.10,
    tiltProne: 0.8,
    adapt: 0.2,
    suspicion: 0.20,
    bullying: 0.2,
    limps: 0.05,
    sizing: Sizing.big,
    tell: Tell.fast,
  ),

  /// Watches the player in seat 0 (you, at your table) and copies them:
  /// as loose, as aggressive, as bluffy.
  copycat(
    'Copycat',
    loose: 0.0,
    aggression: 0.5,
    bluff: 0.08,
    sticky: 0.12,
    cbet: 0.6,
    barrel: 0.35,
    checkRaise: 0.1,
    slowplay: 0.1,
    tiltProne: 0.4,
    adapt: 0.7,
    suspicion: 0.1,
    bullying: 0.0,
    limps: 0.08,
    sizing: Sizing.balanced,
    tell: Tell.random,
  ),

  /// Changes gear every few hands: tight, then wild, then passive, round
  /// and round. Hard to pin down.
  wildcard(
    'Wildcard',
    loose: 0.02,
    aggression: 0.5,
    bluff: 0.10,
    sticky: 0.15,
    cbet: 0.6,
    barrel: 0.4,
    checkRaise: 0.12,
    slowplay: 0.12,
    tiltProne: 0.4,
    adapt: 0.4,
    suspicion: 0.1,
    bullying: 0.1,
    limps: 0.08,
    sizing: Sizing.wild,
    tell: Tell.random,
  );

  const BotStyle(
    this.label, {
    required this.loose,
    required this.aggression,
    required this.bluff,
    required this.sticky,
    required this.cbet,
    required this.barrel,
    required this.checkRaise,
    required this.slowplay,
    required this.tiltProne,
    required this.adapt,
    required this.suspicion,
    required this.bullying,
    required this.limps,
    required this.sizing,
    required this.tell,
  });

  final String label;

  /// Plays weaker hands (> 0) or only strong ones (< 0).
  final double loose;

  /// Chance to bet / raise a good hand rather than check / call it.
  final double aggression;

  /// Appetite for bets with nothing.
  final double bluff;

  /// Chance to call a bet it should fold ("I have to see it").
  final double sticky;

  /// As the pre-flop raiser: chance to bet the flop.
  final double cbet;

  /// Chance to keep betting the next street.
  final double barrel;

  /// Chance to check-raise a strong hand or a draw.
  final double checkRaise;

  /// Chance to check / call a monster to trap.
  final double slowplay;

  /// How much losing a big pot gets to it (0 never).
  final double tiltProne;

  /// How much it learns from what it sees you (and others) do.
  final double adapt;

  /// Extra willingness to call bets it suspects are bluffs.
  final double suspicion;

  /// Pressure on short stacks and timid players.
  final double bullying;

  /// Chance to just call the big blind instead of raising.
  final double limps;

  final Sizing sizing;
  final Tell tell;
}

/// Online, a bot's thinking time from its [Decision.tempo]: 1 to 4
/// seconds (shorter than against bots alone: people are waiting). The
/// referee allows for it in the next person's clock.
int onlineThinkMs(double tempo) => 1000 + (3000 * pow(tempo.clamp(0.0, 1.0), 1.8)).round();

/// A bot's move, and how long it seems to think about it: [tempo] 0 snap,
/// 1 tank (the table turns it into seconds; it may give the hand away).
class Decision {
  const Decision(this.move, this.tempo);
  final Move move;
  final double tempo;
}

/// A Hold'em bot. It weighs its hand against what each opponent likely
/// holds (narrowed by how they've played this hand and what the table has
/// seen them do), plays its position, follows through on plans (c-bets,
/// barrels, check-raises, slow-plays), sizes bets its own way, gets on
/// tilt after a bad loss and tightens up when stacks are short.
/// A boss's habit, played on top of its style: plain to see when
/// [PokerBot.quirkStrength] is high, a tendency when it's low.
enum Quirk {
  /// Calls every bet on the river; never folds a draw (Lucky Lou).
  callsRivers,

  /// Never bluffs; slow-plays its monsters, then springs the trap (Granny
  /// Gold).
  trapsNeverBluffs,

  /// Raises almost every hand before the flop, bets when checked to
  /// (Captain Chaos).
  raisesEverything,

  /// Always takes the same time: no timing tells at all (The Mime).
  noTells,

  /// Studies the person at the table and plays against their habits
  /// (Madame Nine).
  studiesYou,

  // After Hours: the same five, each cured of the old habit and left with
  // a smaller one that comes of the cure.

  /// Has learned to fold the river to a big bet, too well; a small one
  /// still gets paid whatever he holds (Lucky Lou).
  foldsToBigBets,

  /// Has learned to bluff, always in the same spot: the last bet, after a
  /// round that nobody bet. With a real hand there she only checks
  /// (Granny Gold).
  bluffsQuietPots,

  /// Waits for good hands, but can't leave a pot of callers alone: raises
  /// it with anything (Captain Chaos).
  raisesLimpers,

  /// Has learned to act: always thinks long over a very good hand, and
  /// never over anything else (The Mime).
  overActs,

  /// Plays your last three hands back at you: mostly folded, and she
  /// bets at you and believes you if you bet; bet in two of them, and she
  /// calls you down (Madame Nine).
  overAdjusts,
}

class PokerBot {
  PokerBot({
    required this.style,
    required this.difficulty,
    required this.rng,
    this.quirk,
    this.quirkStrength = 1,
    this.memory,
    this.memorySeat = 0,
    this.memoryWeight = 0,
  });

  final BotStyle style;
  final Difficulty difficulty;
  final Random rng;

  /// A boss's habit, and how often it shows (0..1).
  final Quirk? quirk;
  final double quirkStrength;

  /// What it remembers of the person at table seat [memorySeat] from past
  /// games, used at [memoryWeight] (0..1) on top of what it sees now.
  final ReadMemory? memory;
  final int memorySeat;
  final double memoryWeight;

  Move decide(PokerHand hand, {TableReads? reads, List<int>? seats}) =>
      think(hand, reads: reads, seats: seats).move;

  /// The move for whoever is to act. [reads] is the table's memory and
  /// [seats] maps hand index -> table seat (both optional: without them
  /// the bot plays on what it sees in this hand alone).
  Decision think(PokerHand hand, {TableReads? reads, List<int>? seats}) {
    // Its memory of you joins what the table has seen, for this decision.
    final remembered =
        memory != null && reads != null && memoryWeight > 0 && memorySeat < reads.players.length;
    final now = remembered ? reads.players[memorySeat] : null;
    if (remembered) reads.players[memorySeat] = now!.withMemory(memory!, memoryWeight);
    try {
      final at = seats ?? [for (var i = 0; i < hand.players.length; i++) i];
      final c = hand.variant == PokerVariant.draw
          ? _DrawSpot(this, hand, reads, at)
          : _Spot(this, hand, reads, at);
      if (c is _DrawSpot && hand.drawing) return c.swap();
      var move = hand.street == Street.preflop ? c.preflop() : c.postflop();
      if (quirk != null) move = c.quirked(move);
      if (quirk == Quirk.noTells || quirk == Quirk.overActs) {
        final shows = rng.nextDouble() < quirkStrength;
        if (quirk == Quirk.overActs) return Decision(move, shows && c.proud(move) ? 0.95 : 0.4);
        if (shows) return Decision(move, 0.4);
      }
      return Decision(move, c.tempo(move));
    } finally {
      if (remembered) reads.players[memorySeat] = now!;
    }
  }
}

/// Extra Hard's knobs (open for the balance tools).
abstract final class ExtraPoker {
  /// How much wider than the usual it opens.
  static double loose = 0.03;

  /// How wide it reckons people call a shove, and up to how many big
  /// blinds it thinks in shoves.
  static double calls = 1.3, short = 14;

  /// How often it re-raises as a bluff.
  static double three = 0.12;

  /// How much it minds going out before someone shorter.
  static double tax = 0.5;
}

/// One decision's working-out.
class _Spot {
  _Spot(this.bot, this.h, this.reads, this.seats)
    : i = h.toAct!,
      legal = h.legalMoves(),
      roll = bot.rng.nextDouble() {
    me = h.players[i];
    final mood =
        (reads?.players[seats[i]].tilt ?? 0) * habit(style.tiltProne, _solid.tiltProne, _sloppy.tiltProne);
    tilt = mood;
    var (l, a, b) = (style.loose, style.aggression, style.bluff);
    switch (style) {
      case BotStyle.gambler:
        // Small pots: not interested. Big ones: all in on them.
        final big = h.pot >= h.bigBlind * 12;
        l += big ? 0.12 : -0.08;
        a += big ? 0.15 : 0;
      case BotStyle.copycat:
        // Plays like seat 0, once it has seen enough of them.
        final r = reads?.players[0];
        if (r != null && r.hands >= 10 && seats[i] != 0) {
          l = ((r.vpipRate - 0.25) * 0.6).clamp(-0.12, 0.2);
          a = (r.aggression / 3).clamp(0.15, 0.9);
          b = (r.bluffRate * 0.4 + r.pfrRate * 0.1).clamp(0.02, 0.3);
        }
      case BotStyle.wildcard:
        // A new gear every six hands it's dealt.
        switch ((reads?.players[seats[i]].hands ?? 0) ~/ 6 % 3) {
          case 0:
            (l, a, b) = (-0.1, 0.45, 0.03);
          case 1:
            (l, a, b) = (0.14, 0.85, 0.25);
          default:
            (l, a, b) = (0.06, 0.2, 0.04);
        }
      default:
        break;
    }
    l = habit(l, _solid.loose, _sloppy.loose);
    a = habit(a, _solid.aggression, _sloppy.aggression);
    b = habit(b, _solid.bluff, _sloppy.bluff);
    if (bot.difficulty.exact) (l, a) = (ExtraPoker.loose, 0.75);
    loose = l + (bot.difficulty.exact ? 0 : mood * 0.12) + bot.difficulty.leak;
    aggression = ((a + mood * 0.25) * _bySize(bot.difficulty.initiative)).clamp(0.0, 1.0);
    bluff = b + mood * 0.12;
    sticky = habit(style.sticky, _solid.sticky, _sloppy.sticky);
    cbet = habit(style.cbet, _solid.cbet, _sloppy.cbet);
    barrel = habit(style.barrel, _solid.barrel, _sloppy.barrel);
    checkRaise = habit(style.checkRaise, _solid.checkRaise, _sloppy.checkRaise);
    slowplay = habit(style.slowplay, _solid.slowplay, _sloppy.slowplay);
    limps = habit(style.limps, _solid.limps, _sloppy.limps);
    suspicion = habit(style.suspicion, _solid.suspicion, _sloppy.suspicion);
    opponents = [
      for (var k = 0; k < h.players.length; k++)
        if (k != i && !h.players[k].folded) k,
    ];
    reading = _bySize(bot.difficulty.reading);
    adapt = style.adapt + (1 - style.adapt) * _bySize(bot.difficulty.exploits);
  }

  final PokerBot bot;
  final PokerHand h;
  final TableReads? reads;
  final List<int> seats;
  final int i;
  final LegalMoves legal;
  final double roll;
  late final HandPlayer me;
  late final double tilt, loose, aggression, bluff, reading, adapt;
  late final double sticky, cbet, barrel, checkRaise, slowplay, limps, suspicion;

  /// One of the style's habits ([own]) as this bot's level plays it: Hard
  /// bots lean towards what a [solid] player does, Easy ones towards a
  /// [sloppy] beginner.
  double habit(double own, double solid, double sloppy) =>
      own +
      (solid - own) * _bySize(bot.difficulty.discipline) +
      (sloppy - own) * _bySize(bot.difficulty.sloppiness);

  /// A level's (heads-up, full table) setting for this table.
  double _bySize((double, double) v) => v.$1 + (v.$2 - v.$1) * ((h.players.length - 2) / 4).clamp(0.0, 1.0);
  late final List<int> opponents;

  /// Set by the decision for [tempo]: how good it felt about its hand
  /// (0 nothing .. 1 the nuts) and whether the move was a bluff.
  double strength = 0.5;
  bool bluffing = false;

  BotStyle get style => bot.style;
  Random get rng => bot.rng;
  int get bb => h.bigBlind;
  double get stackBB => (me.stack + me.bet) / bb;
  int get pot => h.pot;

  // --- Before the flop -------------------------------------------------------

  /// This hand among all you could be dealt: 0 the best .. 1 the worst.
  double handRank() => preflopRank(me.hole);

  /// What the hand amounts to now.
  Made read() => classify(me.hole, h.board);

  /// How many hands someone calls off [stack] big blinds with (the best
  /// share of them): heads-up about what's worth it, fewer with more
  /// people about, more or fewer by how they've been folding.
  double _callsOff(int k, double stack) {
    final r = reads?.players[seats[k]];
    final conf = r == null ? 0.0 : min(1.0, r.facedBets / 15) * 0.5;
    final folds = (1 - conf) + conf * (1 - (r?.foldToBetRate ?? 0.45)) / 0.55;
    final n = opponents.length;
    final usual = ExtraPoker.calls * pow(max(1.5, stack), -0.63) * (n == 1 ? 1 : (n == 2 ? 0.8 : 0.65));
    return (usual * folds).clamp(0.05, 1.0);
  }

  List<double> _best(double width) => [
    for (final rank in _comboRank) rank <= width ? 1.0 : exp(-(rank - width) / 0.03),
  ];

  /// The hand all in against what [callers] would have (the best share of
  /// hands each), and against those [ks] who've bet already.
  double _vsBest(List<double> callers, int sims) =>
      equityVsRanges(me.hole, h.board, [for (final w in callers) _best(w)], sims, rng);
  double _vsBets(List<int> ks, int sims) =>
      equityVsRanges(me.hole, h.board, [for (final k in ks) _range(k)], sims, rng);

  /// Shove, call or fold by what each wins on average, once stacks are
  /// short or someone's all in. Null: there's still a game to play.
  Move? _exactPreflop(double rank) {
    final mine = me.stack + me.bet;
    final live = [
      for (final k in opponents)
        if (h.players[k].stack > 0 || h.players[k].bet > 0) k,
    ];
    if (live.isEmpty) return null;
    final biggest = live.map((k) => h.players[k].stack + h.players[k].bet).reduce(max);
    final eff = min(mine, biggest) / bb;
    final off = legal.callAmount >= me.stack * 0.45 || live.every((k) => h.players[k].stack == 0);
    if (eff > ExtraPoker.short && !off) return null;
    double tax(num risk) => max(0, _icmTax(risk.round())) * ExtraPoker.tax;

    var best = 0.0;
    var move = legal.canCheck ? const Move.check() : const Move.fold();
    // (A free look at the flop is worth its share of the pot.)
    if (legal.canCheck) {
      strength = _equity(sims: 200);
      best = strength * pot * 0.85;
    } else {
      // The call, against those who've put money in willingly.
      final bettors = [
        for (final k in opponents)
          if (_preflopActs(k).isNotEmpty && h.players[k].bet > 0) k,
      ];
      if (bettors.isNotEmpty) {
        final eq = _vsBets(bettors, 400);
        strength = eq;
        final call = min(legal.callAmount, me.stack);
        final realize = off ? 1.0 : (_actsLast() ? 0.9 : 0.78);
        final ev = (eq * realize - tax(call)) * (pot + call) - call;
        if (ev > best) (best, move) = (ev, const Move.call());
      }
    }
    if (!legal.canRaise) return move;
    // All in: they fold, or the best of what they'd have calls.
    var folds = 1.0, called = 0.0;
    final callers = <double>[];
    for (final k in opponents) {
      final p = h.players[k];
      final stack = min(mine, p.stack + p.bet) / bb;
      final acted = _preflopActs(k).isNotEmpty;
      final had = acted ? _preflopWidth(k) : 1.0;
      final price = (min(mine, p.stack + p.bet) - p.bet) / max(1, pot + mine);
      var width = _callsOff(k, stack);
      // Already in for a good part: the rest is cheap.
      if (price < 0.3) width = max(width, 0.7);
      width = min(width, had);
      final c = p.stack == 0 ? 1.0 : (width / had).clamp(0.0, 1.0);
      folds *= 1 - c;
      called += c * (min(mine, p.stack + p.bet) - p.bet);
      callers.add(p.stack == 0 ? had : width);
    }
    if (callers.isNotEmpty) {
      // (Usually one of them: whoever's likeliest to.)
      final eq = _vsBest([callers.reduce(max)], 400);
      final some = 1 - folds;
      final cost = min(me.stack, biggest - me.bet);
      final won = pot + cost + (some <= 0 ? 0 : min(called / some, cost * 1.0));
      final ev = folds * pot + some * ((eq - tax(cost)) * won - cost);
      if (ev > best) {
        strength = max(strength == 0.5 ? 0 : strength, eq);
        (best, move) = (ev, _shove(bluffed: eq < 0.4));
      }
    }
    return move;
  }

  Move preflop() {
    final rank = handRank();
    if (bot.difficulty.exact && h.toPlay == 0) {
      if (_exactPreflop(rank) case final move?) return move;
    }
    strength = 1 - rank;
    final n = h.players.length;
    final behind = _playersBehind();
    final facingRaise = h.currentBet > bb;
    final flat = n == 2 ? 0.62 : 0.3;
    final open =
        (flat + (_openWidth(behind, n) - flat) * _bySize(bot.difficulty.position)) * (1 + loose * 2.5);

    // Short: push or fold (bullies and maniacs shove wider and earlier).
    final shortAt = style.bullying > 0.5 || style == BotStyle.maniac ? 14 : 10;
    if (stackBB <= shortAt) {
      if (!facingRaise) {
        final push = min(0.75, open * 1.7 + 0.05);
        if (rank <= push || (behind <= 2 && roll < bluff)) return _shove(bluffed: rank > push);
        return legal.canCheck ? const Move.check() : const Move.fold();
      }
      final eq = _equity(sims: 140);
      strength = eq;
      final price = legal.callAmount / (pot + legal.callAmount);
      return eq >= price + _icmTax(legal.callAmount) - loose * 0.15 ? _shove() : _foldOrCheck();
    }

    if (!facingRaise) {
      // Callers in front (the big blind isn't one; with no blinds, everyone
      // who paid to play is).
      final limpers =
          h.players.where((p) => p.bet == bb && p != me && !p.folded).length - (h.toPlay > 0 ? 0 : 1);
      // Steal from tight blinds in late position.
      // (No blinds: nothing in the middle to steal.)
      final steal = behind <= 2 && h.toPlay == 0 ? _foldiness(_blindSeats()) * 0.15 * adapt * reading : 0.0;
      if (rank <= open + steal) {
        if (legal.callAmount > 0 && roll < limps) return const Move.call();
        // No blinds: only the better hands raise; the rest stay in for the
        // price of playing.
        if (h.toPlay > 0 && rank > open * 0.3 && roll > aggression * 0.2) return const Move.call();
        final size = switch (style.sizing) {
          Sizing.wild => 2.0 + rng.nextDouble() * 3,
          Sizing.big => 3.5,
          Sizing.tiny => 2.0,
          Sizing.honest => 3.0,
          _ => 2.5,
        };
        return _raiseTo(((size + max(0, limpers)) * bb).round());
      }
      if (legal.canCheck) return const Move.check();
      // Limp along with something playable for a small price.
      if (legal.callAmount <= bb && rank <= open * 1.6 && roll < limps + loose) {
        return const Move.call();
      }
      // No blinds (the Kitchen Table): a few chips to see a flop, deep
      // stacks behind. Stay in with anything that can make a hand, more of
      // them the more people have already stayed (a bigger pot to win).
      if (h.toPlay > 0 && legal.callAmount <= h.toPlay) {
        final wide = (open * 2 + 0.1 + 0.06 * max(0, limpers) + loose * 0.5).clamp(0.0, 0.85);
        if (rank <= wide) return const Move.call();
      }
      if (behind <= 2 && roll < bluff * (h.toPlay > 0 ? 0.3 : 0.8)) {
        bluffing = true;
        return _raiseTo((2.5 * bb).round());
      }
      return const Move.fold();
    }

    // Facing a raise: what did the raiser open with?
    final raiser = _lastRaiser();
    final width = raiser == null ? 0.2 : _preflopWidth(raiser);
    final eq = _equity(sims: 160);
    strength = eq;
    final call = legal.callAmount;
    final price = call / (pot + call);
    final threeBetTo = h.currentBet * 3 + (pot - h.currentBet) ~/ 2;
    if (rank <= width * 0.3 && roll < aggression + 0.2) return _raiseTo(threeBetTo);
    if (rank > width * 0.3 &&
        rank <= width * 1.2 &&
        behind <= 3 &&
        roll < (bot.difficulty.exact ? ExtraPoker.three : bluff * 0.5)) {
      bluffing = true;
      return _raiseTo(threeBetTo);
    }
    // Equity on paper overstates a call: out of position, dominated, more
    // to pay later. Closing the action from the big blind is cheapest.
    final realize = i == h.bigBlindIndex ? 0.05 : (behind > 0 ? 0.16 : 0.11);
    final needed =
        price +
        realize +
        _icmTax(call) * (bot.difficulty.exact ? ExtraPoker.tax : 1) -
        loose * 0.15 -
        sticky * 0.08 -
        _suspicion(raiser) * 0.05;
    if (eq >= needed) return const Move.call();
    return const Move.fold();
  }

  // --- After the flop --------------------------------------------------------

  Move postflop() {
    final read = this.read();
    final eq =
        (_equity(sims: bot.difficulty.simulations) +
                (rng.nextDouble() * 2 - 1) * _bySize(bot.difficulty.misread))
            .clamp(0.0, 1.0);
    strength = eq;
    final multi = opponents.length;
    final foldEq = _foldiness(opponents.map((k) => seats[k]));
    final exploit = _bySize(bot.difficulty.exploits);
    // Against players who call too much, bet thinner for value.
    final valueEq = 0.52 + 0.07 * (multi - 1) - max(0.0, 0.45 - foldEq) * exploit;
    final last = _actsLast();
    final mySeat = seats[i];
    final cbetSpot = h.street == Street.flop && reads?.preflopAggressor == mySeat;
    final barrelSpot = reads != null && reads!.aggressor == mySeat && _previous(reads!.aggressorStreet);
    final pressure = _pressure();
    final aggr = (aggression + pressure * 0.2).clamp(0.0, 1.0);
    // Bluff more from the button, and at players who fold; less at ones who
    // don't.
    final bluffy =
        (bluff + pressure * 0.15 + (last ? 0.06 * _bySize(bot.difficulty.position) : 0)) *
        (1 + (foldEq - 0.45) * 2 * exploit).clamp(0.3, 1.6);
    final checkedHere = me.lastAction?.label == ActionLabel.check;

    if (legal.canCheck) {
      if (bot.difficulty.plansBets) {
        // Bet when it wins more than checking: the pot when they fold, the
        // showdown against the hands that call. Checking keeps a share of
        // the pot (less out of position). Its style still shows: in its
        // sizes, and in a taste for bluffs or for checking.
        final keep = eq * pot * (last ? 0.95 : 0.8) + pot * (0.55 - aggression) * 0.15;
        var (best, bestSize, bestEq) = (keep, 0.0, eq);
        for (final size in _sizes(true).followedBy(_sizes(false)).toSet()) {
          final b = pot * size;
          final plan = _ifBet(size: size);
          if (!_sizes(plan.eq >= 0.45).contains(size)) continue;
          // Called before the river, a weak hand won't often get to see
          // its share: more bets are coming.
          final got = h.street == Street.river ? plan.eq : plan.eq * (0.7 + 0.3 * plan.eq);
          var ev = plan.folds * pot + (1 - plan.folds) * (got * (pot + 2 * b) - b);
          if (plan.eq < 0.4) ev += pot * (bluff - 0.1) * 0.6;
          if (ev > best) (best, bestSize, bestEq) = (ev, size, plan.eq);
        }
        if (bestSize > 0) {
          // A monster may still lay a trap, its style's way.
          if (h.street != Street.river &&
              read.index >= Made.strong.index &&
              roll < slowplay &&
              !bot.difficulty.exact) {
            return const Move.check();
          }
          bluffing = bestEq < 0.4;
          return _raiseTo(
            legal.isBet
                ? max(bb, (pot * bestSize).round())
                : h.currentBet + max(h.minRaise, (pot * bestSize).round()),
          );
        }
        return const Move.check();
      }
      if (eq >= valueEq + 0.12 && read.index >= Made.goodPair.index && !bot.difficulty.plansBets) {
        // A monster: sometimes trap (not on the river).
        if (h.street != Street.river && read.index >= Made.strong.index && roll < slowplay) {
          return const Move.check();
        }
        // Passive players check good hands, hoping someone else bets.
        if (rng.nextDouble() > _bySize(bot.difficulty.initiative) + 0.2) return const Move.check();
        return _bet(value: true);
      }
      if (cbetSpot && multi <= 2 && roll < cbet + (_dry() ? 0.1 : 0)) {
        bluffing = eq < 0.4;
        return _bet(value: !bluffing, small: true);
      }
      if (barrelSpot &&
          (eq >= valueEq || read == Made.draw) &&
          roll < barrel + (read == Made.draw ? 0.2 : 0)) {
        bluffing = eq < 0.4;
        return _bet(value: !bluffing);
      }
      if (barrelSpot && eq < 0.3 && multi <= 2 && roll < barrel * (0.5 + foldEq)) {
        bluffing = true;
        return _bet(value: false);
      }
      if (multi <= 2 && eq < 0.35 && roll < bluffy * (0.5 + foldEq)) {
        bluffing = true;
        return _bet(value: false);
      }
      if (read == Made.draw && h.street != Street.river && roll < aggr * 0.35) {
        bluffing = true;
        return _bet(value: false, small: true);
      }
      if (eq >= valueEq && roll < aggr && !bot.difficulty.plansBets) return _bet(value: true, small: true);
      return const Move.check();
    }

    // Facing a bet.
    final call = legal.callAmount;
    final price = call / (pot + call);
    final bettor = _lastRaiser();
    // Before the river there's more to pay later.
    var needed =
        price -
        _suspicion(bettor) * 0.15 -
        loose * 0.1 +
        _icmTax(call) +
        (h.street == Street.river ? 0 : 0.06);
    if (read == Made.draw && h.street != Street.river && me.stack > call * 3) {
      needed -= 0.06 + _bySize(bot.difficulty.chases);
    }
    // Out of position, a call is worth less (it plays the rest blind).
    if (!last && h.street != Street.river) needed += 0.03 * _bySize(bot.difficulty.position);
    if (bot.difficulty.plansBets) return _bestAnswer(eq, read, last);
    if (eq >= 0.7 || (read.index >= Made.strong.index && eq >= 0.6)) {
      // Strong: raise it up (a trapper sometimes just calls to spring it later).
      if (h.street != Street.river && roll < slowplay * 0.6) return const Move.call();
      // Against players who call too much, raise for value.
      final callers = max(0.0, 0.45 - foldEq) * 2 * exploit;
      if (roll < aggr + callers + (checkedHere ? checkRaise : 0)) return _raise(value: true);
      return const Move.call();
    }
    if (checkedHere && read == Made.draw && h.street != Street.river && roll < checkRaise * 0.6) {
      bluffing = true;
      return _raise(value: false);
    }
    if (multi == 1 && h.street != Street.river && eq < 0.3 && roll < bluffy * 0.25 * (0.5 + foldEq)) {
      bluffing = true;
      return _raise(value: false);
    }
    if (eq >= needed) return const Move.call();
    if (roll < sticky + bot.difficulty.leak * 2 && call <= me.stack * 0.3 && read.index >= Made.draw.index) {
      return const Move.call();
    }
    return const Move.fold();
  }

  /// Facing a bet, the move that wins most (Hard bots): a fold, a call
  /// (its share of the pot, less before the river, when more betting can
  /// push it out), or a raise (the pot when they fold, the showdown against
  /// the hands that call it).
  Move _bestAnswer(double eq, Made read, bool last) {
    final call = min(legal.callAmount, me.stack);
    final river = h.street == Street.river;
    final realize = river ? 1.0 : (last ? 0.92 : 0.82);
    final callEv =
        (eq * realize - _icmTax(call)) * (pot + call) - call + _suspicion(_lastRaiser()) * call * 0.3;
    var (best, move) = (max(0.0, callEv), callEv > 0 ? const Move.call() : const Move.fold());
    if (legal.canRaise) {
      final opp = h.players[_lastRaiser() ?? opponents.first];
      for (final f in bot.difficulty.exact ? const [0.5, 1.0, 1.8] : const [0.6, 1.0]) {
        final to = min(legal.maxRaiseTo, max(legal.minRaiseTo, h.currentBet * 2 + (pot * f * 0.6).round()));
        final mine = to - me.bet;
        final theirs = min(to, opp.bet + opp.stack) - opp.bet;
        final plan = _ifBet(size: (to - h.currentBet) / (pot + call));
        final got = river ? plan.eq : plan.eq * (0.7 + 0.3 * plan.eq);
        final ev = plan.folds * pot + (1 - plan.folds) * (got * (pot + mine + theirs) - mine);
        if (ev > best) {
          (best, move) = (ev, _raiseTo(to));
          bluffing = plan.eq < 0.4;
        }
      }
    }
    // A monster may just call to spring a trap later, its style's way.
    if (move.kind == MoveKind.raise &&
        !bluffing &&
        !river &&
        !bot.difficulty.exact &&
        roll < slowplay * 0.6) {
      return const Move.call();
    }
    if (move.kind != MoveKind.raise) bluffing = false;
    return move;
  }

  // --- Sizes -----------------------------------------------------------------

  /// The bet sizes (fractions of the pot) a Hard bot picks from, its
  /// style's way: for [value], or as a bluff.
  List<double> _sizes(bool value) => bot.difficulty.exact
      ? const [0.33, 0.55, 0.8, 1.2]
      : switch (style.sizing) {
          Sizing.honest => value ? const [0.7, 1.0, 1.4] : const [0.35, 0.5],
          Sizing.balanced => const [0.5, 0.75],
          Sizing.wild => const [0.5, 1.0, 1.5],
          Sizing.tiny => const [0.3, 0.45],
          Sizing.trappy => value ? const [0.35, 0.5] : const [0.7, 0.85],
          Sizing.big => const [0.9, 1.25],
        };

  Move _bet({required bool value, bool small = false}) {
    final f = _fraction(value: value, small: small);
    final size = max(bb, (pot * f).round());
    return _raiseTo(legal.isBet ? size : h.currentBet + max(h.minRaise, size));
  }

  Move _raise({required bool value}) {
    final f = _fraction(value: value, small: false);
    return _raiseTo(h.currentBet * 2 + (pot * f * 0.6).round());
  }

  /// The bet as a fraction of the pot, the style's way.
  double _fraction({required bool value, required bool small}) {
    double between(double a, double b) => a + rng.nextDouble() * (b - a);
    final f = switch (style.sizing) {
      Sizing.honest => value ? between(0.7, 1.0) : between(0.3, 0.5),
      Sizing.balanced => between(0.5, 0.75),
      Sizing.wild => between(0.5, 1.6),
      Sizing.tiny => between(0.2, 0.4),
      Sizing.trappy => value ? between(0.3, 0.5) : between(0.65, 0.85),
      Sizing.big => between(0.8, 1.25),
    };
    // Sloppy players bet small with their good hands and big with their
    // bluffs; good ones bet bigger into players who call too much.
    final sloppy = (1 - _bySize(bot.difficulty.initiative)) * 0.75;
    var g = value ? f * (1 - sloppy) : f * (1 + sloppy);
    if (value && _bySize(bot.difficulty.exploits) > 0) {
      g *=
          1 +
          max(0.0, 0.45 - _foldiness(opponents.map((k) => seats[k]))) * 2 * _bySize(bot.difficulty.exploits);
    }
    return small && style.sizing != Sizing.wild ? g * 0.65 : g;
  }

  Move _raiseTo(int target) {
    if (!legal.canRaise) return legal.canCheck ? const Move.check() : const Move.call();
    // Round to the small blind, like a person stacking chips.
    final unit = h.smallBlind;
    var to = ((target / unit).round() * unit).clamp(legal.minRaiseTo, legal.maxRaiseTo);
    // Most of the stack in means all of it.
    if (to - me.bet > me.stack * 0.6) to = legal.maxRaiseTo;
    return Move.raiseTo(to);
  }

  Move _shove({bool bluffed = false}) {
    bluffing = bluffed;
    return legal.canRaise ? Move.raiseTo(legal.maxRaiseTo) : const Move.call();
  }

  Move _foldOrCheck() => legal.canCheck ? const Move.check() : const Move.fold();

  // --- Boss quirks -----------------------------------------------------------

  /// [move] as the boss's habit would have it (each time with the quirk's
  /// strength: always at the bottom of the ladder, a tendency at the top).
  Move quirked(Move move) {
    final s = bot.quirkStrength;
    bool often([double f = 1]) => rng.nextDouble() < s * f;
    switch (bot.quirk) {
      case Quirk.callsRivers:
        if (move.kind != MoveKind.fold || legal.canCheck) return move;
        if (h.street == Street.river && often()) return const Move.call();
        final draw = h.board.isEmpty ? null : outs(me.hole, h.board);
        if (draw != null && draw.outs >= 8 && often()) return const Move.call();
      case Quirk.trapsNeverBluffs:
        if (bluffing && move.kind == MoveKind.raise && often()) {
          bluffing = false;
          return _foldOrCheck();
        }
        if (strength >= 0.8 && h.street != Street.river && move.kind == MoveKind.raise && often(0.75)) {
          return legal.canCheck ? const Move.check() : const Move.call();
        }
        // The trap springs on the river.
        if (strength >= 0.8 && h.street == Street.river && move.kind != MoveKind.raise && often()) {
          return legal.canCheck ? _bet(value: true) : _raise(value: true);
        }
      case Quirk.raisesEverything:
        if (move.kind == MoveKind.raise || !legal.canRaise || stackBB < 8) return move;
        // Not into a big raise with rubbish: chaos, not suicide.
        if (legal.callAmount > me.stack * 0.3 && strength < 0.5) return move;
        if (h.street == Street.preflop && often(0.85)) {
          bluffing = strength < 0.4;
          return _raiseTo(max(h.currentBet * 3, bb * 3));
        }
        if (h.street != Street.preflop && legal.canCheck && often(0.55)) {
          bluffing = strength < 0.4;
          return _bet(value: strength >= 0.6);
        }
      case Quirk.studiesYou:
        final you = seats.indexOf(bot.memorySeat);
        if (you < 0 || you == i || h.players[you].folded || reads == null) return move;
        final r = reads!.players[bot.memorySeat];
        // Folds to bets a lot: bet at them with anything.
        if (h.street != Street.preflop &&
            legal.canCheck &&
            move.kind == MoveKind.check &&
            r.facedBets >= 6 &&
            r.foldToBetRate > 0.55 &&
            often()) {
          bluffing = strength < 0.4;
          return _bet(value: strength >= 0.6, small: true);
        }
        // Never folds: don't bluff them, value-bet thinner instead.
        if (bluffing && move.kind == MoveKind.raise && r.facedBets >= 6 && r.foldToBetRate < 0.3 && often()) {
          bluffing = false;
          return _foldOrCheck();
        }
        // Bluffs a lot: catch them.
        if (move.kind == MoveKind.fold &&
            !legal.canCheck &&
            r.aggressiveShowdowns >= 3 &&
            r.bluffRate > 0.4 &&
            strength > 0.3 &&
            often()) {
          return const Move.call();
        }
      case Quirk.foldsToBigBets:
        if (h.street != Street.river || legal.canCheck) return move;
        final size = legal.callAmount / max(1, pot - legal.callAmount);
        if (size >= 0.6 && strength < 0.85 && move.kind != MoveKind.fold && often()) {
          return const Move.fold();
        }
        if (size <= 0.4 && move.kind == MoveKind.fold && often()) return const Move.call();
      case Quirk.bluffsQuietPots:
        if (h.street != Street.river || !legal.canCheck || !legal.canRaise || !_quiet()) return move;
        if (strength < 0.45 && often()) {
          bluffing = true;
          return _raiseTo(h.currentBet + max(bb, (pot * 0.7).round()));
        }
        if (strength >= 0.45 && move.kind == MoveKind.raise && often()) return const Move.check();
      case Quirk.raisesLimpers:
        if (h.street != Street.preflop || h.currentBet > bb || !legal.canRaise || stackBB < 8) return move;
        final callers = [
          for (final k in opponents)
            if (_preflopActs(k).contains(ActionLabel.call)) k,
        ].length;
        if (callers > 0 && often()) {
          bluffing = strength < 0.4;
          return _raiseTo((3 + callers) * bb);
        }
      case Quirk.overAdjusts:
        final you = seats.indexOf(bot.memorySeat);
        if (you < 0 || you == i || h.players[you].folded || reads == null) return move;
        final (:bold, :folded) = _lately(bot.memorySeat);
        final yours = _lastRaiser() == you && !legal.canCheck && h.players[you].bet >= h.currentBet;
        if (folded >= 2 && bold == 0) {
          // "You've given up": bets at you with anything, and believes you
          // when you bet back.
          if (yours && h.currentBet > bb && move.kind != MoveKind.fold && strength < 0.8 && often()) {
            return const Move.fold();
          }
          if (h.street != Street.preflop && legal.canCheck && move.kind == MoveKind.check && often()) {
            bluffing = strength < 0.4;
            return _bet(value: strength >= 0.6, small: true);
          }
        } else if (bold >= 2) {
          // "You can't have it every time": calls you down.
          if (yours && move.kind == MoveKind.fold && strength > 0.15 && often()) return const Move.call();
        }
      case Quirk.noTells:
      case Quirk.overActs:
      case null:
        break;
    }
    return move;
  }

  /// Nobody bet the round before this one (five-card draw has only the one
  /// before the swap, always bet: there it's enough that nobody has yet).
  bool _quiet() {
    if (h.currentBet > 0) return false;
    final before = h.variant == PokerVariant.draw ? h.street : Street.values[h.street.index - 1];
    return !(reads?.actions ?? const <ActionRecord>[]).any(
      (a) =>
          a.street == before &&
          a.label != ActionLabel.check &&
          a.label != ActionLabel.fold &&
          a.label != ActionLabel.swap,
    );
  }

  /// Their last three hands: how many they bet or raised in, and how many
  /// they folded without.
  ({int bold, int folded}) _lately(int seat) {
    var bold = 0, folded = 0, n = 0;
    for (final r in (reads?.history ?? const <HandRecord>[]).reversed) {
      if (!r.holes.containsKey(seat)) continue;
      final theirs = [
        for (final a in r.actions)
          if (a.seat == seat) a.label,
      ];
      if (theirs.any((l) => l == ActionLabel.bet || l == ActionLabel.raise || l == ActionLabel.allIn)) {
        bold++;
      } else if (theirs.contains(ActionLabel.fold)) {
        folded++;
      }
      if (++n == 3) break;
    }
    return (bold: bold, folded: folded);
  }

  /// A very good hand it's putting chips in with: something to ponder over.
  bool proud(Move move) =>
      move.kind != MoveKind.fold &&
      move.kind != MoveKind.check &&
      strength >= (h.street == Street.preflop ? 0.94 : 0.75);

  // --- Thinking time ---------------------------------------------------------

  double tempo(Move move) {
    final easy = move.kind == MoveKind.check && strength < 0.5;
    final big = !legal.canCheck && legal.callAmount >= (me.stack + legal.callAmount) * 0.5;
    var t = switch (bot.difficulty.exact ? Tell.random : style.tell) {
      Tell.classic => bluffing ? 0.85 : (strength > 0.7 ? 0.12 : 0.45),
      Tell.steady => move.kind == MoveKind.fold ? 0.15 : 0.45,
      Tell.random => rng.nextDouble(),
      Tell.fast => 0.1 + rng.nextDouble() * 0.25,
      Tell.reverse => strength > 0.7 ? 0.9 : (bluffing ? 0.15 : 0.4),
    };
    // Tells aren't perfect: a quarter of the time, anything goes.
    if (rng.nextDouble() < 0.25) t = rng.nextDouble();
    if (easy) t *= 0.5;
    if (big) t = min(1.0, t + 0.25);
    return t;
  }

  // --- Reading the table -----------------------------------------------------

  /// Players still to act after this one before the flop.
  int _playersBehind() {
    final n = h.players.length;
    // No blinds: the action starts left of the button and ends on it.
    if (h.toPlay > 0) return n - 1 - (i - h.button - 1) % n;
    if (h.headsUp) return i == h.button ? 1 : 0;
    final o = (i - h.button - 1) % n; // 0 = SB, 1 = BB, 2 = first to act, ...
    if (o == 0) return 1;
    if (o == 1) return 0;
    return (n - 1 - o) + 2;
  }

  static double _openWidth(int behind, int n) {
    if (n == 2) return behind == 1 ? 0.75 : 0.5;
    return switch (behind) {
      0 => 0.5,
      1 => 0.36,
      2 => 0.38,
      3 => 0.25,
      4 => 0.18,
      5 => 0.14,
      _ => 0.12,
    };
  }

  /// Who a late open steals from: the blinds (with no blinds, the last to
  /// act, the button).
  Iterable<int> _blindSeats() =>
      h.toPlay > 0 ? [seats[h.button]] : [seats[h.smallBlindIndex], seats[h.bigBlindIndex]];

  int? _lastRaiser() {
    final r = reads;
    if (r != null && r.aggressor != null && r.aggressorStreet == h.street) {
      final k = seats.indexOf(r.aggressor!);
      if (k >= 0 && k != i) return k;
    }
    int? best;
    for (final k in opponents) {
      if (best == null || h.players[k].bet > h.players[best].bet) best = k;
    }
    return best;
  }

  /// How likely [who] (table seats) fold to a bet, from what's been seen.
  double _foldiness(Iterable<int> who) {
    final list = who.toList();
    if (list.isEmpty) return 0.45;
    var sum = 0.0;
    for (final s in list) {
      final r = reads?.players[s];
      final conf = r == null ? 0.0 : min(1.0, r.facedBets / 12) * adapt * reading;
      sum += 0.45 * (1 - conf) + (r?.foldToBetRate ?? 0.45) * conf;
    }
    return sum / list.length;
  }

  /// Extra reason to call [bettor] down: the style's suspicion, plus their
  /// bluffs seen at showdowns.
  double _suspicion(int? bettor) {
    var s = suspicion;
    if (bettor == null) return s;
    final r = reads?.players[seats[bettor]];
    if (r != null && r.aggressiveShowdowns > 0) {
      final conf = min(1.0, r.aggressiveShowdowns / 5) * adapt * reading;
      s += (r.bluffRate - 0.25) * conf;
    }
    return s;
  }

  /// Bullying: a short-stacked or timid opponent (heads up) invites
  /// pressure. 0 none .. 1 lots.
  double _pressure() {
    if (style.bullying == 0 || opponents.length != 1) return 0;
    final o = h.players[opponents.single];
    final short = (o.stack + o.bet) / bb < 15 ? 0.6 : 0.0;
    final timid = max(0.0, _foldiness([seats[opponents.single]]) - 0.45);
    return (short + timid) * style.bullying;
  }

  /// Tournament sense: calling off a lot with a stack to protect while
  /// someone shorter could go out first costs extra.
  double _icmTax(int call) {
    if (h.players.length < 3 || call < me.stack * 0.4) return 0;
    final shorter = h.players.any(
      (p) => p != me && p.stack + p.bet < (me.stack + me.bet) * 0.5 && p.stack > 0,
    );
    final bigStack = h.players.every((p) => p == me || p.stack + p.bet <= me.stack + me.bet);
    if (bigStack) return -0.02;
    return shorter ? 0.06 : 0.02;
  }

  /// Whether this bot acts last on this street (after the flop): on the
  /// button, or everyone left to its left has folded.
  bool _actsLast() {
    final n = h.players.length;
    int order(int k) => (k - h.button - 1) % n;
    return opponents.every((k) => h.players[k].stack == 0 || order(k) < order(i));
  }

  bool _previous(Street? s) => s != null && s.index == h.street.index - 1;

  /// A board with nothing much going on (no pairs, no flush or straight
  /// draws): good for a cheap c-bet.
  bool _dry() {
    final b = h.board;
    final suits = <Suit, int>{};
    for (final c in b) {
      suits[c.suit] = (suits[c.suit] ?? 0) + 1;
    }
    final ranks = b.map((c) => c.rank).toList()..sort();
    final paired = ranks.toSet().length < ranks.length;
    final connected = ranks.length >= 3 && ranks.last - ranks.first <= 4;
    return !paired && !connected && suits.values.every((v) => v < 2);
  }

  // --- Ranges and equity -----------------------------------------------------

  /// How wide [k]'s pre-flop range is (fraction of hands, best first).
  double _preflopWidth(int k) {
    final seat = seats[k];
    final r = reads?.players[seat];
    final n = h.players.length;
    // Hard bots know short tables play wider, and learn faster.
    final sharp = bot.difficulty.sharpReads;
    final conf = r == null ? 0.0 : min(1.0, r.hands / (sharp ? 15 : 25)) * adapt * reading;
    final vpip0 = sharp ? (n == 2 ? 0.75 : (n <= 4 ? 0.5 : 0.35)) : (n <= 3 ? 0.55 : 0.35);
    final pfr0 = sharp ? (n == 2 ? 0.5 : (n <= 4 ? 0.28 : 0.18)) : 0.18;
    final vpip = vpip0 * (1 - conf) + (r?.vpipRate ?? 0) * conf;
    final pfr = pfr0 * (1 - conf) + (r?.pfrRate ?? 0) * conf;
    final acts = _preflopActs(k);
    final raises = acts.where(
      (l) => l == ActionLabel.raise || l == ActionLabel.bet || l == ActionLabel.allIn,
    );
    // A short stack's shove is a wide range.
    final p = h.players[k];
    final shoveWidth = sharp && acts.contains(ActionLabel.allIn) && p.startStack <= bb * 15
        ? (n == 2 ? 0.55 : 0.3)
        : 0.0;
    if (raises.length >= 2 || (raises.isNotEmpty && _raisesBefore(k) > 0)) {
      return max(max(0.04, pfr * 0.35), shoveWidth * 0.6);
    }
    if (raises.isNotEmpty) return max(max(0.06, pfr), shoveWidth);
    if (acts.contains(ActionLabel.call)) return max(0.1, vpip);
    return 1.0;
  }

  List<ActionLabel> _preflopActs(int k) {
    final r = reads;
    if (r != null) {
      return [
        for (final a in r.actionsOf(seats[k]))
          if (a.street == Street.preflop) a.label,
      ];
    }
    final l = h.street == Street.preflop ? h.players[k].lastAction?.label : null;
    return l == null ? const [] : [l];
  }

  int _raisesBefore(int k) {
    final r = reads;
    if (r == null) return 0;
    var n = 0;
    for (final a in r.actions) {
      if (a.street != Street.preflop) break;
      if (a.seat == seats[k]) return n;
      if (a.label == ActionLabel.raise || a.label == ActionLabel.allIn) n++;
    }
    return n;
  }

  /// Weights over every two-card hand for opponent [k]: their pre-flop
  /// range, narrowed by how they've played since (bets keep strong hands,
  /// draws and their share of bluffs; calls drop the junk; checks drop
  /// some of the monsters). Null: any two cards.
  ///
  /// Hard bots read sharper: each action is judged on the board as it was
  /// then (a flop bet says what they had on the flop), raises apart from
  /// bets, all by how often players really take each line with each kind
  /// of hand ([_lines]).
  List<double>? _range(int k) {
    if (reading == 0) return null;
    final width = _preflopWidth(k);
    final seat = seats[k];
    final r = reads?.players[seat];
    final conf = r == null ? 0.0 : min(1.0, r.aggressiveShowdowns / 5) * adapt * reading;
    final bluffy = 0.25 * (1 - conf) + (r?.bluffRate ?? 0.25) * conf + suspicion * 0.5;
    // Their sizing tell, once seen: big bets mean strength (or don't).
    final tellConf = r == null ? 0.0 : min(1.0, r.bigBetsShown / 4) * adapt * reading;
    final bigHonest = r == null || r.bigBetsShown == 0 ? 0.5 : r.bigBetsStrong / r.bigBetsShown;
    final sharp = bot.difficulty.sharpReads;
    final acts = <({_Line line, bool big, int cards})>[];
    if (reads case final reads?) {
      // Who had bet on each street so far, to tell a raise from a bet.
      var street = Street.preflop;
      var top = 0;
      for (final a in reads.actions) {
        if (a.street != street) (street, top) = (a.street, 0);
        if (a.street == Street.preflop) continue;
        final line = switch (a.label) {
          ActionLabel.check => _Line.check,
          ActionLabel.call => _Line.call,
          ActionLabel.bet => _Line.bet,
          ActionLabel.raise => _Line.raise,
          ActionLabel.allIn => a.to <= top ? _Line.call : (top == 0 ? _Line.bet : _Line.raise),
          _ => null,
        };
        if (a.seat == seat && line != null) {
          acts.add((line: line, big: a.to > a.pot * 0.7, cards: a.street.index + 2));
        }
        top = max(top, a.to);
      }
    } else if (h.players[k].lastAction case final l? when h.street != Street.preflop) {
      final line = switch (l.label) {
        ActionLabel.check => _Line.check,
        ActionLabel.call => _Line.call,
        ActionLabel.bet || ActionLabel.raise || ActionLabel.allIn => _Line.bet,
        _ => null,
      };
      if (line != null) acts.add((line: line, big: l.amount > pot * 0.5, cards: h.board.length));
    }
    final made = h.board.isEmpty ? const <Made?>[] : _madeOn(h.board);
    final then = {
      for (final a in acts)
        if (sharp && a.cards < h.board.length) a.cards: _madeOn(h.board.sublist(0, a.cards)),
    };
    final out = List<double>.filled(_combos.length, 0);
    for (var c = 0; c < _combos.length; c++) {
      final rank = _comboRank[c];
      var w = rank <= width ? 1.0 : exp(-(rank - width) / 0.07);
      if (h.board.isNotEmpty) {
        for (final a in acts) {
          final m = ((then[a.cards] ?? made)[c]) ?? Made.air;
          final strong = m.index >= Made.strong.index;
          final aggressive = a.line == _Line.bet || a.line == _Line.raise;
          final likely = m == Made.air && aggressive
              ? bluffy * (a.line == _Line.raise && sharp ? 0.2 : 1)
              : (sharp ? _lines[a.line]![m.index] : _roughLines[a.line]![m.index]);
          w *=
              likely *
              (aggressive && a.big
                  ? (strong ? 1 + (bigHonest - 0.5) * tellConf : 1 - (bigHonest - 0.5) * tellConf)
                  : 1.0);
        }
      }
      out[c] = w;
    }
    // Normal bots blend in a little of "anything".
    if (reading < 1) {
      for (var c = 0; c < out.length; c++) {
        out[c] = out[c] * reading + (1 - reading) * 0.3;
      }
    }
    return out;
  }

  double _equity({required int sims}) {
    final ranges = _ranges = [for (final k in opponents) _range(k)];
    return equityVsRanges(me.hole, h.board, ranges, sims, rng);
  }

  /// The opponents' ranges from the last [_equity].
  List<List<double>?> _ranges = const [];

  /// What a bet would run into (Hard bots plan their bets): its equity
  /// against the hands that would call it, and how often everyone folds.
  /// Who calls what is judged by how players call in general, scaled by
  /// how often each opponent has been seen to fold to bets.
  ({double eq, double folds}) _ifBet({double size = 0.7, List<double> calls = _calls}) {
    final made = _madeOn(h.board);
    final dead = {...me.hole, ...h.board};
    final callers = <List<double>>[];
    var folds = 1.0;
    for (var j = 0; j < opponents.length; j++) {
      final w = j < _ranges.length ? _ranges[j] : null;
      final r = reads?.players[seats[opponents[j]]];
      final conf = r == null ? 0.0 : min(1.0, r.facedBets / 10) * adapt;
      // Bigger bets fold more hands.
      final scale = ((1 - conf) + conf * (r?.foldToBetRate ?? 0.38) / 0.38) * (0.6 + 0.6 * size);
      final out = List<double>.filled(_combos.length, 0);
      var all = 0.0, called = 0.0;
      for (var c = 0; c < _combos.length; c++) {
        final (a, b) = _combos[c];
        if (dead.contains(a) || dead.contains(b)) continue;
        final weight = w == null ? 1.0 : w[c];
        final m = made[c] ?? Made.air;
        final pCall = (1 - (1 - calls[m.index]) * scale).clamp(0.02, 1.0);
        out[c] = weight * pCall;
        all += weight;
        called += out[c];
      }
      folds *= all == 0 ? 0 : 0.9 * (1 - called / all);
      callers.add(out);
    }
    final eq = equityVsRanges(me.hole, h.board, callers, bot.difficulty.simulations ~/ 2, rng);
    return (eq: eq, folds: folds);
  }
}

/// A line someone took after the flop, for reading their hand.
enum _Line { check, bet, call, raise }

/// How likely each kind of hand ([Made] order: air, draw, weak pair, good
/// pair, strong, monster) takes each line, relative to the likeliest:
/// measured over bot Sit & Gos (Normal and Hard, heads-up and six-handed). Bets
/// and raises with air go by the player's bluffing instead.
const _lines = {
  _Line.check: [1.0, 0.8, 1.0, 0.42, 0.15, 0.14],
  _Line.bet: [0.26, 0.42, 0.25, 0.75, 1.0, 1.0],
  _Line.call: [0.34, 0.95, 0.8, 1.0, 0.8, 0.8],
  _Line.raise: [0.05, 0.17, 0.03, 0.12, 1.0, 1.0],
};

/// How often each kind of hand calls a bet (or raises), by [Made] order:
/// players in general, measured over bot Sit & Gos (a half-pot bet or so).
const _calls = [0.3, 0.88, 0.7, 0.9, 1.0, 1.0];

/// The rule of thumb Normal bots read by (raises like bets).
const _roughLines = {
  _Line.check: [1.0, 1.0, 1.0, 1.0, 0.7, 0.45],
  _Line.bet: [0.25, 0.6, 0.4, 0.7, 1.0, 1.0],
  _Line.call: [0.25, 1.0, 1.0, 1.0, 1.0, 0.5],
  _Line.raise: [0.25, 0.6, 0.4, 0.7, 1.0, 1.0],
};

/// Every two-card hand's [classify] on [board] (null where they share a
/// card), kept for the boards of the hand being played: each bot at the
/// table reads the same boards many times a hand.
List<Made?> _madeOn(List<PlayingCard> board) {
  final key = board.map((c) => '${c.rank}${c.suit.index}').join(',');
  if (_madeCache[key] case final hit?) return hit;
  final out = List<Made?>.filled(_combos.length, null);
  for (var c = 0; c < _combos.length; c++) {
    final (a, b) = _combos[c];
    if (board.contains(a) || board.contains(b)) continue;
    out[c] = classify([a, b], board);
  }
  if (_madeCache.length >= 6) _madeCache.clear();
  return _madeCache[key] = out;
}

final _madeCache = <String, List<Made?>>{};

// --- Hand strength helpers (also used by the app's stats) -------------------

/// What a hand amounts to on a board.
enum Made { air, draw, weakPair, goodPair, strong, monster }

/// [hole] on [board] (3-5 cards): a quick read of how good it is.
Made classify(List<PlayingCard> hole, List<PlayingCard> board) {
  final x = hole[0], y = hole[1];
  final v = quickScore(hole, board), kind = v >> 20;
  int rank(int shift) => ((v >> shift) & 15) + 2;
  bool holds(int r) => x.rank == r || y.rank == r;
  final pocket = x.rank == y.rank;
  switch (kind) {
    case 8 || 7 || 6:
      return Made.monster;
    case 5 || 4:
      // Only if a hole card is part of it.
      return evaluateHand([...hole, ...board]).cards.any(hole.contains) ? Made.monster : Made.weakPair;
    case 3:
      return holds(rank(13)) ? (pocket ? Made.monster : Made.strong) : Made.weakPair;
    case 2:
      final both = (holds(rank(8)) ? 1 : 0) + (holds(rank(4)) ? 1 : 0);
      return both == 2 ? Made.strong : (both == 1 ? Made.goodPair : Made.weakPair);
    case 1:
      final pr = rank(13);
      if (!holds(pr)) return _draw(hole, board) ? Made.draw : Made.air;
      var top = 0;
      for (final c in board) {
        top = max(top, c.rank);
      }
      if (pocket && pr > top) return Made.strong; // overpair
      if (pr == top) {
        return pocket || (x.rank != pr && x.rank >= 10) || (y.rank != pr && y.rank >= 10)
            ? Made.strong
            : Made.goodPair;
      }
      return _draw(hole, board) ? Made.draw : (pr >= _second(board) ? Made.goodPair : Made.weakPair);
    default:
      return _draw(hole, board) ? Made.draw : Made.air;
  }
}

int _second(List<PlayingCard> board) {
  final r = board.map((c) => c.rank).toSet().toList()..sort((a, b) => b.compareTo(a));
  return r.length > 1 ? r[1] : r.first;
}

/// A flush draw or an open-ended straight draw using a hole card (not on
/// the river).
bool _draw(List<PlayingCard> hole, List<PlayingCard> board) {
  if (board.length >= 5) return false;
  // Ranks as bits (the Ace low as well as high), and each suit's cards.
  var all = 0, mine = 0, suits = 0;
  for (final c in board) {
    all |= 1 << c.rank;
    suits += 1 << (c.suit.index * 4);
  }
  for (final c in hole) {
    mine |= 1 << c.rank;
    suits += 1 << (c.suit.index * 4);
  }
  all |= mine;
  for (final c in hole) {
    if ((suits >> (c.suit.index * 4)) & 15 == 4) return true;
  }
  if (all & (1 << 14) != 0) all |= 2;
  if (mine & (1 << 14) != 0) mine |= 2;
  for (var lo = 1; lo <= 10; lo++) {
    final run = 15 << lo;
    if (all & run == run && mine & run != 0) return true;
  }
  return false;
}

/// Cards still to come that would improve [hole] on [board] to a better
/// kind of hand using a hole card ("outs"), with the chance of hitting one
/// by the river. Null on the river or before the flop.
({int outs, double chance})? outs(List<PlayingCard> hole, List<PlayingCard> board) {
  if (board.length < 3 || board.length >= 5) return null;
  final now = evaluateHand([...hole, ...board]).category;
  final dead = {...hole, ...board};
  var n = 0;
  for (final c in PlayingCard.fullDeck) {
    if (dead.contains(c)) continue;
    final better = evaluateHand([...hole, ...board, c]).category;
    if (better.index <= now.index) continue;
    // Not if the board alone gets there (everyone has that).
    if (board.length == 4) {
      if (evaluateHand([...board, c]).category.index >= better.index) continue;
    } else if (better.index <= HandCategory.twoPair.index && board.any((b) => b.rank == c.rank)) {
      continue; // pairing the board helps everyone
    }
    // A pair of the board's low cards isn't worth counting.
    if (better == HandCategory.pair && c.rank < board.map((b) => b.rank).reduce(max)) continue;
    n++;
  }
  final unseen = 52 - dead.length;
  final chance = board.length == 3
      ? 1 - ((unseen - n) * (unseen - n - 1)) / (unseen * (unseen - 1))
      : n / unseen;
  return (outs: n, chance: chance);
}

// --- Pre-flop ranking --------------------------------------------------------

/// Every two-card hand.
final List<(PlayingCard, PlayingCard)> _combos = [
  for (var a = 0; a < 52; a++)
    for (var b = a + 1; b < 52; b++) (PlayingCard.fullDeck[a], PlayingCard.fullDeck[b]),
];

/// Each combo's place among all hands before the flop (0 best .. 1 worst).
final List<double> _comboRank = () {
  final scores = [for (final (a, b) in _combos) _chen(a, b)];
  final sorted = [...scores]..sort((x, y) => y.compareTo(x));
  final n = sorted.length;
  final firstAt = <double, int>{};
  for (var k = 0; k < n; k++) {
    firstAt.putIfAbsent(sorted[k], () => k);
  }
  final count = <double, int>{};
  for (final s in sorted) {
    count[s] = (count[s] ?? 0) + 1;
  }
  return [for (final s in scores) (firstAt[s]! + count[s]! / 2) / n];
}();

/// Where [hole] ranks among all starting hands: 0 = the best (Aces), 1 =
/// the worst (7-2 offsuit).
double preflopRank(List<PlayingCard> hole) => _comboRank[_comboIndex(hole[0], hole[1])];

int _comboIndex(PlayingCard x, PlayingCard y) {
  var a = PlayingCard.fullDeck.indexOf(x), b = PlayingCard.fullDeck.indexOf(y);
  if (a > b) (a, b) = (b, a);
  // Index of (a, b) in the triangle above.
  return a * 51 - a * (a - 1) ~/ 2 + (b - a - 1);
}

/// Bill Chen's quick score for a starting hand.
double _chen(PlayingCard x, PlayingCard y) {
  double value(int r) => switch (r) {
    14 => 10,
    13 => 8,
    12 => 7,
    11 => 6,
    _ => r / 2,
  };
  final hi = max(x.rank, y.rank), lo = min(x.rank, y.rank);
  if (hi == lo) return max(5, value(hi) * 2);
  var s = value(hi);
  if (x.suit == y.suit) s += 2;
  final gap = hi - lo - 1;
  s -= switch (gap) {
    0 => 0,
    1 => 1,
    2 => 2,
    3 => 4,
    _ => 5,
  };
  if (gap <= 1 && hi < 12) s += 1;
  return s.ceilToDouble();
}

// --- Equity ------------------------------------------------------------------

/// Chance [hole] wins against [opponents] random hands, given [board],
/// by dealing out [simulations] random finishes. Ties count as shared.
double equity(List<PlayingCard> hole, List<PlayingCard> board, int opponents, int simulations, Random rng) =>
    equityVsRanges(hole, board, List.filled(opponents, null), simulations, rng);

/// Like [equity], each opponent's hand drawn from their weighted range
/// (weights per two-card hand, as from the bot's reads; null = any two).
double equityVsRanges(
  List<PlayingCard> hole,
  List<PlayingCard> board,
  List<List<double>?> ranges,
  int simulations,
  Random rng,
) {
  if (ranges.isEmpty) return 1;
  final dead = {...hole, ...board};
  // Per opponent: the hands they could have, with running totals.
  final pools = <({List<int> combos, List<double> cum})?>[];
  for (final w in ranges) {
    if (w == null) {
      pools.add(null);
      continue;
    }
    final combos = <int>[], cum = <double>[];
    var total = 0.0;
    for (var c = 0; c < _combos.length; c++) {
      final (a, b) = _combos[c];
      if (w[c] <= 0 || dead.contains(a) || dead.contains(b)) continue;
      total += w[c];
      combos.add(c);
      cum.add(total);
    }
    pools.add(combos.isEmpty ? null : (combos: combos, cum: cum));
  }
  final deck = [
    for (final c in PlayingCard.fullDeck)
      if (!dead.contains(c)) c,
  ];
  var won = 0.0;
  for (var s = 0; s < simulations; s++) {
    final used = <PlayingCard>{};
    final hands = <List<PlayingCard>>[];
    for (final pool in pools) {
      List<PlayingCard>? got;
      if (pool != null) {
        for (var tries = 0; tries < 12 && got == null; tries++) {
          final x = rng.nextDouble() * pool.cum.last;
          var lo = 0, hi = pool.cum.length - 1;
          while (lo < hi) {
            final mid = (lo + hi) ~/ 2;
            if (pool.cum[mid] < x) {
              lo = mid + 1;
            } else {
              hi = mid;
            }
          }
          final (a, b) = _combos[pool.combos[lo]];
          if (!used.contains(a) && !used.contains(b)) got = [a, b];
        }
      }
      if (got == null) {
        final left = deck.where((c) => !used.contains(c)).toList();
        final a = left[rng.nextInt(left.length)];
        left.remove(a);
        got = [a, left[rng.nextInt(left.length)]];
      }
      used.addAll(got);
      hands.add(got);
    }
    final left = deck.where((c) => !used.contains(c)).toList();
    final need = 5 - board.length;
    for (var k = 0; k < need; k++) {
      final j = k + rng.nextInt(left.length - k);
      final t = left[k];
      left[k] = left[j];
      left[j] = t;
    }
    final full = [...board, ...left.take(need)];
    final mine = quickScore(hole, full);
    var ties = 0;
    var beaten = false;
    for (final o in hands) {
      final theirs = quickScore(o, full);
      if (theirs > mine) {
        beaten = true;
        break;
      }
      if (theirs == mine) ties++;
    }
    if (!beaten) won += 1 / (ties + 1);
  }
  return won / simulations;
}
