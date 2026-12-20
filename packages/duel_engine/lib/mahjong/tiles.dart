/// Mahjong tiles as plain ints (kinds), so hands, walls and moves are
/// simple lists and JSON.
///
/// 0–8 dots 1–9, 9–17 bamboo 1–9, 18–26 characters 1–9, 27–30 the winds
/// East, South, West, North, 31–33 the dragons Red, Green, White; then the
/// bonus tiles (one of each): 34–37 flowers 1–4 (plum, orchid,
/// chrysanthemum, bamboo), 38–41 seasons 1–4 (spring, summer, autumn,
/// winter). A set has four of each of the first 34 kinds: 136 + 8 = 144.
library;

enum MjSuit { dots, bamboo, characters, wind, dragon, flower, season }

/// The kinds that make up hands (not the bonus tiles).
const mjKinds = 34;

/// Every kind incl. the bonus tiles.
const mjAllKinds = 42;

const mjEast = 27, mjSouth = 28, mjWest = 29, mjNorth = 30;
const mjRed = 31, mjGreen = 32, mjWhite = 33;

MjSuit suitOf(int t) => switch (t) {
  < 9 => MjSuit.dots,
  < 18 => MjSuit.bamboo,
  < 27 => MjSuit.characters,
  < 31 => MjSuit.wind,
  < 34 => MjSuit.dragon,
  < 38 => MjSuit.flower,
  _ => MjSuit.season,
};

/// 1–9 for the suits; 1–4 for winds (E S W N), dragons (red green white)
/// and the bonus tiles.
int rankOf(int t) => switch (t) {
  < 27 => t % 9 + 1,
  < 31 => t - 27 + 1,
  < 34 => t - 31 + 1,
  < 38 => t - 34 + 1,
  _ => t - 38 + 1,
};

bool isSuited(int t) => t < 27;
bool isHonor(int t) => t >= 27 && t < 34;
bool isBonus(int t) => t >= 34;
bool isTerminal(int t) => t < 27 && (t % 9 == 0 || t % 9 == 8);

/// Ones, nines and honours (Thirteen Orphans).
bool isOrphan(int t) => isTerminal(t) || isHonor(t);

bool isDragon(int t) => t >= 31 && t < 34;
bool isWind(int t) => t >= 27 && t < 31;

/// A wind tile for seat wind [w] (0 = East).
int windTile(int w) => mjEast + w;

const _windNames = ['East', 'South', 'West', 'North'];
const _dragonNames = ['Red', 'Green', 'White'];
const _flowerNames = ['Plum', 'Orchid', 'Chrysanthemum', 'Bamboo'];
const _seasonNames = ['Spring', 'Summer', 'Autumn', 'Winter'];

String windName(int w) => _windNames[w % 4];

/// "5 Dots", "East Wind", "Red Dragon", "Plum".
String tileName(int t) => switch (suitOf(t)) {
  MjSuit.dots => '${rankOf(t)} Dot${rankOf(t) == 1 ? '' : 's'}',
  MjSuit.bamboo => '${rankOf(t)} Bamboo',
  MjSuit.characters => '${rankOf(t)} Character${rankOf(t) == 1 ? '' : 's'}',
  MjSuit.wind => '${_windNames[rankOf(t) - 1]} Wind',
  MjSuit.dragon => '${_dragonNames[rankOf(t) - 1]} Dragon',
  MjSuit.flower => _flowerNames[rankOf(t) - 1],
  MjSuit.season => _seasonNames[rankOf(t) - 1],
};

/// Short names for tight spots: "5 Dot", "3 Bam", "7 Crak", "East", "Red".
String tileShort(int t) => switch (suitOf(t)) {
  MjSuit.dots => '${rankOf(t)} Dot',
  MjSuit.bamboo => '${rankOf(t)} Bam',
  MjSuit.characters => '${rankOf(t)} Crak',
  MjSuit.wind => _windNames[rankOf(t) - 1],
  MjSuit.dragon => _dragonNames[rankOf(t) - 1],
  MjSuit.flower => _flowerNames[rankOf(t) - 1],
  MjSuit.season => _seasonNames[rankOf(t) - 1],
};

/// Tiles from a compact string, for tests and samples: digits then a suit
/// letter, `d` dots, `b` bamboo, `c` characters, `z` honours (1–4 the
/// winds E S W N, 5–7 the dragons red green white), `f` bonus (1–4
/// flowers, 5–8 seasons). "123d 55z" = 1 2 3 Dots and two Red Dragons.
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
    final base = switch (ch) {
      'd' => 0,
      'b' => 9,
      'c' => 18,
      'z' => 27,
      'f' => 34,
      _ => throw FormatException('Bad tile letter $ch in $s'),
    };
    for (final d in digits) {
      out.add(base + d - 1);
    }
    digits.clear();
  }
  if (digits.isNotEmpty) throw FormatException('Digits without a suit in $s');
  return out;
}

/// [parseTiles] backwards: "123d55z".
String tilesCode(Iterable<int> tiles) {
  final sorted = [...tiles]..sort();
  final b = StringBuffer();
  String? letter;
  for (final t in sorted) {
    final l = switch (suitOf(t)) {
      MjSuit.dots => 'd',
      MjSuit.bamboo => 'b',
      MjSuit.characters => 'c',
      MjSuit.wind || MjSuit.dragon => 'z',
      MjSuit.flower || MjSuit.season => 'f',
    };
    if (letter != null && l != letter) b.write(letter);
    letter = l;
    b.write(switch (l) {
      'z' => t - 27 + 1,
      'f' => t - 34 + 1,
      _ => rankOf(t),
    });
  }
  if (letter != null) b.write(letter);
  return '$b';
}

/// How many of each kind (34 long; bonus tiles are left out).
List<int> countsOf(Iterable<int> tiles) {
  final c = List.filled(mjKinds, 0);
  for (final t in tiles) {
    if (t < mjKinds) c[t]++;
  }
  return c;
}

/// Sorted for showing: dots, bamboo, characters, winds, dragons.
List<int> sortTiles(Iterable<int> tiles) => [...tiles]..sort();

/// The full set, unshuffled: 4 of each kind, plus the 8 bonus tiles if
/// [bonus].
List<int> fullSet({bool bonus = true}) => [
  for (var t = 0; t < mjKinds; t++) ...[t, t, t, t],
  if (bonus)
    for (var t = mjKinds; t < mjAllKinds; t++) t,
];
