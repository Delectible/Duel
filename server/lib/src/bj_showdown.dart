import 'dart:math';

import 'package:duel_engine/blackjack/bj_bot.dart';
import 'package:duel_engine/blackjack/blackjack.dart';
import 'package:duel_engine/blackjack/showdown.dart';
import 'package:duel_engine/difficulty.dart';

import 'games.dart';
import 'store.dart';

/// Blackjack Showdown with the party: everyone starts with the same chips
/// and plays a set number of rounds against the dealer at one table; most
/// chips at the end takes the pot (a tie shares it).
///
/// The state is the shoe's seed (secret: the cards to come), each seat's
/// bot level (null for people), the rounds played (`log`: {bets, moves})
/// and, while betting, the bets in so far (`wants`, hidden until all are
/// in). Bets are made by any seat at any time (bots first; the clock runs
/// on the first person still to bet; run out and you bet the least);
/// then each seat plays its hands in turn (run out: you stand).
class BjShowdown extends OnlineGame {
  const BjShowdown();

  @override
  String get id => 'blackjack';
  @override
  int get minPlayers => 2;

  /// Five seats at the table.
  @override
  int get maxPlayers => 5;

  static const betTime = Duration(seconds: 20);
  static const playTime = Duration(seconds: 25);

  static List<Map<Object?, Object?>> _log(Doc state) => (state['log']! as List).cast<Map<Object?, Object?>>();

  static Map<String, Object?> _wants(Doc state) =>
      ((state['wants'] as Map?) ?? const {}).cast<String, Object?>();

  static List<int?> _bets(Map<Object?, Object?> r) => (r['bets']! as List).cast<int?>();

  static List<BjMove> _moves(Map<Object?, Object?> r) => [
    for (final m in (r['moves']! as List)) BjMove.values.byName((m as List)[1]! as String),
  ];

  /// The game after everything played so far.
  static Showdown replay(Doc state) {
    final g = Showdown(
      seed: state['seed']! as int,
      players: state['n']! as int,
      rounds: state['rounds']! as int,
      start: state['start'] as int? ?? showdownChips,
    );
    for (final r in _log(state)) {
      g.deal(_bets(r));
      for (final m in _moves(r)) {
        g.act(m);
      }
    }
    return g;
  }

  @override
  Doc start(int players, Random rng, {required int first, required Set<int> humans, Doc options = const {}}) {
    final rounds = options['rounds'];
    return {
      'seed': wideSeed(rng),
      'n': players,
      'rounds': showdownRoundChoices.contains(rounds) ? rounds : showdownDefaultRounds,
      'start': showdownChips,
      'humans': (humans.toList()..sort()),
      'levels': List<String?>.filled(players, null),
      'log': <Doc>[],
      'wants': <String, Object?>{},
    };
  }

  @override
  Doc withBots(Doc state, List<Object?> bots) => {
    ...state,
    'levels': [for (final b in bots) b is Map ? (b['difficulty'] as String? ?? 'normal') : null],
  };

  @override
  int? turn(Doc state) {
    final g = replay(state);
    if (g.isOver) return null;
    if (g.round != null) return g.turn;
    final wants = _wants(state);
    final levels = (state['levels']! as List).cast<String?>();
    final waiting = [
      for (final s in g.alive)
        if (!wants.containsKey('$s')) s,
    ];
    return waiting.where((s) => levels[s] != null).firstOrNull ?? waiting.first;
  }

  @override
  bool unversioned(Doc move) => move['k'] == 'bet';

  @override
  bool aside(Doc move) => move['k'] == 'bet';

  @override
  Duration? turnTime(Doc state) => replay(state).round != null ? playTime : betTime;

  @override
  Doc play(Doc state, int seat, Doc move) {
    final g = replay(state);
    if (g.isOver) throw const MoveError('The game is over');
    final log = [..._log(state)];
    if (move['k'] == 'bet') {
      if (g.round != null) throw const MoveError('Betting is closed: wait for the next round');
      if (!g.canBet(seat)) throw const MoveError("You're out of chips");
      final wants = _wants(state);
      if (wants.containsKey('$seat')) throw const MoveError('Your bet is in');
      final amount = move['amount'];
      if (amount is! int || amount < g.minBet(seat) || amount > g.maxBet(seat)) {
        throw MoveError('Bet ${g.minBet(seat)} to ${g.maxBet(seat)}');
      }
      final next = {...wants, '$seat': amount};
      if (g.alive.every((s) => next.containsKey('$s'))) {
        // Everyone's in: the cards go out.
        log.add({
          'bets': [for (var s = 0; s < g.players; s++) next['$s'] as int?],
          'moves': <Object?>[],
        });
        return {...state, 'log': log, 'wants': <String, Object?>{}};
      }
      return {...state, 'wants': next};
    }
    if (move['k'] != 'move') throw const MoveError('Bet or play');
    if (g.round == null || g.turn != seat) throw const MoveError('Not your turn');
    final m = BjMove.values.where((v) => v.name == move['m']).firstOrNull;
    if (m == null || !g.moves().contains(m)) throw const MoveError("You can't do that now");
    final last = log.removeLast();
    log.add({
      ...last.cast<String, Object?>(),
      'moves': [
        ...(last['moves']! as List),
        [seat, m.name],
      ],
    });
    return {...state, 'log': log};
  }

  @override
  Result? result(Doc state) {
    final g = replay(state);
    if (!g.isOver) return null;
    final w = g.winners;
    if (w.length == g.players) return const Result(draw: true);
    return Result(winner: w.first, winners: w.length > 1 ? w : null);
  }

  @override
  Doc autoMove(Doc state, int seat, Random rng) {
    final g = replay(state);
    return g.round == null ? {'k': 'bet', 'amount': g.minBet(seat)} : const {'k': 'move', 'm': 'stand'};
  }

  @override
  Doc botMove(Doc state, int seat, Doc bot, Random rng) {
    final g = replay(state);
    final b = BjBot(
      style: Showdown.styleFor(state['seed']! as int, seat),
      difficulty: Difficulty.parse(bot['difficulty']),
      rng: rng,
    );
    final r = g.round;
    if (r == null) return {'k': 'bet', 'amount': g.botBet(b, seat)};
    return {'k': 'move', 'm': b.decide(r.current, r.upCard, g.moves(), trueCount: g.shoe.trueCount).name};
  }

  /// The game goes on without them (the host picks a bot or the end).
  @override
  Doc? leave(Doc state, int seat) => state;

  @override
  bool isOut(Doc state, int seat) => replay(state).chips[seat] <= 0;

  /// Everything played so far, cards and all (the dealer's hole card hidden
  /// until it turns), the chips, and who has bet this round (not what).
  @override
  Doc public(Doc state) {
    final g = replay(state);
    final log = _log(state);
    Doc round(Map<Object?, Object?> r, BjRound played, bool fresh) {
      final cards = Showdown.cardsOf(played);
      // The hole card is the dealer's second: after every seat's two.
      final hole = 2 * played.inPlay.length + 1;
      return {
        'bets': r['bets'],
        'moves': r['moves'],
        'fresh': fresh,
        'hole': hole,
        'cards': [for (final (i, c) in cards.indexed) i == hole && !played.holeShown ? null : c.toString()],
      };
    }

    return {
      'n': g.players,
      'order': [for (var i = 0; i < g.players; i++) i],
      'rounds': g.rounds,
      'start': g.start,
      'min': g.table.min,
      'max': g.table.max,
      'humans': state['humans'],
      'phase': g.isOver ? 'over' : (g.round == null ? 'betting' : 'playing'),
      'chips': g.chips,
      'log': [for (final (i, r) in g.done.indexed) round(log[i], r, g.fresh[i])],
      'cur': g.round == null ? null : round(log.last, g.round!, g.fresh.last),
      'ready': [for (final k in _wants(state).keys) int.parse(k)]..sort(),
      'left': g.shoe.left,
    };
  }

  /// Your bet this round, so a phone that reloads still has it.
  @override
  Doc? private(Doc state, int seat) => {'bet': _wants(state)['$seat']};

  /// Phones play every card back: a beat each, and a pause for the hole
  /// card and the result at the end of a round.
  @override
  Duration show(Doc before, Doc after) {
    int events(Showdown g) => [...g.done, ?g.round].fold(0, (n, r) => n + r.events.length);
    final a = replay(before), b = replay(after);
    final ms = (events(b) - events(a)) * 420 + (b.done.length - a.done.length) * 4500;
    return Duration(milliseconds: min(ms, 60000));
  }
}
