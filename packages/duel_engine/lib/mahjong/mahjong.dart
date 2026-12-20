import 'dart:math';

import 'hands.dart';
import 'tiles.dart';

export 'hands.dart';
export 'tiles.dart';

/// House rules for a game of Mahjong.
class MahjongRules {
  const MahjongRules({this.hands = 4, this.bonus = true, this.minFan = 0});

  /// Hands to play: 4 is an East round (everyone deals once), 1 a quick
  /// game.
  final int hands;

  /// Flowers and seasons in the set (bonus tiles, set aside when drawn).
  final bool bonus;

  /// The least a hand must score to win (0: a Chicken Hand wins).
  final int minFan;
}

/// Tiles kept back at the end of the wall: when only these are left, the
/// hand is a draw. Kong and flower replacements still come from them.
const deadWall = 14;

/// Where a hand is.
enum MjPhase {
  /// [Mahjong.turn] holds a tile too many: discard (or win, or kong).
  turn,

  /// A discard is on offer: others may claim it ([Mahjong.resolve]).
  claims,

  /// The hand's over (a win or a draw): [Mahjong.nextHand].
  handOver,

  /// The last hand's over.
  over,
}

/// What someone can call on a discard.
enum ClaimKind { chow, pung, kong, win }

/// A call on the discard: [chow] gives the chow's lowest tile.
class Claim {
  const Claim(this.kind, [this.chow]);

  const Claim.win() : this(ClaimKind.win);
  const Claim.pung() : this(ClaimKind.pung);
  const Claim.kong() : this(ClaimKind.kong);
  const Claim.chow(int low) : this(ClaimKind.chow, low);

  final ClaimKind kind;
  final int? chow;

  /// 'w', 'k', 'p', 'c12' (moves).
  String get code => switch (kind) {
    ClaimKind.win => 'w',
    ClaimKind.kong => 'k',
    ClaimKind.pung => 'p',
    ClaimKind.chow => 'c$chow',
  };

  static Claim parse(String s) => switch (s[0]) {
    'w' => const Claim.win(),
    'k' => const Claim.kong(),
    'p' => const Claim.pung(),
    'c' => Claim.chow(int.parse(s.substring(1))),
    _ => throw FormatException('Bad claim $s'),
  };

  @override
  bool operator ==(Object other) => other is Claim && other.kind == kind && other.chow == chow;

  @override
  int get hashCode => Object.hash(kind, chow);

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
    this.fans = const [],
    this.payments = const [0, 0, 0, 0],
    this.concealed = const [],
    this.melds = const [],
    this.flowers = const [],
  });

  /// Which hand of the game (0 first).
  final int hand;
  final int dealer;

  /// Null: a draw (the wall ran out).
  final int? winner;

  /// Who discarded the winning tile (null: self-drawn, or a draw).
  final int? from;
  final int? tile;
  final List<Fan> fans;

  /// What each seat won (+) or paid (−).
  final List<int> payments;

  /// The winning hand, as it was shown.
  final List<int> concealed;
  final List<Meld> melds;
  final List<int> flowers;

  bool get drawn => winner == null;
  bool get selfDrawn => winner != null && from == null;
  int get fan => totalFan(fans);
  int get points => pointsFor(fan);
}

/// Something that happened, for the commentary and animations.
sealed class MjEvent {
  const MjEvent(this.player);

  final int player;
}

/// A new hand: [player] deals (East).
class HandDealt extends MjEvent {
  const HandDealt(super.player, this.hand);

  final int hand;
}

class Drew extends MjEvent {
  const Drew(super.player, {this.replacement = false});

  /// From the back of the wall (after a kong or a flower).
  final bool replacement;
}

/// A flower or season set aside.
class Flowered extends MjEvent {
  const Flowered(super.player, this.tile);

  final int tile;
}

class Discarded extends MjEvent {
  const Discarded(super.player, this.tile);

  final int tile;
}

/// [player] claimed [from]'s discard into [meld].
class Claimed extends MjEvent {
  const Claimed(super.player, this.meld, this.from);

  final Meld meld;
  final int from;
}

/// A kong made on your own turn: four drawn ([Meld.concealed]) or a pung
/// topped up.
class Konged extends MjEvent {
  const Konged(super.player, this.meld, {required this.added});

  final Meld meld;
  final bool added;
}

class Won extends MjEvent {
  const Won(super.player, this.result);

  final HandResult result;
}

/// The wall ran out: nobody wins the hand.
class WallEmpty extends MjEvent {
  const WallEmpty() : super(-1);
}

/// Hong Kong style Mahjong for four, simplified and quick: 144 tiles
/// (flowers and seasons are bonus tiles, set aside and replaced), 13 each
/// and East a 14th; draw, discard; claim a discard for a pung, a kong, a
/// chow (from the player before you only) or a win, a win first, then a
/// pung or kong, then a chow; two wins on one tile: the next in turn takes
/// it. Four sets and a pair (or seven pairs, or thirteen orphans) wins,
/// scored in fan (named patterns) and paid in points: a self-drawn win by
/// everyone, a discard by its thrower, three times over. East deals the
/// first hand, then the deal goes round; 1 or 4 hands; the most points
/// wins.
///
/// Everything comes from [seed] and the moves ([apply]), so a game is
/// saved, sent or replayed as its seed and moves.
class Mahjong {
  Mahjong({required this.seed, this.rules = const MahjongRules(), int? firstDealer}) {
    final rng = Random(seed);
    this.firstDealer = firstDealer ?? rng.nextInt(4);
    _deal();
  }

  static const players = 4;

  final int seed;
  final MahjongRules rules;
  late final int firstDealer;

  /// Game totals.
  final List<int> scores = [0, 0, 0, 0];
  final List<HandResult> results = [];
  final List<MjEvent> events = [];

  /// The hand being played (0 first).
  var hand = 0;
  late int dealer;

  /// The tiles still in the wall: drawn from the front, replacements from
  /// the back.
  final List<int> wall = [];

  final List<List<int>> concealed = [for (var p = 0; p < 4; p++) <int>[]];
  final List<List<Meld>> melds = [for (var p = 0; p < 4; p++) <Meld>[]];
  final List<List<int>> flowers = [for (var p = 0; p < 4; p++) <int>[]];

  /// Each seat's discards still on the table (claimed ones are taken).
  final List<List<int>> rivers = [for (var p = 0; p < 4; p++) <int>[]];

  var phase = MjPhase.turn;
  var turn = 0;

  /// The tile [turn] just drew (null after a claim: no draw this turn).
  int? drawn;

  /// The discard on offer and who threw it.
  int? discard;
  var discarder = 0;

  /// The last draw was a replacement after a kong.
  var _afterKong = false;

  /// Moves so far this game (for saving).
  final List<Map<String, Object?>> moves = [];

  bool get isOver => phase == MjPhase.over;
  HandResult? get lastResult => results.lastOrNull;

  /// Tiles left before the dead wall: draws until the hand's a draw.
  int get live => max(0, wall.length - deadWall);

  /// Seat wind (0 = East) of [p] this hand.
  int seatWind(int p) => (p - dealer + 4) % 4;

  /// The prevailing wind: always East (one round).
  int get roundWind => 0;

  /// Whose turn follows [p].
  static int next(int p) => (p + 1) % 4;

  // --- The deal ---------------------------------------------------------

  void _deal() {
    dealer = (firstDealer + hand) % 4;
    final rng = Random(seed * 31 + hand * 7919 + 17);
    wall
      ..clear()
      ..addAll(fullSet(bonus: rules.bonus))
      ..shuffle(rng);
    for (var p = 0; p < 4; p++) {
      concealed[p].clear();
      melds[p].clear();
      flowers[p].clear();
      rivers[p].clear();
    }
    for (var round = 0; round < 13; round++) {
      for (var i = 0; i < 4; i++) {
        concealed[(dealer + i) % 4].add(wall.removeAt(0));
      }
    }
    events.add(HandDealt(dealer, hand));
    // Bonus tiles dealt are set aside and replaced, East first.
    for (var i = 0; i < 4; i++) {
      final p = (dealer + i) % 4;
      while (concealed[p].any(isBonus)) {
        final f = concealed[p].firstWhere(isBonus);
        concealed[p].remove(f);
        flowers[p].add(f);
        events.add(Flowered(p, f));
        concealed[p].add(wall.removeLast());
      }
    }
    discard = null;
    _afterKong = false;
    turn = dealer;
    phase = MjPhase.turn;
    _draw(dealer);
  }

  /// [p] draws (from the back for a replacement); bonus tiles are set
  /// aside and replaced. False if the wall has run out: the hand's a draw.
  bool _draw(int p, {bool replacement = false}) {
    if (replacement ? wall.isEmpty : live == 0) {
      _drawnHand();
      return false;
    }
    var t = replacement ? wall.removeLast() : wall.removeAt(0);
    events.add(Drew(p, replacement: replacement));
    while (isBonus(t)) {
      flowers[p].add(t);
      events.add(Flowered(p, t));
      if (wall.isEmpty) {
        _drawnHand();
        return false;
      }
      t = wall.removeLast();
    }
    concealed[p].add(t);
    drawn = t;
    turn = p;
    phase = MjPhase.turn;
    return true;
  }

  void _drawnHand() {
    drawn = null;
    discard = null;
    final r = HandResult(hand: hand, dealer: dealer);
    results.add(r);
    events.add(const WallEmpty());
    _endHand();
  }

  void _endHand() {
    phase = hand + 1 >= rules.hands ? MjPhase.over : MjPhase.handOver;
  }

  // --- What's allowed ------------------------------------------------------

  /// [p] can win with what they hold (on their turn, after a draw).
  bool canSelfDraw(int p) => phase == MjPhase.turn && p == turn && drawn != null && _winFans(p, null) != null;

  /// Kongs [p] can make on their turn: four in hand, or a pung topped up.
  /// (Tiles; after a draw only, and while there's a tile to replace it.)
  List<int> kongOptions(int p) {
    if (phase != MjPhase.turn || p != turn || drawn == null || wall.isEmpty) return const [];
    final c = countsOf(concealed[p]);
    return [
      for (var t = 0; t < mjKinds; t++)
        if (c[t] == 4 || (c[t] >= 1 && melds[p].any((m) => m.kind == MeldKind.pung && m.tile == t))) t,
    ];
  }

  /// What [p] could call on the discard on offer.
  List<Claim> claimOptions(int p) {
    final t = discard;
    if (phase != MjPhase.claims || t == null || p == discarder) return const [];
    final c = countsOf(concealed[p]);
    final out = <Claim>[];
    if (_winFans(p, t) != null) out.add(const Claim.win());
    if (c[t] >= 3 && wall.isNotEmpty) out.add(const Claim.kong());
    if (c[t] >= 2) out.add(const Claim.pung());
    if (p == next(discarder) && isSuited(t)) {
      final r = t % 9;
      for (final low in [t - 2, t - 1, t]) {
        final lr = r - (t - low);
        if (lr < 0 || lr > 6) continue;
        final need = [low, low + 1, low + 2]..remove(t);
        if (need.every((x) => c[x] > 0)) out.add(Claim.chow(low));
      }
    }
    return out;
  }

  /// The fan [p] would score winning now: on [tile] from a discard, or
  /// self-drawn (null). Null if it isn't a win (or scores too little).
  List<Fan>? _winFans(int p, int? tile) {
    final hand = [...concealed[p], ?tile];
    if (!isComplete(hand, melds[p].length)) return null;
    final fans = scoreHand(hand, melds[p], _situation(p, selfDrawn: tile == null));
    if (fans.isEmpty || totalFan(fans) < rules.minFan) return null;
    return fans;
  }

  WinSituation _situation(int p, {required bool selfDrawn}) => WinSituation(
    seatWind: seatWind(p),
    roundWind: roundWind,
    selfDrawn: selfDrawn,
    lastTile: live == 0,
    afterKong: selfDrawn && _afterKong,
    flowers: flowers[p],
  );

  /// What a win by [p] on the tile on offer (or self-drawn) would score.
  List<Fan>? winFans(int p, {bool selfDrawn = false}) => _winFans(p, selfDrawn ? null : discard);

  /// Who'd take the discard if these [claims] were made: (seat, claim), or
  /// null if nobody. Wins first (the next in turn from the thrower), then
  /// a pung or kong, then a chow.
  (int, Claim)? winningClaim(Map<int, Claim> claims) {
    (int, Claim)? best;
    int rank(Claim c) => switch (c.kind) {
      ClaimKind.win => 3,
      ClaimKind.kong || ClaimKind.pung => 2,
      ClaimKind.chow => 1,
    };
    for (var i = 1; i < 4; i++) {
      final p = (discarder + i) % 4;
      final c = claims[p];
      if (c == null || !claimOptions(p).contains(c)) continue;
      if (best == null || rank(c) > rank(best.$2)) best = (p, c);
    }
    return best;
  }

  // --- Moves ----------------------------------------------------------------

  /// Plays a move ({k: kind, p: seat, ...}) and keeps it.
  void apply(Map<String, Object?> m) {
    switch (m['k']) {
      case 'd':
        _discard(m['p']! as int, m['t']! as int);
      case 'w':
        _selfDraw(m['p']! as int);
      case 'g':
        _kong(m['p']! as int, m['t']! as int);
      case 'c':
        final raw = (m['c'] as Map?) ?? const {};
        _resolve({for (final e in raw.entries) int.parse('${e.key}'): Claim.parse('${e.value}')});
      case 'n':
        _nextHand();
      default:
        throw ArgumentError('Unknown move $m');
    }
    moves.add(m);
  }

  void discardTile(int p, int t) => apply({'k': 'd', 'p': p, 't': t});
  void selfDraw(int p) => apply({'k': 'w', 'p': p});
  void kong(int p, int t) => apply({'k': 'g', 'p': p, 't': t});

  /// Settles the discard on offer with everyone's [claims] (missing =
  /// pass).
  void resolve(Map<int, Claim> claims) => apply({
    'k': 'c',
    'c': {for (final e in claims.entries) '${e.key}': e.value.code},
  });

  void nextHand() => apply({'k': 'n'});

  void _discard(int p, int t) {
    if (phase != MjPhase.turn || p != turn) throw StateError('Not $p\'s turn to discard');
    if (!concealed[p].remove(t)) throw ArgumentError('$p has no ${tileName(t)}');
    rivers[p].add(t);
    discard = t;
    discarder = p;
    drawn = null;
    _afterKong = false;
    phase = MjPhase.claims;
    events.add(Discarded(p, t));
  }

  void _selfDraw(int p) {
    if (!canSelfDraw(p)) throw StateError('$p can\'t win now');
    _win(p, null, drawn!);
  }

  void _kong(int p, int t) {
    if (!kongOptions(p).contains(t)) throw StateError('$p can\'t kong ${tileName(t)}');
    final i = melds[p].indexWhere((m) => m.kind == MeldKind.pung && m.tile == t);
    final Meld meld;
    if (i >= 0) {
      concealed[p].remove(t);
      meld = melds[p][i] = melds[p][i].toKong();
    } else {
      concealed[p].removeWhere((x) => x == t);
      meld = Meld(MeldKind.kong, t, concealed: true);
      melds[p].add(meld);
    }
    events.add(Konged(p, meld, added: i >= 0));
    drawn = null;
    if (_draw(p, replacement: true)) _afterKong = true;
  }

  void _resolve(Map<int, Claim> claims) {
    if (phase != MjPhase.claims) throw StateError('No discard on offer');
    final t = discard!;
    final w = winningClaim(claims);
    if (w == null) {
      discard = null;
      _draw(next(discarder));
      return;
    }
    final (p, c) = w;
    rivers[discarder].removeLast();
    discard = null;
    switch (c.kind) {
      case ClaimKind.win:
        concealed[p].add(t);
        _win(p, discarder, t);
      case ClaimKind.kong || ClaimKind.pung:
        final kind = c.kind == ClaimKind.kong ? MeldKind.kong : MeldKind.pung;
        for (var i = 0; i < (kind == MeldKind.kong ? 3 : 2); i++) {
          concealed[p].remove(t);
        }
        final meld = Meld(kind, t, from: discarder, claimed: t);
        melds[p].add(meld);
        events.add(Claimed(p, meld, discarder));
        turn = p;
        drawn = null;
        phase = MjPhase.turn;
        if (kind == MeldKind.kong && _draw(p, replacement: true)) _afterKong = true;
      case ClaimKind.chow:
        final low = c.chow!;
        for (final x in [low, low + 1, low + 2]) {
          if (x != t) concealed[p].remove(x);
        }
        final meld = Meld(MeldKind.chow, low, from: discarder, claimed: t);
        melds[p].add(meld);
        events.add(Claimed(p, meld, discarder));
        turn = p;
        drawn = null;
        phase = MjPhase.turn;
    }
  }

  /// [p] wins on [tile] (already in their hand), from [from]'s discard or
  /// self-drawn.
  void _win(int p, int? from, int tile) {
    final fans = scoreHand(concealed[p], melds[p], _situation(p, selfDrawn: from == null));
    final pts = pointsFor(totalFan(fans));
    final pay = [0, 0, 0, 0];
    for (var q = 0; q < 4; q++) {
      if (q == p) continue;
      if (from == null) {
        pay[q] -= pts;
        pay[p] += pts;
      }
    }
    if (from != null) {
      pay[from] -= 3 * pts;
      pay[p] += 3 * pts;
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
      fans: fans,
      payments: pay,
      concealed: [...concealed[p]],
      melds: [...melds[p]],
      flowers: [...flowers[p]],
    );
    results.add(r);
    events.add(Won(p, r));
    turn = p;
    drawn = null;
    _endHand();
  }

  void _nextHand() {
    if (phase != MjPhase.handOver) throw StateError('The hand isn\'t over');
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

  /// Tiles [p] can see that aren't in their own hand: every river, every
  /// meld (used by the bots and the hints).
  List<int> visibleTo(int p) => [
    for (final r in rivers) ...r,
    for (final ms in melds)
      for (final m in ms) ...m.tiles,
  ];
}
