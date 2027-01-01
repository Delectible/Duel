import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/four_in_a_row/four_in_a_row.dart';

import 'bj_showdown.dart';
import 'card_games.dart';
import 'mahjong_game.dart';
import 'party_games.dart';
import 'poker_game.dart';
import 'store.dart';
import 'tourney_game.dart';

/// A shuffle's seed: 62 bits, too many deals to try them all against the
/// cards you were dealt (31 bits took minutes on one computer).
int wideSeed(Random rng) => (rng.nextInt(1 << 31) << 31) | rng.nextInt(1 << 31);

/// A move the rules don't allow (or that's not this player's turn).
class MoveError implements Exception {
  const MoveError(this.message);
  final String message;

  @override
  String toString() => 'MoveError: $message';
}

/// The result of a finished game: [winner] seat, or a [draw]. [winners]
/// is everyone who shares the win (Spades partners); else just [winner].
class Result {
  const Result({this.winner, this.draw = false, List<int>? winners}) : _winners = winners;
  final int? winner;
  final bool draw;
  final List<int>? _winners;

  List<int> get winners => _winners ?? [?winner];

  Doc toJson() => {'winner': winner, 'draw': draw, if (_winners != null) 'winners': _winners};
}

/// One game's rules as the referee sees them: state is plain JSON, rebuilt
/// into the shared engine to check each move. The full state stays on the
/// server; players see [public] (and their own [private] part).
abstract class OnlineGame {
  const OnlineGame();

  String get id;
  int get minPlayers;
  int get maxPlayers;

  /// Table sizes it can be played at, when not every one in range works
  /// (Spades: 2 or 4).
  Set<int>? get counts => null;

  /// Bots take the seats left empty up to this many (Mahjong always has
  /// four). Null: only who's in the party plays.
  int? get fillTo => null;

  /// A new game for [players] seats; [first] seat starts; [humans] are the
  /// seats people sit in (the rest are bots); [options] are the game's own
  /// (Spades: the target score).
  Doc start(int players, Random rng, {required int first, required Set<int> humans, Doc options = const {}});

  /// The bots' settings ({name, look, difficulty} per seat, null for
  /// people), for games that need them outside their turns (Bank!: bots
  /// bank after anyone's roll).
  Doc withBots(Doc state, List<Object?> bots) => state;

  /// Moves the game checks for itself, made by any seat at any time
  /// (Goofspiel's bids, banking in Bank!): no version check, so two people
  /// moving at once don't trip over each other.
  bool unversioned(Doc move) => false;

  /// Bots (and people who left) don't move at once but after this long,
  /// claimed by any phone like a timeout, so the others get a moment
  /// (Bank!: to bank between rolls). Null: they move straight away.
  Duration? get botWait => null;

  /// How long the player to move has now, when it isn't the referee's
  /// usual (BS: a few seconds to call). Never more than the usual.
  Duration? turnTime(Doc state) => null;

  /// Whose turn it is, or null when the game is over.
  int? turn(Doc state);

  /// Applies [move] for [seat]; throws [MoveError] if it isn't allowed.
  Doc play(Doc state, int seat, Doc move);

  /// A move made out of turn that doesn't touch whose turn it is (Hold'em:
  /// showing your cards after a hand): the clock keeps running.
  bool aside(Doc move) => false;

  /// [after] is still the same wait as [before] (Mahjong: everyone's
  /// choosing at once, and one more has): the clock everyone has goes on,
  /// whoever it's down to now.
  bool sameWait(Doc before, Doc after) => false;

  Result? result(Doc state);

  /// What to play for a player whose time ran out (or who left).
  Doc autoMove(Doc state, int seat, Random rng);

  /// A bot's move: [bot] is its {name, look, difficulty}.
  Doc botMove(Doc state, int seat, Doc bot, Random rng) => autoMove(state, seat, rng);

  /// What every player may see.
  Doc public(Doc state);

  /// What only [seat] may see (their cards), or null.
  Doc? private(Doc state, int seat) => null;

  /// [seat] left mid-game: the game without them, or null when it can't go
  /// on (two players: the other wins).
  Doc? leave(Doc state, int seat) => null;

  /// [seat] is out of the game for good (no chips, no dice left).
  bool isOut(Doc state, int seat) => false;

  /// [seat] is back (after [leave]).
  Doc rejoin(Doc state, int seat) => state;

  /// How long phones take to show what happened from [before] to [after]
  /// (bots' moves, a new deal): added to the next player's clock.
  Duration show(Doc before, Doc after) => Duration.zero;
}

/// A game that runs on a clock instead of turn by turn (the poker
/// tournament: many tables at once, each at its own pace). The referee
/// has no scheduler, so the game is brought up to the time on every call
/// ([atTime]): any phone asks once [dueAt] has passed (`claimTimeout`).
/// Moves are all unversioned (the game checks them itself), nobody waits
/// for the host when someone leaves (their seat sits out: [seatsOut]), and
/// the pot is shared out by place ([payouts]).
abstract class ClockedGame extends OnlineGame {
  const ClockedGame();

  /// The stake a host may set (one of the game's buy-ins; anything else
  /// is free).
  int stakeFor(int stake);

  /// The game with its people named (the match's [seats] uids, [names]
  /// and [avatars] by seat), started at [now].
  Doc seat(
    Doc state, {
    required List<String> seats,
    required List<String> names,
    required List<Doc?> avatars,
    required int now,
    required Random rng,
  });

  /// Brought up to [now] (null: nothing was due).
  Doc? atTime(Doc state, int now, Random rng);

  /// When it next needs a call (null: not until someone moves).
  int? dueAt(Doc state);

  /// [left] seats have left (and [away] ones are away, a phone gone quiet):
  /// their turns are played for them at once.
  Doc seatsOut(Doc state, {required Set<int> left, required Set<int> away});

  /// What each seat ([seats]: the match's) is paid from the pot of a
  /// finished (or ended) game, from its [public] state; [stake] each.
  Map<int, int> payouts(Doc public, int stake, List<String> seats);

  @override
  bool unversioned(Doc move) => true;

  @override
  int? turn(Doc state) => null;
}

/// Four in a Row: the state is just who started and the columns played.
class RowGame extends OnlineGame {
  const RowGame();

  @override
  String get id => 'connect4';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 2;

  static FourInARow _replay(Doc state) {
    final g = FourInARow(first: state['first']! as int);
    for (final m in (state['moves']! as List).cast<int>()) {
      g.drop(m);
    }
    return g;
  }

  @override
  Doc start(
    int players,
    Random rng, {
    required int first,
    required Set<int> humans,
    Doc options = const {},
  }) => {'first': first, 'moves': <int>[]};

  @override
  int? turn(Doc state) {
    final g = _replay(state);
    return g.isOver ? null : g.turn;
  }

  @override
  Doc play(Doc state, int seat, Doc move) {
    final g = _replay(state);
    if (g.isOver) throw const MoveError('The game is over');
    if (g.turn != seat) throw const MoveError('Not your turn');
    final col = move['column'];
    if (col is! int || !g.canDrop(col)) throw const MoveError('That column is full or not on the board');
    return {
      ...state,
      'moves': [...(state['moves']! as List).cast<int>(), col],
    };
  }

  @override
  Result? result(Doc state) {
    final g = _replay(state);
    if (!g.isOver) return null;
    return g.draw ? const Result(draw: true) : Result(winner: g.winner);
  }

  @override
  Doc autoMove(Doc state, int seat, Random rng) {
    // An Easy bot plays for you: legal, not clever.
    final g = _replay(state);
    final bot = RowBot(difficulty: Difficulty.easy, rng: rng, me: seat);
    return {'column': bot.decide(g)};
  }

  @override
  Doc public(Doc state) => state;
}

/// Every game that can be played online, by id.
const onlineGames = <String, OnlineGame>{
  'connect4': RowGame(),
  'holdem': PokerGame(),
  'crazy8': EightsGame(),
  'gofish': FishGame(),
  'spades': SpadesGame(),
  'hearts': HeartsGame(),
  'blitz': BlitzGame(),
  'gops': GopsGame(),
  'bank': BankOnline(),
  'liars': LiarsOnline(),
  'sunk': SunkOnline(),
  'bs': BsOnline(),
  'farkle': FarkleOnline(),
  'blackjack': BjShowdown(),
  'tourney': TourneyGame(),
  'mahjong': MahjongOnline(),
};
