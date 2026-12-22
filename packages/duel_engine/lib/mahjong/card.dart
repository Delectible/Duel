import 'tiles.dart';

/// Duel's own card of winning hands for American Mahjong: the lines a
/// hand must match exactly to be Mahjong, in the sections American players
/// know. (The National Mah Jongg League's yearly card is theirs; this one
/// was composed for Duel.)
///
/// **The pattern language.** A line is written as groups separated by
/// spaces, the way a card prints it: `FF 2222a 4444b 6666c`.
///
/// * A group is one symbol repeated (a pair, pung, kong, quint, sextet), or
///   different symbols in a row, which are singles (`2027a`, `NEWS`).
/// * Symbols: `1`–`9` a number; `0` a Soap (the white dragon as zero);
///   `x y z u v w` the numbers n, n+1 … n+5 of a run, for any n that fits
///   (so `xxx` alone is "any number", and `xxxa xxxb` are like numbers);
///   `F` a flower; `N E W S` the winds; `D` a dragon.
/// * The letter that ends a group is its colour: `a`, `b`, `c` are three
///   *different* suits, any three (the card prints them in three colours).
///   On a `D` group the colour means the dragon that goes with that suit
///   (Soap with Dots, Green with Bams, Red with Craks); `D…?` is any
///   dragon at all.
/// * A line may limit n ([CardLine.only]: the odd numbers, say).
///
/// **Jokers** may stand in for any tile of a group of three or more,
/// never in a pair or a single. **Concealed** lines (C) can't have
/// anything exposed; for the others (X) any group of three or more may
/// have been called and exposed.
///
/// Every way of filling a line in (suits, n, the free dragon) is a
/// [CardInstance]: plain counts of tile kinds. The matcher
/// ([CardInstance.distance]) and the bots work on those.
enum CardSection {
  year('2027'),
  evens('2468'),
  like('Any Like Numbers'),
  sums('Lucky Sums'),
  quints('Quints'),
  runs('Consecutive Run'),
  odds('13579'),
  winds('Winds & Dragons'),
  threes('369'),
  pairs('Singles & Pairs');

  const CardSection(this.title);

  final String title;
}

/// One group of a line as the card shows it.
class CardGroup {
  const CardGroup(this.symbols, this.colour);

  /// What's printed: '2222', '2027', 'NEWS', 'DDD', 'FF'.
  final String symbols;

  /// 0, 1, 2: the line's first, second, third suit; -1 no suit (flowers,
  /// winds, zeros); 3 any dragon.
  final int colour;

  int get size => symbols.length;

  /// One tile repeated (a pair, pung, kong…), not singles in a row.
  bool get same => symbols.split('').toSet().length == 1;

  /// Three or more of one tile: jokers may fill it, and it can be called.
  bool get joker => same && size >= 3;
}

/// A group a tile kind must fill in a [CardInstance].
class Need {
  const Need(this.kind, this.count, this.group);

  final int kind;
  final int count;

  /// A pung, kong, quint or sextet: jokers allowed, may be exposed.
  /// False: singles and pairs, naturals only.
  final bool group;
}

/// A line of the card.
class CardLine {
  CardLine(
    this.id,
    this.section,
    this.pattern,
    this.value, {
    this.concealed = false,
    this.note = '',
    this.only,
  }) : groups = _parse(pattern) {
    instances = _expand();
  }

  /// 'year.1', 'runs.3': stable (saved pins, online).
  final String id;
  final CardSection section;
  final String pattern;

  /// What it pays (25–75).
  final int value;

  /// C: nothing may be exposed (the last tile may still be a discard).
  final bool concealed;

  /// The small print: which suits, which numbers.
  final String note;

  /// The values n may take (null: any that keeps the run in 1–9).
  final Set<int>? only;

  final List<CardGroup> groups;
  late final List<CardInstance> instances;

  /// Only singles and pairs: no joker can be used, so there's no bonus
  /// for doing without.
  bool get pairsOnly => groups.every((g) => !g.joker);

  /// The n the card prints the line with.
  int get shownN => only?.first ?? 1;

  /// The line as the card prints it: each group's symbols with the run's
  /// letters filled in from [n].
  List<String> printed([int? n]) => [for (final g in groups) _fill(g.symbols, n ?? shownN)];

  static String _fill(String symbols, int n) => symbols.split('').map((s) {
    final off = _offsets.indexOf(s);
    return off < 0 ? s : '${n + off}';
  }).join();

  static const _offsets = 'xyzuvw';

  static List<CardGroup> _parse(String pattern) {
    final out = <CardGroup>[];
    for (final token in pattern.split(' ')) {
      final m = RegExp(r'^([0-9xyzuvwFNEWSD]+)([abc?])?$').firstMatch(token);
      if (m == null) throw FormatException('Bad group "$token" in "$pattern"');
      final symbols = m[1]!;
      final colour = switch (m[2]) {
        'a' => 0,
        'b' => 1,
        'c' => 2,
        '?' => 3,
        _ => -1,
      };
      final suited = symbols.contains(RegExp('[1-9xyzuvwD]'));
      if (suited != (colour >= 0)) throw FormatException('"$token" in "$pattern": colour?');
      if ((colour == 3) != (symbols.contains('D') && m[2] == '?')) {
        throw FormatException('"$token" in "$pattern": ? is for dragons');
      }
      out.add(CardGroup(symbols, colour));
    }
    return out;
  }

  /// The kind [symbol] of a group in [colour] is, with these choices.
  static int _kind(String symbol, int colour, List<int> suits, int n, int dragon) {
    switch (symbol) {
      case 'F':
        return mjFlower;
      case 'E':
        return mjEast;
      case 'S':
        return mjSouth;
      case 'W':
        return mjWest;
      case 'N':
        return mjNorth;
      case '0':
        return mjSoap;
      case 'D':
        return colour == 3 ? mjRed + dragon : dragonOfSuit[suits[colour]];
    }
    final off = _offsets.indexOf(symbol);
    final number = off >= 0 ? n + off : int.parse(symbol);
    return suits[colour] * 9 + number - 1;
  }

  List<CardInstance> _expand() {
    final colours = {
      for (final g in groups)
        if (g.colour >= 0 && g.colour < 3) g.colour,
    };
    final suitChoices = <List<int>>[];
    for (var a = 0; a < 3; a++) {
      for (var b = 0; b < 3; b++) {
        for (var c = 0; c < 3; c++) {
          if (a == b || a == c || b == c) continue;
          suitChoices.add([a, b, c]);
        }
      }
    }
    var top = -1;
    for (final g in groups) {
      for (final s in g.symbols.split('')) {
        final off = _offsets.indexOf(s);
        if (off > top) top = off;
      }
    }
    final ns = top < 0
        ? const [1]
        : [
            for (var n = 1; n + top <= 9; n++)
              if (only?.contains(n) ?? true) n,
          ];
    final dragons = groups.any((g) => g.colour == 3) ? const [0, 1, 2] : const [0];
    final seen = <String>{};
    final out = <CardInstance>[];
    for (final suits in suitChoices) {
      for (final n in ns) {
        for (final dragon in dragons) {
          final shown = <int>[];
          final counts = <int, int>{};
          final grouped = <int>{};
          for (final g in groups) {
            for (final s in g.symbols.split('')) {
              final k = _kind(s, g.colour, suits, n, dragon);
              shown.add(k);
              counts[k] = (counts[k] ?? 0) + 1;
              if (g.joker) grouped.add(k);
            }
          }
          final kinds = counts.keys.toList()..sort();
          final key = kinds.map((k) => '$k:${counts[k]}${grouped.contains(k) ? 'g' : ''}').join(',');
          if (!seen.add(key)) continue;
          out.add(
            CardInstance._(
              this,
              out.length,
              [for (final k in kinds) Need(k, counts[k]!, grouped.contains(k))],
              shown,
              n,
            ),
          );
        }
      }
    }
    // Which suits are which doesn't matter to a line with no colours.
    if (colours.isEmpty && dragons.length == 1) assert(out.length == 1);
    return out;
  }

  @override
  String toString() => '$id ${printed().join(' ')}';
}

/// A group laid face up on a rack: a discard called, with what completed
/// it. [tiles] are the real tiles, jokers among them.
class Exposure {
  Exposure(this.kind, this.tiles);

  /// What it's a group of.
  final int kind;
  final List<int> tiles;

  int get size => tiles.length;
  int get jokers => tiles.where(isJoker).length;

  Map<String, Object?> toJson() => {'k': kind, 't': tiles};

  @override
  String toString() => '${groupName(size)} of ${kindName(kind)}';
}

/// A distance no hand can close: the line can't be made from here.
const mjNever = 99;

/// One way of filling a [CardLine] in: exact counts of tile kinds.
class CardInstance {
  CardInstance._(this.line, this.index, this.needs, this.shown, this.n)
    : _kinds = [for (final x in needs) x.kind],
      _counts = [for (final x in needs) x.count],
      _group = [for (final x in needs) x.group];

  final CardLine line;

  /// Its place in [CardLine.instances].
  final int index;
  final List<Need> needs;

  /// The 14 kinds in the card's order, group by group (to show it).
  final List<int> shown;

  /// The run's n it was filled in with.
  final int n;

  final List<int> _kinds, _counts;
  final List<bool> _group;

  /// How many of [kind] it takes (0: none).
  int needOf(int kind) {
    final i = _kinds.indexOf(kind);
    return i < 0 ? 0 : _counts[i];
  }

  /// Whether [kind] is a group of three or more here (jokers, calls).
  bool groupOf(int kind) {
    final i = _kinds.indexOf(kind);
    return i >= 0 && _group[i];
  }

  /// Whether [exposed] can all be part of this hand: an X line, each
  /// exposure one of its groups, the same size.
  bool fits(List<Exposure> exposed) {
    if (exposed.isEmpty) return true;
    if (line.concealed) return false;
    for (final e in exposed) {
      final i = _kinds.indexOf(e.kind);
      if (i < 0 || !_group[i] || _counts[i] != e.size) return false;
    }
    return true;
  }

  /// How many tiles a hand is from completing this: [counts] the kinds
  /// held (not exposed; jokers under [mjJoker]), [exposed] the groups
  /// already laid down. Jokers held fill groups of three or more only.
  /// [mjNever] when the exposures rule it out. 0 with 14 tiles is Mahjong.
  int distance(List<int> counts, List<Exposure> exposed) {
    if (!fits(exposed)) return mjNever;
    var hard = 0, soft = 0;
    for (var i = 0; i < _kinds.length; i++) {
      final k = _kinds[i];
      if (exposed.isNotEmpty && exposed.any((e) => e.kind == k)) continue;
      final missing = _counts[i] - counts[k];
      if (missing <= 0) continue;
      if (_group[i]) {
        soft += missing;
      } else {
        hard += missing;
      }
    }
    final left = soft - counts[mjJoker];
    return hard + (left > 0 ? left : 0);
  }

  /// Whether a hand of exactly these tiles (and exposures) is this line.
  bool completes(List<int> counts, List<Exposure> exposed) {
    var total = 0;
    for (final c in counts) {
      total += c;
    }
    for (final e in exposed) {
      total += e.size;
    }
    return total == 14 && distance(counts, exposed) == 0;
  }

  @override
  String toString() => '${line.id}#$index ${tilesCode(shown)}';
}

/// A card: its lines, and every instance of them.
class MjCard {
  MjCard(this.name, this.lines) : instances = [for (final l in lines) ...l.instances] {
    for (final l in lines) {
      if (byId.containsKey(l.id)) throw StateError('Two lines called ${l.id}');
      byId[l.id] = l;
    }
  }

  final String name;
  final List<CardLine> lines;
  final List<CardInstance> instances;
  final Map<String, CardLine> byId = {};

  List<CardLine> section(CardSection s) => [
    for (final l in lines)
      if (l.section == s) l,
  ];

  /// The best line a complete hand makes (the highest paying), or null if
  /// it isn't Mahjong.
  CardInstance? winning(List<int> counts, List<Exposure> exposed) {
    CardInstance? best;
    for (final i in instances) {
      if (best != null && i.line.value <= best.line.value) continue;
      if (i.completes(counts, exposed)) best = i;
    }
    return best;
  }

  /// The closest instance of [line] to a hand and how far it is.
  (CardInstance, int) closest(CardLine line, List<int> counts, List<Exposure> exposed) {
    var best = line.instances.first;
    var least = mjNever + 1;
    for (final i in line.instances) {
      final d = i.distance(counts, exposed);
      if (d < least) (best, least) = (i, d);
    }
    return (best, least);
  }

  /// What's wrong with the card, if anything (a test keeps this empty):
  /// lines that aren't 14 tiles, can't be made from one set, or use a
  /// tile in two groups.
  List<String> problems() {
    final out = <String>[];
    for (final l in lines) {
      if (l.value < 25 || l.value > 75 || l.value % 5 != 0) out.add('${l.id}: value ${l.value}');
      if (l.instances.isEmpty) out.add('${l.id}: no way to make it');
      for (final i in l.instances) {
        final total = i.needs.fold(0, (a, x) => a + x.count);
        if (total != 14) out.add('$i: $total tiles');
        var jokers = 0;
        for (final x in i.needs) {
          final have = copiesOf(x.kind);
          if (x.group) {
            if (x.count > 6) out.add('$i: ${x.count} of ${kindName(x.kind)}');
            if (x.count > have) jokers += x.count - have;
          } else if (x.count > have) {
            out.add('$i: ${x.count} single ${kindName(x.kind)}');
          }
        }
        if (jokers > 8) out.add('$i: needs $jokers jokers');
        // A tile in a group of three or more must be only there: the
        // matcher counts kinds.
        final symbols = <int, Set<int>>{};
        var at = 0;
        for (final (gi, g) in l.groups.indexed) {
          for (var s = 0; s < g.size; s++) {
            (symbols[i.shown[at++]] ??= {}).add(g.joker ? gi : -1);
          }
        }
        for (final e in symbols.entries) {
          if (e.value.length > 1) out.add('$i: ${kindName(e.key)} in two groups');
        }
      }
    }
    return out;
  }
}

CardLine _l(
  String id,
  CardSection s,
  String pattern,
  int value, {
  bool c = false,
  String note = '',
  Set<int>? only,
}) => CardLine(id, s, pattern, value, concealed: c, note: note, only: only);

/// Duel's card for 2027.
final duelCard = MjCard('Duel 2027', [
  // --- 2027 -----------------------------------------------------------------
  _l('year.1', CardSection.year, 'FF 2027a 2222b 7777b', 25, note: 'Any 2 suits'),
  _l('year.2', CardSection.year, 'FF 2222a 0000 7777a', 30, note: 'Any 1 suit'),
  _l('year.3', CardSection.year, 'NNN EEE 2027a WW SS', 25, note: 'Any 1 suit'),
  _l('year.4', CardSection.year, '2027a 2027b 222c 777c', 35, c: true, note: 'Any 3 suits'),
  // --- 2468 -----------------------------------------------------------------
  _l('evens.1', CardSection.evens, '222a 444a 6666b 8888b', 30, note: 'Any 2 suits'),
  _l('evens.2', CardSection.evens, '2222a 4444a 6666a 88a', 30, note: 'Any 1 suit'),
  _l('evens.3', CardSection.evens, '2222a DDDa 8888b DDDb', 30, note: 'Any 2 suits, their own dragons'),
  _l('evens.4', CardSection.evens, '22a 44a 666b 888b DDDDc', 25, note: 'Any 3 suits'),
  _l('evens.5', CardSection.evens, 'FF 2468a 4444b 6666b', 25, note: 'Any 2 suits'),
  _l('evens.6', CardSection.evens, '222a 444a 666b 888b 22c', 35, c: true, note: 'Any 3 suits'),
  // --- Any Like Numbers -------------------------------------------------------
  _l('like.1', CardSection.like, 'FF xxxxa xxxxb xxxxc', 30, note: 'Any number, 3 suits'),
  _l('like.2', CardSection.like, 'xxxa xxxb xxxxc DDDDc', 25, note: 'Any number, the kong\'s own dragon'),
  _l('like.3', CardSection.like, 'FF xxxa xxxb xxxc DDD?', 30, c: true, note: 'Any number, any dragon'),
  // --- Lucky Sums -------------------------------------------------------------
  _l('sums.1', CardSection.sums, 'FFFF 333a 444a 7777b', 25, note: '3 + 4 = 7, any 2 suits'),
  _l('sums.2', CardSection.sums, '1111a 2222a 3333b 33c', 30, note: '1 + 2 = 3, any 3 suits'),
  _l('sums.3', CardSection.sums, 'FFFF 222a 666a 88b 88c', 35, c: true, note: '2 + 6 = 8, any 3 suits'),
  // --- Quints -----------------------------------------------------------------
  _l('quints.1', CardSection.quints, 'FFFF xxxxxa xxxxxb', 45, note: 'Any number, 2 suits'),
  _l('quints.2', CardSection.quints, 'FFFFF DDDD? xxxxxa', 40, note: 'Any dragon, any number'),
  _l('quints.3', CardSection.quints, 'xxxxxa yyyyb zzzzzc', 45, note: 'Any run of 3, 3 suits'),
  _l('quints.4', CardSection.quints, 'FF xxxxxa yya zzzzza', 45, note: 'Any run of 3, 1 suit'),
  // --- Consecutive Run ----------------------------------------------------------
  _l('runs.1', CardSection.runs, 'xxa yyya zzzza uuua vva', 25, note: 'Any run of 5, 1 suit'),
  _l('runs.2', CardSection.runs, 'FF xxxxa yyyya zzzza', 30, note: 'Any run of 3, 1 suit'),
  _l('runs.3', CardSection.runs, 'xxxa yyya zzzzb uuuub', 25, note: 'Any run of 4, 2 suits'),
  _l('runs.4', CardSection.runs, 'FF xxxxa yyyyb zzzzc', 25, note: 'Any run of 3, 3 suits'),
  _l('runs.5', CardSection.runs, 'FF xxxxa yya zzzzb uub', 25, note: 'Any run of 4, 2 suits'),
  _l('runs.6', CardSection.runs, 'xxa yya zzza uuua vvvva', 35, c: true, note: 'Any run of 5, 1 suit'),
  _l('runs.7', CardSection.runs, 'xxxxa yyya zzzza xyzb', 30, c: true, note: 'Any run of 3, 2 suits'),
  // --- 13579 --------------------------------------------------------------------
  _l('odds.1', CardSection.odds, '11a 333a 5555a 777a 99a', 30, note: 'Any 1 suit'),
  _l('odds.2', CardSection.odds, 'FF 1111a 5555b 9999c', 30, note: 'Any 3 suits'),
  _l('odds.3', CardSection.odds, '111a 333a 555b 777b 99c', 25, note: 'Any 3 suits'),
  _l('odds.4', CardSection.odds, '1111a 33a 55b 77b 9999c', 30, note: 'Any 3 suits'),
  _l('odds.5', CardSection.odds, 'FF 13579a 555b 5555c', 25, note: 'Any 3 suits'),
  _l('odds.6', CardSection.odds, '111a 333a 555a 777a 99a', 35, c: true, note: 'Any 1 suit'),
  // --- Winds & Dragons ------------------------------------------------------------
  _l('winds.1', CardSection.winds, 'NNNN EEE WWW SSSS', 30),
  _l('winds.2', CardSection.winds, 'FF NNNN SSSS DDDDa', 30, note: 'Any dragon'),
  _l('winds.3', CardSection.winds, 'NNN EEE WWW SSS DDa', 25, note: 'Any dragon'),
  _l('winds.4', CardSection.winds, 'FFFF DDDa DDDDb DDDc', 30, note: 'All three dragons'),
  _l('winds.5', CardSection.winds, 'NN EEE WWW SS xxxxa', 25, note: 'Any kong'),
  _l('winds.6', CardSection.winds, 'NEWS FFFF DDDa DDDb', 30, c: true, note: 'Any 2 dragons'),
  // --- 369 ------------------------------------------------------------------------
  _l('threes.1', CardSection.threes, '333a 666a 6666b 9999b', 30, note: 'Any 2 suits'),
  _l('threes.2', CardSection.threes, 'FF 3333a 6666b 9999c', 30, note: 'Any 3 suits'),
  _l('threes.3', CardSection.threes, 'FF 333a 666a 999a DDDa', 25, note: 'Any 1 suit, its own dragon'),
  _l('threes.4', CardSection.threes, '33a 66a 99a 3333b 9999c', 30, note: 'Any 3 suits'),
  _l('threes.5', CardSection.threes, '333a 666a 999a 369b 99c', 30, c: true, note: 'Any 3 suits'),
  // --- Singles & Pairs ----------------------------------------------------------------
  _l('pairs.1', CardSection.pairs, 'NN EE WW SS xxa xxb xxc', 50, c: true, note: 'Any number, 3 suits'),
  _l('pairs.2', CardSection.pairs, 'FF xxa yya zza uua vva wwa', 50, c: true, note: 'Any run of 6, 1 suit'),
  _l('pairs.3', CardSection.pairs, 'FF 22a 44a 66a 88a 22b 88b', 50, c: true, note: 'Any 2 suits'),
  _l(
    'pairs.4',
    CardSection.pairs,
    'FF 11a 33a 55a 77a 99a DDa',
    60,
    c: true,
    note: 'Any 1 suit, its own dragon',
  ),
  _l('pairs.5', CardSection.pairs, 'FF NN EE WW SS DDa DDb', 60, c: true, note: 'Any 2 dragons'),
  _l('pairs.6', CardSection.pairs, 'FF 2027a 2027b 2027c', 75, c: true, note: 'All 3 suits'),
]);
