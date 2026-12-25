import 'dart:math';

import 'card.dart';
import 'tiles.dart';

export 'card.dart';
export 'tiles.dart';

part 'mahjong_phone.dart';

/// How much of the Charleston (the passing of tiles before play) a game
/// has.
enum Charleston {
  /// The first Charleston, the second if nobody stops it, the courtesy
  /// pass across.
  full,

  /// The first Charleston only: right, across, left.
  quick,

  /// No passing: straight to play (tests, tuning).
  none,
}

/// House rules for a game of Mahjong.
class MahjongRules {
  const MahjongRules({this.hands = 4, this.charleston = Charleston.full});

  /// Hands to play: 4 is a round (everyone is East once), 1 a quick game.
  final int hands;
  final Charleston charleston;
}

/// Where a hand is.
enum MjPhase {
  /// The Charleston: everyone picks three tiles to pass ([Mahjong.passNo]).
  passing,

  /// After the first Charleston: does anyone stop the second?
  voting,

  /// The courtesy pass: everyone says how many (0–3) they'd swap across.
  courtesy,

  /// The courtesy pass: everyone picks the tiles agreed.
  courtesyPass,

  /// [Mahjong.turn] holds 14: discard (or Mahjong, or a joker exchange).
  turn,

  /// A discard is on offer: others may call it ([Mahjong.resolve]).
  claims,

  /// The hand's over (Mahjong or a wall game): [Mahjong.nextHand].
  handOver,

  /// The last hand's over.
  over,
}

/// A call on the discard: Mahjong, or the tile for a pung, kong, quint or
/// sextet to expose.
class MjCall {
  const MjCall.mahjong() : size = 0;
  const MjCall.expose(this.size);

  /// 3–6 for an exposure; 0: Mahjong.
  final int size;

  bool get mahjong => size == 0;

  /// 'm', 'e3' … 'e6' (moves).
  String get code => mahjong ? 'm' : 'e$size';

  static MjCall parse(String s) =>
      s == 'm' ? const MjCall.mahjong() : MjCall.expose(int.parse(s.substring(1)));

  @override
  bool operator ==(Object other) => other is MjCall && other.size == size;

  @override
  int get hashCode => size;

  @override
  String toString() => code;
}

/// How a hand ended.
class HandResult {
  const HandResult({
    required this.hand,
    required this.dealer,
    this.winner,
    this.from,
    this.tile,
    this.made,
    this.jokerless = false,
    this.payments = const [0, 0, 0, 0],
    this.concealed = const [],
    this.exposed = const [],
  });

  /// Which hand of the game (0 first).
  final int hand;
  final int dealer;

  /// Null: a wall game (the wall ran out, nobody won).
  final int? winner;

  /// Who discarded the winning tile (null: self-drawn, or a wall game).
  final int? from;
  final int? tile;

  /// The line of the card the hand made, filled in.
  final CardInstance? made;

  /// No jokers anywhere in the hand: it pays double (except Singles &
  /// Pairs, which never has any).
  final bool jokerless;

  /// What each seat won (+) or paid (−).
  final List<int> payments;

  /// The winning hand, as it was shown: the tiles held (the winning one
  /// among them) and the groups exposed.
  final List<int> concealed;
  final List<Exposure> exposed;

  bool get wallGame => winner == null;
  bool get selfDrawn => winner != null && from == null;

  /// The line's value on the card.
  int get value => made?.line.value ?? 0;
}

/// Something that happened, for the commentary and animations.
sealed class MjEvent {
  const MjEvent(this.player);

  final int player;
}

/// A new hand: [player] is East.
class HandDealt extends MjEvent {
  const HandDealt(super.player, this.hand);

  final int hand;
}

/// A pass of the Charleston went round: [passNo] 0–5, or 6 for the
/// courtesy pass. [got]: how many tiles each seat got.
class Passed extends MjEvent {
  const Passed(this.passNo, this.got) : super(-1);

  final int passNo;
  final List<int> got;
}

/// The vote on a second Charleston: [stoppedBy] stopped it (empty: on it
/// goes).
class Voted extends MjEvent {
  const Voted(this.stoppedBy) : super(-1);

  final List<int> stoppedBy;
}

class Drew extends MjEvent {
  const Drew(super.player);
}

class Discarded extends MjEvent {
  const Discarded(super.player, this.tile);

  final int tile;
}

/// [player] called [from]'s discard and exposed [exposure].
class Called extends MjEvent {
  const Called(super.player, this.exposure, this.from);

  final Exposure exposure;
  final int from;
}

/// [player] swapped a tile from their rack for a joker in [seat]'s
/// exposure of [kind].
class Exchanged extends MjEvent {
  const Exchanged(super.player, this.seat, this.kind);

  final int seat;
  final int kind;
}

class Won extends MjEvent {
  const Won(super.player, this.result);

  final HandResult result;
}

/// The wall ran out: nobody wins the hand.
class WallGame extends MjEvent {
  const WallGame() : super(-1);
}

/// American Mahjong for four: 152 tiles (three suits, winds, dragons,
/// eight flowers, eight jokers). East holds 14 tiles, the others 13. The
/// Charleston passes tiles round before play: right, across, left (the
/// last may be passed blind: tiles you're being passed sent on unseen);
/// then, if nobody stops it, left, across, right; then a courtesy pass
/// across of up to three (the lower of what the two ask for). Jokers are
/// never passed.
///
/// East discards first; then each player draws and discards. A discard
/// may be called for Mahjong, or to finish a pung, kong, quint or sextet
/// that is then exposed (jokers may fill a group of three or more, never
/// a pair or single; a discarded joker is dead). Calls are only allowed
/// while the exposures still fit a line of the card, so nobody's hand
/// goes dead. On your turn you may swap the real tile from your rack for
/// a joker in anyone's exposure.
///
/// A hand must match a line of the [card] exactly. It pays the line's
/// value: the discarder double and the others single, or everyone double
/// when self-drawn; a hand without jokers pays double again (not Singles
/// & Pairs). The wall running out is a wall game: nobody pays.
///
/// Everything comes from [seed] and the moves ([apply]), so a game is
/// saved, sent or replayed as its seed and moves.
class Mahjong {
  Mahjong({required this.seed, this.rules = const MahjongRules(), int? firstDealer, MjCard? card})
    : card = card ?? duelCard {
    final rng = Random(seed);
    this.firstDealer = firstDealer ?? rng.nextInt(4);
    _deal();
  }

  /// A phone's copy of a table the referee runs ([MjPhone] feeds it): no
  /// seed, nothing dealt yet, others' tiles unknown ([mjHidden]).
  Mahjong._phone({required int first, required this.rules, MjCard? card})
    : seed = 0,
      card = card ?? duelCard {
    firstDealer = first;
    dealer = first;
    hand = -1;
  }

  static const players = 4;

  final int seed;
  final MahjongRules rules;
  final MjCard card;
  late final int firstDealer;

  /// Game totals.
  final List<int> scores = [0, 0, 0, 0];
  final List<HandResult> results = [];
  final List<MjEvent> events = [];

  /// The hand being played (0 first), and who's East.
  var hand = 0;
  late int dealer;

  /// The two dice East rolled to break the wall (for show).
  List<int> dice = const [1, 1];

  /// The tiles still in the wall, the next to be drawn first.
  final List<int> wall = [];

  /// The tiles each seat holds (not exposed).
  final List<List<int>> concealed = [for (var p = 0; p < 4; p++) <int>[]];

  /// The groups each seat has called and laid face up.
  final List<List<Exposure>> exposed = [for (var p = 0; p < 4; p++) <Exposure>[]];

  /// The discards on the table, oldest first (called ones are taken),
  /// and who threw each.
  final List<int> discards = [];
  final List<int> discardedBy = [];

  var phase = MjPhase.turn;
  var turn = 0;

  /// The tile [turn] just drew (null: no draw this turn, East's first or
  /// after a call).
  int? drawn;

  /// The discard on offer and who threw it.
  int? discard;
  var discarder = 0;

  /// How much of the Charleston this hand plays ([MahjongRules.charleston]
  /// to start with; [nextHand] can change it).
  late Charleston charleston = rules.charleston;

  /// The Charleston: which pass is being picked (0–2 the first: right,
  /// across, left; 3–5 the second: left, across, right).
  var passNo = 0;

  /// The courtesy pass: how many tiles seats 0 and 2 swap, and 1 and 3.
  List<int> courtesy = const [0, 0];

  /// What each seat got in the last pass (to show them).
  final List<List<int>> lastGot = [for (var p = 0; p < 4; p++) <int>[]];

  /// After a call: whose discard it was (a Mahjong declared right after
  /// counts as won on that discard). A joker exchange clears it.
  int? _calledFrom;

  /// Moves so far this game (for saving).
  final List<Map<String, Object?>> moves = [];

  bool get isOver => phase == MjPhase.over;
  HandResult? get lastResult => results.lastOrNull;

  /// In the Charleston (any step of it).
  bool get passingPhase =>
      phase == MjPhase.passing ||
      phase == MjPhase.voting ||
      phase == MjPhase.courtesy ||
      phase == MjPhase.courtesyPass;

  /// Seat wind (0 = East) of [p] this hand.
  int seatWind(int p) => (p - dealer + 4) % 4;

  /// Whose turn follows [p] (to the right).
  static int next(int p) => (p + 1) % 4;

  /// Where pass [passNo] goes: seats along (1 right, 2 across, 3 left).
  static const passSteps = [1, 2, 3, 3, 2, 1];
  static const passNames = ['right', 'across', 'left', 'left', 'across', 'right'];

  /// Who [p] passes to now, and who passes to [p].
  int passTo(int p) => (p + (phase == MjPhase.passing ? passSteps[passNo] : 2)) % 4;
  int passFrom(int p) => (p - (phase == MjPhase.passing ? passSteps[passNo] : 2) + 8) % 4;

  /// The last pass of a Charleston may be passed blind: fewer than three
  /// tiles of your own, the rest sent on unseen from what you're passed.
  bool get blindAllowed => phase == MjPhase.passing && (passNo == 2 || passNo == 5);

  /// How many tiles [p] passes across in the courtesy pass.
  int courtesyCount(int p) => courtesy[p % 2];

  /// Every tile is somewhere: the wall, a rack, an exposure, the table.
  int get tilesInPlay =>
      wall.length +
      discards.length +
      [for (final c in concealed) c.length].reduce((a, b) => a + b) +
      [
        for (final es in exposed)
          for (final e in es) e.size,
      ].fold(0, (a, b) => a + b);

  // --- The deal ---------------------------------------------------------

  void _deal() {
    dealer = (firstDealer + hand) % 4;
    final rng = Random((seed % 0x3fffffff) * 2 + hand * 7919 + 17);
    dice = [rng.nextInt(6) + 1, rng.nextInt(6) + 1];
    wall
      ..clear()
      ..addAll(fullSet())
      ..shuffle(rng);
    for (var p = 0; p < 4; p++) {
      concealed[p].clear();
      exposed[p].clear();
      lastGot[p].clear();
    }
    discards.clear();
    discardedBy.clear();
    // East takes four, then everyone in turn, three times round; then
    // East "one and three" (two tiles) and the others one each.
    for (var round = 0; round < 3; round++) {
      for (var i = 0; i < 4; i++) {
        final p = (dealer + i) % 4;
        concealed[p].addAll(wall.take(4));
        wall.removeRange(0, 4);
      }
    }
    for (var i = 0; i < 4; i++) {
      final n = i == 0 ? 2 : 1;
      concealed[(dealer + i) % 4].addAll(wall.take(n));
      wall.removeRange(0, n);
    }
    events.add(HandDealt(dealer, hand));
    discard = null;
    drawn = null;
    _calledFrom = null;
    turn = dealer;
    passNo = 0;
    courtesy = const [0, 0];
    phase = charleston == Charleston.none ? MjPhase.turn : MjPhase.passing;
  }

  void _startPlay() {
    turn = dealer;
    drawn = null;
    phase = MjPhase.turn;
  }

  /// [p] draws. False if the wall has run out: a wall game.
  bool _draw(int p) {
    if (wall.isEmpty) {
      drawn = null;
      discard = null;
      results.add(HandResult(hand: hand, dealer: dealer));
      events.add(const WallGame());
      _endHand();
      return false;
    }
    final t = wall.removeAt(0);
    concealed[p].add(t);
    drawn = t;
    turn = p;
    _calledFrom = null;
    phase = MjPhase.turn;
    events.add(Drew(p));
    return true;
  }

  void _endHand() {
    phase = hand + 1 >= rules.hands ? MjPhase.over : MjPhase.handOver;
  }

  // --- What's allowed ------------------------------------------------------

  /// The line [p]'s whole hand makes right now, if it's Mahjong.
  CardInstance? made(int p, {int? withTile}) {
    final counts = countsOf(concealed[p]);
    if (withTile != null) counts[kindOf(withTile)]++;
    return card.winning(counts, exposed[p]);
  }

  /// [p] can declare Mahjong on their turn (self-drawn, or after a call
  /// or a joker exchange).
  bool canDeclare(int p) => phase == MjPhase.turn && p == turn && made(p) != null;

  /// The sizes of group (3–6) [p] may expose with a tile of [kind] called
  /// from a discard: they hold the rest (jokers count), and the exposures
  /// would still fit a line of the card.
  List<int> exposeSizes(int p, int kind) {
    if (kind == mjJoker) return const [];
    var have = 0, jokers = 0;
    for (final t in concealed[p]) {
      final k = kindOf(t);
      if (k == kind) {
        have++;
      } else if (k == mjJoker) {
        jokers++;
      }
    }
    if (have + jokers < 2) return const [];
    if (exposed[p].any((e) => e.kind == kind)) return const [];
    final sizes = <int>{};
    for (final i in card.instances) {
      if (i.line.concealed || !i.groupOf(kind)) continue;
      final size = i.needOf(kind);
      if (sizes.contains(size) || have + jokers < size - 1) continue;
      if (i.fits(exposed[p])) sizes.add(size);
    }
    return sizes.toList()..sort();
  }

  /// What [p] could call on the discard on offer.
  List<MjCall> claimOptions(int p) {
    final t = discard;
    if (phase != MjPhase.claims || t == null || p == discarder || isJoker(t)) return const [];
    return [
      if (made(p, withTile: t) != null) const MjCall.mahjong(),
      for (final s in exposeSizes(p, kindOf(t))) MjCall.expose(s),
    ];
  }

  /// Who'd take the discard if these [claims] were made: (seat, call), or
  /// null if nobody. Mahjong first, then an exposure; among equals the
  /// next in turn from the discarder.
  (int, MjCall)? winningClaim(Map<int, MjCall> claims) {
    (int, MjCall)? best;
    for (var i = 1; i < 4; i++) {
      final p = (discarder + i) % 4;
      final c = claims[p];
      if (c == null || !claimOptions(p).contains(c)) continue;
      if (best == null || (c.mahjong && !best.$2.mahjong)) best = (p, c);
    }
    return best;
  }

  /// Jokers [p] could take on their turn: (seat, which exposure), for each
  /// exposure with a joker whose real tile [p] holds.
  List<(int, int)> exchangeOptions(int p) {
    if (phase != MjPhase.turn || p != turn) return const [];
    final counts = countsOf(concealed[p]);
    return [
      for (var s = 0; s < 4; s++)
        for (final (i, e) in exposed[s].indexed)
          if (e.jokers > 0 && counts[e.kind] > 0) (s, i),
    ];
  }

  // --- Moves ----------------------------------------------------------------

  /// Plays a move ({k: kind, ...}) and keeps it.
  void apply(Map<String, Object?> m) {
    switch (m['k']) {
      case 'x':
        _pass(_lists(m['t']));
      case 'v':
        _vote([for (final v in m['s']! as List) v == 1 || v == true]);
      case 'q':
        _courtesyWants((m['n']! as List).cast<int>());
      case 'y':
        _courtesyPass(_lists(m['t']));
      case 'd':
        _discard(m['p']! as int, m['t']! as int);
      case 'w':
        _declare(m['p']! as int);
      case 'j':
        _exchange(m['p']! as int, m['s']! as int, m['e']! as int, m['r'] as int?);
      case 'c':
        final raw = (m['c'] as Map?) ?? const {};
        _resolve({for (final e in raw.entries) int.parse('${e.key}'): MjCall.parse('${e.value}')});
      case 'n':
        _nextHand(m['c'] as String?);
      default:
        throw ArgumentError('Unknown move $m');
    }
    moves.add(m);
  }

  static List<List<int>> _lists(Object? raw) => [for (final l in raw! as List) (l as List).cast<int>()];

  /// A pass of the Charleston: the tiles each seat passes from their own
  /// rack (three; fewer on a blind pass).
  void pass(List<List<int>> tiles) => apply({'k': 'x', 't': tiles});

  /// The vote after the first Charleston: true to go on with the second.
  void vote(List<bool> goOn) => apply({
    'k': 'v',
    's': [for (final v in goOn) v ? 1 : 0],
  });

  /// The courtesy pass: how many tiles (0–3) each seat would swap across.
  void courtesyWants(List<int> wants) => apply({'k': 'q', 'n': wants});

  /// The courtesy pass: the tiles each seat passes ([courtesyCount]).
  void courtesyTiles(List<List<int>> tiles) => apply({'k': 'y', 't': tiles});

  void discardTile(int p, int t) => apply({'k': 'd', 'p': p, 't': t});
  void declare(int p) => apply({'k': 'w', 'p': p});
  void exchange(int p, int seat, int index) => apply({'k': 'j', 'p': p, 's': seat, 'e': index});

  /// Settles the discard on offer with everyone's [claims] (missing =
  /// pass).
  void resolve(Map<int, MjCall> claims) => apply({
    'k': 'c',
    'c': {for (final e in claims.entries) '${e.key}': e.value.code},
  });

  /// On to the next hand; [charleston] changes how much of it is played
  /// from this hand on.
  void nextHand({Charleston? charleston}) => apply({'k': 'n', 'c': ?charleston?.name});

  void _checkOwn(int p, List<int> tiles, int least, int most) {
    if (tiles.length < least || tiles.length > most) {
      throw ArgumentError('$p passes ${tiles.length} tiles ($least–$most)');
    }
    final hand = [...concealed[p]];
    for (final t in tiles) {
      if (isJoker(t)) throw ArgumentError('Jokers can\'t be passed');
      if (!hand.remove(t)) throw ArgumentError('$p has no ${tileName(t)}');
    }
  }

  void _pass(List<List<int>> own) {
    if (phase != MjPhase.passing) throw StateError('Not passing');
    final step = passSteps[passNo];
    final blindOk = blindAllowed;
    for (var p = 0; p < 4; p++) {
      _checkOwn(p, own[p], blindOk ? 0 : 3, 3);
    }
    for (var p = 0; p < 4; p++) {
      for (final t in own[p]) {
        concealed[p].remove(t);
      }
    }
    // Blind passes: a seat short of three sends on, unseen, tiles it is
    // being passed. Slots everyone left blind hold nothing: everyone
    // passes that many fewer. The seat with the most tiles of its own
    // sets its stack down first; the stacks then go round from there.
    final blind = [for (var p = 0; p < 4; p++) 3 - own[p].length];
    final empty = blind.reduce(min);
    final out = <int, List<int>>{};
    final got = [for (var p = 0; p < 4; p++) <int>[]];
    final first = blind.indexOf(empty);
    out[first] = [...own[first]];
    for (var i = 1; i < 4; i++) {
      final p = (first + i * step) % 4;
      if (out.containsKey(p)) break; // across: two pairs, handled below
      final from = (p - step + 4) % 4;
      final sentOn = blind[p] - empty;
      out[p] = [...own[p], ...out[from]!.take(sentOn)];
      got[p].addAll(out[from]!.skip(sentOn));
    }
    if (step == 2) {
      // Across: no blind passes, two straight swaps.
      for (var p = 0; p < 4; p++) {
        got[p]
          ..clear()
          ..addAll(own[(p + 2) % 4]);
      }
    } else {
      got[first].addAll(out[(first - step + 4) % 4]!);
    }
    for (var p = 0; p < 4; p++) {
      concealed[p].addAll(got[p]);
      lastGot[p]
        ..clear()
        ..addAll(got[p]);
    }
    events.add(Passed(passNo, [for (final g in got) g.length]));
    passNo++;
    if (passNo == 3) {
      if (charleston == Charleston.quick) {
        _startPlay();
      } else {
        phase = MjPhase.voting;
      }
    } else if (passNo == 6) {
      phase = MjPhase.courtesy;
    }
  }

  void _vote(List<bool> goOn) {
    if (phase != MjPhase.voting) throw StateError('No vote now');
    final stopped = [
      for (var p = 0; p < 4; p++)
        if (!goOn[p]) p,
    ];
    events.add(Voted(stopped));
    phase = stopped.isEmpty ? MjPhase.passing : MjPhase.courtesy;
  }

  void _courtesyWants(List<int> wants) {
    if (phase != MjPhase.courtesy) throw StateError('No courtesy pass now');
    if (wants.any((n) => n < 0 || n > 3)) throw ArgumentError('0–3 tiles');
    courtesy = [min(wants[0], wants[2]), min(wants[1], wants[3])];
    if (courtesy[0] == 0 && courtesy[1] == 0) {
      for (final g in lastGot) {
        g.clear();
      }
      events.add(const Passed(6, [0, 0, 0, 0]));
      _startPlay();
    } else {
      phase = MjPhase.courtesyPass;
    }
  }

  void _courtesyPass(List<List<int>> own) {
    if (phase != MjPhase.courtesyPass) throw StateError('No courtesy pass now');
    for (var p = 0; p < 4; p++) {
      _checkOwn(p, own[p], courtesyCount(p), courtesyCount(p));
    }
    for (var p = 0; p < 4; p++) {
      for (final t in own[p]) {
        concealed[p].remove(t);
      }
    }
    for (var p = 0; p < 4; p++) {
      final got = own[(p + 2) % 4];
      concealed[p].addAll(got);
      lastGot[p]
        ..clear()
        ..addAll(got);
    }
    events.add(Passed(6, [for (var p = 0; p < 4; p++) courtesyCount(p)]));
    _startPlay();
  }

  void _discard(int p, int t) {
    if (phase != MjPhase.turn || p != turn) throw StateError('Not $p\'s turn to discard');
    if (!concealed[p].remove(t)) throw ArgumentError('$p has no ${tileName(t)}');
    discards.add(t);
    discardedBy.add(p);
    discard = t;
    discarder = p;
    drawn = null;
    _calledFrom = null;
    phase = MjPhase.claims;
    events.add(Discarded(p, t));
  }

  void _declare(int p) {
    if (!canDeclare(p)) throw StateError('$p can\'t call Mahjong now');
    _win(p, _calledFrom, drawn ?? concealed[p].last);
  }

  /// [tile]: the very tile swapped in (a flower has eight pictures); null:
  /// the first that fits.
  void _exchange(int p, int seat, int index, [int? tile]) {
    if (!exchangeOptions(p).contains((seat, index))) throw StateError('$p can\'t take that joker');
    final e = exposed[seat][index];
    final real = tile ?? concealed[p].firstWhere((t) => kindOf(t) == e.kind);
    if (kindOf(real) != e.kind || !concealed[p].contains(real)) {
      throw ArgumentError('$p has no ${tileName(real)}');
    }
    concealed[p]
      ..remove(real)
      ..add(mjJokerTile);
    e.tiles[e.tiles.indexOf(mjJokerTile)] = real;
    _calledFrom = null;
    events.add(Exchanged(p, seat, e.kind));
  }

  void _resolve(Map<int, MjCall> claims) {
    if (phase != MjPhase.claims) throw StateError('No discard on offer');
    final t = discard!;
    final w = winningClaim(claims);
    if (w == null) {
      discard = null;
      _draw(next(discarder));
      return;
    }
    final (p, c) = w;
    discards.removeLast();
    discardedBy.removeLast();
    discard = null;
    if (c.mahjong) {
      concealed[p].add(t);
      _win(p, discarder, t);
      return;
    }
    // The tile called, then real ones from the rack, then jokers.
    final kind = kindOf(t);
    final tiles = [t];
    for (final want in [false, true]) {
      for (final x in [...concealed[p]]) {
        if (tiles.length == c.size) break;
        if (want ? isJoker(x) : kindOf(x) == kind) {
          concealed[p].remove(x);
          tiles.add(x);
        }
      }
    }
    final e = Exposure(kind, tiles);
    exposed[p].add(e);
    events.add(Called(p, e, discarder));
    turn = p;
    drawn = null;
    _calledFrom = discarder;
    phase = MjPhase.turn;
  }

  /// [p] wins on [tile] (already in their hand), from [from]'s discard or
  /// self-drawn.
  void _win(int p, int? from, int tile) {
    final line = made(p)!;
    final jokerless =
        !line.line.pairsOnly && !concealed[p].any(isJoker) && !exposed[p].any((e) => e.jokers > 0);
    final base = line.line.value * (jokerless ? 2 : 1);
    final pay = [0, 0, 0, 0];
    for (var q = 0; q < 4; q++) {
      if (q == p) continue;
      final owes = base * (from == null || from == q ? 2 : 1);
      pay[q] -= owes;
      pay[p] += owes;
    }
    for (var q = 0; q < 4; q++) {
      scores[q] += pay[q];
    }
    final r = HandResult(
      hand: hand,
      dealer: dealer,
      winner: p,
      from: from,
      tile: tile,
      made: line,
      jokerless: jokerless,
      payments: pay,
      concealed: [...concealed[p]],
      exposed: [
        for (final e in exposed[p]) Exposure(e.kind, [...e.tiles]),
      ],
    );
    results.add(r);
    events.add(Won(p, r));
    turn = p;
    drawn = null;
    discard = null;
    _endHand();
  }

  void _nextHand(String? how) {
    if (phase != MjPhase.handOver) throw StateError('The hand isn\'t over');
    if (how != null) charleston = Charleston.values.byName(how);
    hand++;
    _deal();
  }

  /// Seats with the most points at the end (several: a tie).
  List<int> get leaders {
    final top = scores.reduce(max);
    return [
      for (var p = 0; p < 4; p++)
        if (scores[p] == top) p,
    ];
  }

  /// How many of each kind [p] can't see: not in their rack, not exposed,
  /// not discarded (still in the wall or someone's hand).
  List<int> unseenBy(int p) {
    final left = [for (var k = 0; k < mjKinds; k++) copiesOf(k)];
    for (final t in concealed[p]) {
      left[kindOf(t)]--;
    }
    for (final t in discards) {
      left[kindOf(t)]--;
    }
    for (final es in exposed) {
      for (final e in es) {
        for (final t in e.tiles) {
          left[kindOf(t)]--;
        }
      }
    }
    return left;
  }
}
