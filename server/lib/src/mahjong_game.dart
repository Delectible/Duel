import 'dart:convert';
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:duel_engine/mahjong/mahjong_bot.dart';

import 'games.dart';
import 'store.dart';

/// American Mahjong with friends: two to four people, bots in the empty
/// seats ([fillTo]).
///
/// The game is the shared engine, replayed from its seed and moves. Where
/// everyone chooses at once (the Charleston, its vote, the courtesy pass,
/// calling a discard, going on to the next hand) the answers are kept in
/// `pend` and played together once everyone needed has given theirs; until
/// then nobody can see what the others chose. A discard only waits for the
/// seats with a call worth asking about ([worthAsking]); with none, play
/// goes straight on.
///
/// Phones read `log`, the table's own ([mjTell]: discards, calls, how
/// many tiles went round), and each person's own document has the tiles
/// they were dealt, passed and drew. Nobody is ever sent anyone else's.
///
/// Moves (`at`: how long the log was when they were made; a late or double
/// one is refused): `x` tiles to pass, `v` go on with the second
/// Charleston, `q` how many to swap across, `y` the tiles for that, `c` a
/// call (or none), `n` ready for the next hand; on your turn `d` discard,
/// `j` swap for a joker, `w` Mahjong. `pins`: the lines a player has
/// pinned, so they're asked about the tiles those want.
class MahjongOnline extends OnlineGame {
  const MahjongOnline();

  @override
  String get id => 'mahjong';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 4;
  @override
  int get fillTo => 4;

  /// To call a discard, and to look at the scores between hands.
  static const callTime = Duration(seconds: 15), scoresTime = Duration(seconds: 30);

  static final _engines = Expando<Mahjong>();

  static Mahjong replay(Doc state) {
    final kept = _engines[state];
    if (kept != null) return kept;
    final g = Mahjong(
      seed: state['seed']! as int,
      rules: MahjongRules(hands: state['hands']! as int),
      firstDealer: state['first']! as int,
    );
    for (final m in (state['moves']! as List).cast<String>()) {
      g.apply((jsonDecode(m) as Map).cast<String, Object?>());
    }
    return _engines[state] = g;
  }

  static List<String> _log(Doc state) => (state['log']! as List).cast<String>();
  static Map<Object?, Object?> _pend(Doc state) => state['pend']! as Map;

  @override
  Doc start(int players, Random rng, {required int first, required Set<int> humans, Doc options = const {}}) {
    final state = <String, Object?>{
      'seed': wideSeed(rng),
      'first': first,
      'hands': options['hands'] == 4 ? 4 : 1,
      'humans': (humans.toList()..sort()),
      'moves': <String>[],
      'log': <String>[],
      'gets': ['', '', '', ''],
      'gave': ['', '', '', ''],
      'pend': <String, Object?>{},
      'pins': <String, Object?>{},
      'ask': <int>[],
    };
    _tell(state, mjDealt(replay(state)));
    return state;
  }

  /// Notes what everyone's told in [state] (a new one, not yet shared).
  static void _tell(Doc state, MjTold told) {
    state['log'] = [..._log(state), told.entry];
    for (final (key, more) in [('gets', told.gets), ('gave', told.gave)]) {
      state[key] = [
        for (final (p, was) in (state[key]! as List).cast<String>().indexed)
          if (more[p] case final tiles?) '$was${was.isEmpty ? '' : ' '}${MjPhone.group(tiles)}' else was,
      ];
    }
  }

  static List<String> _pinsOf(Doc state, int seat) =>
      (((state['pins'] as Map?)?['$seat'] as List?) ?? const []).cast<String>();

  /// Whose answers the table needs now, in or not.
  static List<int> _needed(Doc state, Mahjong g) => switch (g.phase) {
    MjPhase.passing || MjPhase.voting || MjPhase.courtesy => const [0, 1, 2, 3],
    MjPhase.courtesyPass => [
      for (var p = 0; p < 4; p++)
        if (g.courtesyCount(p) > 0) p,
    ],
    MjPhase.claims => (state['ask']! as List).cast<int>(),
    MjPhase.handOver => (state['humans']! as List).cast<int>(),
    MjPhase.turn || MjPhase.over => const [],
  };

  static List<int> _waiting(Doc state, Mahjong g) => [
    for (final p in _needed(state, g))
      if (!_pend(state).containsKey('$p')) p,
  ];

  @override
  int? turn(Doc state) {
    final g = replay(state);
    if (g.isOver) return null;
    if (g.phase == MjPhase.turn) return g.turn;
    final humans = (state['humans']! as List).cast<int>();
    final waiting = _waiting(state, g);
    return waiting.where((p) => !humans.contains(p)).firstOrNull ?? waiting.first;
  }

  @override
  bool unversioned(Doc move) => true;

  /// Everyone choosing at once has the same time: one answer in doesn't
  /// give the rest more.
  @override
  bool sameWait(Doc before, Doc after) => _log(before).length == _log(after).length;

  @override
  Duration? turnTime(Doc state) => switch (replay(state).phase) {
    MjPhase.claims => callTime,
    MjPhase.handOver => scoresTime,
    _ => null,
  };

  /// [state] with engine move [m] played.
  static void _apply(Doc state, Mahjong g, Map<String, Object?> m) {
    final told = mjTell(g, m);
    state['moves'] = [...(state['moves']! as List).cast<String>(), jsonEncode(m)];
    state['pend'] = <String, Object?>{};
    _tell(state, told);
    state['ask'] = [
      if (g.phase == MjPhase.claims)
        for (var p = 0; p < 4; p++)
          if (p != g.discarder && worthAsking(g, p, pins: _pinsOf(state, p)).isNotEmpty) p,
    ];
  }

  /// Plays what everyone chose, once they all have.
  static void _settle(Doc state, Mahjong g) {
    while (g.phase != MjPhase.turn && g.phase != MjPhase.over && _waiting(state, g).isEmpty) {
      final pend = _pend(state);
      _apply(state, g, switch (g.phase) {
        MjPhase.passing || MjPhase.courtesyPass => {
          'k': g.phase == MjPhase.passing ? 'x' : 'y',
          't': [for (var p = 0; p < 4; p++) ((pend['$p'] as List?) ?? const []).cast<int>()],
        },
        MjPhase.voting => {
          'k': 'v',
          's': [for (var p = 0; p < 4; p++) pend['$p']],
        },
        MjPhase.courtesy => {
          'k': 'q',
          'n': [for (var p = 0; p < 4; p++) pend['$p']],
        },
        MjPhase.claims => {
          'k': 'c',
          'c': {
            for (final e in pend.entries)
              if (e.value != '') '${e.key}': e.value,
          },
        },
        _ => {'k': 'n'},
      });
    }
  }

  @override
  Doc play(Doc state, int seat, Doc move) {
    final g = replay(state);
    if (g.isOver) throw const MoveError('The game is over');
    final at = move['at'];
    if (at is int && at != _log(state).length) throw const MoveError('The table has moved on');
    final next = {...state};
    if (move['pins'] case final List<Object?> pins) {
      next['pins'] = {
        ...state['pins']! as Map,
        '$seat': [
          for (final id in pins.take(3))
            if (g.card.byId.containsKey(id)) '$id',
        ],
      };
    }
    // Played in the engine kept for [state]: it's [next]'s from here (and
    // nobody's, if this goes wrong).
    _engines[state] = null;
    try {
      if (move['auto'] == 'all') {
        // Out of time: whoever hasn't answered is answered for.
        final rng = Random((state['seed']! as int) % 0x3fffffff + _log(state).length);
        next['pend'] = {..._pend(state), for (final p in _waiting(state, g)) '$p': _choice(g, p, null, rng)};
      } else if (g.phase == MjPhase.turn) {
        if (g.turn != seat) throw const MoveError('Not your turn');
        _apply(next, g, _own(seat, move));
      } else {
        if (!_waiting(state, g).contains(seat)) throw const MoveError('Nothing to answer');
        next['pend'] = {..._pend(state), '$seat': _answer(g, seat, move)};
      }
      _settle(next, g);
    } on MoveError {
      rethrow;
    } on StateError catch (e) {
      throw MoveError(e.message);
    } on Object {
      throw const MoveError('Not a move');
    }
    _engines[next] = g;
    return next;
  }

  /// A move on [seat]'s own turn, with nothing in it but what's known.
  static Map<String, Object?> _own(int seat, Doc move) => switch (move['k']) {
    'd' => {'k': 'd', 'p': seat, 't': move['t']! as int},
    'j' => {'k': 'j', 'p': seat, 's': move['s']! as int, 'e': move['e']! as int, 'r': ?move['r'] as int?},
    'w' => {'k': 'w', 'p': seat},
    _ => throw const MoveError('Discard a tile first'),
  };

  /// What [seat] chose, checked, as `pend` keeps it.
  static Object _answer(Mahjong g, int seat, Doc move) {
    final kind = move['k'];
    final wants = switch (g.phase) {
      MjPhase.passing => 'x',
      MjPhase.voting => 'v',
      MjPhase.courtesy => 'q',
      MjPhase.courtesyPass => 'y',
      MjPhase.claims => 'c',
      _ => 'n',
    };
    if (kind != wants) throw const MoveError('The table has moved on');
    switch (kind) {
      case 'x' || 'y':
        final tiles = (move['t']! as List).cast<int>().toList();
        final most = kind == 'x' ? 3 : g.courtesyCount(seat);
        final least = kind == 'x' && g.blindAllowed ? 0 : most;
        if (tiles.length < least || tiles.length > most) throw MoveError('Pass $most tiles');
        if (tiles.any(isJoker)) throw const MoveError("Jokers can't be passed");
        final hand = [...g.concealed[seat]];
        if (!tiles.every(hand.remove)) throw const MoveError("You don't have that tile");
        return tiles;
      case 'v':
        return move['go'] == true ? 1 : 0;
      case 'q':
        return (move['n']! as int).clamp(0, 3);
      case 'c':
        final c = move['c'];
        if (c == null) return '';
        final call = MjCall.parse('$c');
        if (!g.claimOptions(seat).contains(call)) throw const MoveError("You can't call that");
        return call.code;
      default:
        return 1;
    }
  }

  /// What [seat] would choose now, played by [bot] (null: their time ran
  /// out, so nothing they might not have wanted).
  static Object _choice(Mahjong g, int seat, MahjongBot? bot, Random rng) {
    final b = bot ?? MahjongBot(difficulty: Difficulty.normal, rng: rng);
    return switch (g.phase) {
      MjPhase.passing => b.passTiles(g, seat),
      MjPhase.voting => bot != null && b.goOn(g, seat) ? 1 : 0,
      MjPhase.courtesy => bot == null ? 0 : b.courtesyWant(g, seat),
      MjPhase.courtesyPass => b.courtesyTiles(g, seat),
      MjPhase.claims => bot == null ? '' : b.claim(g, seat)?.code ?? '',
      _ => 1,
    };
  }

  @override
  Result? result(Doc state) {
    final g = replay(state);
    if (!g.isOver) return null;
    final top = g.leaders;
    if (top.length == 4) return const Result(draw: true);
    return Result(winner: top.first, winners: top.length > 1 ? top : null);
  }

  @override
  Doc botMove(Doc state, int seat, Doc bot, Random rng) {
    final g = replay(state);
    final b = MahjongBot(
      difficulty: Difficulty.values.asNameMap()[bot['difficulty']] ?? Difficulty.normal,
      rng: rng,
    );
    if (g.phase == MjPhase.turn) return b.turn(g, seat);
    final c = _choice(g, seat, b, rng);
    return switch (g.phase) {
      MjPhase.passing => {'k': 'x', 't': c},
      MjPhase.voting => {'k': 'v', 'go': c == 1},
      MjPhase.courtesy => {'k': 'q', 'n': c},
      MjPhase.courtesyPass => {'k': 'y', 't': c},
      MjPhase.claims => {'k': 'c', if (c != '') 'c': c},
      _ => {'k': 'n'},
    };
  }

  /// Out of time on your turn: Mahjong if you have it, else the tile you
  /// drew goes back out. Out of time when everyone's choosing: whoever is
  /// left is chosen for.
  @override
  Doc autoMove(Doc state, int seat, Random rng) {
    final g = replay(state);
    if (g.phase != MjPhase.turn) return {'auto': 'all'};
    if (g.canDeclare(seat)) return {'k': 'w', 'auto': true};
    final drawn = g.drawn;
    // (It may have gone for a joker since.)
    if (drawn != null && !isJoker(drawn) && g.concealed[seat].contains(drawn)) {
      return {'k': 'd', 't': drawn, 'auto': true};
    }
    // (No Mahjong and no swap left out: a bot's turn may be either.)
    final spare = MahjongBot(difficulty: Difficulty.normal, rng: rng).spare(g, seat);
    return {'k': 'd', 't': spare, 'auto': true};
  }

  @override
  Doc? leave(Doc state, int seat) => state;

  @override
  Doc public(Doc state) {
    final g = replay(state);
    return {
      'n': 4,
      'first': state['first'],
      'order': const [0, 1, 2, 3],
      'hands': state['hands'],
      'log': state['log'],
      // Whose choice is in, for the others to see who the table's waiting
      // for. (Not while a discard's on offer: who could call it is a secret.)
      if (g.phase != MjPhase.turn && g.phase != MjPhase.claims && g.phase != MjPhase.over)
        'waiting': _waiting(state, g),
    };
  }

  /// Your tiles, group by group as you were given them, those you passed,
  /// and what you've chosen while the others still are.
  @override
  Doc? private(Doc state, int seat) => {
    'gets': (state['gets']! as List)[seat],
    'gave': (state['gave']! as List)[seat],
    // The discard on offer, and it's yours to call or let go.
    if ((state['ask']! as List).contains(seat) && !_pend(state).containsKey('$seat'))
      'ask': _log(state).length,
    if (_pend(state)['$seat'] case final chose?) 'chose': {'at': _log(state).length, 'what': chose},
  };

  @override
  Duration show(Doc before, Doc after) {
    var ms = 0;
    // A new game: its deal.
    final seen = identical(before, after) && _log(after).length == 1 ? 0 : _log(before).length;
    for (final e in _log(after).skip(seen)) {
      ms += switch (e[0]) {
        'h' => 6500,
        'x' || 'y' => 1400,
        'v' || 'q' => 900,
        'd' => 1100,
        'c' => e.length > 1 ? 1000 : 500,
        'j' => 800,
        _ => 2500,
      };
    }
    return Duration(milliseconds: min(ms, 45000));
  }
}
