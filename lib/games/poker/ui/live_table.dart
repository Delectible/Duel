part of 'poker_controller.dart';

/// A table of a [Tournament] shown from its live hands ([LiveHand]), as TV
/// shows a table: each hand dealt when the tournament deals it, the moves
/// at the players' own pace, catching up when it's behind. Out of the
/// tournament you see everyone's cards (the hole cam) and their chances;
/// still in, only what's shown at the table.
///
/// Online you also play your own table this way ([LiveTableController.seated]):
/// your seat turned round to the bottom, your own two cards, and your moves
/// sent to the referee.
class LiveTableController extends PokerController implements TourneyView {
  LiveTableController._({
    required this.feed,
    required this.tableNo,
    required super.you,
    required super.seats,
    required _LiveTable super.table,
    super.pace,
    this.mySeat = 0,
    this.send,
    this.nudge,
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

  /// Playing [table] online from [seat] (its seat at the table, turned
  /// round to the bottom): your moves go to [send].
  factory LiveTableController.seated(
    TourneyFeed feed,
    int table,
    int seat, {
    required void Function(Map<String, Object?> move) send,
    void Function(Map<String, Object?> move)? nudge,
    double pace = 1,
  }) {
    final c = LiveTableController._(
      feed: feed,
      tableNo: table,
      you: feed.you,
      seats: List.filled(tournamentSeats, CashController._open),
      table: _LiveTable(feed.t),
      pace: pace,
      mySeat: seat,
      send: send,
      nudge: nudge,
    );
    c._seatFrom(null);
    return c;
  }

  @override
  final TourneyFeed feed;

  /// Your seat at the table (playing), turned round to local seat 0.
  final int mySeat;

  /// Sends your move (playing); null: watching.
  final void Function(Map<String, Object?> move)? send;

  /// Tells the referee something that needs no answer (you've seen the
  /// hand: the next can come).
  final void Function(Map<String, Object?> move)? nudge;

  /// Local seat (you at 0 when playing) from the table's seat, and back.
  int _l(int seat) => (seat - mySeat) % tournamentSeats;
  int _s(int local) => (local + mySeat) % tournamentSeats;

  /// The table watched.
  final int tableNo;

  _LiveTable get _table => game as _LiveTable;

  @override
  bool get spectating => send == null;

  @override
  bool get online => send != null;

  @override
  bool isBotSeat(int seat) {
    final e = _who(_s(seat));
    return e != null && !e.person;
  }

  /// Your cards stay yours: nobody else would see them turned up.
  @override
  bool get _mayShow => false;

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

  /// Sits everyone in [lh] (null: whoever's at the table now). Between
  /// hands the last one's chips count as soon as it's played out (the
  /// referee settles it a moment later): nobody's stack jumps back to what
  /// it was, and whoever went out is gone from their seat.
  void _seatFrom(LiveHand? lh) {
    final last = _live;
    final played = lh == null && last != null && !last.settled ? last.after : null;
    for (var s = 0; s < tournamentSeats; s++) {
      final k = lh?.seats.indexOf(s) ?? -1;
      var e = lh == null ? feed.t.at(tableNo, s) : (k >= 0 ? _who(s) : null);
      final j = played == null ? -1 : last!.seats.indexOf(s);
      final stack = j >= 0 ? played![j] : e?.stack;
      if (lh == null && stack == 0) e = null;
      final l = _l(s);
      if (e == null) {
        _table.clear(l);
        personas[l] = CashController._open;
        continue;
      }
      final persona = feed.persona(e);
      if (personas[l].name != persona.name) reads.players[l] = PlayerReads();
      personas[l] = persona;
      _table.sit(l, e.name, lh == null ? stack! : lh.stacks[k]);
    }
  }

  // --- Replaying the table's hands ------------------------------------------

  @override
  bool get _youDeal => false;

  /// Playing: you went out in the hand just shown. No waiting for the
  /// referee to settle it: you're out on this phone at once.
  @override
  bool get _youBusted => send != null && justBusted.contains(0);

  /// The place you went out in (worked out here, as the referee will:
  /// whoever had fewer chips going into the hand finishes lower).
  int? outPlace;

  /// Works out [outPlace] from the hand you went out in.
  void _placeOut(LiveHand lh) {
    final after = lh.after;
    // (Settled on the referee's side already: its places stand.)
    if (after == null || lh.settled) return;
    final out = [
      for (final (k, s) in lh.seats.indexed)
        if (after[k] == 0) (seat: s, start: lh.stacks[k]),
    ]..sort((a, b) => a.start.compareTo(b.start));
    var place = feed.t.entrants.where((e) => e.place == null).length;
    for (final o in out) {
      if (o.seat == mySeat) outPlace = place;
      place--;
    }
  }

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
    // Dealt ahead (the first hands come with the seat draw): the cards go
    // round when the tournament starts.
    final early = lh.at - feed.now;
    if (early > 300) {
      _dealTimer?.cancel();
      _dealTimer = Timer(Duration(milliseconds: early), _onFeed);
      if (hand == null) _seatFrom(null);
      return false;
    }
    // Playing: your cards first.
    if (send != null && lh.seats.contains(mySeat)) {
      final mine = feed.mine;
      if (mine == null || mine.table != tableNo || mine.no != lh.no) return false;
    }
    _seatFrom(lh);
    _table
      ..nextButton = _l(lh.button)
      ..blindsNow = (lh.sb, lh.bb)
      ..levelNow = feed.t.levelAt(lh.at);
    return true;
  }

  static const _blank = PlayingCard(2, Suit.clubs);

  /// The hand numbered [no] as fresh as this phone has it.
  LiveHand? _numbered(int? no) => _live?.no == no ? _live : (_played?.no == no ? _played : null);

  @override
  Deck? _nextDeck() {
    final dealt = game.active.length * variant.cards;
    const boardAt = {1: 0, 2: 1, 3: 2, 5: 3, 7: 4};
    final no = _live?.no;
    return Deck.lazy((i) {
      if (isDraw) return i < dealt ? _blank : PlayingCard.hidden;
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
    _pos = lh.at + LiveHand.dealMs(lh.seats.length, lh.variant);
    // Under way already (the table just opened, or this phone was away):
    // straight to where it's got to, not played through.
    _jumping = _pos < feed.now - 500;
    if (!_jumping) _tableMoment(lh);
    // Playing: your own cards.
    final mine = feed.mine;
    final me = handIndex(0);
    if (send != null && mine != null && mine.no == lh.no && mine.table == tableNo && me != null) {
      h.players[me].hole
        ..clear()
        ..addAll([for (final c in mine.cards) PlayingCard.parse(c)]);
    }
    // The hole cam: every hand face up, and their chances.
    if (_camCards(h)) _camOdds(h);
  }

  /// Five-card draw: the new cards of whoever has swapped, as far as this
  /// phone may see them (yours; everyone's on the hole cam).
  void _newCards(PokerHand h) {
    if (!isDraw) return;
    final mine = feed.mine;
    final cam = feed.drawnAt(tableNo, _dealtNo ?? -1);
    for (final (k, p) in h.players.indexed) {
      if (!p.hole.any((c) => c.isHidden)) continue;
      final local = game.handSeats[k];
      final cards = send != null && local == 0 && mine?.no == _dealtNo && mine?.table == tableNo
          ? mine?.drawn
          : cam?[_s(local)];
      if (cards == null) continue;
      p.hole
        ..clear()
        ..addAll([for (final c in cards) PlayingCard.parse(c)]);
    }
  }

  @override
  void _play(PokerHand h, Move m) {
    super._play(h, m);
    _newCards(h);
  }

  /// Turns up the hole cam's cards for [h] (if they've come). True if any.
  bool _camCards(PokerHand h) {
    final holes = feed.holesAt(tableNo, _dealtNo ?? -1);
    if (holes == null) return false;
    // Turned up after the swap: what they had then.
    final drawn = isDraw ? feed.drawnAt(tableNo, _dealtNo ?? -1) : null;
    var any = false;
    for (final (k, p) in h.players.indexed) {
      final local = game.handSeats[k];
      final cards = p.swapped == null ? holes[_s(local)] : drawn?[_s(local)];
      if (cards == null || revealed.contains(local)) continue;
      p.hole
        ..clear()
        ..addAll([for (final c in cards) PlayingCard.parse(c)]);
      revealed.add(local);
      any = true;
    }
    return any;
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
    // Tables with someone still in: the hole cam once it's played out.
    _camCards(h);
    if (isDraw && (h.drawing || h.street == Street.preflop)) return;
    final shown = _played?.shown ?? const {};
    for (final e in shown.entries) {
      final i = handIndex(_l(e.key));
      if (i == null || revealed.contains(_l(e.key))) continue;
      h.players[i].hole
        ..clear()
        ..addAll([for (final c in e.value) PlayingCard.parse(c)]);
    }
  }

  @override
  bool _canAdvance(PokerHand h) {
    final lh = _played;
    if (lh == null || (isDraw && h.street == Street.preflop)) return true;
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
      if (!(_played?.shown.containsKey(_s(game.handSeats[i])) ?? true) &&
          !revealed.contains(game.handSeats[i]))
        i,
  };

  @override
  void _actFor(int seat, PokerHand h) {
    final lh = _played!;
    if (h.street.index > _street) {
      _street = h.street.index;
      _pos += 1000;
    }
    if (h.drawing && _drawPause != lh.no) {
      _drawPause = lh.no;
      _pos += 1000;
    }
    _camOdds(h);
    if (_cursor >= lh.moves.length) {
      _jumping = false;
      // The table moved on and this hand's moves never all came: catch up.
      if (_movedOn) return _resync();
      // Yours: the buttons are up (once). If your time runs out, the
      // referee's move for you comes next.
      if (seat == 0 && _yourTurnNow && _turnFor != (lh.no, _cursor)) {
        _turnFor = (lh.no, _cursor);
        hurrying = false;
        Sound.play(Sfx.yourTurn, gain: 0.7);
      }
      _park(_step);
      return;
    }
    final m = lh.moves[_cursor];
    final tempo = m[2];
    final think = tempo >= 0 ? onlineThinkMs(tempo / 100) + 300 : 700;
    _pos += think;
    // Caught up: from here on at the table's pace.
    if (_jumping && _pos > feed.now) _jumping = false;
    // Behind the table (the phone was busy): quicker.
    final wait = _movedOn ? 150 : (_pos - feed.now).clamp(150, think);
    _after(wait, () {
      final youBet = send != null && _youAreAggressor(h);
      _cursor++;
      _play(h, LiveHand.toMove(MoveKind.values[m[0]], m[1]));
      if (!_jumping && seat != 0) _talkAbout(seat, h, youBet: youBet);
      _afterMove();
    });
  }

  /// The hand whose pause before the swap has been counted ([_pos]).
  int? _drawPause;

  /// A hand's first word: the tournament's moment (the final table, the
  /// blinds up, the bubble), else now and then a bot passing the time.
  /// The same on every phone: the dice are the table's and the hand's.
  void _tableMoment(LiveHand lh) {
    final t = feed.t;
    final rng = Random(lh.no * 4099 + tableNo * 389 + 17);
    final bots = [
      for (final s in lh.seats)
        if (_who(s) case final e? when !e.person) s,
    ];
    if (bots.isEmpty) return;
    final fin = t.events.where((e) => e.kind == 'final').lastOrNull;
    final (what, chance) = fin != null && lh.at >= fin.t && lh.at - fin.t < 15000
        ? (Talk.finalTable, 0.9)
        : t.levelAt(lh.at) > t.levelAt(lh.at - 20000)
        ? (Talk.blindsUp, 0.6)
        : t.left == t.shares.length + 1
        ? (Talk.bubble, 0.35)
        : (Talk.chatter, 0.15);
    final roll = rng.nextDouble();
    final who = bots[rng.nextInt(bots.length)];
    if (roll < chance) _say(_l(who), what);
  }

  /// Catching up with a hand that was under way when the table opened.
  bool _jumping = false;

  /// (The result, once there, shows for its time.)
  @override
  bool get _instant => _jumping && phase != TablePhase.payout;

  /// The hand and move your turn sounded for.
  (int, int)? _turnFor;

  /// The tournament is waiting on you here (playing).
  bool get _yourTurnNow {
    final tt = _tt;
    return send != null && tt != null && tt.turn == mySeat && tt.hand?.no == _dealtNo && !tt.hand!.over;
  }

  @override
  bool get yourTurn => super.yourTurn && _yourTurnNow && (_played?.moves.length ?? 0) <= _cursor;

  /// Your move: shown at once, sent to the referee (which checks it).
  @override
  void act(Move move) {
    final lh = _played;
    final out = send;
    if (!yourTurn || out == null || lh == null) return;
    _parked = null;
    _cursor++;
    _pos = max(_pos, feed.now);
    super.act(move);
    out({'k': 'act', 'table': tableNo, 'no': lh.no, 'kind': move.kind.name, 'amount': move.amount});
  }

  /// Seconds left on your turn (the referee's clock).
  @override
  int? get turnSecondsLeft {
    final d = _tt?.deadline;
    if (!yourTurn || d == null) return null;
    return ((d - feed.now) / 1000).ceil().clamp(0, Tournament.turnMs ~/ 1000);
  }

  @override
  int get turnSeconds => Tournament.turnMs ~/ 1000;

  @override
  void _handEnded() {
    _jumping = false;
    _cursor = 0;
    _finishedNo = _dealtNo;
    _oddsFor = null;
    final lh = _played;
    // Whoever knocked someone out has a word.
    final won = [
      for (final e in (lh?.won ?? const <int, int>{}).entries)
        if (e.value > 0) e.key,
    ];
    if (justBusted.isNotEmpty && won.length == 1 && !justBusted.contains(_l(won.single))) {
      _say(_l(won.single), Talk.knockOut, chance: 0.7);
    }
    if (send == null || lh == null || lh.no != _live?.no) return;
    if (justBusted.contains(0)) _placeOut(lh);
    // You've seen it (Next hand, or its countdown ran out): once everyone
    // at the table has, the referee deals the next at once.
    if (lh.over && !lh.settled) nudge?.call({'k': 'next', 'table': tableNo, 'no': lh.no});
  }

  /// Wakes the table when a hand dealt ahead is due.
  Timer? _dealTimer;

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
    final e = _who(_s(seat));
    return e == null || e.person ? null : e.botStyle;
  }

  @override
  Random _talkRandom(int seat) => Random((_dealtNo ?? 0) * 7919 + _cursor * 131 + seat);

  // --- Following the tournament -----------------------------------------------

  void _onFeed() {
    if (_disposed) return;
    // Online the tournament comes afresh each time: the hand being shown
    // is the table's newest copy of it.
    final live = _live;
    if (live != null && _played != null && live.no == _played!.no) _played = live;
    if (hand case final h? when isDraw && h.players.any((p) => p.hole.any((c) => c.isHidden))) {
      _newCards(h);
      _notify();
    }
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
    _dealTimer?.cancel();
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
