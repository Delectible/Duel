import 'dart:math';

import '../cards.dart';
import '../difficulty.dart';
import 'bj_bot.dart';
import 'bj_tables.dart';
import 'blackjack.dart';

/// Showdown's house rules: the usual (6 decks, dealer stands on soft 17,
/// blackjack pays 3 to 2, double after split), no insurance, no surrender.
const showdownRules = BjRules(insurance: false);

/// The table Showdown is played at: its bet limits.
const showdownTable = BjTable('showdown', 'Showdown', 10, 200, Difficulty.normal, showdownRules);

/// Everyone's chips at the start.
const showdownChips = 1000;

/// Rounds to play: the preview's choice.
const showdownRoundChoices = [5, 10, 15];
const showdownDefaultRounds = 10;

/// Blackjack Showdown, the party game: everyone starts with the same chips
/// and plays a set number of rounds against the dealer at one table; most
/// chips at the end wins. Bets go in together, then each seat plays in
/// turn. Out of chips: out (watching). Everyone else out: it ends early.
/// The whole game replays from the shoe's [seed] and what was played.
class Showdown {
  Showdown({
    required int seed,
    required this.players,
    this.rounds = showdownDefaultRounds,
    this.start = showdownChips,
    this.table = showdownTable,
  }) : shoe = Shoe(Random(seed), decks: table.onlineRules.decks),
       chips = List.filled(players, start);

  final Shoe shoe;
  final int players;
  final int rounds;
  final int start;
  final BjTable table;

  /// Each seat's chips before the current round's bets.
  final List<int> chips;

  /// Rounds played out.
  final List<BjRound> done = [];

  /// Whether a fresh shoe was shuffled before each round (played or on).
  final List<bool> fresh = [];

  /// The round being played (null while betting, or once it's over).
  BjRound? round;

  BjRules get rules => table.onlineRules;

  /// Seats with chips.
  List<int> get alive => [
    for (var s = 0; s < players; s++)
      if (chips[s] > 0) s,
  ];

  bool get isOver => round == null && (done.length >= rounds || alive.length <= 1);

  bool get betting => round == null && !isOver;

  /// The round on now (1-based; the last once it's over).
  int get roundNo => min(rounds, done.length + 1);

  bool canBet(int seat) => betting && chips[seat] > 0;

  /// The smallest and biggest bet [seat] can make (all in when short).
  int minBet(int seat) => min(table.min, chips[seat]);
  int maxBet(int seat) => min(table.max, chips[seat]);

  /// Bets down ([bets] per seat; null for seats out of chips), cards out.
  void deal(List<int?> bets) {
    if (!betting) throw StateError('Not betting now');
    for (var s = 0; s < players; s++) {
      final b = s < bets.length ? bets[s] : null;
      if (canBet(s) != (b != null)) throw ArgumentError('Seat $s: ${b == null ? 'no bet' : 'out of chips'}');
      if (b != null && (b < minBet(s) || b > maxBet(s))) throw ArgumentError('Seat $s bets $b');
    }
    final shuffled = shoe.due;
    if (shuffled) shoe.shuffle();
    fresh.add(shuffled);
    round = BjRound(
      shoe: shoe,
      bets: [for (var s = 0; s < players; s++) s < bets.length ? bets[s] : null],
      rules: rules,
    );
    _settled();
  }

  /// Whose turn it is in the round (null while betting or over).
  int? get turn => round?.turn?.$1;

  /// What [seat] can still put on the table this round (doubles, splits).
  int free(int seat) => chips[seat] - (round?.staked(seat) ?? 0);

  /// The moves open to whoever's turn it is.
  List<BjMove> moves() {
    final t = turn;
    return t == null ? const [] : round!.moves(balance: free(t));
  }

  void act(BjMove m) {
    if (!moves().contains(m)) throw StateError("Can't $m now");
    round!.act(m);
    _settled();
  }

  void _settled() {
    final r = round!;
    if (!r.settled) return;
    for (final s in r.inPlay) {
      chips[s] += r.net(s);
    }
    done.add(r);
    round = null;
  }

  /// The seats with the most chips (more than one: they share the win).
  List<int> get winners {
    final top = chips.reduce(max);
    return [
      for (var s = 0; s < players; s++)
        if (chips[s] == top) s,
    ];
  }

  /// A bot's bet: its own way, but racing: behind on the last round it goes
  /// for the most it can; well ahead near the end, the least.
  int botBet(BjBot bot, int seat) {
    final lo = minBet(seat), hi = maxBet(seat);
    final last = done.length == rounds - 1;
    final others = [
      for (var s = 0; s < players; s++)
        if (s != seat) chips[s],
    ];
    final best = others.isEmpty ? 0 : others.reduce(max);
    if (last && chips[seat] <= best) return hi;
    if (done.length >= rounds - 2 && chips[seat] - best > table.max * 2) return lo;
    final b = bot.bet(min: table.min, max: table.max, chips: chips[seat], trueCount: shoe.trueCount);
    return b.clamp(lo, hi);
  }

  /// A bot's style at [seat] (fixed for the game).
  static BjStyle styleFor(int seed, int seat) => BjStyle.values[(seed + seat) % BjStyle.values.length];

  /// The cards dealt in [r], in the order they came out of the shoe.
  static List<PlayingCard> cardsOf(BjRound r) => [
    for (final e in r.events)
      if (e is BjDealt) e.card,
  ];

  /// A round rebuilt from what a phone sees of it: the [cards] dealt so far
  /// in order (null for the dealer's hole card while it's down), the [bets]
  /// and the [moves] made.
  static BjRound rebuild({
    required List<int?> bets,
    required List<BjMove> moves,
    required List<PlayingCard?> cards,
    BjRules rules = showdownRules,
  }) {
    final r = BjRound(
      shoe: Shoe(
        Random(0),
        decks: rules.decks,
        stacked: [for (final c in cards) c ?? PlayingCard.parse('2c')],
      ),
      bets: bets,
      rules: rules,
    );
    for (final m in moves) {
      if (!r.playing) break;
      r.act(m);
    }
    return r;
  }
}
