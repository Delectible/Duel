/// American Mahjong tiles as plain ints, so hands, walls and moves are
/// simple lists and JSON.
///
/// A set has 152 tiles: 0–8 Dots 1–9, 9–17 Bams 1–9, 18–26 Craks 1–9,
/// 27–30 the winds East, South, West, North, 31–33 the dragons Red, Green
/// and White (Soap, which also stands for 0), four of each; 34–41 the
/// eight Flowers (eight pictures, all the same tile in play); 42 the
/// Joker, eight of them.
///
/// The card and the matcher count in *kinds* ([kindOf]): the 34 above,
/// then [mjFlower] for any flower and [mjJoker].
library;

enum MjSuit { dots, bams, craks, wind, dragon, flower, joker }

/// Kinds a hand is counted in: 34 suited and honour tiles, Flower, Joker.
const mjKinds = 36;

/// Different tiles in the box (the eight flowers each have a picture).
const mjTiles = 43;

/// Tiles in a full set.
const mjSetSize = 152;

const mjEast = 27, mjSouth = 28, mjWest = 29, mjNorth = 30;
const mjRed = 31, mjGreen = 32, mjSoap = 33;

/// The kind every flower counts as, and the first flower tile.
const mjFlower = 34;

/// The Joker's kind, and its tile.
const mjJoker = 35;
const mjJokerTile = 42;

/// What [tile] counts as: itself, [mjFlower] for the eight flowers,
/// [mjJoker] for a joker.
int kindOf(int tile) => tile < mjFlower ? tile : (tile < mjJokerTile ? mjFlower : mjJoker);

bool isJoker(int tile) => tile == mjJokerTile;
bool isFlower(int tile) => tile >= mjFlower && tile < mjJokerTile;

/// A tile of [kind] (the first flower for [mjFlower]).
int tileOfKind(int kind) => kind == mjJoker ? mjJokerTile : kind;

MjSuit suitOf(int tile) => switch (tile) {
  < 9 => MjSuit.dots,
  < 18 => MjSuit.bams,
  < 27 => MjSuit.craks,
  < 31 => MjSuit.wind,
  < 34 => MjSuit.dragon,
  < 42 => MjSuit.flower,
  _ => MjSuit.joker,
};

/// 1–9 for the suits; 1–4 for winds (E S W N); 1–3 for dragons (red,
/// green, soap); 1–8 for the flowers; 0 for a joker.
int rankOf(int tile) => switch (tile) {
  < 27 => tile % 9 + 1,
  < 31 => tile - 27 + 1,
  < 34 => tile - 31 + 1,
  < 42 => tile - 34 + 1,
  _ => 0,
};

bool isSuited(int tile) => tile < 27;
bool isDragon(int tile) => tile >= 31 && tile < 34;
bool isWind(int tile) => tile >= 27 && tile < 31;

/// The suit (0 dots, 1 bams, 2 craks) a dragon goes with: Soap with Dots,
/// Green with Bams, Red with Craks.
const dragonOfSuit = [mjSoap, mjGreen, mjRed];

/// How many of [kind] a set holds.
int copiesOf(int kind) => kind >= mjFlower ? 8 : 4;

const _windNames = ['East', 'South', 'West', 'North'];
const _dragonNames = ['Red Dragon', 'Green Dragon', 'Soap'];

String windName(int w) => _windNames[w % 4];

/// "5 Dot", "3 Bam", "7 Crak", "East", "Red Dragon", "Soap", "Flower",
/// "Joker".
String tileName(int tile) => switch (suitOf(tile)) {
  MjSuit.dots => '${rankOf(tile)} Dot',
  MjSuit.bams => '${rankOf(tile)} Bam',
  MjSuit.craks => '${rankOf(tile)} Crak',
  MjSuit.wind => _windNames[rankOf(tile) - 1],
  MjSuit.dragon => _dragonNames[rankOf(tile) - 1],
  MjSuit.flower => 'Flower',
  MjSuit.joker => 'Joker',
};

/// [tileName] for a kind.
String kindName(int kind) => tileName(tileOfKind(kind));

/// "Pung", "Kong", "Quint", "Sextet" for groups of 3 to 6 ("Pair",
/// "Single" below).
String groupName(int size) => const ['', 'Single', 'Pair', 'Pung', 'Kong', 'Quint', 'Sextet'][size];

/// Tiles from a compact string, for tests and samples: digits then a
/// letter, `d` dots, `b` bams, `c` craks, `z` honours (1–4 the winds
/// E S W N, 5–7 the dragons red, green, soap), `f` flowers (1–8), `j`
/// jokers (any digit, one each). "123d 55z 1f 00j" = 1 2 3 Dot, two Red
/// Dragons, a flower and two jokers.
List<int> parseTiles(String s) {
  final out = <int>[];
  final digits = <int>[];
  for (final ch in s.split('')) {
    final d = int.tryParse(ch);
    if (d != null) {
      digits.add(d);
      continue;
    }
    if (ch.trim().isEmpty) continue;
    for (final d in digits) {
      out.add(switch (ch) {
        'd' => d - 1,
        'b' => 9 + d - 1,
        'c' => 18 + d - 1,
        'z' => 27 + d - 1,
        'f' => 34 + d - 1,
        'j' => mjJokerTile,
        _ => throw FormatException('Bad tile letter $ch in $s'),
      });
    }
    digits.clear();
  }
  if (digits.isNotEmpty) throw FormatException('Digits without a suit in $s');
  return out;
}

/// [parseTiles] backwards: "123d55z1f00j".
String tilesCode(Iterable<int> tiles) {
  final sorted = [...tiles]..sort();
  final b = StringBuffer();
  String? letter;
  for (final t in sorted) {
    final l = switch (suitOf(t)) {
      MjSuit.dots => 'd',
      MjSuit.bams => 'b',
      MjSuit.craks => 'c',
      MjSuit.wind || MjSuit.dragon => 'z',
      MjSuit.flower => 'f',
      MjSuit.joker => 'j',
    };
    if (letter != null && l != letter) b.write(letter);
    letter = l;
    b.write(switch (l) {
      'z' => t - 27 + 1,
      'f' => t - 34 + 1,
      'j' => 0,
      _ => rankOf(t),
    });
  }
  if (letter != null) b.write(letter);
  return '$b';
}

/// How many of each kind ([mjKinds] long).
List<int> countsOf(Iterable<int> tiles) {
  final c = List.filled(mjKinds, 0);
  for (final t in tiles) {
    c[kindOf(t)]++;
  }
  return c;
}

/// Where a tile sorts on a rack: flowers, the suits (Bams, Craks, Dots),
/// winds N E W S, dragons, jokers last.
int _rackOrder(int t) => switch (suitOf(t)) {
  MjSuit.flower => t - 34,
  MjSuit.bams => 10 + (t - 9),
  MjSuit.craks => 20 + (t - 18),
  MjSuit.dots => 30 + t,
  MjSuit.wind => 40 + const [1, 3, 2, 0][t - 27],
  MjSuit.dragon => 50 + (t - 31),
  MjSuit.joker => 60,
};

/// Sorted for a rack: flowers, Bams, Craks, Dots, winds (N E W S),
/// dragons, jokers.
List<int> sortTiles(Iterable<int> tiles) => [...tiles]..sort((a, b) => _rackOrder(a) - _rackOrder(b));

/// The full set, unshuffled: 152 tiles.
List<int> fullSet() => [
  for (var t = 0; t < mjFlower; t++) ...[t, t, t, t],
  for (var t = mjFlower; t < mjJokerTile; t++) t,
  for (var i = 0; i < 8; i++) mjJokerTile,
];
