import 'dart:math';

/// What a card in the sea is.
enum SunkKind {
  /// Treasure worth 1..[sunkTop]; there are as many of each as its number.
  treasure,

  /// Spare Air: keep it instead of a treasure; it saves you from one sinking.
  air,

  /// Captain Boo: never kept. Everyone else still diving must flip a card
  /// of their own (no choosing), then you flip again.
  boo,
}

class SunkCard {
  const SunkCard(this.kind, [this.value = 0]);

  final SunkKind kind;
  final int value;

  bool get isTreasure => kind == SunkKind.treasure;

  /// Short id: 't5', 'air', 'boo'.
  String get id => isTreasure ? 't$value' : kind.name;

  static SunkCard parse(String s) => s.startsWith('t')
      ? SunkCard(SunkKind.treasure, int.parse(s.substring(1)))
      : SunkCard(SunkKind.values.byName(s));

  @override
  bool operator ==(Object o) => o is SunkCard && o.kind == kind && o.value == value;
  @override
  int get hashCode => Object.hash(kind, value);
  @override
  String toString() => id;
}

/// The biggest treasure. There's one 1, two 2s … eight 8s: big treasures
/// are worth more, and more likely to turn up again.
const sunkTop = 8;
const sunkAirCount = 3;
const sunkBooCount = 3;

/// Every id in the sea, in the tracker's order.
const sunkIds = ['t1', 't2', 't3', 't4', 't5', 't6', 't7', 't8', 'air', 'boo'];

/// The whole sea, in order (shuffle it).
List<SunkCard> sunkDeck() => [
  for (var v = 1; v <= sunkTop; v++)
    for (var i = 0; i < v; i++) SunkCard(SunkKind.treasure, v),
  for (var i = 0; i < sunkAirCount; i++) const SunkCard(SunkKind.air),
  for (var i = 0; i < sunkBooCount; i++) const SunkCard(SunkKind.boo),
];

/// Six different treasures in your bag: you come up at once with this
/// much more.
const sunkHaulSize = 6;
const sunkHaulBonus = 15;

/// Rounds in a game (the preview's choice), and the usual.
const sunkRoundChoices = [4, 6, 8];
const sunkRounds = 6;

/// A save or a referee state from these rules (older ones are dropped).
const sunkRules = 2;

enum SunkState { diving, surfaced, busted }

/// What happened, for the table to show.
sealed class SunkEvent {
  const SunkEvent(this.player);
  final int player;
}

/// A card turned face up: for [player]'s dive, for a fright ([scared]), or
/// to start the drift ([player] -1).
class SunkFlipped extends SunkEvent {
  const SunkFlipped(super.player, this.card, {this.scared = false});
  final SunkCard card;
  final bool scared;
}

/// [player] kept [card] (from the drift, or the card they flipped); [left]
/// is face up in the drift now.
class SunkKept extends SunkEvent {
  const SunkKept(super.player, this.card, {required this.fromDrift, this.left, this.scared = false});
  final SunkCard card;
  final bool fromDrift;
  final SunkCard? left;
  final bool scared;
}

/// Nothing [player] could keep: Spare Air spent instead of sinking.
class SunkSaved extends SunkEvent {
  const SunkSaved(super.player, this.card);
  final SunkCard card;
}

class SunkBusted extends SunkEvent {
  const SunkBusted(super.player, this.card, this.lost, {this.scared = false});
  final SunkCard card;
  final int lost;
  final bool scared;
}

class SunkSurfaced extends SunkEvent {
  const SunkSurfaced(super.player, this.points, {this.haul = false});
  final int points;
  final bool haul;
}

/// Captain Boo: [victims] each flip a card of their own.
class SunkBoo extends SunkEvent {
  const SunkBoo(super.player, this.victims);
  final List<int> victims;
}

/// [player] dived and has two to choose from (the drift and the new card).
class SunkChoosing extends SunkEvent {
  const SunkChoosing(super.player);
}

class SunkRoundOver extends SunkEvent {
  const SunkRoundOver(super.player, this.round);
  final int round;
}

/// The sea ran dry: the wreck's cards are shuffled back in.
class SunkReshuffled extends SunkEvent {
  const SunkReshuffled() : super(-1);
}

/// The table as it stood right after an event (for showing moves one step
/// at a time).
class SunkView {
  SunkView(SunkGame g)
    : bags = [for (final b in g.bags) List.unmodifiable(b)],
      air = List.unmodifiable(g.air),
      scores = List.unmodifiable(g.scores),
      state = List.unmodifiable(g.state),
      drift = g.drift,
      offer = g.offer,
      left = Map.unmodifiable(g.left),
      round = g.round;

  final List<List<SunkCard>> bags;
  final List<int> air;
  final List<int> scores;
  final List<SunkState> state;
  final SunkCard? drift, offer;
  final Map<String, int> left;
  final int round;
}

/// Sunk: a few rounds of diving to Captain Boo's wreck.
///
/// One card always lies face up beside the sea: the drift. On your turn,
/// dive or surface. Dive: flip the top card of the sea, then keep it or the
/// drift card; the one you don't keep is the new drift (so you pick what
/// the next diver sees). A treasure number you already hold can't be kept:
/// if neither card can be, you sink and lose your bag (Spare Air saves
/// you once). Surface: bank your bag and sit out the rest of the round.
/// Six different numbers: you surface at once with a bonus. Captain Boo,
/// flipped, makes everyone else still diving flip a card they must keep
/// (or sink), then you flip again. After the last round, most treasure
/// wins. The sea's only reshuffled when it runs dry: what's left in it is
/// on show, so counting it is half the game.
class SunkGame {
  SunkGame({
    required this.players,
    required List<SunkCard> sea,
    this.rounds = sunkRounds,
    int first = 0,
    this.track = false,
  }) : sea = [...sea],
       scores = List.filled(players, 0),
       bags = List.generate(players, (_) => <SunkCard>[]),
       air = List.filled(players, 0),
       state = List.filled(players, SunkState.diving),
       first = first % players,
       starter = first % players,
       turn = first % players {
    for (final c in sea.isEmpty ? sunkDeck() : sea) {
      left[c.id] = (left[c.id] ?? 0) + 1;
    }
  }

  /// [g] as a bot might guess it, with the [sea] in this order: for
  /// playing out in its head.
  SunkGame.guess(SunkGame g, List<SunkCard> sea)
    : players = g.players,
      rounds = g.rounds,
      first = g.first,
      track = false,
      sea = [...sea],
      scores = [...g.scores],
      bags = [
        for (final b in g.bags) [...b],
      ],
      air = [...g.air],
      state = [...g.state],
      drift = g.drift,
      offer = g.offer,
      round = g.round,
      starter = g.starter,
      turn = g.turn {
    left.addAll(g.left);
    discard.addAll(g.discard);
    _started = g._started;
  }

  final int players;
  final int rounds;
  final int first;

  /// Keep a [SunkView] after each event ([views]).
  final bool track;

  /// Top of the sea is the last card (empty on a phone online: [source]).
  final List<SunkCard> sea;

  /// The wreck: cards played and gone, face up (shuffled back in when the
  /// sea runs dry).
  final List<SunkCard> discard = [];

  /// How many of each card are still in the sea (everyone can see this).
  final Map<String, int> left = {for (final id in sunkIds) id: 0};

  /// Called to shuffle the wreck back in when the sea runs dry.
  void Function(List<SunkCard> cards)? reshuffle;

  /// Online, on a phone: where the next card comes from (the referee's
  /// list of cards drawn so far), instead of [sea].
  SunkCard? Function()? source;

  /// Every card taken from the sea, in order (null: there was none left).
  final List<SunkCard?> taken = [];

  final List<int> scores;
  final List<List<SunkCard>> bags;
  final List<int> air;
  final List<SunkState> state;

  /// The card face up beside the sea.
  SunkCard? drift;

  /// The card [turn] just flipped, waiting on [pick] (both it and the
  /// drift could be kept).
  SunkCard? offer;

  int round = 1;
  int starter;
  int turn;
  bool isOver = false;
  final List<SunkEvent> events = [];
  final List<SunkView> views = [];

  bool _started = false;

  bool diving(int p) => state[p] == SunkState.diving;
  Iterable<int> get divers sync* {
    for (var p = 0; p < players; p++) {
      if (diving(p)) yield p;
    }
  }

  int bagValue(int p) => bags[p].fold(0, (a, c) => a + c.value);
  bool holds(int p, int v) => bags[p].any((c) => c.value == v);
  int kinds(int p) => bags[p].length;

  /// What surfacing now would bank.
  int worth(int p) => bagValue(p);

  /// [p] could keep [c] (Spare Air, or a number they don't hold).
  bool keeps(int p, SunkCard? c) =>
      c != null && (c.kind == SunkKind.air || (c.isTreasure && !holds(p, c.value)));

  int get seaSize => left.values.fold(0, (a, b) => a + b);

  void _event(SunkEvent e) {
    events.add(e);
    if (track) views.add(SunkView(this));
  }

  /// Turns the first drift card up (done by the first move; a table can
  /// call it to show the drift before anyone has moved).
  void begin() {
    if (_started) return;
    _started = true;
    _flipDrift();
  }

  void _flipDrift() {
    while (drift == null) {
      final c = _take();
      if (c == null) return;
      if (c.kind == SunkKind.boo) {
        // Captain Boo never stays face up.
        discard.add(c);
        continue;
      }
      drift = c;
      _event(SunkFlipped(-1, c));
    }
  }

  /// The top card (refilling the sea from the wreck if needed).
  SunkCard? _take() {
    if (seaSize == 0) _refill();
    if (seaSize == 0) {
      taken.add(null);
      return null;
    }
    final src = source;
    final c = src != null ? src() : sea.removeLast();
    if (c != null) left[c.id] = max(0, (left[c.id] ?? 0) - 1);
    taken.add(c);
    return c;
  }

  void _refill() {
    if (discard.isEmpty) return;
    for (final c in discard) {
      left[c.id] = (left[c.id] ?? 0) + 1;
    }
    if (source == null) {
      final back = [...discard];
      reshuffle?.call(back);
      sea
        ..clear()
        ..addAll(back);
    }
    discard.clear();
    _event(const SunkReshuffled());
  }

  void _need(bool ok, String why) {
    if (!ok) throw StateError(why);
  }

  // --- Moves ----------------------------------------------------------------------

  /// Flip the top card: keep it or the drift. With both keepable (and
  /// different), waits for [pick].
  void dive(int p) {
    begin();
    _need(!isOver && p == turn && diving(p) && offer == null, 'Not your dive');
    var c = _take();
    while (c != null && c.kind == SunkKind.boo) {
      _event(SunkFlipped(p, c));
      discard.add(c);
      _boo(p);
      c = _take();
    }
    if (c == null) {
      // The sea's empty: the drift, if it's any use, else up you come.
      if (keeps(p, drift)) {
        _keep(p, drift!, fromDrift: true, left: null);
        drift = null;
        _flipDrift();
        return _next();
      }
      return _end(p);
    }
    _event(SunkFlipped(p, c));
    final d = drift;
    final a = keeps(p, c), b = keeps(p, d);
    if (a && b && c != d) {
      offer = c;
      _event(SunkChoosing(p));
      return;
    }
    if (a) {
      _keep(p, c, fromDrift: false, left: d);
    } else if (b) {
      drift = c;
      _keep(p, d!, fromDrift: true, left: c);
    } else {
      // Nothing to keep: the new card's the drift now; the old one sinks.
      if (d != null) discard.add(d);
      drift = c;
      if (air[p] > 0) {
        air[p]--;
        discard.add(const SunkCard(SunkKind.air));
        _event(SunkSaved(p, c));
      } else {
        _sink(p, c);
      }
    }
    _next();
  }

  /// After a dive with two to choose from: keep the drift ([fromDrift]) or
  /// the card just flipped.
  void pick(int p, {required bool fromDrift}) {
    final c = offer, d = drift;
    _need(!isOver && p == turn && c != null && d != null, 'Nothing to pick');
    offer = null;
    if (fromDrift) {
      drift = c;
      _keep(p, d!, fromDrift: true, left: c);
    } else {
      _keep(p, c!, fromDrift: false, left: d);
    }
    _next();
  }

  void surface(int p) {
    begin();
    _need(!isOver && p == turn && diving(p) && offer == null, 'Not your turn');
    _bank(p);
    _next();
  }

  /// Ends [p]'s dive with nothing left to flip.
  void _end(int p) {
    _bank(p);
    _next();
  }

  void _keep(int p, SunkCard c, {required bool fromDrift, SunkCard? left, bool scared = false}) {
    if (c.kind == SunkKind.air) {
      air[p]++;
    } else {
      bags[p].add(c);
    }
    _event(SunkKept(p, c, fromDrift: fromDrift, left: left, scared: scared));
    if (diving(p) && kinds(p) >= sunkHaulSize) _bank(p, haul: true);
  }

  void _sink(int p, SunkCard c, {bool scared = false}) {
    final lost = bagValue(p);
    discard.addAll(bags[p]);
    bags[p].clear();
    state[p] = SunkState.busted;
    _event(SunkBusted(p, c, lost, scared: scared));
  }

  /// Captain Boo: everyone else still diving flips one they must keep.
  void _boo(int p) {
    final victims = [
      for (var i = 1; i < players; i++)
        if (diving((p + i) % players)) (p + i) % players,
    ];
    _event(SunkBoo(p, victims));
    for (final q in victims) {
      final d = _take();
      if (d == null) break;
      _event(SunkFlipped(q, d, scared: true));
      if (d.kind == SunkKind.boo) {
        discard.add(d);
      } else if (keeps(q, d)) {
        _keep(q, d, fromDrift: false, scared: true);
      } else if (air[q] > 0) {
        air[q]--;
        discard
          ..add(const SunkCard(SunkKind.air))
          ..add(d);
        _event(SunkSaved(q, d));
      } else {
        discard.add(d);
        _sink(q, d, scared: true);
      }
    }
  }

  void _bank(int p, {bool haul = false}) {
    final pts = bagValue(p) + (haul ? sunkHaulBonus : 0);
    scores[p] += pts;
    discard.addAll(bags[p]);
    bags[p].clear();
    state[p] = SunkState.surfaced;
    _event(SunkSurfaced(p, pts, haul: haul));
  }

  void _next() {
    if (divers.isEmpty) return _endRound();
    for (var i = 1; i <= players; i++) {
      final q = (turn + i) % players;
      if (diving(q)) {
        turn = q;
        return;
      }
    }
  }

  void _endRound() {
    // Spare Air doesn't keep between rounds.
    for (var p = 0; p < players; p++) {
      for (var i = 0; i < air[p]; i++) {
        discard.add(const SunkCard(SunkKind.air));
      }
      air[p] = 0;
    }
    if (round >= rounds) {
      isOver = true;
      _event(SunkRoundOver(turn, round));
      return;
    }
    round++;
    starter = (starter + 1) % players;
    turn = starter;
    for (var p = 0; p < players; p++) {
      state[p] = SunkState.diving;
    }
    _event(SunkRoundOver(turn, round - 1));
  }

  List<int> get winners {
    final top = scores.reduce(max);
    return [
      for (var p = 0; p < players; p++)
        if (scores[p] == top) p,
    ];
  }

  // --- Reading the sea -----------------------------------------------------------

  /// Of what's left in the sea, the share [p] couldn't keep (numbers they
  /// hold): what a dive risks when the drift's no use to them.
  double repeatChance(int p) {
    final total = seaSize - (left['boo'] ?? 0);
    if (total <= 0) return 0;
    var bad = 0;
    for (final c in bags[p]) {
      bad += left[c.id] ?? 0;
    }
    return bad / total;
  }

  /// The chance [p]'s next dive sinks them (Spare Air or a drift they can
  /// keep makes it safe).
  double bustChance(int p) {
    if (air[p] > 0 || keeps(p, drift)) return 0;
    return repeatChance(p);
  }
}
