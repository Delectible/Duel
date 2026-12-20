part of 'poker_controller.dart';

/// A table of a [Tournament] shown from its live hands ([LiveHand]), as TV
/// shows a table: each hand dealt when the tournament deals it, the moves
/// at the players' own pace, catching up when it's behind. Out of the
/// tournament you see everyone's cards (the hole cam) and their chances;
/// still in, only what's shown at the table.
class LiveTableController extends PokerController {
  LiveTableController._({
    required this.feed,
    required this.tableNo,
    required super.you,
    required super.seats,
    required _LiveTable super.table,
    super.pace,
  }) : super._cash(
         difficulty: Difficulty.normal,
         styles: List.filled(tournamentSeats, null),
         rng: Random(),
         resultTimeout: const Duration(seconds: 4),
       );

  /// Watching [table] of [feed]'s tournament.
  factory LiveTableController.watch(TourneyFeed feed, int table, {double pace = 1}) {
    final c = LiveTableController._(
      feed: feed,
      tableNo: table,
      you: const Persona.you(),
      seats: List.filled(tournamentSeats, CashController._open),
      table: _LiveTable(feed.t),
      pace: pace,
    );
    c._seatFrom(null);
    return c;
  }

  final TourneyFeed feed;

  /// The table watched.
  final int tableNo;

  _LiveTable get _table => game as _LiveTable;

  @override
  bool get spectating => true;

  @override
  String get title => 'Table ${tableNo + 1}';

  TourneyTable? get _tt => tableNo < feed.t.tables.length ? feed.t.tables[tableNo] : null;

  /// The table's hand as the tournament has it now.
  LiveHand? get _live => _tt?.hand;

  /// The hand being shown (kept when the table moves on to the next, so
  /// this one can finish).
  LiveHand? _played;
  int? _dealtNo, _finishedNo;
  int _cursor = 0;

  /// Where the hand being shown has got to on the tournament's clock.
  int _pos = 0;
  int _street = 0;

  /// The table dealt a newer hand than the one being shown.
  bool get _movedOn => _dealtNo != null && _live?.no != _dealtNo;

  /// Nobody plays here any more (it broke up), and the last hand's done.
  bool get gone => !feed.t.liveTables.contains(tableNo) && hand == null;

  /// Who sat at [seat] for the hand: whoever's there, else whoever went
  /// out there last.
  Entrant? _who(int seat) {
    final t = feed.t;
    final live = t.at(tableNo, seat);
    if (live != null) return live;
    final out = t.entrants.where((e) => !e.live && e.table == tableNo && e.seat == seat).toList()
      ..sort((a, b) => (a.place ?? 99).compareTo(b.place ?? 99));
    return out.firstOrNull;
  }

  /// Sits everyone in [lh] (null: whoever's at the table now).
  void _seatFrom(LiveHand? lh) {
    for (var s = 0; s < tournamentSeats; s++) {
      final k = lh?.seats.indexOf(s) ?? -1;
      final e = lh == null ? feed.t.at(tableNo, s) : (k >= 0 ? _who(s) : null);
      if (e == null) {
        _table.clear(s);
        personas[s] = CashController._open;
        continue;
      }
      final persona = feed.persona(e);
      if (personas[s].name != persona.name) reads.players[s] = PlayerReads();
      personas[s] = persona;
      _table.sit(s, e.name, lh == null ? e.stack : lh.stacks[k]);
    }
  }

  // --- Replaying the table's hands ------------------------------------------

  @override
  bool get _youDeal => false;

  @override
  bool get _youBusted => false;

  @override
  bool _canDeal() {
    final lh = _live;
    final ends = lh?.ends;
    if (lh == null ||
        lh.no == _dealtNo ||
        lh.no == _finishedNo ||
        // Over by now (on the board a while ago): wait for the next.
        lh.settled ||
        (ends != null && feed.now >= ends)) {
      // Between hands: who's sitting there now.
      if (hand == null) _seatFrom(null);
      return false;
    }
    _seatFrom(lh);
    _table
      ..nextButton = lh.button
      ..blindsNow = (lh.sb, lh.bb)
      ..levelNow = feed.t.levelAt(lh.at);
    return true;
  }

  static const _blank = PlayingCard(2, Suit.clubs);

  /// The hand numbered [no] as fresh as this phone has it.
  LiveHand? _numbered(int? no) => _live?.no == no ? _live : (_played?.no == no ? _played : null);

  @override
  Deck? _nextDeck() {
    final dealt = game.active.length * 2;
    const boardAt = {1: 0, 2: 1, 3: 2, 5: 3, 7: 4};
    final no = _live?.no;
    return Deck.lazy((i) {
      if (i < dealt) return _blank;
      final k = boardAt[i - dealt];
      final board = _numbered(no)?.board ?? const [];
      return k != null && k < board.length ? PlayingCard.parse(board[k]) : _blank;
    });
  }

  @override
  void _dealt(PokerHand h) {
    final lh = _live!;
    _cursor = 0;
    _street = 0;
    _dealtNo = lh.no;
    _played = lh;
    _pos = lh.at + LiveHand.dealMs(lh.seats.length);
    // The hole cam: every hand face up, and their chances.
    final holes = feed.holesAt(tableNo, lh.no);
    if (holes == null) return;
    for (final (k, p) in h.players.indexed) {
      final cards = holes[game.handSeats[k]];
      if (cards == null) continue;
      p.hole
        ..clear()
        ..addAll([for (final c in cards) PlayingCard.parse(c)]);
      revealed.add(game.handSeats[k]);
    }
    _camOdds(h);
  }

  /// Hole cam: everyone's chances, as the cards come.
  String? _oddsFor;
  void _camOdds(PokerHand h) {
    if (!feed.holeCam || revealed.isEmpty) return;
    final key = '${h.board.length}-${h.players.where((p) => !p.folded).length}';
    if (key == _oddsFor) return;
    _oddsFor = key;
    odds = const {};
    _updateOdds(h);
  }

  void _showCards(PokerHand h) {
    final shown = _played?.shown ?? const {};
    for (final e in shown.entries) {
      final i = handIndex(e.key);
      if (i == null || revealed.contains(e.key)) continue;
      h.players[i].hole
        ..clear()
        ..addAll([for (final c in e.value) PlayingCard.parse(c)]);
    }
  }

  @override
  bool _canAdvance(PokerHand h) {
    final lh = _played;
    if (lh == null) return true;
    final needed = switch (h.street) {
      Street.preflop => 3,
      Street.flop => 4,
      _ => 5,
    };
    final ok = h.isAllInRunout || h.street == Street.river ? lh.won != null : lh.board.length >= needed;
    if (!ok && _movedOn) _after(0, _resync);
    return ok;
  }

  @override
  void _beforeAdvance(PokerHand h) => _showCards(h);

  @override
  Set<int> _mucked(PokerHand h) => {
    for (final i in h.result?.shown.keys ?? const <int>[])
      if (!(_played?.shown.containsKey(game.handSeats[i]) ?? true) && !revealed.contains(game.handSeats[i]))
        i,
  };

  @override
  void _actFor(int seat, PokerHand h) {
    final lh = _played!;
    if (h.street.index > _street) {
      _street = h.street.index;
      _pos += 1000;
    }
    _camOdds(h);
    if (_cursor >= lh.moves.length) {
      // The table moved on and this hand's moves never all came: catch up.
      if (_movedOn) return _resync();
      _park(_step);
      return;
    }
    final m = lh.moves[_cursor];
    final tempo = m[2];
    final think = tempo >= 0 ? onlineThinkMs(tempo / 100) + 300 : 700;
    _pos += think;
    // Behind the table (just tuned in, or the phone was busy): quicker.
    final wait = _movedOn ? 150 : (_pos - feed.now).clamp(150, think);
    _after(wait, () {
      _cursor++;
      _play(h, LiveHand.toMove(MoveKind.values[m[0]], m[1]));
      _talkAbout(seat, h, youBet: false);
      _afterMove();
    });
  }

  @override
  void _handEnded() {
    _cursor = 0;
    _finishedNo = _dealtNo;
    _oddsFor = null;
  }

  /// Gives up on a hand this phone can't finish and deals the table's
  /// current one.
  void _resync() {
    if (_disposed || !_movedOn) return;
    _timer?.cancel();
    _countdown?.cancel();
    _parked = null;
    waitingForYou = false;
    secondsLeft = null;
    _cursor = 0;
    _finishedNo = _dealtNo;
    _played = null;
    _dealtNo = null;
    game.hand = null;
    phase = TablePhase.dealing;
    _newHand();
  }

  @override
  BotStyle? _talkStyle(int seat) {
    final e = _who(seat);
    return e == null || e.person ? null : e.botStyle;
  }

  @override
  Random _talkRandom(int seat) => Random((_dealtNo ?? 0) * 7919 + _cursor * 131 + seat);

  // --- Following the tournament -----------------------------------------------

  void _onFeed() {
    if (_disposed) return;
    // The table's dealt the next hand: don't sit on this one's result.
    if (waitingForYou && _movedOn) return nextHand();
    final parked = _parked;
    if (parked != null) {
      _parked = null;
      parked();
    }
  }

  @override
  void start() {
    feed.addListener(_onFeed);
    _newHand();
  }

  @override
  void dispose() {
    feed.removeListener(_onFeed);
    super.dispose();
  }
}

/// The table being shown: six seats, the hand's own blinds and button.
class _LiveTable extends TournamentTable {
  _LiveTable(Tournament t) : super(tournament: t, rng: Random(), button: 0);

  (int, int) blindsNow = blindLevels.first;
  int levelNow = 0;
  int? nextButton;

  @override
  (int, int) get blinds => blindsNow;

  @override
  int get level => levelNow;

  @override
  (int, int)? get nextBlinds => null;

  @override
  int get nextButtonSeat => nextButton ?? super.nextButtonSeat;

  @override
  bool get isOver => false;
}
