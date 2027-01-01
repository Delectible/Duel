part of 'poker_controller.dart';

/// A shared cash table, online: the referee deals and plays the bots;
/// this table replays each hand through the same engine (turned round so
/// you sit at the bottom), as the online Sit & Go does. Between hands it
/// takes the table as the server has it: who sat down, who left, stacks.
class OnlineCashController extends PokerController {
  OnlineCashController._({
    required this.service,
    required this.stake,
    required int mySeat,
    required Doc doc,
    required super.you,
    required super.seats,
    required CashGame super.table,
    super.pace,
    DateTime Function()? clock,
  }) : _mySeat = mySeat, // ignore: prefer_initializing_formals
       _doc = doc, // ignore: prefer_initializing_formals
       _clock = clock ?? DateTime.now,
       super._cash(
         difficulty: stake.difficulty,
         styles: List.filled(cashSeats, null),
         rng: Random(),
         resultTimeout: const Duration(seconds: 5),
       );

  /// The table [doc] (from the referee) with you sitting at it.
  factory OnlineCashController.forTable(
    CashService service,
    Doc heard, {
    required Persona you,
    double pace = 1,
    DateTime Function()? clock,
  }) {
    final doc = Blocks.of(service.party)?.masked(heard) ?? heard;
    final t = CashTableState.fromJson(doc);
    final me = t.seats.indexWhere((s) => s?.id == service.uid);
    final mySeat = me < 0 ? 0 : me;
    final game = CashGame(stake: t.stake, rng: Random(), button: (t.button - mySeat) % cashSeats);
    final c = OnlineCashController._(
      service: service,
      stake: t.stake,
      mySeat: mySeat,
      doc: doc,
      you: you,
      seats: List.filled(cashSeats, CashController._open),
      table: game,
      pace: pace,
      clock: clock,
    );
    c._seatFrom(t, null);
    // Lines said before you sat down aren't news.
    c._saidSeen = ((doc['said'] as Map?)?['n'] as int?) ?? 0;
    // Sat down mid-hand or opened again: what's happened plays at once.
    c._rushNo = (doc['hand'] as Map?)?['no'] as int?;
    c._rushTo = ((doc['hand'] as Map?)?['moves'] as List?)?.length ?? 0;
    for (final s in ((doc['hand'] as Map?)?['showed'] as List?) ?? const []) {
      if (c._rushNo case final no?) c._showsSeen.add((no, s as int));
    }
    c._listen();
    return c;
  }

  /// Follows the table and your cards; a stream that drops is picked up
  /// again (the watchdog in [_second] fetches the table meanwhile).
  void _listen() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    void again(Object? _) {
      if (_disposed || _relisten != null) return;
      _relisten = Timer(const Duration(seconds: 3), () {
        _relisten = null;
        if (!_disposed) _listen();
      });
    }

    _subs = [
      service
          .watch(stake)
          .listen(
            (d) {
              if (d == null) return;
              _beat.live();
              _onDoc(d);
            },
            onError: again,
            onDone: () => again(null),
          ),
      service
          .mine(stake)
          .listen(
            (d) {
              _mine = d;
              _newCards();
              _onDoc(_doc);
            },
            onError: again,
            onDone: () => again(null),
          ),
    ];
  }

  final CashService service;
  final CashStake stake;

  /// Your seat on the server; the table is turned round so it's at the
  /// bottom. Changes only if you sit back down somewhere else ([rebuy]).
  int get mySeat => _mySeat;
  int _mySeat;
  final DateTime Function() _clock;
  Doc _doc;
  Doc? _mine;
  List<StreamSubscription<Doc?>> _subs = const [];
  Timer? _tick;
  Timer? _relisten;

  @override
  bool get isCash => true;

  @override
  String? get _handId => '${stake.name} $_dealtNo';

  String get tableName => stake.label;

  CashGame get table => game as CashGame;

  /// The table as the server last had it.
  CashTableState get state => CashTableState.fromJson(_doc);

  /// Still seated on the server.
  bool get seated => state.seats.any((s) => s?.id == service.uid);

  /// Hands the referee has folded for you here (sat out for being away, or
  /// out of time): told when you're back.
  int get autoFolds => _playedFor('af');

  /// Turns it has checked for you.
  int get autoChecks => _playedFor('ac');

  int _playedFor(String key) {
    for (final s in (_doc['seats'] as List?) ?? const []) {
      if (s is Map && s['id'] == service.uid) return s[key] as int? ?? 0;
    }
    return 0;
  }

  /// The referee stood you up for being away five minutes ([LeftTable]):
  /// its note, or null. The screen closes and says so.
  Map<Object?, Object?>? get leftIdle => LeftTable.noteOf(_doc, service.uid);

  /// A call to the server failed: the HUD says it's reconnecting.
  bool trouble = false;

  /// The person (not you, not a bot) in the seat shown at [local], for a
  /// report: their uid, or null.
  String? personAt(int local) {
    final seats = state.seats;
    final s = local > 0 && local < cashSeats ? seats[_server(local)] : null;
    return s == null || s.id == service.uid || s.id.startsWith('bot:') ? null : s.id;
  }

  int _local(int server) => (server - mySeat) % cashSeats;
  int _server(int local) => (local + mySeat) % cashSeats;

  Map<Object?, Object?>? get _hand => _doc['hand'] as Map?;
  int? get _handNo => _hand?['no'] as int?;
  bool get _handOver => _hand?['won'] != null;

  /// The hand dealt on this table.
  int? _dealtNo;

  /// The hand this table is showing (the referee's number), for tests.
  @visibleForTesting
  int? get shownHandNo => _dealtNo;
  int _cursor = 0;

  /// The hand being shown, as the server last had it: kept when the
  /// server moves on to the next one, so this phone (still showing the
  /// bots think) can finish it.
  Map<Object?, Object?>? _played;

  /// The last hand this phone finished showing.
  int? _finishedNo;

  /// The server's hand [no], if this phone has it.
  Map<Object?, Object?>? _handNumbered(int? no) {
    if (no == null) return null;
    if (_played?['no'] == no) return _played;
    return _handNo == no ? _hand : null;
  }

  /// The server moved past the hand this phone is showing.
  bool get _movedOn => _dealtNo != null && _handNo != _dealtNo;

  /// Chips you'd leave with now (mid-hand: what's not in the pot).
  int get yourChips => handPlayer(0)?.stack ?? state.seats[mySeat]?.stack ?? 0;

  /// Top-up waiting for the next hand, as the server has it.
  int get pendingTopUp => state.seats[mySeat]?.topUp ?? 0;

  int get maxTopUp => max(0, stake.maxBuyIn - (state.seats[mySeat]?.stack ?? 0) - pendingTopUp);

  /// Seats everyone as [t] has them; for a hand, only those dealt in have
  /// chips (the rest sit out until the next).
  void _seatFrom(CashTableState t, Map<Object?, Object?>? hand) {
    final inHand = (hand?['seats'] as List?)?.cast<int>();
    final stacks = (hand?['stacks'] as List?)?.cast<int>();
    for (var l = 0; l < cashSeats; l++) {
      final s = _server(l);
      final seat = t.seats[s];
      if (seat == null) {
        table.clear(l);
        personas[l] = CashController._open;
        continue;
      }
      final k = inHand?.indexOf(s) ?? -1;
      final stack = inHand == null ? seat.stack : (k >= 0 ? stacks![k] : 0);
      final persona = l == 0
          ? you
          : seat.bot
          ? Persona.bot(seat.name, Look.values.asNameMap()[seat.look] ?? Look.cap)
          : Persona(
              name: seat.name,
              look: Look.headband,
              avatar: seat.avatar == null ? Avatar.forName(seat.name) : Avatar.fromJson(seat.avatar!),
            );
      _sitReads(l, persona.name);
      personas[l] = persona;
      table.sit(l, persona.name, stack);
    }
  }

  static const _blank = PlayingCard(2, Suit.clubs);

  List<PlayingCard>? get _myCards {
    final m = _mine;
    if (m == null || m['no'] != _handNo) return null;
    return [for (final c in (m['cards'] as List?) ?? const []) PlayingCard.parse('$c')];
  }

  /// Five-card draw: your new cards, once you've swapped and they've come.
  void _newCards() {
    if (!_drawnMissing) return;
    final m = _mine, drawn = m?['drawn'];
    if (drawn is! List || m?['no'] != _dealtNo) return;
    handPlayer(0)!.hole
      ..clear()
      ..addAll([for (final c in drawn) PlayingCard.parse('$c')]);
    _notify();
  }

  /// You've swapped and still hold cards nobody's told this phone.
  bool get _drawnMissing {
    final me = isDraw && hand != null ? handPlayer(0) : null;
    return me != null && (me.swapped ?? 0) > 0 && me.hole.any((c) => c.isHidden);
  }

  bool get _imIn => ((_hand?['seats'] as List?) ?? const []).contains(mySeat);

  // --- Replaying the server's hands ------------------------------------------

  @override
  bool get _youDeal => false;

  @override
  bool _canDeal() {
    // Stood up while waiting for the next hand (broke, or cashed out by
    // the referee): no more hands here; buy back in or leave.
    if (_youBusted) {
      if (phase != TablePhase.finished) {
        phase = TablePhase.finished;
        _notify();
      }
      return false;
    }
    final no = _handNo;
    if (no == null || no == _dealtNo) return false;
    if (_imIn && _myCards == null) return false;
    _seatFrom(state, _hand);
    table.nextButton = _local(_hand!['button']! as int);
    return table.canDeal;
  }

  @override
  Deck? _nextDeck() {
    final dealt = game.active.length * variant.cards;
    const boardAt = {1: 0, 2: 1, 3: 2, 5: 3, 7: 4};
    final no = _handNo;
    return Deck.lazy((i) {
      if (i < dealt) return _blank;
      // Five-card draw: new cards nobody here can see (yours come soon).
      if (isDraw) return PlayingCard.hidden;
      final k = boardAt[i - dealt];
      final board = (_handNumbered(no)?['board'] as List?) ?? const [];
      return k != null && k < board.length ? PlayingCard.parse('${board[k]}') : _blank;
    });
  }

  @override
  void _dealt(PokerHand h) {
    _cursor = 0;
    _dealtNo = _handNo;
    _played = _hand;
    final mine = _myCards;
    final me = handIndex(0);
    if (mine != null && me != null) {
      h.players[me].hole
        ..clear()
        ..addAll(mine);
    }
  }

  void _showCards(PokerHand h) {
    // Five-card draw: what's shown is what they had after the swap.
    if (isDraw && (h.drawing || h.street == Street.preflop)) return;
    final shown = (_played?['shown'] as Map?) ?? const {};
    for (final e in shown.entries) {
      final i = handIndex(_local(int.parse('${e.key}')));
      if (i == null) continue;
      h.players[i].hole
        ..clear()
        ..addAll([for (final c in e.value as List) PlayingCard.parse('$c')]);
    }
  }

  @override
  bool _canAdvance(PokerHand h) {
    final played = _played;
    if (played == null) return true;
    if (isDraw && h.street == Street.preflop) return true;
    final needed = switch (h.street) {
      Street.preflop => 3,
      Street.flop => 4,
      _ => 5,
    };
    final ok = h.isAllInRunout || h.street == Street.river
        ? played['won'] != null
        : ((played['board'] as List?) ?? const []).length >= needed;
    // The rest of the hand never reached this phone: on to the server's.
    if (!ok && _movedOn) _after(0, _resync);
    return ok;
  }

  @override
  void _beforeAdvance(PokerHand h) => _showCards(h);

  List<List<Object?>> get _playedMoves => ((_played?['moves'] as List?) ?? const []).cast<List<Object?>>();

  Move? _logged() {
    final moves = _playedMoves;
    if (_cursor >= moves.length) return null;
    final m = moves[_cursor];
    return OnlinePokerController._toMove(MoveKind.values[m[0]! as int], m[1]! as int);
  }

  @override
  void _actFor(int seat, PokerHand h) {
    _newCards();
    final m = _logged();
    if (m == null) {
      // The server moved on and this hand's moves never all came: catch up.
      if (_movedOn) return _resync();
      // Yours too: if your time runs out, the server's fold comes next.
      _park(_step);
      return;
    }
    final raw = _playedMoves[_cursor];
    final youBet = _youAreAggressor(h);
    final tempo = raw.length > 2 ? (raw[2]! as int) / 100 : null;
    // Bots take their time even when you've folded or sat out (you're
    // watching the table); only a phone that's fallen behind hurries.
    final think = seat == 0 || (_rushNo == _dealtNo && _cursor < _rushTo)
        ? 0
        : _movedOn
        ? 150
        : tempo != null
        ? onlineThinkMs(tempo)
        : 400;
    _after(think, () {
      _cursor++;
      _play(h, m);
      // The bots talk as they do at a table on the phone.
      if (seat != 0) _talkAbout(seat, h, youBet: youBet);
      _afterMove();
    });
  }

  // --- Talk, chat, sitting out ----------------------------------------------

  @override
  BotStyle? _talkStyle(int seat) {
    final s = state.seats[_server(seat)];
    return s != null && s.bot ? s.botStyle : null;
  }

  /// The same lines on every phone at the table: seeded by the hand, the
  /// move and the seat.
  @override
  Random _talkRandom(int seat) => Random((_dealtNo ?? 0) * 7919 + _cursor * 131 + _server(seat));

  @override
  bool get canChat => true;

  @override
  bool get preActions => true;

  /// The last line said at the table that this phone has shown.
  int _saidSeen = 0;

  @override
  void say(int line) {
    if (line < 0 || line >= cashChatLines.length) return;
    _showLine(0, cashChatLines[line], real: true);
    unawaited(service.say(stake, line).then((d) => _onDoc(d), onError: (Object _) {}));
  }

  /// Someone said something: a bubble by their seat (yours shows at once).
  void _heardSaid(Doc d) {
    final said = (d['said'] as Map?)?.cast<String, Object?>();
    final n = said?['n'] as int? ?? 0;
    if (said == null || n <= _saidSeen) return;
    _saidSeen = n;
    final seat = said['seat'] as int?, line = said['line'] as int?;
    if (seat == null || line == null || line < 0 || line >= cashChatLines.length) return;
    if (seat == mySeat) return;
    _showLine(_local(seat), cashChatLines[line], real: true);
  }

  @override
  bool get sittingOut => _sitOutAsked ?? state.seats[mySeat]?.sittingOut ?? false;

  /// Sit out / I'm back, just tapped: shown at once, until the referee
  /// answers (or doesn't: then it's as the table has it again).
  bool? _sitOutAsked;

  @override
  Future<void> setSittingOut(bool out) async {
    _sitOutAsked = out;
    _notify();
    try {
      final d = await service.sitOut(stake, out);
      _sitOutAsked = null;
      _onDoc(d);
    } on OnlineError {
      _sitOutAsked = null;
      _notify();
    } on Object {
      _sitOutAsked = null;
      _troubled();
    }
  }

  @override
  bool get yourTurn => super.yourTurn && !_movedOn && _doc['turn'] == mySeat && _logged() == null;

  @override
  void act(Move move) {
    if (!yourTurn) return;
    final version = _doc['version']! as int;
    final no = _dealtNo, at = _cursor;
    _cursor++;
    _play(hand!, move);
    _afterMove();
    final once = PartyService.newMove();
    _shownMine = (no, at, move);
    Future<void> send(int tries) async {
      try {
        final d = await service.move(stake, version, {
          'kind': move.kind.name,
          'amount': move.amount,
        }, once: once);
        _onDoc(d);
        // Answered, but not with this move in the hand's log (stood
        // up meanwhile, say): what this phone showed never happened.
        if (!_tookMove(no, at, move)) _redo();
        return;
      } on OnlineError {
        // Turned down: below.
      } on Object {
        _troubled();
        if (_disposed) return;
        final h = _handNumbered(no);
        final logged = ((h?['moves'] as List?) ?? const []).length > at;
        if (h != null && !logged && tries < 20) {
          await Future<void>.delayed(Duration(milliseconds: min(800 << min(tries, 2), 3000)));
          if (!_disposed) return send(tries + 1);
          return;
        }
      }
      if (_disposed) return;
      try {
        final d = await service.tick(stake, deal: false, beat: _beat.beat, cards: true);
        _takeCards(d);
        _onDoc(d);
        if (!_tookMove(no, at, move)) _redo();
      } on Object {
        _troubled();
      }
    }

    unawaited(send(0));
  }

  /// Your last move as this phone showed it, until the log has it.
  (int?, int, Move)? _shownMine;

  /// Whether hand [no]'s log, as this phone has it, has [move] at [at]
  /// (true too once that hand is out of sight: the table has moved on and
  /// catches up by itself).
  bool _tookMove(int? no, int at, Move move) {
    final h = _handNumbered(no);
    if (h == null) return true;
    final moves = (h['moves'] as List?) ?? const [];
    return at < moves.length && (moves[at] as List)[0] == move.kind.index;
  }

  /// Shows the hand again from the referee's log (a move this phone
  /// showed wasn't taken): dealt afresh, the moves so far at once.
  void _redo() {
    if (_disposed) return;
    _timer?.cancel();
    _countdown?.cancel();
    _parked = null;
    waitingForYou = false;
    secondsLeft = null;
    _cursor = 0;
    _played = null;
    _dealtNo = null;
    _rushNo = _handNo;
    _rushTo = ((_hand?['moves'] as List?) ?? const []).length;
    if (phase == TablePhase.finished) return _notify();
    phase = TablePhase.dealing;
    _newHand();
  }

  /// A tick's answer may carry your own cards (asked for with `cards`).
  void _takeCards(Doc d) {
    final mine = d['mine'];
    if (mine is! Map) return;
    final had = _mine?['no'];
    // (Never an older hand's over a newer one the listener brought.)
    if (had is int && mine['no'] is int && (mine['no']! as int) < had) return;
    _mine = mine.cast<String, Object?>();
    _newCards();
  }

  @override
  void _handEnded() {
    _cursor = 0;
    _finishedNo = _dealtNo;
  }

  // --- Showing cards after a hand -----------------------------------------

  /// Losing hands at a showdown that stay face down: yours unless you
  /// showed, and other people's as the referee has them.
  @override
  Set<int> _mucked(PokerHand h) => {
    ...super._mucked(h),
    for (final s in (_played?['mucked'] as List?) ?? const []) ?handIndex(_local(s as int)),
  };

  @override
  void _shown(int i) {
    final no = _dealtNo;
    if (no == null) return;
    unawaited(service.show(stake, no).then((d) => _onDoc(d), onError: (Object _) {}));
  }

  /// Everyone folded to a person (not you, not a bot): they may show.
  @override
  bool _othersMayShow(PokerHand h) {
    final w = h.showable;
    if (w == null || h.result?.showdown != false) return false;
    final seat = state.seats[_server(game.handSeats[w])];
    return game.handSeats[w] != 0 && seat != null && !seat.bot;
  }

  @override
  void _atPayout() => _heardShows();

  /// Shows already turned up here, by hand number.
  final _showsSeen = <(int, int)>{};

  /// Someone showed: up on the table while it's still on that hand, else
  /// (this phone moved on) a bubble by their seat with the cards.
  void _heardShows() {
    final played = _played;
    final h = hand;
    if (played != null && h != null && h.result != null && phase == TablePhase.payout) {
      for (final s in (played['showed'] as List?) ?? const []) {
        final server = s as int;
        if (server == mySeat || !_showsSeen.add((played['no']! as int, server))) continue;
        _showCards(h);
        if (handIndex(_local(server)) case final i?) _othersShowed(h, i);
      }
    }
    final last = _hand;
    final no = last?['no'] as int?;
    if (last == null || no == null || no != _finishedNo) return;
    final shown = (last['shown'] as Map?) ?? const {};
    for (final s in (last['showed'] as List?) ?? const []) {
      final server = s as int;
      if (server == mySeat || !_showsSeen.add((no, server))) continue;
      final cards = shown['$server'];
      if (cards is! List) continue;
      _showLine(
        _local(server),
        PokerController.shownLine([for (final c in cards) PlayingCard.parse('$c')]),
        real: true,
      );
    }
  }

  /// Gives up on a hand this phone can't finish (its moves were missed)
  /// and deals the server's current one.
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
    if (phase == TablePhase.finished) return _notify();
    phase = TablePhase.dealing;
    _newHand();
  }

  // --- Coming back to the app -------------------------------------------------

  /// Moves of hand [_rushNo] up to [_rushTo] play at once: they happened
  /// while this phone was away (or before it sat down).
  int? _rushNo;
  int _rushTo = 0;
  DateTime? _awayAt, _backAt;

  /// Back from the background: a hand or more past the one being shown,
  /// straight to the current one; what's happened in it plays at once.
  void _awayChanged() {
    if (_disposed) return;
    if (Away.now) {
      _awayAt = _clock();
      return;
    }
    if (_awayAt == null) return;
    _awayAt = null;
    _backAt = _clock();
    _jumpIfBehind();
  }

  /// Just back (a few seconds, while the table's news arrives): on to the
  /// server's hand, and its moves so far at once.
  void _jumpIfBehind() {
    final back = _backAt;
    if (back == null) return;
    if (_clock().difference(back) > const Duration(seconds: 6)) {
      _backAt = null;
      return;
    }
    final no = _handNo;
    // A whole hand or more went by: straight to the server's. (Only the
    // hand being shown finished: its end plays at once.)
    if (_movedOn && no != null && no > (_dealtNo ?? no) + 1 && phase != TablePhase.finished) {
      _resync();
    }
    final moves = ((_hand?['moves'] as List?) ?? const []).length;
    _rushTo = _rushNo == no ? max(_rushTo, moves) : moves;
    _rushNo = no;
  }

  /// Out of chips as the server has it (sitting out a hand isn't broke).
  @override
  bool get _youBusted {
    final me = state.seats[mySeat];
    return me == null || me.id != service.uid || me.stack + me.topUp == 0;
  }

  // --- Following the server --------------------------------------------------

  late DateTime _heard = _clock();
  Object? _turnAt;
  Object? _endedAt;
  late DateTime _endedHeard = _clock();
  int? _asked;
  late DateTime _askedAt = _clock();

  /// Since when this table has been waiting on the server (null: it isn't).
  DateTime? _stuckSince;
  late DateTime _fetchedAt = _clock();
  DateTime? _relistenedAt;

  /// How often this phone checks in ([TableBeat]).
  final _beat = TableBeat();

  /// This phone's place among the people at the table who are here (0:
  /// the first to ask for what's due).
  int get _rank {
    final seats = (_doc['seats'] as List?) ?? const [];
    var n = 0;
    for (var i = 0; i < seats.length && i < _mySeat; i++) {
      final s = seats[i];
      if (s is Map && s['away'] != true && s['out'] == null && !'${s['id']}'.startsWith('bot:')) n++;
    }
    return n;
  }

  /// The table version this phone has shown up for (its turn).
  int? _shownUp;

  /// Dealt into the hand on the table and your cards haven't come.
  bool get _noCards => _imIn && !_handOver && _myCards == null;
  DateTime? _noCardsSince, _cardsAskedAt;

  /// Asks the referee to move the table on, and says this phone's here.
  /// Your cards come back with the answer when their live document isn't
  /// bringing them (a deaf listener: every tick; else only once they're
  /// missing).
  void _ask({bool deal = true}) {
    final cards = _beat.deaf || _noCards;
    if (cards) _cardsAskedAt = _clock();
    unawaited(
      service
          .tick(stake, deal: deal, beat: _beat.beat, cards: cards)
          .then(
            (d) {
              _beat.answered(d, news: (d['version'] as int? ?? 0) > (_doc['version'] as int? ?? 0));
              _takeCards(d);
              _onDoc(d);
            },
            onError: (Object _) {
              // (It never arrived: this phone hasn't shown up yet.)
              _shownUp = null;
              _troubled();
            },
          ),
    );
  }

  void _onDoc(Doc heard) {
    if (_disposed) return;
    // Someone you blocked: "Player", a plain face, nothing they say.
    final d = Blocks.of(service.party)?.masked(heard) ?? heard;
    if ((d['version'] as int? ?? 0) < (_doc['version'] as int? ?? 0)) return;
    if (d['version'] != _doc['version']) _stuckSince = null;
    _doc = d;
    trouble = false;
    // Stood up for being away: nothing more to show here.
    if (leftIdle != null) return _notify();
    _heardSaid(d);
    if (_hand?['no'] == _dealtNo && _dealtNo != null) _played = _hand;
    _heardShows();
    _jumpIfBehind();
    if (d['turnAt'] != _turnAt) {
      _turnAt = d['turnAt'];
      _heard = _clock();
    }
    if (d['endedAt'] != _endedAt) {
      _endedAt = d['endedAt'];
      _endedHeard = _clock();
    }
    // Not dealt into a hand yet (sat down mid-hand, or between hands):
    // show the table as it is.
    if (hand == null && phase != TablePhase.finished) _seatFrom(state, null);
    if (_shownMine case (final no, final at, final move)?) {
      final moves = _handNumbered(no)?['moves'] as List?;
      if (moves == null || moves.length > at) {
        _shownMine = null;
        if (!_tookMove(no, at, move)) return _redo();
      }
    }
    final parked = _parked;
    if (parked != null) {
      _parked = null;
      parked();
    } else {
      _notify();
    }
  }

  void _troubled() {
    if (_disposed) return;
    trouble = true;
    _notify();
  }

  @override
  void start() {
    _tick = awakeTimer(const Duration(seconds: 1), (_) => _second());
    Absent.notifier.addListener(_absentChanged);
    Away.notifier.addListener(_awayChanged);
    _newHand();
  }

  /// Stepped away ([Absent]) or back: the referee hears at once (sat out,
  /// your turn played; or back in), not at the next check-in.
  void _absentChanged() {
    if (_disposed) return;
    IdleWatch.expect(this, false);
    _askedAt = _clock();
    _ask(deal: false);
  }

  /// Asks the server to move on: deal the next hand once the last has been
  /// up a while, or claim a turn that ran out.
  void _second() {
    if (_disposed) return;
    final v = _doc['version'] as int?;
    final now = _clock();
    var due = false;
    if (_hand == null) {
      due = true;
    } else if (_handOver) {
      // The next hand once this phone has shown this one (the server
      // waits its two seconds), or after a while whatever this phone's up to.
      // One phone asks; the others see the table move (each a second
      // later than the one before, if it hasn't).
      final since = now.difference(_endedHeard).inMilliseconds - _rank * 1000;
      due = (_finishedNo == _handNo && since > 2000) || since > 15000;
      // Asked a little early: again next second, not in five.
      if (due && _asked == v && now.difference(_askedAt).inMilliseconds >= 1000) _asked = null;
    } else {
      final d = _doc['deadline'] as int?, at = _doc['turnAt'] as int?;
      if (d != null && at != null) {
        due = (d - at) - now.difference(_heard).inMilliseconds < -1500 - _rank * 1000;
      }
    }
    _watchdog(now);
    // "Are you still here?" counts while the table waits on you.
    IdleWatch.expect(this, yourTurn && !Absent.now);
    _notify();
    // Asked once per table version; again every few seconds if nothing came
    // of it (a lost call, or the server not ready yet). Now and then
    // regardless ([TableBeat]): it tells the referee this phone's still
    // here, and moves on anyone else whose phone has gone.
    final since = now.difference(_askedAt);
    final checkIn = since.inSeconds >= _beat.every;
    final again = due && since.inSeconds >= TableBeat.fast;
    // The table's waiting on you and you haven't moved yet: still here.
    final showUp =
        _beat.slowNow &&
        !_handOver &&
        _doc['turn'] == _mySeat &&
        _doc['deadline'] != null &&
        _shownUp != v &&
        now.difference(_heard).inMilliseconds >= TableBeat.showUp;
    // Dealt in and your cards haven't come within a second or two (they
    // have their own live document, a third of a second behind the table
    // as a rule): asked for, and again every three seconds until they do.
    if (!_noCards) {
      _noCardsSince = null;
    } else {
      _noCardsSince ??= now;
    }
    final asked = _cardsAskedAt;
    final wantCards =
        _noCards &&
        now.difference(_noCardsSince!).inMilliseconds >= 1000 &&
        (asked == null || now.difference(asked).inSeconds >= 3);
    if ((due && _asked != v) || again || checkIn || showUp || wantCards) {
      _asked = v;
      _askedAt = now;
      _fetchedAt = now;
      if (_doc['turn'] == _mySeat) _shownUp = v;
      // Between hands, only once this phone has shown the last one.
      _ask(deal: due || !_handOver);
    }
  }

  /// A table waiting on a move that never comes (a dropped stream, a lost
  /// update): fetch the table afresh every few seconds until it moves.
  void _watchdog(DateTime now) {
    if (!_drawnMissing && (_parked == null || yourTurn)) {
      _stuckSince = null;
      return;
    }
    final since = _stuckSince ??= now;
    // Dealt in, but your cards haven't come (their stream went quiet):
    // listen afresh, which reads them again.
    if (_imIn &&
        (_myCards == null || _drawnMissing) &&
        now.difference(since).inSeconds >= 3 &&
        now.difference(_relistenedAt ?? since).inSeconds >= 3) {
      _relistenedAt = now;
      _listen();
    }
    // (Every ten seconds while the listener seems fine; it counts as a
    // check-in too.)
    final every = _beat.slowNow ? 2 * TableBeat.fast : TableBeat.fast;
    if (now.difference(since).inSeconds < 10 || now.difference(_fetchedAt).inSeconds < every) return;
    _fetchedAt = now;
    _askedAt = now;
    _ask();
  }

  /// Seconds left for whoever is to act: people only, once this phone has
  /// reached their turn (never under a bot it's still showing).
  @override
  int? get turnSecondsLeft {
    final d = _doc['deadline'] as int?, at = _doc['turnAt'] as int?;
    if (d == null || at == null || _handOver || _movedOn) return null;
    final seat = actingSeat;
    if (seat == null || _server(seat) != _doc['turn'] || _logged() != null) return null;
    final ms = (d - at) - _clock().difference(_heard).inMilliseconds;
    return (ms / 1000).ceil().clamp(0, 30);
  }

  /// Stands you up (now, or once you've folded and the hand is over).
  Future<void> leave() async {
    try {
      await service.leave(stake);
    } on Object {
      // The server stands you up after your turns run out, chips and all.
    }
  }

  Future<String?> topUp(int pips) async {
    try {
      _onDoc(await service.topUp(stake, pips));
      return null;
    } on OnlineError catch (e) {
      return e.message;
    } on Object {
      return OnlineError.unreachable;
    }
  }

  /// Broke: more chips (still seated), or sit back down.
  Future<String?> rebuy(int pips) async {
    try {
      // Cashed out already (broke): back to the same seat if it's open.
      final d = seated ? await service.topUp(stake, pips) : await service.sit(stake, pips, seat: mySeat);
      _onDoc(d);
      final at = state.seats.indexWhere((s) => s?.id == service.uid);
      if (at >= 0 && at != mySeat && phase == TablePhase.finished) _moveTo(at);
      if (phase == TablePhase.finished) {
        _seatFrom(state, null);
        phase = TablePhase.dealing;
        _newHand();
      }
      return null;
    } on OnlineError catch (e) {
      return _seatedAfterAll() ? null : e.message;
    } on Object {
      try {
        _onDoc(await service.tick(stake));
      } on Object {
        // Still no line.
      }
      return _seatedAfterAll() ? null : OnlineError.unreachable;
    }
  }

  /// "Out of chips", yet the referee has you seated with some (the buy-in's
  /// answer was lost): back in the game.
  bool _seatedAfterAll() {
    final at = state.seats.indexWhere((s) => s?.id == service.uid);
    if (phase != TablePhase.finished || at < 0 || state.seats[at]!.stack <= 0) return false;
    if (at != mySeat) _moveTo(at);
    _seatFrom(state, null);
    phase = TablePhase.dealing;
    _newHand();
    return true;
  }

  /// Sat back down in seat [at] (yours was taken): turn the table round to
  /// it and start afresh from the server's next hand.
  void _moveTo(int at) {
    _mySeat = at;
    for (var l = 0; l < cashSeats; l++) {
      _sitReads(l, '');
    }
    _cursor = 0;
    _played = null;
    _dealtNo = _handNo;
    _finishedNo = _handNo;
  }

  @override
  void dispose() {
    _tick?.cancel();
    _relisten?.cancel();
    Absent.notifier.removeListener(_absentChanged);
    Away.notifier.removeListener(_awayChanged);
    IdleWatch.expect(this, false);
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    super.dispose();
  }
}
