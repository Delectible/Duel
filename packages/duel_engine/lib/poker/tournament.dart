import 'dart:math';

import 'bot.dart';
import 'poker_hand.dart';
import 'reads.dart';
import 'sit_and_go.dart';

/// Six seats a table; the lounge's tournament is three tables (18 players).
const tournamentSeats = 6, tournamentTables = 3, tournamentPlayers = tournamentTables * tournamentSeats;

/// Field sizes a party can pick (2, 3 or 5 tables).
const tournamentFields = [12, 18, 27];

/// Tables for a field of [field] players (six a table, the last ones a
/// little short).
int tablesFor(int field) => (field + tournamentSeats - 1) ~/ tournamentSeats;

/// One player in a tournament: where they sit and their chips. [style]
/// null is a person (you, offline; [id] is their uid online).
class Entrant {
  Entrant({
    required this.name,
    required this.look,
    required this.style,
    required this.stack,
    required this.table,
    required this.seat,
    this.place,
    this.id,
    this.avatar,
    this.waiting = false,
    this.away = false,
    this.left = false,
    this.autoFolds = 0,
    this.autoChecks = 0,
  });

  final String name;

  /// Their face's look (a [Look] name in the app).
  final String look;

  /// How they play (a [BotStyle] name); null for a person.
  final String? style;

  /// A person's uid (online).
  final String? id;

  /// A person's face (online), as the app's JSON.
  final Map<String, Object?>? avatar;

  int stack;
  int table;
  int seat;

  /// Finishing place once out (1 for the winner).
  int? place;

  /// Moved to this table in the middle of its hand: dealt in from the next.
  bool waiting;

  /// A person sitting out (gone quiet, or their clock ran out): their turns
  /// are played at once (check, else fold), as in a real tournament, until
  /// they're back.
  bool away;

  /// A person who left the tournament (online): away until they come back.
  bool left;

  /// Hands folded for this person (away, or their clock ran out): their
  /// phone tells them so when they're back.
  int autoFolds;

  /// Turns checked for them.
  int autoChecks;

  void _playedFor(MoveKind kind) => kind == MoveKind.fold ? autoFolds++ : autoChecks++;

  /// You (offline: the one person).
  bool get you => style == null && id == null;
  bool get person => style == null;

  /// Still has chips.
  bool get live => stack > 0;

  BotStyle get botStyle => BotStyle.values.asNameMap()[style] ?? BotStyle.shark;

  Map<String, Object?> toJson() => {
    'n': name,
    'l': look,
    'st': style,
    's': stack,
    't': table,
    'seat': seat,
    'p': place,
    if (id != null) 'id': id,
    if (avatar != null) 'av': avatar,
    if (waiting) 'w': true,
    if (away) 'a': true,
    if (left) 'x': true,
    if (autoFolds > 0) 'af': autoFolds,
    if (autoChecks > 0) 'ac': autoChecks,
  };

  static Entrant fromJson(Map<String, Object?> j) => Entrant(
    name: j['n']! as String,
    look: j['l']! as String,
    style: j['st'] as String?,
    stack: j['s']! as int,
    table: j['t']! as int,
    seat: j['seat']! as int,
    place: j['p'] as int?,
    id: j['id'] as String?,
    avatar: (j['av'] as Map?)?.cast<String, Object?>(),
    waiting: j['w'] == true,
    away: j['a'] == true,
    left: j['x'] == true,
    autoFolds: j['af'] as int? ?? 0,
    autoChecks: j['ac'] as int? ?? 0,
  );
}

/// One hand at a tournament table, as it's played out on the clock. The
/// moves are worked out as soon as they can be (the bots' at once, up to a
/// person's turn), each with the time it shows on screen ([t]); the hand
/// is over for the table at [ends]. A table with nobody to wait for works a
/// whole hand out when it's dealt, and the phones watching play it back.
class LiveHand {
  LiveHand({
    required this.no,
    required this.seats,
    required this.stacks,
    required this.button,
    required this.sb,
    required this.bb,
    required this.at,
    this.seed,
    List<List<int>>? moves,
    int? t,
    this.ends,
    this.shownStreet = 0,
    this.settled = false,
    List<String>? board,
    Map<int, List<String>>? shown,
    this.won,
    this.after,
    this.best,
    this.holes,
    this.variant = PokerVariant.holdem,
    this.drawn,
    Set<int>? ready,
  }) : moves = moves ?? [],
       t = t ?? at + dealMs(seats.length, variant),
       board = board ?? [],
       shown = shown ?? {},
       ready = ready ?? {};

  /// The hand's number at its table.
  final int no;

  /// The shuffle (secret: only the referee, or the phone running the
  /// tournament, has it).
  final int? seed;

  /// Table seats dealt in, and their chips when it was dealt.
  final List<int> seats;
  final List<int> stacks;

  /// The button's table seat.
  final int button;
  final int sb, bb;

  /// When it was dealt.
  final int at;

  /// Each move: [kind, amount, tempo% (bots; -1 a person's)].
  final List<List<int>> moves;

  /// When the last move shows on screen.
  int t;

  /// When it's over on screen (null while it's being played).
  int? ends;

  /// How far the street timing has got (index of [Street]).
  int shownStreet;

  /// Its chips are back with the players (and who went out is placed).
  bool settled;

  /// The board so far, the cards turned up at the showdown (by table
  /// seat), and what each seat won (once it's over).
  List<String> board;
  Map<int, List<String>> shown;
  Map<int, int>? won;

  /// Everyone's chips at the end (by hand index), once it's over.
  List<int>? after;

  /// The winning hand, in words (a showdown).
  String? best;

  /// Everyone's own cards as dealt, by table seat (secret).
  Map<int, List<String>>? holes;

  /// Hold'em or five-card draw.
  final PokerVariant variant;

  /// Five-card draw: the cards of everyone who's had their swap (secret).
  Map<int, List<String>>? drawn;

  /// Table seats whose person has seen it played out and asked for the
  /// next hand ([Tournament.next]).
  Set<int> ready;

  bool get over => ends != null;

  /// Time for the cards to go round before anyone acts.
  static int dealMs(int players, [PokerVariant variant = PokerVariant.holdem]) =>
      500 + players * variant.cards * dealGap(variant) + 350;

  /// Time between cards in the deal (five each go out quicker).
  static int dealGap(PokerVariant variant) => variant == PokerVariant.draw ? 55 : 90;

  Map<String, Object?> toJson({bool secret = true}) => {
    'no': no,
    if (secret && seed != null) 'seed': seed,
    'seats': seats,
    'stacks': stacks,
    'button': button,
    'sb': sb,
    'bb': bb,
    'at': at,
    'moves': moves,
    't': t,
    'ends': ends,
    'ss': shownStreet,
    if (settled) 'done': true,
    'board': board,
    'shown': {for (final e in shown.entries) '${e.key}': e.value},
    if (won != null) 'won': {for (final e in won!.entries) '${e.key}': e.value},
    if (after != null) 'after': after,
    if (best != null) 'best': best,
    if (secret && holes != null) 'holes': {for (final e in holes!.entries) '${e.key}': e.value},
    if (variant != PokerVariant.holdem) 'g': variant.name,
    if (secret && drawn != null) 'drawn': {for (final e in drawn!.entries) '${e.key}': e.value},
    if (ready.isNotEmpty) 'rd': (ready.toList()..sort()),
  };

  static Map<int, List<String>> _cards(Object? m) => {
    for (final e in ((m as Map?) ?? const {}).entries)
      int.parse('${e.key}'): [for (final c in e.value as List) '$c'],
  };

  static LiveHand fromJson(Map<String, Object?> j) => LiveHand(
    no: j['no']! as int,
    seed: j['seed'] as int?,
    seats: [...(j['seats']! as List).cast<int>()],
    stacks: [...(j['stacks']! as List).cast<int>()],
    button: j['button']! as int,
    sb: j['sb']! as int,
    bb: j['bb']! as int,
    at: j['at']! as int,
    moves: [for (final m in (j['moves'] as List?) ?? const []) (m as List).cast<int>().toList()],
    t: j['t'] as int?,
    ends: j['ends'] as int?,
    shownStreet: j['ss'] as int? ?? 0,
    settled: j['done'] == true,
    board: [for (final c in (j['board'] as List?) ?? const []) '$c'],
    shown: _cards(j['shown']),
    won: j['won'] == null
        ? null
        : {for (final e in (j['won']! as Map).entries) int.parse('${e.key}'): e.value as int},
    after: (j['after'] as List?)?.cast<int>().toList(),
    best: j['best'] as String?,
    holes: j['holes'] == null ? null : _cards(j['holes']),
    variant: PokerVariant.values.asNameMap()[j['g']] ?? PokerVariant.holdem,
    drawn: j['drawn'] == null ? null : _cards(j['drawn']),
    ready: {...((j['rd'] as List?) ?? const []).cast<int>()},
  );

  /// The hand rebuilt from its shuffle and moves (needs [seed]), with the
  /// table's read of it for the bots. [advance]: dealt on to the next
  /// decision.
  ({PokerHand h, TableReads reads}) replay({bool advance = true}) {
    final h = PokerHand(
      players: [for (final (k, s) in seats.indexed) HandPlayer(seat: s, stack: stacks[k])],
      button: seats.indexOf(button),
      smallBlind: sb,
      bigBlind: bb,
      rng: Random(seed!),
      variant: variant,
    );
    final reads = TableReads(tournamentSeats)..startHand(h, seats);
    for (final m in moves) {
      _deal(h);
      final move = toMove(MoveKind.values[m[0]], m[1]);
      reads.observe(h, seats, move);
      h.apply(move);
    }
    if (advance) _deal(h);
    return (h: h, reads: reads);
  }

  static void _deal(PokerHand h) {
    while (h.result == null && h.toAct == null) {
      h.nextStreet();
    }
  }

  static Move toMove(MoveKind kind, int amount) => switch (kind) {
    MoveKind.fold => const Move.fold(),
    MoveKind.check => const Move.check(),
    MoveKind.call => const Move.call(),
    MoveKind.raise => Move.raiseTo(amount),
    MoveKind.swap => Move.swap(amount),
  };
}

/// One table of a [Tournament].
class TourneyTable {
  TourneyTable({
    required this.button,
    this.hands = 0,
    this.hand,
    this.turn,
    this.deadline,
    this.external = false,
    this.breaking = false,
  });

  /// The last hand's button (table seat).
  int button;

  /// Hands dealt here.
  int hands;

  /// The hand being played, or the last one.
  LiveHand? hand;

  /// A person to act (table seat), and when their time runs out.
  int? turn;
  int? deadline;

  /// Played somewhere else (your table offline: the app plays it and
  /// reports each hand, [Tournament.homeHandOver]).
  bool external;

  /// To break up once its hand is over.
  bool breaking;

  bool get between => hand == null || hand!.settled;

  Map<String, Object?> toJson({bool secret = true}) => {
    'b': button,
    'h': hands,
    'hand': hand?.toJson(secret: secret),
    'turn': turn,
    'dl': deadline,
    if (external) 'ext': true,
    if (breaking) 'brk': true,
  };

  static TourneyTable fromJson(Map<String, Object?> j) => TourneyTable(
    button: j['b'] as int? ?? 0,
    hands: j['h'] as int? ?? 0,
    hand: j['hand'] == null ? null : LiveHand.fromJson((j['hand']! as Map).cast<String, Object?>()),
    turn: j['turn'] as int?,
    deadline: j['dl'] as int?,
    external: j['ext'] == true,
    breaking: j['brk'] == true,
  );
}

/// Someone moved table between hands (a table broke up, or the tables
/// were evened out).
typedef TableMove = ({Entrant who, int from, int to});

/// Something the tournament's ticker tells: a bust, a big pot, the blinds
/// going up, a table breaking, the final table, the bubble, the winner.
class TourneyEvent {
  const TourneyEvent(
    this.n,
    this.kind, {
    required this.t,
    this.table,
    this.who,
    this.amount,
    this.place,
    this.text,
  });

  /// Numbered in order (phones show the ones they haven't yet).
  final int n;

  /// bust, pot, double, level, break, move, final, bubble, win.
  final String kind;
  final int t;
  final int? table;

  /// Whose it is (a name), and the uid of a person.
  final String? who;
  final int? amount;
  final int? place;

  /// More: the winning hand, who busted them, the new blinds.
  final String? text;

  Map<String, Object?> toJson() => {
    'n': n,
    'k': kind,
    't': t,
    'tb': ?table,
    'w': ?who,
    'a': ?amount,
    'p': ?place,
    'x': ?text,
  };

  static TourneyEvent fromJson(Map<String, Object?> j) => TourneyEvent(
    j['n']! as int,
    j['k']! as String,
    t: j['t'] as int? ?? 0,
    table: j['tb'] as int?,
    who: j['w'] as String?,
    amount: j['a'] as int?,
    place: j['p'] as int?,
    text: j['x'] as String?,
  );
}

/// A multi-table tournament played live: everyone starts with the same
/// stack, the blinds go up on a clock at every table together, and each
/// table plays its own hands at its own pace. As players go out, tables
/// break up and the rest are moved to keep them even (only between a
/// table's hands: a player moved to a table in the middle of a hand is
/// dealt in from its next), until the last six meet at the final table.
///
/// Time is in milliseconds on any clock the caller keeps (the referee's;
/// offline, a clock that runs while the game is on screen): [advance]
/// brings every table up to a time. Nothing happens between calls, so a
/// table waits for its next call (a lazy referee is fine). Offline your
/// table is [TourneyTable.external]: the app plays it and reports each
/// hand ([homeHandOver]); it never breaks and you never move.
class Tournament {
  /// Each hand's shuffle. The referee makes its own, too big to guess (a
  /// browser's numbers don't go that far).
  static int Function(Random rng) seedOf = (rng) => rng.nextInt(1 << 31);

  Tournament._({
    required this.entrants,
    required this.tables,
    required this.startedAt,
    required this.now,
    this.levelMs = defaultLevelMs,
    this.variant = PokerVariant.holdem,
    this.protect,
    List<TourneyEvent>? events,
    this.level0 = 0,
    this.bubbleSaid = false,
    this.finalSaid = false,
  }) : events = events ?? [];

  /// You and [bots] (17: name, look, style) seated at random.
  factory Tournament.fresh({
    required String you,
    required String yourLook,
    required List<({String name, String look, String style})> bots,
    required Random rng,
    int now = 0,
    PokerVariant variant = PokerVariant.holdem,
  }) => Tournament.field(
    people: [(name: you, look: yourLook, id: null, avatar: null)],
    bots: bots,
    rng: rng,
    now: now,
    variant: variant,
  );

  /// A field of [people] and [bots] at [tablesFor] tables, seated at
  /// random (spread evenly); [together]: the people at one table (as many
  /// as fit). [now]: when it starts.
  factory Tournament.field({
    required List<({String name, String look, String? id, Map<String, Object?>? avatar})> people,
    required List<({String name, String look, String style})> bots,
    required Random rng,
    int now = 0,
    bool together = false,
    int levelMs = defaultLevelMs,
    PokerVariant variant = PokerVariant.holdem,
  }) {
    final n = people.length + bots.length;
    final count = tablesFor(n);
    // Seats round the tables in turn, so they're even (six, six, five…).
    final spots = <(int, int)>[];
    for (var s = 0; spots.length < n; s++) {
      for (var t = 0; t < count && spots.length < n; t++) {
        spots.add((t, s));
      }
    }
    spots.shuffle(rng);
    if (together) {
      // Your party at one table (one with the most seats).
      final sizes = <int, int>{};
      for (final (t, _) in spots) {
        sizes[t] = (sizes[t] ?? 0) + 1;
      }
      final most = sizes.values.reduce(max);
      final home = spots.firstWhere((s) => sizes[s.$1] == most).$1;
      final at = spots.where((s) => s.$1 == home).toList();
      final rest = spots.where((s) => s.$1 != home).toList();
      spots
        ..clear()
        ..addAll([...at.take(people.length), ...rest, ...at.skip(people.length)]);
    }
    // Each table's seats spread round its six (not all bunched at one end).
    final perTable = <int, List<int>>{};
    for (final (t, s) in spots) {
      (perTable[t] ??= []).add(s);
    }
    final remap = <(int, int), int>{};
    for (final e in perTable.entries) {
      final seats = [for (var s = 0; s < tournamentSeats; s++) s]..shuffle(rng);
      final chosen = (seats.take(e.value.length).toList()..sort());
      final order = (e.value.toList()..sort());
      for (final (k, s) in order.indexed) {
        remap[(e.key, s)] = chosen[k];
      }
    }
    final entrants = <Entrant>[
      for (final (k, p) in people.indexed)
        Entrant(
          name: p.name,
          look: p.look,
          style: null,
          id: p.id,
          avatar: p.avatar,
          stack: startingStack,
          table: spots[k].$1,
          seat: remap[spots[k]]!,
        ),
      for (final (k, b) in bots.indexed)
        Entrant(
          name: b.name,
          look: b.look,
          style: b.style,
          stack: startingStack,
          table: spots[people.length + k].$1,
          seat: remap[spots[people.length + k]]!,
        ),
    ];
    return Tournament._(
      entrants: entrants,
      tables: [for (var t = 0; t < count; t++) TourneyTable(button: rng.nextInt(tournamentSeats))],
      startedAt: now,
      now: now,
      levelMs: levelMs,
      variant: variant,
    );
  }

  static const startingStack = 1500;

  /// The blinds go up every three minutes (each table plays five or six
  /// hands a level).
  static const defaultLevelMs = 3 * 60 * 1000;

  /// How long a person has to act (after the moves before theirs show).
  static const turnMs = 30000;

  /// Shares of the prize pool for 1st, 2nd and 3rd (the lounge's 18).
  static const paid = [0.5, 0.3, 0.2];

  /// The shares for a field of [field]: the top three, or four of 27.
  static List<double> paidFor(int field) => field >= 24 ? const [0.4, 0.25, 0.2, 0.15] : paid;

  /// What [place] wins from a [pool] (the top three of 18).
  static int prize(int pool, int place) => prizeIn(pool, place, tournamentPlayers);

  /// What [place] wins from a [pool] in a field of [field].
  static int prizeIn(int pool, int place, int field) {
    final shares = paidFor(field);
    return place >= 1 && place <= shares.length ? (pool * shares[place - 1]).round() : 0;
  }

  final List<Entrant> entrants;
  final List<TourneyTable> tables;

  /// When it began, and the time it's been brought up to ([advance]).
  final int startedAt;
  int now;

  /// How long each blind level lasts.
  final int levelMs;

  /// Hold'em or five-card draw, at every table.
  final PokerVariant variant;

  /// A table that never breaks (yours, offline).
  int? protect;

  /// The ticker, oldest first (the last [keepEvents]).
  final List<TourneyEvent> events;
  static const keepEvents = 30;

  /// The last level announced, and whether the bubble and the final table
  /// have been.
  int level0;
  bool bubbleSaid, finalSaid;

  int get field => entrants.length;
  List<double> get shares => paidFor(field);

  /// What [place] wins from [pool] here.
  int prizeFor(int pool, int place) => prizeIn(pool, place, field);

  int levelAt(int time) => min(max(0, time - startedAt) ~/ levelMs, blindLevels.length - 1);
  int get level => levelAt(now);
  (int, int) get blinds => blindLevels[level];
  (int, int)? get nextBlinds => level >= blindLevels.length - 1 ? null : blindLevels[level + 1];

  (int, int) blindsAtNow(int time) => blindLevels[levelAt(time)];
  (int, int)? nextBlindsAt(int time) {
    final l = levelAt(time);
    return l >= blindLevels.length - 1 ? null : blindLevels[l + 1];
  }

  /// Time left at this level (null at the top one).
  int? msToNextLevelAt(int time) =>
      levelAt(time) >= blindLevels.length - 1 ? null : levelMs - max(0, time - startedAt) % levelMs;

  Entrant get you => entrants.firstWhere((e) => e.you);
  Entrant? byId(String id) => entrants.where((e) => e.id == id).firstOrNull;

  /// Players still in.
  int get left => entrants.where((e) => e.live).length;

  bool get over => left <= 1;

  /// The winner, once it's over.
  Entrant? get champion => over ? entrants.where((e) => e.place == 1).firstOrNull : null;

  /// Who's sitting at [table], seat [seat] (null: empty).
  Entrant? at(int table, int seat) =>
      entrants.where((e) => e.live && e.table == table && e.seat == seat).firstOrNull;

  List<Entrant> playersAt(int table) => entrants.where((e) => e.live && e.table == table).toList();

  /// Tables with anyone at them.
  List<int> get liveTables => [
    for (var t = 0; t < tables.length; t++)
      if (entrants.any((e) => e.live && e.table == t)) t,
  ];

  /// Everyone, best first: those still in by chips, then by place.
  List<Entrant> get standings => [
    ...entrants.where((e) => e.live).toList()..sort((a, b) => b.stack.compareTo(a.stack)),
    ...entrants.where((e) => !e.live).toList()..sort((a, b) => (a.place ?? 99).compareTo(b.place ?? 99)),
  ];

  /// Average stack of those still in.
  int get average => left == 0 ? 0 : field * startingStack ~/ left;

  // --- Playing it out ---------------------------------------------------------

  /// When [t] next needs a call (null: nothing to do there until something
  /// changes).
  int? dueAt(int t) {
    final tt = tables[t];
    if (tt.external) return null;
    final h = tt.hand;
    // The first hands wait for the start (online: the seat draw shows).
    if (h == null || h.settled) return _canDeal(t) ? max(now, startedAt) : null;
    if (h.over) return h.ends;
    final turn = tt.turn;
    if (turn == null) return now;
    final e = at(t, turn);
    if (e == null || e.away || e.left) return now;
    return tt.deadline;
  }

  /// The soonest anything is due at any table (for the referee's clock).
  int? get nextDue {
    int? best;
    for (var t = 0; t < tables.length; t++) {
      final d = dueAt(t);
      if (d != null && (best == null || d < best)) best = d;
    }
    return best;
  }

  /// Brings every table up to [time]: hands dealt, bots' moves worked out,
  /// clocks that ran out played (a check, else a fold), hands that are over
  /// settled, tables broken and evened out. In time order, at most [budget]
  /// steps (a long way behind: the rest next time). True if anything
  /// changed.
  bool advance(int time, {required PokerBot Function(Entrant e) bot, required Random rng, int budget = 80}) {
    if (time > now) now = time;
    var changed = false;
    for (var k = 0; k < budget && !over; k++) {
      int? pick;
      int? when;
      for (var t = 0; t < tables.length; t++) {
        final d = dueAt(t);
        if (d != null && d <= now && (when == null || d < when)) {
          when = d;
          pick = t;
        }
      }
      if (pick == null) break;
      _step(pick, bot, rng);
      changed = true;
    }
    return changed;
  }

  void _step(int t, PokerBot Function(Entrant e) bot, Random rng) {
    final tt = tables[t];
    final h = tt.hand;
    if (h == null || h.settled) {
      _deal(t, rng, bot);
      return;
    }
    if (h.over) {
      _settle(t);
      _rebalance(t, rng);
      if (!over && _canDeal(t)) _deal(t, rng, bot);
      return;
    }
    // A person's clock ran out (or they're away): check, else fold.
    final turn = tt.turn;
    if (turn != null) {
      final e = at(t, turn);
      if (e != null && !e.away && !e.left) e.away = true;
      _autoMove(t);
    }
    _playOn(t, bot);
  }

  bool _canDeal(int t) => !tables[t].external && playersAt(t).length >= 2;

  void _deal(int t, Random rng, PokerBot Function(Entrant e) bot) {
    final tt = tables[t];
    final people = playersAt(t)..sort((a, b) => a.seat.compareTo(b.seat));
    if (people.length < 2) return;
    for (final e in people) {
      e.waiting = false;
    }
    final seats = [for (final e in people) e.seat];
    var b = seats.first;
    for (var k = 1; k <= tournamentSeats; k++) {
      final s = (tt.button + k) % tournamentSeats;
      if (seats.contains(s)) {
        b = s;
        break;
      }
    }
    tt.button = b;
    tt.hands++;
    // Behind (nobody called for a while): the hand follows on from the
    // last, so the table's clock stays true.
    final last = tt.hand?.ends;
    final at = last != null && last < now ? max(last, now - catchUp) : now;
    final lvl = levelAt(at);
    final (sb, bb) = blindLevels[lvl];
    if (lvl > level0) {
      level0 = lvl;
      _say('level', t: at, amount: bb, text: '${_chips(sb)} / ${_chips(bb)}');
    }
    final seed = seedOf(rng);
    final h = tt.hand = LiveHand(
      no: tt.hands,
      seed: seed,
      seats: seats,
      stacks: [for (final e in people) e.stack],
      button: b,
      sb: sb,
      bb: bb,
      at: at,
      variant: variant,
    );
    final dealt = h.replay(advance: false).h;
    h.holes = {
      for (final (k, p) in dealt.players.indexed) seats[k]: [for (final c in p.hole) '$c'],
    };
    _playOn(t, bot);
  }

  /// A hand that falls behind the clock starts at most this long ago.
  static const catchUp = 60000;

  /// Bots' moves (and people sitting out) until a person has to act or the
  /// hand is over, each timed for the screen.
  void _playOn(int t, PokerBot Function(Entrant e) bot) {
    final tt = tables[t];
    final lh = tt.hand!;
    final (:h, :reads) = lh.replay(advance: false);
    tt.turn = null;
    tt.deadline = null;
    for (var guard = 0; guard < 400; guard++) {
      if (h.result != null) break;
      if (h.toAct == null) {
        h.nextStreet();
        if (h.drawing) lh.t += 1000;
        if (h.street.index > lh.shownStreet) {
          lh.shownStreet = h.street.index;
          lh.t += h.isAllInRunout ? 2800 : 1000;
        }
        continue;
      }
      final seat = lh.seats[h.toAct!];
      final e = at(t, seat);
      if (e != null && e.person && !e.away && !e.left) {
        tt.turn = seat;
        tt.deadline = max(now, lh.t) + turnMs;
        break;
      }
      final Move m;
      var tempo = -1;
      if (e == null || e.person) {
        m = h.legalMoves().canCheck ? const Move.check() : const Move.fold();
        if (!h.drawing) e?._playedFor(m.kind);
        lh.t += 700;
      } else {
        final d = bot(e).think(h, reads: reads, seats: lh.seats);
        m = d.move;
        tempo = (d.tempo * 100).round().clamp(0, 100);
        lh.t += onlineThinkMs(d.tempo) + 300;
      }
      reads.observe(h, lh.seats, m);
      h.apply(m);
      lh.moves.add([m.kind.index, m.amount, tempo]);
    }
    _publish(t, h);
  }

  /// The board, the shown cards and, once over, who won and when it ends.
  void _publish(int t, PokerHand h) {
    final lh = tables[t].hand!;
    lh.board = [for (final c in h.board) '$c'];
    if (lh.variant == PokerVariant.draw) {
      lh.drawn = {
        for (final (k, p) in h.players.indexed)
          if (p.swapped != null) lh.seats[k]: [for (final c in p.hole) '$c'],
      };
    }
    final r = h.result;
    if (r == null) return;
    lh.shown = {
      for (final k in r.shown.keys) lh.seats[k]: [for (final c in h.players[k].hole) '$c'],
    };
    lh.won = {for (final e in r.winnings.entries) lh.seats[e.key]: e.value};
    lh.after = [for (final p in h.players) p.stack];
    lh.best = r.showdown ? r.pots.first.hand?.describe() : null;
    lh.ends = lh.t + (r.showdown ? 6000 : 2500);
  }

  /// Check, else fold, for the person to act at [t] (their clock ran out,
  /// they're away or they left).
  void _autoMove(int t) {
    final tt = tables[t];
    final lh = tt.hand!;
    final h = lh.replay().h;
    if (h.toAct == null) return;
    final m = h.legalMoves().canCheck ? const Move.check() : const Move.fold();
    if (!h.drawing) at(t, lh.seats[h.toAct!])?._playedFor(m.kind);
    lh.moves.add([m.kind.index, 0, -1]);
    lh.t = max(lh.t, now) + 300;
    tt.turn = null;
    tt.deadline = null;
  }

  /// [who] has seen hand [no] at [table] played out and wants the next:
  /// once everyone still in there who's at their phone has said so, the
  /// hand ends now rather than on its clock (the next is dealt at once).
  /// False if there's nothing to hurry (the hand isn't over, or is gone).
  bool next(Entrant who, int table, int no, {required int time}) {
    if (time > now) now = time;
    if (table < 0 || table >= tables.length) return false;
    final lh = tables[table].hand;
    final ends = lh?.ends;
    final after = lh?.after;
    if (lh == null || lh.no != no || ends == null || after == null || lh.settled || ends <= now) return false;
    if (who.table != table || !lh.seats.contains(who.seat)) return false;
    lh.ready.add(who.seat);
    for (final (k, s) in lh.seats.indexed) {
      final e = at(table, s);
      if (e == null || !e.person || e.away || e.left || after[k] == 0) continue;
      if (!lh.ready.contains(s)) return true;
    }
    lh.ends = now;
    return true;
  }

  /// [who] (a person) plays [move] at [table] in hand [no]. Throws
  /// [TourneyError] if it isn't theirs to play, or isn't allowed.
  void act(
    Entrant who,
    int table,
    int no,
    MoveKind kind,
    int amount, {
    required int time,
    required PokerBot Function(Entrant e) bot,
  }) {
    if (time > now) now = time;
    if (table < 0 || table >= tables.length) throw const TourneyError('No such table');
    final tt = tables[table];
    final lh = tt.hand;
    if (lh == null || lh.no != no || lh.over) throw const TourneyError('That hand is over');
    if (who.table != table || tt.turn != who.seat) throw const TourneyError('Not your turn');
    final h = lh.replay().h;
    final i = h.toAct;
    if (i == null || lh.seats[i] != who.seat) throw const TourneyError('Not your turn');
    final legal = h.legalMoves();
    var k = kind;
    // A call with nothing to call is a check.
    if (k == MoveKind.call && legal.canCheck) k = MoveKind.check;
    final raise = min(amount, legal.maxRaiseTo);
    final ok = switch (k) {
      MoveKind.fold => !legal.swap,
      MoveKind.check => legal.canCheck,
      MoveKind.call => !legal.canCheck,
      MoveKind.raise => legal.canRaise && raise >= legal.minRaiseTo && raise <= legal.maxRaiseTo,
      MoveKind.swap => legal.swap && amount >= 0 && amount < 32,
    };
    if (!ok) throw const TourneyError("That move isn't allowed now");
    who.away = false;
    lh.moves.add([k.index, k == MoveKind.raise ? raise : (k == MoveKind.swap ? amount : 0), -1]);
    lh.t = max(lh.t, now) + 300;
    _playOn(table, bot);
  }

  /// The hand at [t] is over: chips back to the players, and whoever went
  /// out is placed (the smaller stack going in finishes lower).
  void _settle(int t) {
    final tt = tables[t];
    final lh = tt.hand!;
    final after = lh.after!;
    final who = {for (final s in lh.seats) s: at(t, s)};
    for (final (k, s) in lh.seats.indexed) {
      who[s]?.stack = after[k];
    }
    lh.settled = true;
    final ends = lh.ends ?? now;
    final won = lh.won ?? const {};
    final winners = [
      for (final e in won.entries)
        if (e.value > 0) e.key,
    ];
    final winner = winners.length == 1 ? who[winners.single] : null;
    // Big pots and double-ups make the ticker.
    final pot = won.values.fold(0, (s, x) => s + x);
    if (winner != null) {
      final k = lh.seats.indexOf(winner.seat);
      final allIn = lh.stacks[k] > 0 && after[k] >= lh.stacks[k] * 1.8 && lh.stacks[k] <= pot ~/ 2 + lh.bb;
      if (allIn && lh.best != null) {
        _say('double', t: ends, table: t, who: winner.name, amount: after[k], text: lh.best);
      } else if (pot >= max(lh.bb * 25, average ~/ 2)) {
        _say('pot', t: ends, table: t, who: winner.name, amount: pot, text: lh.best);
      }
    }
    final out = [
      for (final (k, s) in lh.seats.indexed)
        if (after[k] == 0 && who[s] != null) (e: who[s]!, start: lh.stacks[k]),
    ]..sort((a, b) => a.start.compareTo(b.start));
    var place = entrants.where((e) => e.place == null).length;
    for (final o in out) {
      o.e
        ..place = place
        ..waiting = false;
      _say(
        'bust',
        t: ends,
        table: t,
        who: o.e.name,
        place: place,
        text: winner != null && winner != o.e ? winner.name : null,
      );
      place--;
    }
    if (!bubbleSaid && left == shares.length + 1 && left > 1) {
      bubbleSaid = true;
      _say('bubble', t: ends, amount: shares.length);
    }
    if (left == 1) {
      final champ = entrants.firstWhere((e) => e.live)..place = 1;
      _say('win', t: ends, table: champ.table, who: champ.name, amount: champ.stack);
    }
  }

  /// [t] is between hands: break a table if the rest fit at one fewer (or
  /// it's down to one player), and keep the tables within one player of
  /// each other. Players only leave a table between its hands; one moved
  /// to a table in the middle of a hand waits for its next.
  List<TableMove> _rebalance(int t, Random rng) {
    final moves = <TableMove>[];
    if (over) return moves;
    int count(int x) => playersAt(x).length;
    List<int> open(int x) => [
      for (var s = 0; s < tournamentSeats; s++)
        if (at(x, s) == null) s,
    ];
    void move(Entrant e, int to) {
      final seats = open(to);
      if (seats.isEmpty) return;
      final from = e.table;
      e
        ..table = to
        ..seat = seats[rng.nextInt(seats.length)]
        ..waiting = !tables[to].between;
      moves.add((who: e, from: from, to: to));
      _say('move', t: now, table: to, who: e.name, amount: from);
    }

    final before = liveTables.length;
    for (final x in tables) {
      x.breaking = false;
    }
    for (var guard = 0; guard < 40; guard++) {
      final live = liveTables;
      if (live.length <= 1) break;
      // Break a table: the rest fit at one fewer, or one's down to a
      // single player. The one with the fewest people, then the fewest
      // players, then the last.
      final breakable = live.where((x) => x != protect).toList()
        ..sort((a, b) {
          final people = _people(a).compareTo(_people(b));
          if (people != 0) return people;
          final n = count(a).compareTo(count(b));
          return n != 0 ? n : b.compareTo(a);
        });
      // (Nowhere to go while every other table is full: then somebody comes
      // over from one of them instead, below.)
      final lonely = breakable
          .where((x) => count(x) < 2 && live.any((y) => y != x && open(y).isNotEmpty))
          .firstOrNull;
      final victim = lonely ?? (left <= tournamentSeats * (live.length - 1) ? breakable.firstOrNull : null);
      if (victim != null) {
        if (!tables[victim].between) {
          // In the middle of a hand: it breaks once that's over.
          tables[victim].breaking = true;
          break;
        }
        tables[victim].breaking = false;
        _say('break', t: now, table: victim);
        for (final e in playersAt(victim)) {
          final rest = live.where((x) => x != victim).toList()..sort((a, b) => count(a).compareTo(count(b)));
          final to = rest.where((x) => open(x).isNotEmpty).firstOrNull;
          if (to != null) move(e, to);
        }
        continue;
      }
      // Even them out, from this table only (it's the one between hands).
      final low = (live.toList()..sort((a, b) => count(a).compareTo(count(b)))).first;
      if (t == low || count(t) - count(low) < 2) break;
      final pool = playersAt(t).where((e) => !e.you || protect == null).toList()
        // Bots before people (people moving round is a nuisance).
        ..sort((a, b) => (a.person ? 1 : 0).compareTo(b.person ? 1 : 0));
      final bots = pool.where((e) => !e.person).toList();
      final pick = bots.isNotEmpty ? bots[rng.nextInt(bots.length)] : pool.firstOrNull;
      if (pick == null) break;
      move(pick, low);
    }
    if (!finalSaid && liveTables.length == 1 && before > 1) {
      finalSaid = true;
      _say('final', t: now, table: liveTables.single);
    }
    return moves;
  }

  int _people(int t) => playersAt(t).where((e) => e.person).length;

  /// Offline: your table's hand is over. [stacks] by table seat (seat ->
  /// chips), and the hand's starting stacks (for who finishes lower when
  /// two go out at once); [button] its button. Returns who moved.
  List<TableMove> homeHandOver(int t, Map<int, int> stacks, Map<int, int> started, int button, Random rng) {
    final tt = tables[t];
    tt.button = button;
    tt.hands++;
    final busted = <({Entrant e, int start})>[];
    for (final e in stacks.entries) {
      final who = at(t, e.key);
      if (who == null) continue;
      who.stack = e.value;
      if (e.value == 0) busted.add((e: who, start: started[e.key] ?? 0));
    }
    busted.sort((a, b) => a.start.compareTo(b.start));
    var place = entrants.where((e) => e.place == null).length;
    for (final b in busted) {
      b.e.place = place;
      _say('bust', t: now, table: t, who: b.e.name, place: place);
      place--;
    }
    if (!bubbleSaid && left == shares.length + 1 && left > 1) {
      bubbleSaid = true;
      _say('bubble', t: now, amount: shares.length);
    }
    if (left == 1) {
      final champ = entrants.firstWhere((e) => e.live)..place = 1;
      _say('win', t: now, table: champ.table, who: champ.name, amount: champ.stack);
      return const [];
    }
    return _rebalance(t, rng);
  }

  /// Offline: you're out. Your table plays on by itself from now (and may
  /// break like any other).
  void release(int t) {
    tables[t]
      ..external = false
      ..hand = null;
    if (protect == t) protect = null;
  }

  /// Plays the rest straight through (nobody left to watch it): at most
  /// [budget] steps a call.
  void finishFast({required PokerBot Function(Entrant e) bot, required Random rng}) {
    for (var guard = 0; guard < 200 && !over; guard++) {
      final next = nextDue;
      if (next == null) break;
      advance(max(now, next), bot: bot, rng: rng, budget: 400);
    }
  }

  void _say(String kind, {required int t, int? table, String? who, int? amount, int? place, String? text}) {
    events.add(
      TourneyEvent(
        (events.lastOrNull?.n ?? 0) + 1,
        kind,
        t: t,
        table: table,
        who: who,
        amount: amount,
        place: place,
        text: text,
      ),
    );
    if (events.length > keepEvents) events.removeRange(0, events.length - keepEvents);
  }

  Map<String, Object?> toJson({bool secret = true}) => {
    'v': 2,
    'e': [for (final e in entrants) e.toJson()],
    'tables': [for (final t in tables) t.toJson(secret: secret)],
    'start': startedAt,
    'now': now,
    'lvl': levelMs,
    if (variant != PokerVariant.holdem) 'g': variant.name,
    'prot': protect,
    'ev': [for (final e in events) e.toJson()],
    'l0': level0,
    if (bubbleSaid) 'bub': true,
    if (finalSaid) 'fin': true,
  };

  /// A tournament saved by [toJson] (or by the round-by-round version
  /// before it, picked up at the start of a level).
  static Tournament fromJson(Map<String, Object?> j) {
    final entrants = [
      for (final e in (j['e']! as List)) Entrant.fromJson((e as Map).cast<String, Object?>()),
    ];
    if (j['v'] != 2) {
      // Saved round by round: each table between hands, the clock where
      // its rounds had got to.
      final round = j['r'] as int? ?? 0;
      final now = round * 30000;
      return Tournament._(
        entrants: entrants,
        tables: [for (final b in (j['b']! as List).cast<int>()) TourneyTable(button: b)],
        startedAt: 0,
        now: now,
        level0: (now ~/ defaultLevelMs).clamp(0, blindLevels.length - 1),
      );
    }
    return Tournament._(
      entrants: entrants,
      tables: [
        for (final t in (j['tables']! as List)) TourneyTable.fromJson((t as Map).cast<String, Object?>()),
      ],
      startedAt: j['start'] as int? ?? 0,
      now: j['now'] as int? ?? 0,
      levelMs: j['lvl'] as int? ?? defaultLevelMs,
      variant: PokerVariant.values.asNameMap()[j['g']] ?? PokerVariant.holdem,
      protect: j['prot'] as int?,
      events: [
        for (final e in (j['ev'] as List?) ?? const [])
          TourneyEvent.fromJson((e as Map).cast<String, Object?>()),
      ],
      level0: j['l0'] as int? ?? 0,
      bubbleSaid: j['bub'] == true,
      finalSaid: j['fin'] == true,
    );
  }
}

/// A tournament move that isn't allowed.
class TourneyError implements Exception {
  const TourneyError(this.message);
  final String message;

  @override
  String toString() => 'TourneyError: $message';
}

/// Your table in a [Tournament], as the hand engine sees it: six seats
/// (empty ones sit out), the tournament's blinds, nobody placed here (the
/// tournament does that).
class TournamentTable extends SitAndGo {
  TournamentTable({required this.tournament, required super.rng, required int button})
    : super(
        names: List.filled(tournamentSeats, ''),
        config: const SitAndGoConfig(startingStack: 0, handsPerLevel: 6),
        button: button,
        variant: tournament.variant,
      ) {
    for (final p in players) {
      p.empty = true;
    }
  }

  final Tournament tournament;

  @override
  (int, int) get blinds => tournament.blinds;

  @override
  int get level => tournament.level;

  /// The blinds go up on the clock, not by hands.
  @override
  int? get handsToNextLevel => null;

  @override
  (int, int)? get nextBlinds => tournament.nextBlinds;

  @override
  bool get isOver => tournament.over;

  /// [name] sits at [seat] with [stack].
  void sit(int seat, String name, int stack) =>
      players[seat] = TablePlayer(seat: seat, name: name, stack: stack);

  void clear(int seat) => players[seat] = TablePlayer(seat: seat, name: '', stack: 0)..empty = true;

  @override
  List<int> finishHand() {
    final h = hand;
    if (h == null || h.result == null) throw StateError('Hand not finished');
    for (final hp in h.players) {
      players[hp.seat].stack = hp.stack;
    }
    handsPlayed++;
    hand = null;
    return [
      for (final hp in h.players)
        if (hp.stack == 0) hp.seat,
    ];
  }
}

/// Chips the way the ticker writes them: 1,500.
String _chips(int n) {
  final s = '$n';
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}
