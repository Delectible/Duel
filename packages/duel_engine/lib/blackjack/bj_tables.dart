import '../difficulty.dart';
import 'blackjack.dart';

/// Seats at a blackjack table (the dealer aside).
const bjSeatCount = 5;

/// A blackjack table: its limits, how well its bots play, and (online,
/// where everyone at a table plays alike) its own house rules. Local
/// tables play your house rules instead.
class BjTable {
  const BjTable(this.id, this.name, this.min, this.max, this.difficulty, this.onlineRules, {this.stack});

  /// Its name online (`bj/{id}`).
  final String id;
  final String name;
  final int min;
  final int max;

  /// How well the bots here play (and count).
  final Difficulty difficulty;

  /// The rules at the shared table.
  final BjRules onlineRules;

  /// A home table ([HomeSetup]): everyone plays with play chips, starting
  /// with this many (refilled to it whenever they like). Null: a casino
  /// table, where bets are your pips.
  final int? stack;

  /// Play chips, not pips: nothing here touches your balance.
  bool get playChips => stack != null;

  /// Open once your balance covers a max bet (the first, and home tables,
  /// always open).
  int get unlock => playChips || id == bjTables.first.id ? 0 : max;

  bool openFor(int balance) => balance >= unlock;

  /// Chips to bet with at this table.
  List<int> get chips => [min, min * 5, min * 10];

  static BjTable? byId(String id) {
    for (final t in bjTables) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// A table doc's table (`bj/{table}`): a casino table by its id, or a
  /// home table from the setup it keeps (`home`).
  static BjTable? ofDoc(Map<Object?, Object?> doc) {
    final id = '${doc['table']}';
    if (!isHomeTable(id)) return byId(id);
    return HomeSetup.fromJson(doc['home'])?.table(id: id);
  }

  @override
  bool operator ==(Object other) =>
      other is BjTable &&
      other.id == id &&
      other.min == min &&
      other.max == max &&
      other.stack == stack &&
      other.onlineRules == onlineRules;

  @override
  int get hashCode => Object.hash(id, min, max, stack, onlineRules);
}

/// A party's home table online: `bj/home-{party}`.
String homeTableId(String party) => 'home-$party';

bool isHomeTable(String id) => id == 'home' || id.startsWith('home-');

/// The party a home table belongs to (null: a table on this phone).
String? homeTableParty(String id) => id.startsWith('home-') ? id.substring(5) : null;

/// Play chips everyone starts with at a home table.
const homeStacks = [500, 1000, 5000];

/// Bet limits at a home table (min, max).
const homeLimits = [(5, 50), (10, 100), (25, 250), (100, 1000)];

/// A home table: like the kitchen table with a box of play chips. Whoever
/// sets it up picks the starting [stack], the bet limits and the house
/// rules; nothing touches anyone's pips, and anyone can refill to the
/// starting stack between hands.
class HomeSetup {
  const HomeSetup({this.stack = 1000, this.min = 10, this.max = 100, this.rules = const BjRules()});

  final int stack;
  final int min;
  final int max;
  final BjRules rules;

  /// The setup most start with.
  static const usual = HomeSetup();

  /// The bet limits that fit [stack] (the minimum a tenth of it at most).
  static List<(int, int)> limitsFor(int stack) => [
    for (final l in homeLimits)
      if (l.$1 * 10 <= stack) l,
  ];

  bool get valid => homeStacks.contains(stack) && limitsFor(stack).contains((min, max));

  HomeSetup copyWith({int? stack, int? min, int? max, BjRules? rules}) {
    final s = stack ?? this.stack;
    var lim = (min ?? this.min, max ?? this.max);
    // A smaller stack: the limits come down to fit it.
    if (!limitsFor(s).contains(lim)) lim = limitsFor(s).last;
    return HomeSetup(stack: s, min: lim.$1, max: lim.$2, rules: rules ?? this.rules);
  }

  /// The table it makes ([id]: `home` on this phone, `home-{party}`
  /// online). Bots play at normal strength.
  BjTable table({String id = 'home'}) =>
      BjTable(id, 'Home table', min, max, Difficulty.normal, rules, stack: stack);

  Map<String, Object> toJson() => {'stack': stack, 'min': min, 'max': max, 'rules': rules.toJson()};

  /// Null unless it's one of the setups on offer.
  static HomeSetup? fromJson(Object? j) {
    if (j is! Map) return null;
    final s = HomeSetup(
      stack: j['stack'] is int ? j['stack']! as int : 0,
      min: j['min'] is int ? j['min']! as int : 0,
      max: j['max'] is int ? j['max']! as int : 0,
      rules: BjRules.fromJson(j['rules']),
    );
    return s.valid ? s : null;
  }

  @override
  bool operator ==(Object other) =>
      other is HomeSetup && other.stack == stack && other.min == min && other.max == max && other.rules == rules;

  @override
  int get hashCode => Object.hash(stack, min, max, rules);
}

/// The tables, cheapest first. Online, the cheap table plays the cheap
/// casino's rules (H17, 8 decks; blackjack still pays 3:2) and the
/// high-limit rooms the friendlier ones (fewer decks, surrender).
const bjTables = [
  BjTable(
    'corner',
    'Corner table',
    10,
    100,
    Difficulty.easy,
    BjRules(decks: 8, hitSoft17: true),
  ),
  BjTable('main', 'Main floor', 50, 500, Difficulty.normal, BjRules()),
  BjTable('high', 'High limit', 250, 2500, Difficulty.hard, BjRules(decks: 2, surrender: true)),
  BjTable(
    'vault',
    'The vault',
    1000,
    10000,
    Difficulty.hard,
    BjRules(decks: 1, surrender: true, doubleAfterSplit: false),
  ),
];
