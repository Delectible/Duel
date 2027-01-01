import 'dart:math';

import 'package:duel_engine/bank/bank.dart';
import 'package:duel_engine/bank/bank_bot.dart';
import 'package:duel_engine/bs/bs.dart';
import 'package:duel_engine/bs/bs_bot.dart';
import 'package:duel_engine/bs/bs_talk.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/farkle/farkle.dart';
import 'package:duel_engine/farkle/farkle_bot.dart';
import 'package:duel_engine/goofspiel/goofspiel.dart';
import 'package:duel_engine/goofspiel/gops_bot.dart';
import 'package:duel_engine/liars/liars.dart';
import 'package:duel_engine/liars/liars_bot.dart';
import 'package:duel_engine/sunk/sunk.dart';
import 'package:duel_engine/sunk/sunk_bot.dart';

import 'games.dart';
import 'store.dart';

Difficulty _level(Object? name) => Difficulty.parse(name);

Result _top(List<int> winners, int players) {
  if (winners.length == players) return const Result(draw: true);
  return Result(winner: winners.first, winners: winners.length > 1 ? winners : null);
}

/// Goofspiel: everyone bids at once, face down. The state is the seed (the
/// prizes' order, secret) and every bid in the order made; seats are the
/// engine's players. Bids are in by any seat at any time; the round's are
/// hidden until the last is in. Bots bid first ([turn] picks them), then
/// the clock runs on the first person still to bid.
class GopsGame extends OnlineGame {
  const GopsGame();

  @override
  String get id => 'gops';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 3;

  static List<int> prizeOrder(int seed) => [for (var v = 1; v <= 13; v++) v]..shuffle(Random(seed));

  static List<List<int>> _bids(Doc state) => [
    for (final b in (state['bids']! as List)) (b as List).cast<int>(),
  ];

  static Goofspiel replay(Doc state) {
    final g = Goofspiel(players: state['n']! as int, prizeOrder: prizeOrder(state['seed']! as int));
    for (final [p, v] in _bids(state)) {
      g.bid(p, v);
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
  }) => {'seed': wideSeed(rng), 'n': players, 'humans': (humans.toList()..sort()), 'bids': <List<int>>[]};

  @override
  int? turn(Doc state) {
    final g = replay(state);
    if (g.isOver) return null;
    final humans = (state['humans']! as List).cast<int>();
    final waiting = [
      for (var p = 0; p < g.players; p++)
        if (!g.hasBid(p)) p,
    ];
    return waiting.where((p) => !humans.contains(p)).firstOrNull ?? waiting.first;
  }

  @override
  bool unversioned(Doc move) => true;

  @override
  bool aside(Doc move) => true;

  @override
  Doc play(Doc state, int seat, Doc move) {
    final g = replay(state);
    if (g.isOver) throw const MoveError('The game is over');
    if (g.hasBid(seat)) throw const MoveError('You have bid already');
    final v = move['bid'];
    if (v is! int || !g.hands[seat].contains(v)) throw const MoveError("That card isn't in your hand");
    return {
      ...state,
      'bids': [
        ..._bids(state),
        [seat, v],
      ],
    };
  }

  @override
  Result? result(Doc state) {
    final g = replay(state);
    return g.isOver ? _top(g.winners, g.players) : null;
  }

  @override
  Doc botMove(Doc state, int seat, Doc bot, Random rng) => {
    'bid': GopsBot(me: seat, difficulty: _level(bot['difficulty']), rng: rng).decide(replay(state)),
  };

  @override
  Doc autoMove(Doc state, int seat, Random rng) => botMove(state, seat, const {'difficulty': 'easy'}, rng);

  @override
  Doc? leave(Doc state, int seat) => state;

  /// The prizes turned up so far, the finished rounds' bids, and who has
  /// bid this one (not what).
  @override
  Doc public(Doc state) {
    final n = state['n']! as int;
    final bids = _bids(state);
    final done = bids.length ~/ n;
    return {
      'n': n,
      'order': [for (var i = 0; i < n; i++) i],
      'humans': state['humans'],
      'prizes': prizeOrder(state['seed']! as int).take(min(13, done + 1)).toList(),
      'bids': bids.take(done * n).toList(),
      'ready': [for (final [p, _] in bids.skip(done * n)) p],
    };
  }

  /// Your bid this round, so a phone that reloads still shows it.
  @override
  Doc? private(Doc state, int seat) {
    final n = state['n']! as int;
    final bids = _bids(state);
    final mine = bids.skip(bids.length ~/ n * n).where((b) => b[0] == seat).firstOrNull;
    return {'bid': mine?[1]};
  }

  @override
  Duration show(Doc before, Doc after) {
    final n = after['n']! as int;
    final rounds = _bids(after).length ~/ n - _bids(before).length ~/ n;
    return Duration(milliseconds: rounds * 2600);
  }
}

/// Bank!: the roller rolls (dice from the server), anyone still in banks
/// at any time. The state is the seed (secret: the dice), each seat's bot
/// level (null for people) and the log: `{p, k: roll, a, b}` and
/// `{p, k: bank}`. Bots bank right after a roll; a bot's roll waits
/// [botWait] so people can bank between rolls. A bank names the roll it
/// was made on (`at`): one that crosses with the next roll is refused.
class BankOnline extends OnlineGame {
  const BankOnline();

  @override
  String get id => 'bank';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 6;

  @override
  Duration? get botWait => const Duration(milliseconds: 1200);

  static List<Map<Object?, Object?>> _moves(Doc state) =>
      (state['moves']! as List).cast<Map<Object?, Object?>>();

  /// The game after the log; [settle]: on to the next round if this one's
  /// done (as the server sees it; phones pause there first).
  static BankGame replay(Doc state, {bool settle = true}) {
    final g = BankGame(
      players: state['n']! as int,
      rounds: state['rounds']! as int,
      firstRoller: state['first']! as int,
    );
    for (final m in _moves(state)) {
      if (g.roundOver && !g.isOver) g.nextRound();
      if (m['k'] == 'roll') {
        g.roll(m['a']! as int, m['b']! as int);
      } else {
        g.bankFor(m['p']! as int);
      }
    }
    if (settle && g.roundOver && !g.isOver) g.nextRound();
    return g;
  }

  @override
  Doc start(
    int players,
    Random rng, {
    required int first,
    required Set<int> humans,
    Doc options = const {},
  }) => {
    'seed': wideSeed(rng),
    'n': players,
    'rounds': ((options['rounds'] as int?) ?? 10).clamp(1, 30),
    'first': first,
    'order': [for (var i = 0; i < players; i++) i],
    'levels': List<String?>.filled(players, null),
    'moves': <Doc>[],
  };

  @override
  Doc withBots(Doc state, List<Object?> bots) => {
    ...state,
    'levels': [for (final b in bots) b is Map ? (b['difficulty'] as String? ?? 'normal') : null],
  };

  @override
  int? turn(Doc state) {
    final g = replay(state);
    return g.isOver ? null : g.roller;
  }

  @override
  bool unversioned(Doc move) => move['k'] == 'bank';

  @override
  bool aside(Doc move) => move['k'] == 'bank';

  @override
  Doc play(Doc state, int seat, Doc move) {
    final g = replay(state);
    if (g.isOver) throw const MoveError('The game is over');
    final moves = [..._moves(state)];
    final seed = state['seed']! as int;
    if (move['k'] == 'bank') {
      if (!g.canBank(seat)) throw const MoveError("You can't bank now");
      if (move['at'] != g.rolls || move['round'] != g.round) {
        throw const MoveError('Too late: the dice rolled on');
      }
      moves.add({'p': seat, 'k': 'bank'});
      return {...state, 'moves': moves};
    }
    if (move['k'] != 'roll') throw const MoveError('Roll or bank');
    if (g.roller != seat) throw const MoveError('Not your roll');
    final dice = Random(seed ^ (moves.length * 7919 + 1));
    final a = 1 + dice.nextInt(6), b = 1 + dice.nextInt(6);
    g.roll(a, b);
    moves.add({'p': seat, 'k': 'roll', 'a': a, 'b': b});
    // The bots have their say.
    final levels = (state['levels']! as List).cast<String?>();
    // (Extra Hard waits to see who else banks: a second look for it.)
    for (var k = 0; k < g.players * 2 && !g.roundOver; k++) {
      final p = k % g.players, level = levels[p];
      if (level == null || !g.canBank(p)) continue;
      if (k >= g.players && _level(level) != Difficulty.extraHard) continue;
      final bot = BankBot(
        me: p,
        style: BankStyle.values[(seed + p) % 3],
        difficulty: _level(level),
        rng: Random(seed ^ (g.round * 977 + p * 31)),
      );
      if (bot.wantsToBank(g)) {
        g.bankFor(p);
        moves.add({'p': p, 'k': 'bank'});
      }
    }
    return {...state, 'moves': moves};
  }

  @override
  Result? result(Doc state) {
    final g = replay(state);
    return g.isOver ? _top(g.winners, g.players) : null;
  }

  @override
  Doc autoMove(Doc state, int seat, Random rng) => const {'k': 'roll'};

  @override
  Doc? leave(Doc state, int seat) => state;

  @override
  Doc public(Doc state) => {...state}..remove('seed');

  @override
  Duration show(Doc before, Doc after) {
    final a = _moves(before), b = _moves(after);
    final rolls = b.skip(a.length).where((m) => m['k'] == 'roll').length;
    final rounds = replay(after, settle: false).round - replay(before, settle: false).round;
    return Duration(milliseconds: rolls * 1500 + rounds * 2600);
  }
}

/// Liar's Dice: every cup is rolled by the referee (seed secret); each
/// player sees only their own (`hands`), and the cups come up in public
/// (`cups`, per finished round) once someone calls. The log is
/// `{p, kind: bid, count, face, tempo}` and `{p, kind: liar | spotOn}`.
class LiarsOnline extends OnlineGame {
  const LiarsOnline();

  @override
  String get id => 'liars';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 6;

  static List<Map<Object?, Object?>> _moves(Doc state) =>
      (state['moves']! as List).cast<Map<Object?, Object?>>();

  static List<List<int>> _cups(LiarsGame g, int seed) => g.rollFor(Random(seed ^ ((g.round + 1) * 7919)));

  /// The game after the log, the next round rolled if one's due. [reads]
  /// collects how each player's bids held up when called.
  static LiarsGame replay(Doc state, {LiarsReads? reads}) {
    final seed = state['seed']! as int;
    final g = LiarsGame(
      players: state['n']! as int,
      rules: LiarsRules.fromJson(state['rules'] as Map?),
      first: state['first']! as int,
    );
    for (final m in _moves(state)) {
      if (g.needsRoll) g.roll(_cups(g, seed));
      final p = m['p']! as int;
      if (m['kind'] == 'bid') {
        g.raise(p, LiarsBid(m['count']! as int, m['face']! as int));
      } else {
        final r = g.challenge(p, LiarsCall.values.byName(m['kind']! as String));
        reads?.saw(r);
      }
    }
    if (g.needsRoll) g.roll(_cups(g, seed));
    return g;
  }

  @override
  Doc start(
    int players,
    Random rng, {
    required int first,
    required Set<int> humans,
    Doc options = const {},
  }) => {
    'seed': wideSeed(rng),
    'n': players,
    'first': first,
    'order': [for (var i = 0; i < players; i++) i],
    'rules': LiarsRules.fromJson((options['rules'] as Map?) ?? options).toJson(),
    'moves': <Doc>[],
  };

  @override
  int? turn(Doc state) {
    final g = replay(state);
    return g.isOver ? null : g.turn;
  }

  @override
  Doc play(Doc state, int seat, Doc move) {
    final g = replay(state);
    if (g.isOver) throw const MoveError('The game is over');
    if (g.turn != seat) throw const MoveError('Not your turn');
    final kind = move['kind'];
    final Doc clean;
    if (kind == 'bid') {
      final count = move['count'], face = move['face'];
      if (count is! int || face is! int || !g.beats(LiarsBid(count, face))) {
        throw const MoveError("That bid doesn't beat the last one");
      }
      clean = {'p': seat, 'kind': 'bid', 'count': count, 'face': face, 'tempo': ?move['tempo']};
    } else if (kind == 'liar' || (kind == 'spotOn' && g.rules.spotOn)) {
      if (!g.canCall) throw const MoveError('Nothing to call yet');
      clean = {'p': seat, 'kind': kind, 'tempo': ?move['tempo']};
    } else {
      throw const MoveError('Bid, or call');
    }
    return {
      ...state,
      'moves': [..._moves(state), clean],
    };
  }

  @override
  Result? result(Doc state) {
    final g = replay(state);
    return g.isOver ? Result(winner: g.winner) : null;
  }

  @override
  Doc botMove(Doc state, int seat, Doc bot, Random rng) {
    final reads = LiarsReads(state['n']! as int);
    final g = replay(state, reads: reads);
    final seed = state['seed']! as int;
    return LiarsBot(
      me: seat,
      difficulty: _level(bot['difficulty']),
      style: LiarsStyle.values[(seed + seat) % 3],
      rng: rng,
      reads: reads,
    ).decide(g).toJson();
  }

  @override
  Doc autoMove(Doc state, int seat, Random rng) => botMove(state, seat, const {'difficulty': 'easy'}, rng);

  @override
  Doc? leave(Doc state, int seat) => state;

  @override
  bool isOut(Doc state, int seat) => !replay(state).isIn(seat);

  /// No dice but those already shown: each finished round's cups.
  @override
  Doc public(Doc state) {
    final g = replay(state);
    final cups = <List<List<int>>>[
      for (final e in g.events)
        if (e is LiarsCalled) e.reveal.dice,
    ];
    return {...state, 'cups': cups, 'round': g.round}..remove('seed');
  }

  /// Your cup this round.
  @override
  Doc? private(Doc state, int seat) {
    final g = replay(state);
    return {'round': g.round, 'dice': g.isOver ? <int>[] : g.dice[seat]};
  }

  /// Bots think (their tempo), calls take a while to show.
  @override
  Duration show(Doc before, Doc after) {
    final a = _moves(before), b = _moves(after);
    var ms = 0;
    for (final m in b.skip(a.length)) {
      ms += m['kind'] == 'bid' ? 1500 + (m['tempo'] as int? ?? 50) * 25 : 5000;
    }
    return Duration(milliseconds: min(60000, ms));
  }
}

/// Sunk: the sea is dealt from the secret seed. Phones never see what's
/// still in it, only the cards turned up so far (`taken`, in order, which
/// is all a phone's replay needs; the first is the drift, turned up before
/// anyone moves). Everything else is face up. The log is `{p, kind: dive |
/// surface | pick, drift, tempo}`. A game from the first rules (`rules`
/// missing: draw / aim / chart, a target score) can't be played on: it
/// ends as a draw, stakes back.
class SunkOnline extends OnlineGame {
  const SunkOnline();

  @override
  String get id => 'sunk';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 6;

  static List<Map<Object?, Object?>> _moves(Doc state) =>
      (state['moves']! as List).cast<Map<Object?, Object?>>();

  static bool _old(Doc state) => state['rules'] != sunkRules;

  static SunkGame replay(Doc state) {
    final seed = state['seed']! as int;
    var shuffles = 0;
    final g = SunkGame(
      players: state['n']! as int,
      sea: sunkDeck()..shuffle(Random(seed)),
      rounds: state['rounds'] as int? ?? sunkRounds,
      first: state['first']! as int,
    )..reshuffle = (cards) => cards.shuffle(Random(seed + (++shuffles) * 7919));
    if (_old(state)) return g;
    g.begin();
    for (final m in _moves(state)) {
      sunkPlay(g, SunkChoice.fromJson(m));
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
  }) => {
    'rules': sunkRules,
    'seed': wideSeed(rng),
    'n': players,
    'first': first,
    'rounds': ((options['rounds'] as int?) ?? sunkRounds).clamp(1, 12),
    'order': [for (var i = 0; i < players; i++) i],
    'levels': List<String?>.filled(players, null),
    'moves': <Doc>[],
  };

  @override
  Doc withBots(Doc state, List<Object?> bots) => {
    ...state,
    'levels': [for (final b in bots) b is Map ? (b['difficulty'] as String? ?? 'normal') : null],
  };

  @override
  int? turn(Doc state) {
    if (_old(state)) return null;
    final g = replay(state);
    return g.isOver ? null : g.turn;
  }

  @override
  Doc play(Doc state, int seat, Doc move) {
    if (_old(state)) throw const MoveError('This game of Sunk is from an older Duel');
    final g = replay(state);
    if (g.isOver) throw const MoveError('The game is over');
    if (g.turn != seat) throw const MoveError('Not your turn');
    final kind = move['kind'];
    final clean = <String, Object?>{'p': seat, 'kind': kind};
    try {
      switch (kind) {
        case 'dive':
        case 'surface':
          break;
        case 'pick':
          clean['drift'] = move['drift'] == true;
        default:
          throw const MoveError('Dive, surface or pick');
      }
      if (move['tempo'] is int) clean['tempo'] = move['tempo'];
      sunkPlay(g, SunkChoice.fromJson(clean));
    } on StateError catch (e) {
      throw MoveError(e.message);
    } on TypeError {
      throw const MoveError('Not a move');
    }
    return {
      ...state,
      'moves': [..._moves(state), clean],
    };
  }

  @override
  Result? result(Doc state) {
    if (_old(state)) return const Result(draw: true);
    final g = replay(state);
    return g.isOver ? _top(g.winners, g.players) : null;
  }

  @override
  Doc botMove(Doc state, int seat, Doc bot, Random rng) {
    final g = replay(state);
    final seed = state['seed']! as int;
    final b = SunkBot(
      me: seat,
      difficulty: _level(bot['difficulty']),
      style: SunkStyle.values[(seed + seat) % 3],
      rng: rng,
    );
    return {...b.decide(g).toJson(), 'tempo': (b.tempo(g) * 100).round()};
  }

  @override
  Doc autoMove(Doc state, int seat, Random rng) {
    // Out of time: keep the safer card, or surface (dive with an empty bag).
    final g = replay(state);
    if (g.offer != null) {
      int twins(SunkCard c) => c.isTreasure ? g.left[c.id] ?? 0 : -1;
      return {'kind': 'pick', 'drift': twins(g.drift!) <= twins(g.offer!)};
    }
    return {'kind': g.bags[seat].isEmpty || g.keeps(seat, g.drift) ? 'dive' : 'surface'};
  }

  @override
  Doc? leave(Doc state, int seat) => state;

  /// Everything but the seed: the cards turned up so far, in order.
  @override
  Doc public(Doc state) {
    final g = replay(state);
    return {
      ...state,
      'taken': [for (final c in g.taken) c?.id],
      'round': g.round,
    }..remove('seed');
  }

  @override
  Duration show(Doc before, Doc after) {
    final a = _moves(before), b = _moves(after);
    var ms = 0;
    for (final m in b.skip(a.length)) {
      ms += 1100 + (m['tempo'] as int? ?? 0) * 15;
    }
    return Duration(milliseconds: min(60000, ms));
  }
}

/// BS: the deck is shuffled from the secret seed and every hand stays on
/// its own phone (`hands`: what you were dealt, played and picked up). The
/// full log is `{p, kind: play, cards, tempo}` and `{p, kind: call | pass}`
/// (answers to the last play, any seat, any order, hidden until all are
/// in); the public log is `{p, kind: play, n}`, `{p, kind: feed}` (a Ghost
/// turn) and, once the answers are in, `{p, kind: resolve, callers, shown,
/// books}`. Bots answer first; the clock runs on the first person still to.
class BsOnline extends OnlineGame {
  const BsOnline();

  @override
  String get id => 'bs';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 6;

  static List<Map<Object?, Object?>> _moves(Doc state) =>
      (state['moves']! as List).cast<Map<Object?, Object?>>();

  static BsGame replay(Doc state) {
    final g = BsGame.deal(
      state['n']! as int,
      BsGame.shuffled(Random(state['seed']! as int)),
      first: state['first']! as int,
    );
    for (final m in _moves(state)) {
      _apply(g, m);
    }
    return g;
  }

  static void _apply(BsGame g, Map<Object?, Object?> m) {
    final p = m['p']! as int;
    switch (m['kind']) {
      case 'play':
        g.play(p, [for (final c in m['cards']! as List) PlayingCard.parse('$c')]);
      case 'call':
        g.answer(p, call: true);
      case 'pass':
        g.answer(p, call: false);
    }
  }

  @override
  Doc start(
    int players,
    Random rng, {
    required int first,
    required Set<int> humans,
    Doc options = const {},
  }) => {
    'seed': wideSeed(rng),
    'n': players,
    'first': first,
    'humans': (humans.toList()..sort()),
    'order': [for (var i = 0; i < players; i++) i],
    'moves': <Doc>[],
  };

  @override
  int? turn(Doc state) {
    final g = replay(state);
    if (g.isOver) return null;
    if (g.phase == BsPhase.play) return g.turn;
    final humans = (state['humans']! as List).cast<int>();
    final waiting = g.waitingOn;
    return waiting.where((p) => !humans.contains(p)).firstOrNull ?? waiting.first;
  }

  bool _answer(Doc move) => move['kind'] == 'call' || move['kind'] == 'pass';

  @override
  bool unversioned(Doc move) => _answer(move);

  @override
  bool aside(Doc move) => _answer(move);

  /// Answers get a short clock.
  @override
  Duration? turnTime(Doc state) => replay(state).phase == BsPhase.answer ? const Duration(seconds: 15) : null;

  @override
  Doc play(Doc state, int seat, Doc move) {
    final g = replay(state);
    if (g.isOver) throw const MoveError('The game is over');
    final kind = move['kind'];
    final clean = <String, Object?>{'p': seat, 'kind': kind};
    try {
      switch (kind) {
        case 'play':
          if (!g.canPlay(seat)) throw const MoveError('Not your turn');
          final cards = [for (final c in move['cards']! as List) PlayingCard.parse('$c')];
          clean['cards'] = [for (final c in cards) '$c'];
        case 'call':
        case 'pass':
          if (!g.canAnswer(seat)) throw const MoveError('Nothing to answer');
        default:
          throw const MoveError('Play, call or pass');
      }
      if (move['tempo'] is int) clean['tempo'] = move['tempo'];
      if (kind == 'play' && move['say'] is int) clean['say'] = move['say'];
      _apply(g, clean);
    } on StateError catch (e) {
      throw MoveError(e.message);
    } on MoveError {
      rethrow;
    } on Object {
      throw const MoveError('Not a move');
    }
    return {
      ...state,
      'moves': [..._moves(state), clean],
    };
  }

  @override
  Result? result(Doc state) {
    final g = replay(state);
    return g.isOver ? Result(winner: g.winner) : null;
  }

  @override
  Doc botMove(Doc state, int seat, Doc bot, Random rng) {
    final g = replay(state);
    final b = BsBot(
      me: seat,
      difficulty: _level(bot['difficulty']),
      style: BsStyle.values[((state['seed']! as int) + seat) % 3],
      rng: rng,
    );
    if (g.phase == BsPhase.play) {
      final ghost = g.ghostTurn;
      final cards = b.play(g);
      return {
        'kind': 'play',
        'cards': [for (final c in cards) '$c'],
        'tempo': (b.tempo * 100).round(),
        // What it says as they go down (it knows if it lied).
        if (!ghost)
          'say': bsClaimLine(b, lied: b.bluffed, last: cards.length == g.hands[seat].length, rng: rng),
      };
    }
    final yes = b.call(g);
    return {'kind': yes ? 'call' : 'pass', 'tempo': (b.tempo * 100).round()};
  }

  /// Out of time: an easy bot's play, or letting it go.
  @override
  Doc autoMove(Doc state, int seat, Random rng) {
    final g = replay(state);
    if (g.phase == BsPhase.answer) return const {'kind': 'pass'};
    return botMove(state, seat, const {'difficulty': 'easy'}, rng)..remove('tempo');
  }

  @override
  Doc? leave(Doc state, int seat) => state;

  /// What the table saw: how many cards each play was, Ghost turns, and
  /// each call's outcome with the cards it turned up; no hands, no seed.
  /// Once it's over, everyone's lies come out too.
  @override
  Doc public(Doc state) {
    final g = replay(state);
    final moves = _moves(state);
    final log = <Map<String, Object?>>[];
    final opening = <List<int>>[];
    var i = 0;
    Map<String, Object?>? lastResolve;
    for (final e in g.events) {
      switch (e) {
        case BsPlayed(:final play):
          while (i < moves.length && moves[i]['kind'] != 'play') {
            i++;
          }
          final tempo = i < moves.length ? moves[i]['tempo'] : null;
          final say = i < moves.length ? moves[i]['say'] : null;
          i++;
          log.add({'p': play.player, 'kind': 'play', 'n': play.count, 'tempo': ?tempo, 'say': ?say});
        case BsFed(:final player):
          while (i < moves.length && moves[i]['kind'] != 'play') {
            i++;
          }
          final tempo = i < moves.length ? moves[i]['tempo'] : null;
          i++;
          log.add({'p': player, 'kind': 'feed', 'tempo': ?tempo});
        case BsResolved(:final play, :final callers):
          lastResolve = {
            'p': play.player,
            'kind': 'resolve',
            'callers': callers,
            if (callers.isNotEmpty) 'shown': [for (final c in play.cards) '$c'],
            'books': <int>[],
          };
          log.add(lastResolve);
        case BsBooked(:final player, :final rank):
          if (lastResolve == null) {
            opening.add([player, rank]);
          } else {
            (lastResolve['books']! as List<int>).add(rank);
          }
        case BsWon():
      }
    }
    return {
      'n': g.players,
      'first': state['first'],
      'order': state['order'],
      'humans': state['humans'],
      'deal': bsHandSize(g.players),
      'ghost': g.ghost,
      'opening': opening,
      'moves': log,
      'answered': [...g.answers.keys]..sort(),
      if (g.isOver)
        'stats': {
          'liesTold': g.liesTold,
          'liesCaught': g.liesCaught,
          'goodCalls': g.goodCalls,
          'badCalls': g.badCalls,
          'biggestPickup': g.biggestPickup,
        },
    };
  }

  /// Your cards: what you were dealt, each play you made and each pile you
  /// picked up, so a phone replaying the table keeps your hand exactly.
  @override
  Doc? private(Doc state, int seat) {
    final deck = BsGame.shuffled(Random(state['seed']! as int));
    final size = bsHandSize(state['n']! as int);
    final g = replay(state);
    return {
      'dealt': [for (final c in deck.sublist(seat * size, (seat + 1) * size)) '$c'],
      'played': [
        for (final e in g.events)
          if (e is BsPlayed && e.play.player == seat)
            [for (final c in e.play.cards) '$c']
          else if (e is BsFed && e.player == seat)
            ['${e.card}'],
      ],
      'got': [
        for (final e in g.events)
          if (e is BsResolved && e.taker == seat)
            [
              for (final pl in e.taken)
                for (final c in pl.cards) '$c',
            ],
      ],
      'answer': g.answers[seat],
      // Which play that answer was to (plays so far).
      'at': g.plays,
    };
  }

  @override
  Duration show(Doc before, Doc after) {
    final a = (public(before)['moves']! as List).length;
    final log = (public(after)['moves']! as List).cast<Map<String, Object?>>();
    final humans = (after['humans']! as List).cast<int>();
    var ms = 0;
    for (final m in log.skip(a)) {
      final bot = !humans.contains(m['p']);
      ms += switch (m['kind']) {
        'play' => bot ? 1500 + (m['tempo'] as int? ?? 40) * 20 : 900,
        'feed' => 1400,
        _ => (m['callers'] as List).isEmpty ? 500 : 4800,
      };
    }
    return Duration(milliseconds: min(60000, ms));
  }
}

/// Farkle: the referee rolls (seed secret), so no phone can pick its dice.
/// The log is `{p, k: roll, dice}`, `{p, k: keep, i, tempo}`, `{p, k:
/// bank}` and `{p, k: pass}` (written by the referee right after a roll
/// that scores nothing). A person sends `{k: roll}`, `{k: keep, i, then:
/// roll | bank}` (one call for Keep & roll / Keep & bank) or `{k: bank}`.
class FarkleOnline extends OnlineGame {
  const FarkleOnline();

  @override
  String get id => 'farkle';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 6;

  static List<Map<Object?, Object?>> _moves(Doc state) =>
      (state['moves']! as List).cast<Map<Object?, Object?>>();

  static FarkleGame replay(Doc state) {
    final g = FarkleGame(
      players: state['n']! as int,
      target: state['target'] as int? ?? 10000,
      first: state['first']! as int,
    );
    for (final m in _moves(state)) {
      switch (m['k']) {
        case 'roll':
          g.roll((m['dice']! as List).cast<int>());
        case 'keep':
          g.keep((m['i']! as List).cast<int>());
        case 'bank':
          g.bank();
        case 'pass':
          g.pass();
      }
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
  }) => {
    'seed': wideSeed(rng),
    'n': players,
    'first': first,
    'target': ((options['target'] as int?) ?? 10000).clamp(1000, 20000),
    'order': [for (var i = 0; i < players; i++) i],
    'moves': <Doc>[],
  };

  @override
  int? turn(Doc state) {
    final g = replay(state);
    return g.isOver ? null : g.turn;
  }

  /// Rolls the dice left for [seat] (from the seed and how far the log
  /// is), and passes the turn on at once if nothing scores.
  static void _roll(FarkleGame g, List<Doc> moves, int seed, int seat) {
    final rng = Random(seed ^ (moves.length * 7919 + 1));
    final dice = g.rollFor(rng);
    g.roll(dice);
    moves.add({'p': seat, 'k': 'roll', 'dice': dice});
    if (g.farkled) {
      g.pass();
      moves.add({'p': seat, 'k': 'pass'});
    }
  }

  @override
  Doc play(Doc state, int seat, Doc move) {
    final g = replay(state);
    if (g.isOver) throw const MoveError('The game is over');
    if (g.turn != seat) throw const MoveError('Not your turn');
    final moves = <Doc>[for (final m in _moves(state)) m.cast<String, Object?>()];
    final seed = state['seed']! as int;
    switch (move['k']) {
      case 'roll':
        if (g.mustKeep) throw const MoveError('Keep some dice first');
        _roll(g, moves, seed, seat);
      case 'bank':
        if (!g.canBank) throw const MoveError("You can't bank now");
        g.bank();
        moves.add({'p': seat, 'k': 'bank'});
      case 'keep':
        if (!g.mustKeep) throw const MoveError('Nothing to keep');
        final raw = move['i'];
        if (raw is! List || raw.any((i) => i is! int)) throw const MoveError('Pick the dice to keep');
        final keep = {...raw.cast<int>()}.toList()..sort();
        if (g.keepScore(keep) == null) throw const MoveError('Every die you keep must score');
        g.keep(keep);
        moves.add({'p': seat, 'k': 'keep', 'i': keep, if (move['tempo'] is int) 'tempo': move['tempo']});
        if (move['then'] == 'bank') {
          if (!g.canBank) throw const MoveError("You can't bank yet");
          g.bank();
          moves.add({'p': seat, 'k': 'bank'});
        } else {
          _roll(g, moves, seed, seat);
        }
      default:
        throw const MoveError('Roll, keep or bank');
    }
    return {...state, 'moves': moves};
  }

  @override
  Result? result(Doc state) {
    final g = replay(state);
    return g.isOver ? _top(g.winners, g.players) : null;
  }

  @override
  Doc botMove(Doc state, int seat, Doc bot, Random rng) {
    final g = replay(state);
    if (!g.mustKeep) return const {'k': 'roll'};
    final seed = state['seed']! as int;
    final c = FarkleBot(
      me: seat,
      difficulty: _level(bot['difficulty']),
      style: FarkleStyle.values[(seed + seat) % 3],
      rng: rng,
    ).decide(g);
    final s = g.keepScore(c.keep) ?? 0;
    final bank = !c.rollOn && (g.scores[seat] > 0 || g.turnPoints + s >= g.entry);
    return {
      'k': 'keep',
      'i': c.keep,
      'then': bank ? 'bank' : 'roll',
      // How long it looks at the dice (more dice, longer; a close call too).
      'tempo': (20 + c.keep.length * 8 + rng.nextInt(30)).clamp(0, 100),
    };
  }

  /// Out of time (or left): roll, or keep the best and bank it.
  @override
  Doc autoMove(Doc state, int seat, Random rng) {
    final g = replay(state);
    if (!g.mustKeep) return {'k': g.canBank ? 'bank' : 'roll'};
    final (best, s) = farkleBestKeep(g.rolled);
    final bank = g.scores[seat] > 0 || g.turnPoints + s >= g.entry;
    return {'k': 'keep', 'i': best, 'then': bank ? 'bank' : 'roll'};
  }

  @override
  Doc? leave(Doc state, int seat) => state;

  /// Everything but the seed: every roll is public once it's made.
  @override
  Doc public(Doc state) => {...state}..remove('seed');

  /// Phones throw the dice, pick the keeps one by one, stamp a Farkle.
  @override
  Duration show(Doc before, Doc after) {
    final a = _moves(before), b = _moves(after);
    var ms = 0;
    for (final m in b.skip(a.length)) {
      ms += switch (m['k']) {
        'roll' => 1700,
        'keep' => 900 + (m['i']! as List).length * 260 + (m['tempo'] as int? ?? 0) * 10,
        'pass' => 2000,
        _ => 900,
      };
    }
    return Duration(milliseconds: min(60000, ms));
  }
}
