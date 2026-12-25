part of 'mahjong.dart';

/// A tile this phone can't see.
const mjHidden = -1;

/// What came of a move the referee played ([mjTell]): the entry everyone
/// reads, and what each seat alone may know.
class MjTold {
  const MjTold(this.entry, {this.gets = const {}, this.gave = const {}});

  /// The table's log: a letter, then seats and tiles.
  /// - `h34` a hand is dealt, the dice a 3 and a 4
  /// - `x3331` a pass went round: how many tiles each seat got
  /// - `v02` the vote: seats 0 and 2 stopped it (`v`: on it goes)
  /// - `q21` the courtesy pass: seats 0 and 2 swap two, 1 and 3 one
  /// - `y` the courtesy tiles went across
  /// - `d1.23` seat 1 discarded tile 23
  /// - `c` nobody took it (the next in turn draws, or the wall's out)
  /// - `c2.23.23.42` seat 2 took it for this group
  /// - `j1.3.0.5` seat 1 swapped tile 5 for the joker in seat 3's group 0
  /// - `w1.0.23.…` seat 1 made Mahjong on seat 0's (`-`: their own) tile
  ///   23; then their tiles
  final String entry;

  /// Tiles each seat was given that nobody else saw, and those they passed.
  final Map<int, List<int>> gets, gave;
}

/// The deal [g] stands at, as the table is told it (the first hand; later
/// ones come from [mjTell]).
MjTold mjDealt(Mahjong g) => MjTold(
  'h${g.dice[0]}${g.dice[1]}',
  gets: {
    for (var p = 0; p < 4; p++) p: [...g.concealed[p]],
  },
);

/// Plays [m] in [g] (the referee's) and says what to tell the table.
MjTold mjTell(Mahjong g, Map<String, Object?> m) {
  final kind = m['k'];
  final before = g.events.length;
  final swapped = kind == 'j'
      ? m['r'] as int? ??
            g.concealed[m['p']! as int].firstWhere(
              (t) => kindOf(t) == g.exposed[m['s']! as int][m['e']! as int].kind,
            )
      : null;
  final results = g.results.length;
  g.apply(m);
  String win() {
    final r = g.lastResult!;
    return 'w${r.winner}.${r.from ?? '-'}.${r.tile}.${r.concealed.join('.')}';
  }

  switch (kind) {
    case 'x' || 'y':
      return MjTold(
        kind == 'y' ? 'y' : 'x${[for (final got in g.lastGot) got.length].join()}',
        gets: {
          for (var p = 0; p < 4; p++) p: [...g.lastGot[p]],
        },
        gave: {for (final (p, l) in (m['t']! as List).indexed) p: (l as List).cast<int>()},
      );
    case 'v':
      return MjTold('v${g.events.whereType<Voted>().last.stoppedBy.join()}');
    case 'q':
      return MjTold('q${g.courtesy.join()}');
    case 'd':
      return MjTold('d${m['p']}.${m['t']}');
    case 'j':
      return MjTold('j${m['p']}.${m['s']}.${m['e']}.$swapped');
    case 'w':
      return MjTold(win());
    case 'n':
      return mjDealt(g);
    default:
      if (g.results.length > results && !g.lastResult!.wallGame) return MjTold(win());
      if (!g.events.skip(before).any((e) => e is Called)) {
        return MjTold(
          'c',
          gets: {
            if (g.drawn case final t?) g.turn: [t],
          },
        );
      }
      return MjTold('c${g.turn}.${g.exposed[g.turn].last.tiles.join('.')}');
  }
}

/// A phone's side of an online game: [game] is the table with this player
/// in seat 0 and everyone else's tiles hidden, kept up by the referee's
/// log ([hear]) and this player's own tiles ([gets], [gave]: a group for
/// every deal, pass and draw, in order).
class MjPhone {
  MjPhone({required this.me, required int first, MahjongRules rules = const MahjongRules(), MjCard? card})
    : game = Mahjong._phone(first: (first - me) % 4, rules: rules, card: card);

  /// This player's seat at the referee's table.
  final int me;
  final Mahjong game;

  /// This player's groups, as far as they've come.
  List<List<int>> gets = const [], gave = const [];
  var _got = 0, _given = 0;

  /// Log entries played here so far.
  var heard = 0;

  int _local(int seat) => (seat - me) % 4;

  /// Groups as the referee sends them: "1.2.3 - 4".
  static List<List<int>> groups(Object? raw) => [
    for (final g in '${raw ?? ''}'.split(' '))
      if (g.isNotEmpty) g == '-' ? <int>[] : [for (final t in g.split('.')) int.parse(t)],
  ];

  static String group(List<int> tiles) => tiles.isEmpty ? '-' : tiles.join('.');

  /// Whether the tiles [entry] gives this player have come.
  bool ready(String entry) {
    final passes = entry[0] == 'x' || entry[0] == 'y';
    final needs = switch (entry[0]) {
      'h' || 'x' || 'y' => true,
      'c' => entry.length == 1 && Mahjong.next(game.discarder) == 0 && game.wall.isNotEmpty,
      _ => false,
    };
    return (!needs || gets.length > _got) && (!passes || gave.length > _given);
  }

  /// [m] (a move of this player's own turn) as the table will hear it.
  String entryFor(Map<String, Object?> m) {
    final g = game;
    switch (m['k']) {
      case 'd':
        return 'd$me.${m['t']}';
      case 'j':
        final s = m['s']! as int, e = m['e']! as int;
        final real = m['r'] ?? g.concealed[0].firstWhere((t) => kindOf(t) == g.exposed[s][e].kind);
        return 'j$me.${(s + me) % 4}.$e.$real';
      default:
        final from = g._calledFrom;
        return 'w$me.${from == null ? '-' : (from + me) % 4}.${g.drawn ?? g.concealed[0].last}.'
            '${g.concealed[0].join('.')}';
    }
  }

  void _take(int p, List<int> tiles) {
    final hand = game.concealed[p];
    for (final t in tiles) {
      if (!hand.remove(t)) hand.remove(mjHidden);
    }
  }

  static List<int> _hidden(int n) => List.filled(n, mjHidden, growable: true);

  /// Plays the log's next [entry].
  void hear(String entry) {
    final g = game;
    final body = entry.substring(1);
    final parts = body.split('.');
    switch (entry[0]) {
      case 'h':
        _deal(body);
      case 'x':
        final got = [for (var p = 0; p < 4; p++) int.parse(body[(p + me) % 4])];
        final no = g.passNo;
        _pass(got);
        g.events.add(Passed(no, got));
        g.passNo++;
        if (g.passNo == 3) {
          g.charleston == Charleston.quick ? g._startPlay() : g.phase = MjPhase.voting;
        } else if (g.passNo == 6) {
          g.phase = MjPhase.courtesy;
        }
      case 'v':
        final stopped = [
          for (final c in body.split(''))
            if (c.isNotEmpty) _local(int.parse(c)),
        ];
        g._vote([for (var p = 0; p < 4; p++) !stopped.contains(p)]);
      case 'q':
        final pair = [int.parse(body[0]), int.parse(body[1])];
        final n = [for (var p = 0; p < 4; p++) pair[(p + me) % 2]];
        g._courtesyWants(n);
      case 'y':
        final got = [for (var p = 0; p < 4; p++) g.courtesyCount(p)];
        _pass(got);
        g.events.add(Passed(6, got));
        g._startPlay();
      case 'd':
        final p = _local(int.parse(parts[0])), t = int.parse(parts[1]);
        if (p != 0) {
          _take(p, [t]);
          g.concealed[p].add(t);
        }
        g._discard(p, t);
      case 'c':
        body.isEmpty
            ? _nobody()
            : _called(_local(int.parse(parts[0])), [for (final t in parts.skip(1)) int.parse(t)]);
      case 'j':
        final [p, s, e, real] = [for (final x in parts) int.parse(x)];
        final exposure = g.exposed[_local(s)][e];
        if (p == me) {
          g.concealed[0]
            ..remove(real)
            ..add(mjJokerTile);
        }
        exposure.tiles[exposure.tiles.indexOf(mjJokerTile)] = real;
        g._calledFrom = null;
        g.events.add(Exchanged(_local(p), _local(s), exposure.kind));
      case 'w':
        final p = _local(int.parse(parts[0]));
        final from = parts[1] == '-' ? null : _local(int.parse(parts[1]));
        if (g.phase == MjPhase.claims) {
          g.discards.removeLast();
          g.discardedBy.removeLast();
        }
        g.concealed[p]
          ..clear()
          ..addAll([for (final t in parts.skip(3)) int.parse(t)]);
        g._win(p, from, int.parse(parts[2]));
      default:
        throw ArgumentError('Unknown entry $entry');
    }
    g.moves.add({'e': entry});
    heard++;
  }

  void _deal(String dice) {
    final g = game;
    g.hand++;
    g
      ..dealer = (g.firstDealer + g.hand) % 4
      ..dice = [int.parse(dice[0]), int.parse(dice[1])]
      ..discard = null
      ..drawn = null
      .._calledFrom = null
      ..passNo = 0
      ..courtesy = const [0, 0]
      ..turn = (g.firstDealer + g.hand) % 4
      ..phase = g.charleston == Charleston.none ? MjPhase.turn : MjPhase.passing;
    g.discards.clear();
    g.discardedBy.clear();
    for (var p = 0; p < 4; p++) {
      g.exposed[p].clear();
      g.lastGot[p].clear();
      g.concealed[p]
        ..clear()
        ..addAll(p == 0 ? gets[_got++] : _hidden(p == g.dealer ? 14 : 13));
    }
    g.wall
      ..clear()
      ..addAll(_hidden(mjSetSize - 53));
    g.events.add(HandDealt(g.dealer, g.hand));
  }

  /// Everyone passed tiles on and got [got] each: as many as they gave.
  void _pass(List<int> got) {
    final g = game;
    _take(0, gave[_given++]);
    // (On a blind pass what you give and get can differ: what you sent on
    // unseen was never in your hand.)
    final mine = gets[_got++];
    g.concealed[0].addAll(mine);
    for (var p = 0; p < 4; p++) {
      g.lastGot[p]
        ..clear()
        ..addAll(p == 0 ? mine : _hidden(got[p]));
    }
  }

  void _nobody() {
    final g = game;
    final p = Mahjong.next(g.discarder);
    g.discard = null;
    if (p == 0 && g.wall.isNotEmpty) g.wall[0] = gets[_got++].single;
    g._draw(p);
  }

  void _called(int p, List<int> tiles) {
    final g = game;
    final t = g.discard!;
    g.discards.removeLast();
    g.discardedBy.removeLast();
    g.discard = null;
    _take(p, [...tiles]..remove(t));
    final e = Exposure(kindOf(t), [...tiles]);
    g.exposed[p].add(e);
    g.events.add(Called(p, e, g.discarder));
    g
      ..turn = p
      ..drawn = null
      .._calledFrom = g.discarder
      ..phase = MjPhase.turn;
  }
}
