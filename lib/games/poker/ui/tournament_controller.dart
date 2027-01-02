part of 'poker_controller.dart';

/// A tournament as it stands, for the live board, the ticker and the
/// tables you watch. Told when it moves on (every second while it runs);
/// the table you're playing doesn't listen, so it isn't redrawn for it.
class TourneyFeed extends ChangeNotifier {
  TourneyFeed(
    this._t, {
    required this.you,
    required this.title,
    required this.pool,
    this.meId,
    this.prizes = true,
  });

  Tournament _t;
  Tournament get t => _t;

  /// Online: the tournament as the referee last had it.
  set t(Tournament v) {
    _t = v;
    _personas.removeWhere((name, _) => !v.entrants.any((e) => e.name == name));
    changed();
  }

  /// Your face (your entrant's).
  final Persona you;

  /// "Regular", "Party tournament".
  final String title;

  /// The prize pool (0: played for fun).
  final int pool;

  /// Online: your uid (offline you're the entrant with none).
  final String? meId;

  /// Online: ended before it was won (the host's say, or everyone left).
  bool stopped = false;

  /// Prize money is paid (pips or dollars); false: for fun.
  final bool prizes;

  /// The time on the tournament's clock (online: the referee's, from this
  /// phone's).
  int Function()? clock;
  int get now => clock?.call() ?? _t.now;

  /// Hole cards of the hands being played, by table (online: from the
  /// hole cam, once you're out; offline the tournament has them), and the
  /// hand each is for.
  Map<int, Map<int, List<String>>> holes = const {};
  Map<int, int> holeNo = const {};

  /// Online: your own cards, in hand [no] at [table]; [drawn]: since your
  /// swap (five-card draw).
  ({int table, int no, List<String> cards, List<String>? drawn})? mine;

  /// [holes] after the swap (five-card draw).
  Map<int, Map<int, List<String>>> drawn = const {};

  /// [holesAt] after the swap: those who've had theirs.
  Map<int, List<String>>? drawnAt(int table, int no) {
    if (!holeCam) return null;
    final h = _t.tables[table].hand;
    if (h == null || h.no != no) return null;
    return h.drawn ?? (holeNo[table] == no ? drawn[table] : null);
  }

  /// You, as the tournament has you (null: watching, not playing).
  Entrant? get me => meId == null ? _t.entrants.where((e) => e.you).firstOrNull : _t.byId(meId!);

  /// Online, in the party but not in the field (joined after it started):
  /// you watch with every card down until it's shown (no hole cam: that's
  /// for players who are out).
  bool watcher = false;

  /// You're out (or never in): every hand's cards are up for you, as on
  /// TV. Never while you're still playing, nor for a [watcher].
  bool get holeCam => !watcher && !(me?.live ?? false);

  /// The cards in [table]'s hand [no], if you may see them.
  Map<int, List<String>>? holesAt(int table, int no) {
    if (!holeCam) return null;
    final h = _t.tables[table].hand;
    if (h == null || h.no != no) return null;
    return h.holes ?? (holeNo[table] == no ? holes[table] : null);
  }

  /// The finished tournament, once written down ([tourneyRecap]).
  GameRecap? recap;

  final _personas = <String, Persona>{};

  /// [e]'s face: yours, a rival's, a bot's or a friend's.
  Persona persona(Entrant e) {
    if (e.you || (meId != null && e.id == meId)) return you;
    return _personas[e.name] ??= personaOf(e);
  }

  var _disposed = false;

  void changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// An online tournament for your record and rank: the whole field, from
/// [feed]'s final standings.
GameRecap tourneyRecap(TourneyFeed feed, Entrant me) {
  final t = feed.t, order = t.standings;
  int placeOf(Entrant e) => e.place ?? order.indexOf(e) + 1;
  final place = placeOf(me);
  return GameRecap(
    gameId: 'holdem',
    title: 'Tournament',
    online: true,
    notes: const PokerNotes(),
    weight: pokerWeight(t.field),
    // (The bots count for the rank; they aren't people you've met.)
    field: [
      for (final e in order)
        if (!e.person)
          (
            rating: Ratings.bot('holdem', Difficulty.normal).toDouble(),
            score: placeOf(e) > place ? 1.0 : 0.0,
          ),
    ],
    players: [
      for (final e in order.where((e) => e.person))
        RecapPlayer(
          who: identical(e, me) ? feed.you : personaOf(e),
          place: placeOf(e),
          line: _ordinal(placeOf(e)),
          you: identical(e, me),
          bot: false,
          traits: identical(e, me)
              ? {'tourneys': 1, if (place <= t.shares.length) 'cashes': 1, if (place == 1) 'tourneyWins': 1}
              : const {},
        ),
    ],
  );
}

/// [e]'s face: a rival's own, a bot's look, a person's avatar.
Persona personaOf(Entrant e) {
  if (e.person) {
    return Persona(
      name: e.name,
      look: Look.headband,
      avatar: e.avatar == null ? Avatar.forName(e.name) : Avatar.fromJson(e.avatar!.cast<String, dynamic>()),
    );
  }
  final rival = Rival.all.where((r) => r.name == e.name).firstOrNull;
  return rival?.persona ?? Persona.bot(e.name, Look.values.asNameMap()[e.look] ?? Look.cap);
}

/// A table in a [Tournament]: the screen shows its live board, ticker and
/// clock.
abstract interface class TourneyView {
  TourneyFeed get feed;
}

/// Your table in a tournament ([Tournament]): 12 to 27 players at two to
/// five tables. You play your table here; the others play on by
/// themselves on the tournament's clock, hand by hand, while you do
/// (bots think, the blinds go up on time at every table, tables break up
/// and players move to fill seats, until the final table). You never move
/// (everyone comes to you); seats are turned round so you're at the
/// bottom. Out, you can watch the rest.
class TournamentController extends PokerController implements TourneyView {
  TournamentController._({
    required this.tournament,
    required this.tier,
    required this.memoryOf,
    required super.you,
    required super.seats,
    required TournamentTable super.table,
    required super.styles,
    required super.rng,
    super.pace,
  }) : _home = tournament.you.table,
       _homeSeat = tournament.you.seat,
       feed = TourneyFeed(tournament, you: you, title: tier.label, pool: tier.pool, prizes: tier.pool > 0),
       super._cash(difficulty: tier.difficulty);

  /// Sits you at your table in [t] (a new tournament, or one picked up
  /// again). [memoryOf] gives what a rival remembers of you.
  factory TournamentController.seat({
    required Tournament t,
    required TournamentTier tier,
    required Persona you,
    ReadMemory? Function(String name)? memoryOf,
    double pace = 1,
    Random? rng,
  }) {
    final r = rng ?? Random();
    final home = t.you.table, hs = t.you.seat;
    // Your table is played here; it never breaks.
    t.tables[home]
      ..external = true
      ..hand = null;
    t.protect = home;
    final table = TournamentTable(
      tournament: t,
      rng: r,
      button: (t.tables[home].button - hs) % tournamentSeats,
    );
    final c = TournamentController._(
      tournament: t,
      tier: tier,
      memoryOf: memoryOf ?? (_) => null,
      you: you,
      seats: List.filled(tournamentSeats, CashController._open),
      table: table,
      styles: List.filled(tournamentSeats, null),
      rng: r,
      pace: pace,
    );
    table.sit(0, you.name, t.you.stack);
    c.personas[0] = you;
    c._reseat(first: true);
    return c;
  }

  final Tournament tournament;
  final TournamentTier tier;
  final ReadMemory? Function(String name) memoryOf;
  final int _home, _homeSeat;

  @override
  final TourneyFeed feed;

  /// Who sits in each of your table's seats (local, you at 0).
  final List<Entrant?> _at = List.filled(tournamentSeats, null);

  TournamentTable get table => game as TournamentTable;

  int _tournamentSeat(int local) => (local + _homeSeat) % tournamentSeats;

  @override
  String get title => tier.label;

  @override
  int get fieldSize => tournament.field;

  @override
  int? get yourPlace => tournament.you.place ?? (tournament.over ? 1 : null);

  /// Your table as the tournament has it: newcomers sit down (a fresh read,
  /// a rival's memory), the empty seats clear. Says who joined.
  void _reseat({bool first = false}) {
    _at[0] = tournament.you;
    final joined = <String>[];
    for (var l = 1; l < tournamentSeats; l++) {
      final e = tournament.at(_home, _tournamentSeat(l));
      if (identical(e, _at[l])) continue;
      _at[l] = e;
      _sitReads(l, e?.name ?? '');
      if (e == null) {
        table.clear(l);
        personas[l] = CashController._open;
        _styles[l] = null;
        _bots[l] = null;
        continue;
      }
      joined.add(e.name);
      final rival = Rival.all.where((r) => r.name == e.name).firstOrNull;
      table.sit(l, e.name, e.stack);
      personas[l] = feed.persona(e);
      _styles[l] = e.botStyle;
      final memory = rival == null ? null : memoryOf(e.name);
      _bots[l] = PokerBot(
        style: e.botStyle,
        // A rival remembers you.
        difficulty: difficulty,
        rng: _rng,
        memory: memory,
        memoryWeight: rivalMemoryWeight(difficulty),
      );
    }
    if (first || joined.isEmpty) return;
    _nextBanner = joined.length == 1
        ? '${joined.single} joins your table'
        : '${joined.length} players join your table';
  }

  /// Rivals who sat at your table this tournament (they remember you).
  Iterable<({String name, PlayerReads reads})> get rivalsMet => [
    for (var l = 1; l < tournamentSeats; l++)
      if (_at[l] case final e? when Rival.all.any((r) => r.name == e.name))
        (name: e.name, reads: reads.players[0]),
  ];

  // --- The clock ----------------------------------------------------------------

  Timer? _clock;

  /// The bots at the other tables (one each, so each keeps its way).
  final _others = <String, PokerBot>{};

  PokerBot _bot(Entrant e) =>
      _others[e.name] ??= PokerBot(style: e.botStyle, difficulty: difficulty, rng: _rng);

  /// Seconds the table has waited on you in a row: past [_patience] the
  /// tournament's clock waits too (a bot game shouldn't punish a phone put
  /// down).
  var _waited = 0;
  static const _patience = 45;

  /// The tournament's events already passed on as banners here.
  int _heard = 0;

  @override
  void start() {
    _heard = tournament.events.lastOrNull?.n ?? 0;
    _clock = awakeTimer(Duration(milliseconds: (1000 * pace).round().clamp(1, 1000)), (_) => _second());
    super.start();
  }

  /// A second on the tournament's clock: the other tables play on.
  void _second() {
    if (_disposed) return;
    final waiting =
        tournament.you.live && (yourTurn || waitingForYou || canShowCards || phase == TablePhase.shuffle);
    _waited = waiting ? _waited + 1 : 0;
    if (_waited > _patience || tournament.over) return;
    tournament.advance(tournament.now + 1000, bot: _bot, rng: _rng);
    final last = tournament.events.lastOrNull?.n ?? 0;
    if (last > _heard) {
      for (final e in tournament.events.where((e) => e.n > _heard)) {
        if (e.kind == 'final' && tournament.you.live) _finalNext = true;
      }
      _heard = last;
    }
    feed.changed();
    // Waiting for players to come to your table.
    final parked = _parked;
    if (parked != null && tournament.you.live && tournament.playersAt(_home).length >= 2) {
      _parked = null;
      parked();
    }
  }

  /// Your table plays on once there are two of you.
  @override
  bool _canDeal() {
    _reseat();
    return tournament.playersAt(_home).length >= 2;
  }

  /// The stacks going into the hand, by tournament seat (who finishes
  /// lower when two go out at once).
  Map<int, int> _started = const {};

  /// The final table's first hand (its moment on screen).
  int? finalHand;
  var _finalNext = false;

  @override
  void _dealt(PokerHand h) {
    if (_finalNext) {
      _finalNext = false;
      finalHand = handNumber + 1;
    }
    _started = {for (final p in h.players) _tournamentSeat(p.seat): game.players[p.seat].stack};
  }

  @override
  void _betweenHands() {
    // Your table's hand into the tournament: stacks, who's out, who moves.
    final stacks = {
      for (var l = 0; l < tournamentSeats; l++)
        if (_at[l] != null) _tournamentSeat(l): game.players[l].stack,
    };
    final before = tournament.liveTables.length;
    tournament.homeHandOver(_home, stacks, _started, _tournamentSeat(game.buttonSeat), _rng);
    _heard = tournament.events.lastOrNull?.n ?? _heard;
    if (!tournament.you.live) {
      // Out: your table plays on by itself (watch the rest).
      tournament.release(_home);
      feed.changed();
      return;
    }
    _reseat();
    final tables = tournament.liveTables.length;
    if (tables == 1 && before > 1) {
      _finalNext = true;
    } else if (tables < before && _nextBanner == null) {
      _nextBanner = 'A table breaks up: $tables left';
    }
    feed.changed();
  }

  @override
  bool get _youBusted => !tournament.you.live;

  @override
  List<({int place, Persona who, bool you})> get lineup {
    // Your table, in tournament order.
    final order = tournament.standings;
    final here = [
      for (var l = 0; l < tournamentSeats; l++)
        if (_at[l] case final e? when l == 0 || !game.players[l].empty) (e: e, who: personas[l], you: l == 0),
    ];
    return [for (final x in here) (place: x.e.place ?? order.indexOf(x.e) + 1, who: x.who, you: x.you)]
      ..sort((a, b) => a.place.compareTo(b.place));
  }

  @override
  Traits _gameTraits(int place) => {
    'tourneys': 1,
    if (place <= tournament.shares.length) 'cashes': 1,
    if (place == 1) 'tourneyWins': 1,
    if (place == 1 && tier == TournamentTier.main) 'mainWins': 1,
  };

  @override
  List<({double rating, double score})> get _beyond {
    final order = tournament.standings, me = order.indexWhere((e) => e.you);
    final here = {for (var l = 0; l < tournamentSeats; l++) ?_at[l]};
    final theirs = Ratings.bot('holdem', difficulty).toDouble();
    return [
      for (final (k, e) in order.indexed)
        if (k != me && !here.contains(e)) (rating: theirs, score: k > me ? 1.0 : 0.0),
    ];
  }

  /// To pick it up again (between hands).
  @override
  Map<String, Object?> snapshot() => tournament.toJson();

  @override
  void dispose() {
    _clock?.cancel();
    feed.dispose();
    super.dispose();
  }
}
