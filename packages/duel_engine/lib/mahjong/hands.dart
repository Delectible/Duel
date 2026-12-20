import 'dart:math';

import 'tiles.dart';

/// A set of three (or four) on the table or in the hand.
enum MeldKind { chow, pung, kong }

/// A meld: a chow (three in a row, [tile] the lowest), a pung (three the
/// same) or a kong (four). Claimed ones say [from] whom and which tile
/// ([claimed]); a kong made from your own four is [concealed].
class Meld {
  const Meld(this.kind, this.tile, {this.from, this.claimed, this.concealed = false});

  final MeldKind kind;
  final int tile;

  /// The seat that discarded the claimed tile (null: none claimed).
  final int? from;

  /// The tile that came from a discard (shown turned sideways).
  final int? claimed;

  /// A kong of four drawn yourself: counts as concealed.
  final bool concealed;

  List<int> get tiles => switch (kind) {
    MeldKind.chow => [tile, tile + 1, tile + 2],
    MeldKind.pung => [tile, tile, tile],
    MeldKind.kong => [tile, tile, tile, tile],
  };

  bool get isPung => kind != MeldKind.chow;

  /// A pung made into a kong with the fourth tile (from the hand).
  Meld toKong() => Meld(MeldKind.kong, tile, from: from, claimed: claimed);

  Map<String, Object?> toJson() => {
    'k': kind.index,
    't': tile,
    'from': ?from,
    'c': ?claimed,
    if (concealed) 'x': true,
  };

  static Meld fromJson(Map<String, Object?> j) => Meld(
    MeldKind.values[j['k']! as int],
    j['t']! as int,
    from: j['from'] as int?,
    claimed: j['c'] as int?,
    concealed: j['x'] == true,
  );

  @override
  bool operator ==(Object other) =>
      other is Meld &&
      other.kind == kind &&
      other.tile == tile &&
      other.from == from &&
      other.claimed == claimed &&
      other.concealed == concealed;

  @override
  int get hashCode => Object.hash(kind, tile, from, claimed, concealed);

  @override
  String toString() => '${kind.name}(${tileName(tile)})';
}

/// One way to read a winning hand's concealed tiles: [sets] and the [pair].
class Reading {
  const Reading(this.sets, this.pair);

  final List<Meld> sets;
  final int pair;
}

/// Every way [counts] (34 long) splits into [sets] sets and one pair.
List<Reading> readings(List<int> counts, int sets) {
  final out = <Reading>[];
  final c = [...counts];
  final chosen = <Meld>[];
  void go(int i, int? pair) {
    while (i < mjKinds && c[i] == 0) {
      i++;
    }
    if (i == mjKinds) {
      if (pair != null && chosen.length == sets) out.add(Reading([...chosen], pair));
      return;
    }
    if (pair == null && c[i] >= 2) {
      c[i] -= 2;
      go(i, i);
      c[i] += 2;
    }
    if (c[i] >= 3 && chosen.length < sets) {
      c[i] -= 3;
      chosen.add(Meld(MeldKind.pung, i));
      go(i, pair);
      chosen.removeLast();
      c[i] += 3;
    }
    if (isSuited(i) && i % 9 <= 6 && c[i + 1] > 0 && c[i + 2] > 0 && chosen.length < sets) {
      c[i]--;
      c[i + 1]--;
      c[i + 2]--;
      chosen.add(Meld(MeldKind.chow, i));
      go(i, pair);
      chosen.removeLast();
      c[i]++;
      c[i + 1]++;
      c[i + 2]++;
    }
  }

  go(0, null);
  return out;
}

/// Seven different pairs, nothing else.
bool isSevenPairs(List<int> counts) =>
    counts.where((n) => n == 2).length == 7 && counts.every((n) => n == 0 || n == 2);

/// One of every terminal and honour, and a second of one of them.
bool isThirteenOrphans(List<int> counts) {
  var pair = false;
  for (var t = 0; t < mjKinds; t++) {
    final n = counts[t];
    if (!isOrphan(t)) {
      if (n > 0) return false;
      continue;
    }
    if (n == 0 || n > 2) return false;
    if (n == 2) {
      if (pair) return false;
      pair = true;
    }
  }
  return pair;
}

/// Whether [concealed] (with [melds] sets already down) is a complete
/// hand: four sets and a pair, seven pairs, or thirteen orphans.
bool isComplete(List<int> concealed, int melds) {
  if (concealed.length != 3 * (4 - melds) + 2) return false;
  final c = countsOf(concealed);
  if (c.any((n) => n > 4)) return false;
  if (melds == 0 && (isSevenPairs(c) || isThirteenOrphans(c))) return true;
  return readings(c, 4 - melds).isNotEmpty;
}

/// The tiles that would complete [concealed] (one short of a hand), each
/// once. A tile you already hold all four of can't come.
List<int> waitsFor(List<int> concealed, int melds) {
  final c = countsOf(concealed);
  return [
    for (var t = 0; t < mjKinds; t++)
      if (c[t] < 4 && isComplete([...concealed, t], melds)) t,
  ];
}

/// How many tiles away from ready [concealed] is (with [melds] down): 0 =
/// ready (one tile from winning), -1 = complete. The usual count of sets,
/// partial sets and a pair, also seven pairs and thirteen orphans when
/// nothing's been claimed.
int shanten(List<int> concealed, int melds) {
  final c = countsOf(concealed);
  var best = _regular(c, melds);
  if (melds == 0) best = min(best, min(_pairs(c), _orphans(c)));
  return best;
}

/// Shanten from counts (faster for bots trying many hands).
int shantenOf(List<int> counts, int melds) {
  var best = _regular(counts, melds);
  if (melds == 0) best = min(best, min(_pairs(counts), _orphans(counts)));
  return best;
}

int _pairs(List<int> c) {
  var pairs = 0, kinds = 0;
  for (final n in c) {
    if (n > 0) kinds++;
    if (n >= 2) pairs++;
  }
  return 6 - pairs + max(0, 7 - kinds);
}

int _orphans(List<int> c) {
  var kinds = 0;
  var pair = false;
  for (var t = 0; t < mjKinds; t++) {
    if (!isOrphan(t) || c[t] == 0) continue;
    kinds++;
    if (c[t] >= 2) pair = true;
  }
  return 13 - kinds - (pair ? 1 : 0);
}

int _regular(List<int> counts, int melds) {
  // Each suit (and each honour on its own) splits up separately: the
  // best (sets, partials, pair) of each, cached, then combined.
  List<(int, int, int)> combos = const [(0, 0, 0)];
  for (final (start, len, suited) in _blocks) {
    if (!suited) {
      // An honour alone: a pung, a pair (as the head or a partial) or
      // nothing.
      for (var t = start; t < start + len; t++) {
        final n = counts[t];
        if (n == 0) continue;
        combos = _join(
          combos,
          n >= 3 ? const [(1, 0, 0)] : (n == 2 ? const [(0, 1, 0), (0, 0, 1)] : const [(0, 0, 0)]),
        );
      }
      continue;
    }
    var key = 0;
    for (var i = 0; i < len; i++) {
      key = key * 5 + counts[start + i];
    }
    if (key == 0) continue;
    combos = _join(
      combos,
      _suitCache[key] ??= _suitOptions([for (var i = 0; i < len; i++) counts[start + i]]),
    );
  }
  var best = 8;
  for (final (sets, partials, head) in combos) {
    final s = sets + melds;
    final usable = min<int>(partials, max<int>(0, 4 - s));
    best = min(best, 8 - 2 * s - usable - head);
  }
  return best;
}

const _blocks = [(0, 9, true), (9, 9, true), (18, 9, true), (27, 7, false)];

final _suitCache = <int, List<(int, int, int)>>{};

/// Every (sets, partials, pair) pairing of [a] and [b], one pair at most,
/// keeping only the ones no other beats.
List<(int, int, int)> _join(List<(int, int, int)> a, List<(int, int, int)> b) {
  final out = <(int, int, int)>[];
  for (final x in a) {
    for (final y in b) {
      if (x.$3 + y.$3 > 1) continue;
      out.add((x.$1 + y.$1, x.$2 + y.$2, x.$3 + y.$3));
    }
  }
  return _front(out);
}

/// Drops the options another is at least as good as in every way.
List<(int, int, int)> _front(List<(int, int, int)> all) {
  final out = <(int, int, int)>[];
  for (final x in all) {
    if (out.any((y) => y.$1 >= x.$1 && y.$2 >= x.$2 && y.$3 >= x.$3)) continue;
    out
      ..removeWhere((y) => x.$1 >= y.$1 && x.$2 >= y.$2 && x.$3 >= y.$3)
      ..add(x);
  }
  return out;
}

/// The ways one suit's nine counts split into sets, partial sets and
/// (at most) one pair as the head.
List<(int, int, int)> _suitOptions(List<int> c) {
  final found = <(int, int, int)>[];
  var sets = 0, partials = 0, head = 0;
  void go(int i) {
    while (i < 9 && c[i] == 0) {
      i++;
    }
    if (i == 9) {
      found.add((sets, partials, head));
      return;
    }
    if (c[i] >= 3) {
      c[i] -= 3;
      sets++;
      go(i);
      sets--;
      c[i] += 3;
    }
    if (i <= 6 && c[i + 1] > 0 && c[i + 2] > 0) {
      c[i]--;
      c[i + 1]--;
      c[i + 2]--;
      sets++;
      go(i);
      sets--;
      c[i]++;
      c[i + 1]++;
      c[i + 2]++;
    }
    if (c[i] >= 2) {
      c[i] -= 2;
      if (head == 0) {
        head = 1;
        go(i);
        head = 0;
      }
      partials++;
      go(i);
      partials--;
      c[i] += 2;
    }
    if (i <= 7 && c[i + 1] > 0) {
      c[i]--;
      c[i + 1]--;
      partials++;
      go(i);
      partials--;
      c[i]++;
      c[i + 1]++;
    }
    if (i <= 6 && c[i + 2] > 0) {
      c[i]--;
      c[i + 2]--;
      partials++;
      go(i);
      partials--;
      c[i]++;
      c[i + 2]++;
    }
    // The rest of this kind left on its own.
    final keep = c[i];
    c[i] = 0;
    go(i + 1);
    c[i] = keep;
  }

  go(0);
  return _front(found);
}

/// A named scoring pattern and what it's worth in fan.
class Fan {
  const Fan(this.name, this.fan);

  final String name;
  final int fan;

  @override
  String toString() => '$name $fan';
}

/// Where a win came from and what's around it, for scoring.
class WinSituation {
  const WinSituation({
    required this.seatWind,
    this.roundWind = 0,
    this.selfDrawn = false,
    this.lastTile = false,
    this.afterKong = false,
    this.flowers = const [],
  });

  /// 0 = East.
  final int seatWind;
  final int roundWind;
  final bool selfDrawn;

  /// Won on the wall's last tile (or its last discard).
  final bool lastTile;

  /// Won on the tile drawn after a kong.
  final bool afterKong;
  final List<int> flowers;
}

/// Fan at which a hand is a limit hand (the most it can score).
const limitFan = 10;

/// Points for a hand of this many fan (0 = a Chicken Hand still scores).
int pointsFor(int fan) => const [1, 2, 4, 8, 16, 24, 32, 48, 64, 96, 128][min(fan, limitFan)];

/// The best way to score a complete hand: [concealed] (winning tile
/// included) and [melds] already down.
List<Fan> scoreHand(List<int> concealed, List<Meld> melds, WinSituation s) {
  final c = countsOf(concealed);
  final candidates = <List<Fan>>[];
  final extras = _extras(melds, s);
  if (melds.isEmpty && isThirteenOrphans(c)) {
    candidates.add([const Fan('Thirteen Orphans', 13), ...extras]);
  }
  final all = [...concealed, for (final m in melds) ...m.tiles];
  if (melds.isEmpty && isSevenPairs(c)) {
    candidates.add([const Fan('Seven Pairs', 4), ..._colours(all), ...extras]);
  }
  for (final r in readings(c, 4 - melds.length)) {
    candidates.add([
      ..._sets([...melds, ...r.sets], r.pair, all, s),
      ..._colours(all),
      ...extras,
    ]);
  }
  if (candidates.isEmpty) return const [];
  List<Fan> best = candidates.first;
  for (final f in candidates.skip(1)) {
    if (totalFan(f) > totalFan(best)) best = f;
  }
  if (totalFan(best) == 0) return const [Fan('Chicken Hand', 0)];
  return best;
}

int totalFan(List<Fan> fans) => min(limitFan, fans.fold(0, (s, f) => s + f.fan));

/// Self-drawn, concealed, last tile, after a kong, own flowers.
List<Fan> _extras(List<Meld> melds, WinSituation s) => [
  if (s.selfDrawn) const Fan('Self-drawn', 1),
  if (melds.every((m) => m.concealed)) const Fan('Concealed Hand', 1),
  if (s.lastTile) const Fan('Last Tile', 1),
  if (s.afterKong) const Fan('Win on a Kong', 1),
  for (final f in s.flowers)
    if (rankOf(f) - 1 == s.seatWind) const Fan('Own Flower', 1),
];

/// Flushes and all honours.
List<Fan> _colours(List<int> all) {
  final suits = {for (final t in all) suitOf(t)};
  final honours = suits.contains(MjSuit.wind) || suits.contains(MjSuit.dragon);
  final plain = suits.where((x) => x.index < 3).length;
  if (plain == 0) return const [Fan('All Honours', 10)];
  if (plain > 1) return const [];
  return honours ? const [Fan('Half Flush', 3)] : const [Fan('Full Flush', 7)];
}

/// What the sets and pair are worth.
List<Fan> _sets(List<Meld> sets, int pair, List<int> all, WinSituation s) {
  final out = <Fan>[];
  final pungs = sets.where((m) => m.isPung).map((m) => m.tile).toList();
  final chows = sets.where((m) => !m.isPung).length;
  if (chows == 4) out.add(const Fan('All Chows', 1));
  if (pungs.length == 4) out.add(const Fan('All Pungs', 3));
  final dragons = pungs.where(isDragon).length;
  final winds = pungs.where(isWind).length;
  if (dragons == 3) {
    out.add(const Fan('Big Three Dragons', 8));
  } else {
    for (final d in pungs.where(isDragon)) {
      out.add(Fan('${tileShort(d)} Dragon', 1));
    }
    if (dragons == 2 && isDragon(pair)) out.add(const Fan('Little Three Dragons', 5));
  }
  if (winds == 4) {
    out.add(const Fan('Big Four Winds', 13));
  } else if (winds == 3 && isWind(pair)) {
    out.add(const Fan('Little Four Winds', 10));
  } else {
    if (pungs.contains(windTile(s.seatWind))) out.add(const Fan('Seat Wind', 1));
    if (pungs.contains(windTile(s.roundWind))) out.add(const Fan('Round Wind', 1));
  }
  return out;
}
