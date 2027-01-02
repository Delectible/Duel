part of 'bj_controller.dart';

/// A shared blackjack table, played through the referee. The table doc has
/// every card dealt so far (the dealer's hole card hidden until it turns),
/// the bets, insurance and moves: the round is rebuilt from them through
/// the same engine and played back event by event, as at a table here.
/// Your bets, insurance and moves go to the referee; it plays the bots and
/// moves the pips (your balance follows the wallet).
class OnlineBjController extends BjController {
  OnlineBjController({required this.service, required Doc doc, required super.account, super.pace})
    : _doc = doc,
      super(table: BjTable.ofDoc(doc) ?? bjTables.first, bots: 0, rules: _rulesOf(doc)) {
    _applySeats(doc);
    _apply(doc, first: true);
    _listen();
    // Any phone at the table moves it on when something's due ([_armDue]),
    // and says now and then that it's still here ([_beatNow]).
    _ticker = awakeTimer(const Duration(seconds: _beatSecs), (_) => _beatNow());
    // Stepped away ([Absent]) or back: the referee hears at once.
    Absent.notifier.addListener(_tick);
    // "Are you still here?" counts while the table waits on you.
    addListener(_expect);
  }

  /// The table waits on you: your bet, your insurance answer, your hand.
  bool get waitingOnYou =>
      seated &&
      !away &&
      (yourTurn ||
          (canInsure && !_sending) ||
          (phase == BjPhase.betting && _doc['phase'] == 'betting' && !betIn && !_sending));

  void _expect() => IdleWatch.expect(this, !_disposed && waitingOnYou && !Absent.now);

  /// Follows the table; a listener that breaks is picked up again (the
  /// ticks fetch the table meanwhile).
  void _listen() {
    _sub?.cancel();
    _sub = service
        .watch(table.id)
        .listen(
          (d) {
            if (d == null) return;
            _beat.live();
            _apply(d);
          },
          onError: (Object _) {
            _troubled();
            _relisten?.cancel();
            _relisten = Timer(const Duration(seconds: 3), () {
              if (!_disposed) _listen();
            });
          },
        );
  }

  Timer? _relisten;

  /// A call to the table isn't getting through: "Reconnecting…".
  bool trouble = false;

  void _troubled() {
    if (_disposed || trouble) return;
    trouble = true;
    _notify();
  }

  final BjService service;
  Doc _doc;
  StreamSubscription<Doc?>? _sub;
  Timer? _ticker;

  /// The round on show (its number), and a newer table waiting for the
  /// playback to finish.
  int _roundNo = -1;
  Doc? _pending;

  /// Caught up and waiting for the table to move.
  bool _idle = false;

  /// Showing the last round's result for a moment.
  bool _resting = false;

  /// Your bet for this round is in.
  bool betIn = false;
  bool _sending = false;

  /// The move just tapped, until the referee answers.
  BjMove? _sentMove;

  @override
  bool get canAutoSkip => false;

  @override
  BjMove? get sent => _sending ? _sentMove : null;

  /// Insurance answered (on its way): the question goes at once.
  @override
  bool get canInsure => super.canInsure && !(_sending && _answering);
  var _answering = false;

  static BjRules _rulesOf(Doc doc) => (BjTable.ofDoc(doc) ?? bjTables.first).onlineRules;

  int get _version => _doc['version'] as int? ?? 0;

  List<Map<Object?, Object?>?> get _seatDocs => [for (final s in (_doc['seats']! as List)) s as Map?];

  int get _mine => [for (final s in (_doc['seats']! as List)) (s as Map?)?['id']].indexOf(service.uid);

  /// Still seated here, as the referee has it (stood up after a long
  /// quiet spell, or too many rounds sat out: the screen offers to sit
  /// again).
  bool get seated => _mine >= 0;

  /// The referee stood you up for being away five minutes ([LeftTable]):
  /// its note (from the newest table heard), or null. The screen closes
  /// and says so.
  Map<Object?, Object?>? get leftIdle =>
      _tableGone ? const {} : LeftTable.noteOf(_pending ?? _doc, service.uid);

  /// The home table itself is no more (a day with nobody there).
  var _tableGone = false;

  /// The referee is sitting you out: your phone went quiet (back on its
  /// next check-in, which is now).
  bool get away => seated && (_seatDocs[_mine]?['away'] == true);

  /// Hands the dealer has stood for you here (away, or out of time): told
  /// when you're back.
  int get stoodFor => seated ? (_seatDocs[_mine]?['as'] as int? ?? 0) : 0;

  /// Your seat (where you last sat, once you're stood up: the table keeps
  /// its place).
  @override
  int get youSeat {
    final i = _mine;
    if (i >= 0) _lastSeat = i;
    return _lastSeat;
  }

  int _lastSeat = 2;

  /// Sits you down again (stood up while away).
  Future<String?> sitAgain() async {
    try {
      final d = await service.sit(table.id, seat: _lastSeat);
      news = null;
      _apply(d);
      service.party.account.seatedAt = 'bj:${table.id}';
      return null;
    } on OnlineError catch (e) {
      return e.message;
    } on Object {
      _troubled();
      return OnlineError.unreachable;
    }
  }

  @override
  bool get _local => false;

  @override
  bool get credit => false;

  /// A home table's play chips: everyone's, as the referee has them.
  Map<Object?, Object?> get _stacks => (_doc['stacks'] as Map?) ?? const {};

  /// Pips here (the wallet, followed by the account); at a home table, your
  /// play chips.
  @override
  int get balance => table.playChips ? _stacks[service.uid] as int? ?? 0 : super.balance;

  @override
  int get spare => balance - (round!.staked(youSeat) - (you.bet ?? 0));

  /// Home tables keep your pips record out of it.
  @override
  bool get _pips => !table.playChips;

  @override
  bool get canTopUp => super.canTopUp && seated && !betIn && !_sending && _doc['phase'] == 'betting';

  @override
  void topUp() {
    if (!canTopUp) return;
    final no = _doc['no'];
    _send(
      () => service.refill(table.id),
      then: () {
        Sound.play(Sfx.chips);
        _say(-1, 'Fresh chips. Good luck!');
      },
      still: () => _doc['phase'] == 'betting' && _doc['no'] == no,
    );
  }

  @override
  int get shoeLeft => _doc['left'] as int? ?? table.onlineRules.decks * 52;

  @override
  int get shoeDecks => table.onlineRules.decks;

  @override
  double get decksLeft => max(0.5, shoeLeft / 52);

  @override
  bool get canDeal => super.canDeal && seated && !betIn && !_sending && _doc['phase'] == 'betting';

  // --- The table doc -----------------------------------------------------------

  void _apply(Doc d, {bool first = false}) {
    if (!first && (d['version'] as int? ?? 0) < _version) return;
    trouble = false;
    _armDue(d);
    // Still playing back the last round (or showing how it went): a newer
    // round waits for it.
    final later = (d['no'] as int? ?? 0) > _roundNo && round != null;
    if (!first && later && (_resting || !_idle)) {
      _pending = d;
      if (leftIdle != null) _notify();
      return;
    }
    final shuffled = (d['shuffles'] as int? ?? 0) > (_doc['shuffles'] as int? ?? 0);
    _doc = d;
    // The table has moved past what was sent: it's in (or too late).
    if (_sending && !(_sentStill?.call() ?? true)) {
      _sendNo++;
      _sending = _answering = false;
      _sentMove = null;
    }
    if (shuffled && !first) {
      shuffles++;
      Sound.play(Sfx.shuffle);
      _say(-1, dealerLine(BjTalk.shuffle, _rng));
    }
    final no = d['no'] as int? ?? 0;
    switch (d['phase']) {
      case 'idle':
      case 'betting':
        _applySeats(d);
        _betting(d);
      default:
        if (no != _roundNo) {
          _applySeats(d);
          _newRound(d, first: first);
        } else {
          _rebuild(d);
          if (phase == BjPhase.insurance && !round!.insuring) phase = BjPhase.dealing;
          if (_idle) {
            _idle = false;
            _playBack();
          }
        }
    }
    _notify();
  }

  /// The seats from the doc: you, bots and other people (each a bot-shaped
  /// seat here: the referee plays the bots).
  void _applySeats(Doc heard) {
    // Someone you blocked: "Player" with a plain face.
    final d = Blocks.of(service.party)?.masked(heard) ?? heard;
    final docs = [for (final s in (d['seats']! as List)) s as Map?];
    seats
      ..clear()
      ..addAll([
        for (final s in docs)
          if (s == null)
            BjSeat.empty()
          else if (s['id'] == service.uid)
            BjSeat(account.persona, null, 0)
          else if (s['bot'] == true)
            BjSeat(
              Persona.bot(s['name']! as String, Look.values.asNameMap()[s['look']] ?? Look.cap),
              BjBot(style: BjStyle.bookie, difficulty: table.difficulty, rng: _rng),
              s['chips'] as int? ?? 0,
            )
          else
            BjSeat(
              Persona(
                name: s['name'] as String? ?? 'Player',
                look: Look.headband,
                avatar: s['avatar'] is Map
                    ? Avatar.fromJson((s['avatar']! as Map).cast<String, dynamic>())
                    : Avatar.forName(s['name'] as String? ?? 'Player'),
              ),
              BjBot(style: BjStyle.bookie, difficulty: table.difficulty, rng: _rng),
              // Play chips are on show at a home table; pips never are.
              _stacksIn(d)[s['id']] as int? ?? 0,
              person: true,
            ),
      ]);
  }

  /// The person (not you) in [seat], for a report: their uid, or null.
  String? personAt(int seat) {
    final s = seat >= 0 && seat < _seatDocs.length ? _seatDocs[seat] : null;
    final id = s?['id'];
    return s == null || s['bot'] == true || id is! String || id == service.uid ? null : id;
  }

  static Map<Object?, Object?> _stacksIn(Doc d) => (d['stacks'] as Map?) ?? const {};

  void _betting(Doc d) {
    final wants = (d['wants'] as Map?) ?? const {};
    betIn = wants.containsKey('$youSeat');
    if (phase != BjPhase.betting) {
      phase = BjPhase.betting;
      speech.clear();
      for (final s in seats) {
        s.bet = null;
      }
      bet = min(max(bet, table.min), maxBet);
    }
    news = d['phase'] == 'idle' ? 'Waiting for the table to open…' : null;
  }

  /// The round from the doc: the cards dealt so far (a stand-in for the
  /// hole card while it's down), the bets, insurance and moves.
  BjRound _build(Doc d) {
    final hole = d['hole'] as int?;
    final cards = <PlayingCard>[
      for (final (i, c) in ((d['cards'] as List?) ?? const []).indexed)
        c == null || i == hole && c == null ? PlayingCard.parse('2c') : PlayingCard.parse(c as String),
    ];
    final bets = [for (final b in (d['bets'] as List?) ?? List<Object?>.filled(bjSeatCount, null)) b as int?];
    final r = BjRound(
      shoe: Shoe(_rng, decks: shoeDecks, stacked: cards),
      bets: bets,
      rules: table.onlineRules,
    );
    final insured = d['insured'] as List?;
    if (r.insuring && insured != null) r.insure({for (final s in insured) s as int});
    for (final m in (d['moves'] as List?) ?? const []) {
      if (!r.playing) break;
      r.act(BjMove.values.byName((m as List)[1]! as String));
    }
    return r;
  }

  void _newRound(Doc d, {required bool first}) {
    _roundNo = d['no'] as int? ?? 0;
    round = _build(d);
    final bets = (d['bets'] as List?) ?? const [];
    for (final (i, s) in seats.indexed) {
      s.bet = i < bets.length ? bets[i] as int? : null;
    }
    shown = [for (final h in round!.hands) List.filled(h.length, 0, growable: true)];
    dealerShown = 0;
    holeUp = false;
    resultsUp = false;
    lastNet = null;
    lastBlackjack = false;
    _cursor = 0;
    _idle = false;
    betIn = false;
    rounds++;
    phase = BjPhase.dealing;
    speech.clear();
    Sound.play(Sfx.chips);
    _after(300, _playBack);
  }

  /// The same round, further on: rebuilt (the events so far are the same;
  /// the hole card may now be the real one).
  void _rebuild(Doc d) => round = _build(d);

  // --- Playback hooks ------------------------------------------------------------

  @override
  void _decide() {
    final r = round!;
    _idle = true;
    if (r.turn?.$1 == youSeat) hurrying = false;
    if (r.insuring) return;
    final t = r.turn;
    if (t == null) return;
    phase = BjPhase.playing;
    if (t.$1 == youSeat) Sound.play(Sfx.yourTurn, gain: 0.7);
    _notify();
  }

  @override
  void _insuranceOffered() {
    _idle = true;
    // The referee may have moved on already (insurance answered).
    if (!round!.insuring) {
      _idle = false;
      phase = BjPhase.dealing;
      _after(250, _playBack);
    }
  }

  @override
  void _paid(int staked, int net) {
    if (you.bet case final b?) session.yourBet(b, 0);
    // Play chips: the referee moved them, and they're kept out of your record.
    if (table.playChips) return;
    account.payoutStats('blackjack', staked: staked, back: staked + net);
  }

  @override
  void _afterRound() {
    _idle = true;
    _resting = true;
    _after(2600, () {
      _resting = false;
      final next = _pending;
      _pending = null;
      if (next != null) _apply(next);
    });
  }

  // --- Your side --------------------------------------------------------------------

  @override
  void deal() {
    if (!canDeal) return;
    final no = _doc['no'];
    _send(
      () => service.bet(table.id, bet),
      // (An answer a whole round late isn't about this one.)
      then: () => betIn = betIn || _doc['no'] == no,
      still: () => _doc['phase'] == 'betting' && _doc['no'] == no,
    );
    Sound.play(Sfx.chips);
  }

  /// Sit this round out.
  void skip() {
    if (_doc['phase'] != 'betting' || betIn) return;
    final no = _doc['no'];
    _send(
      () => service.bet(table.id, 0),
      // (An answer a whole round late isn't about this one.)
      then: () => betIn = betIn || _doc['no'] == no,
      still: () => _doc['phase'] == 'betting' && _doc['no'] == no,
    );
  }

  @override
  void act(BjMove m) {
    if (!moves.contains(m) || _sending) return;
    final r = round!, allowed = moves;
    final h = r.current, up = r.upCard;
    final version = _version;
    _sentMove = m;
    // Resent only while the table is where it was (the referee checks
    // the version, so a move that did land can't land twice).
    _send(
      () => service.move(table.id, version, m.name),
      then: () => session.decided(h, up, allowed, m, rules: table.onlineRules),
      still: () => _version == version,
    );
  }

  @override
  void insure(bool yes) {
    if (!canInsure || _sending) return;
    final no = _doc['no'];
    _answering = true;
    // The count isn't kept here: insurance is off the book.
    _send(
      () => service.insure(table.id, yes),
      then: () => session.insured(yes),
      still: () => _doc['phase'] == 'insurance' && _doc['no'] == no,
    );
  }

  /// Sends a bet, an answer or a move. A dropped connection: tried again
  /// (a few times, "Reconnecting…") while [still] holds; turned down (out
  /// of date, betting closed): the table is fetched afresh, nothing shown.
  void _send(Future<Doc> Function() call, {VoidCallback? then, required bool Function() still}) {
    _sending = true;
    _notify();
    final mine = ++_sendNo;
    _sentStill = still;
    void done() {
      if (mine != _sendNo) return;
      _sending = false;
      _sentMove = null;
      _answering = false;
    }

    Future<void> go(int attempt) async {
      try {
        final d = await call();
        done();
        if (_disposed) return;
        then?.call();
        _apply(d);
      } on OnlineError {
        if (mine != _sendNo) return;
        done();
        _tick();
        _notify();
      } on Object {
        if (_disposed) return;
        _troubled();
        if (attempt < 4 && still()) {
          await Future<void>.delayed(Duration(milliseconds: 800 * (1 << attempt)));
          if (!_disposed && still()) return go(attempt + 1);
        }
        done();
        _notify();
      }
    }

    unawaited(go(0));
  }

  /// The referee's rest between a round's end and the next bets
  /// (`Referee.bjPause`).
  static const _donePause = 4000;

  /// Asked this long after a step falls due, and each person further
  /// round the table that much later again: one phone asks, the others see
  /// the table move (they all ask only if the first ones have gone).
  static const _dueGrace = 150, _dueStep = 700;

  Timer? _due;
  Object? _dueFor;

  /// The referee has no clock of its own: the table moves on when a phone
  /// asks. So the next step (betting closes, a turn runs out, the next
  /// round opens) is asked for when it falls due, not at the next
  /// check-in, which could be twenty seconds later. Counted from when this
  /// phone heard [d], so never early.
  void _armDue(Doc d) {
    final key = d['version'];
    if (key == _dueFor) return;
    _dueFor = key;
    _waited = 0;
    _overdue = false;
    _due?.cancel();
    _due = null;
    final at = d['turnAt'], deadline = d['deadline'];
    final wait = switch (d['phase']) {
      'done' => _donePause,
      'betting' || 'insurance' || 'playing' => at is int && deadline is int ? deadline - at : null,
      // Nothing going with people seated: betting opens when someone asks.
      _ => 0,
    };
    final seats = [for (final s in (d['seats'] as List?) ?? const []) s as Map?];
    final me = seats.indexWhere((s) => s?['id'] == service.uid);
    if (wait == null || me < 0) return;
    // This phone's place among the people here, counted from whoever the
    // table waits on.
    final turn = d['turn'] is int ? d['turn']! as int : -1;
    var rank = 0;
    for (var k = 1; k <= seats.length; k++) {
      final i = (turn + k) % seats.length;
      if (i == me) break;
      final s = seats[i];
      if (s != null && s['bot'] != true && s['away'] != true) rank++;
    }
    _due = Timer(Duration(milliseconds: max(0, wait) + _dueGrace + rank * _dueStep), () {
      _due = null;
      if ((_pending ?? _doc)['version'] != key) return;
      // (Asked again every few seconds until the table moves: [_beatNow].)
      _overdue = true;
      if (!Away.now) _tick();
    });
  }

  /// How often this phone checks in ([TableBeat]).
  final _beat = TableBeat();
  static const _beatSecs = 3;

  /// Beats ([_beatSecs] each) since the last tick, and since this version
  /// of the table was heard; whether its step has fallen due, and whether
  /// this phone has shown up for it.
  var _sinceTick = 0, _waited = 0, _overdue = false;
  Object? _shownUp;

  /// The referee is waiting on this phone (as the table doc has it).
  bool get _waitsOnMe {
    final d = _pending ?? _doc;
    final seats = (d['seats'] as List?) ?? const [];
    final me = seats.indexWhere((s) => s is Map && s['id'] == service.uid);
    if (me < 0 || (seats[me] as Map)['away'] == true) return false;
    return switch (d['phase']) {
      'playing' => d['turn'] == me,
      'betting' => (d['wants'] as Map?)?.containsKey('$me') != true,
      'insurance' =>
        ((d['bets'] as List?)?.elementAtOrNull(me) != null) &&
            (d['answers'] as Map?)?.containsKey('$me') != true,
      _ => false,
    };
  }

  /// Every [_beatSecs]: a check-in when one's due ([TableBeat.every]),
  /// when a step that's overdue still hasn't happened, or to show up for
  /// a wait on this phone that the person hasn't answered yet.
  void _beatNow() {
    _sinceTick++;
    _waited++;
    final key = (_pending ?? _doc)['version'];
    final showUp =
        _beat.slowNow && _shownUp != key && _waited * _beatSecs * 1000 >= TableBeat.showUp && _waitsOnMe;
    if (showUp) _shownUp = key;
    // (The old way was every beat: three seconds.)
    if (showUp || _overdue || !_beat.slowNow || _sinceTick * _beatSecs >= TableBeat.slow) _tick();
  }

  var _sendNo = 0;
  bool Function()? _sentStill;

  void _tick() {
    if (_disposed) return;
    _sinceTick = 0;
    service
        .tick(table.id, beat: _beat.beat)
        .then(
          (d) {
            if (_disposed) return;
            _beat.answered(d, news: (d['version'] as int? ?? 0) > _version);
            if ((d['version'] as int? ?? 0) > _version) {
              _apply(d);
            } else if (trouble) {
              trouble = false;
              _notify();
            }
          },
          onError: (Object e) {
            if (_disposed) return;
            if (e is OnlineError && e.status == 404) {
              _tableGone = true;
              return _notify();
            }
            // (It never arrived: this phone hasn't shown up yet.)
            _shownUp = null;
            _troubled();
          },
        );
  }

  @override
  Future<void> leaveTable() async {
    service.party.account.seatedAt = null;
    try {
      await service.leave(table.id);
    } on Object {
      // Offline: the referee stands you up when your turns run out.
    }
  }

  /// The other people here who aren't in yet: no bet down (`bets`), or
  /// insurance not answered (`answers`; only those with a bet are asked).
  List<String> _stillTo(String what) {
    final bets = (_doc['bets'] as List?) ?? const [];
    final answers = (_doc['answers'] as Map?) ?? const {};
    bool bet(int i) => bets.elementAtOrNull(i) != null;
    return [
      for (final (i, s) in _seatDocs.indexed)
        if (s != null && s['id'] != null && i != _mine && s['away'] != true && s['leaving'] != true)
          if (what == 'bets' ? !bet(i) : bet(i) && !answers.containsKey('$i')) '${s['name'] ?? 'Player'}',
    ];
  }

  @override
  String commentary() {
    if (!seated) return "You're not at the table any more.";
    if (phase == BjPhase.betting) {
      final n = news;
      if (n != null) return n;
      // (Sent and not yet answered reads the same: the tap was heard.)
      if (betIn || _sending) {
        final waiting = _stillTo('bets');
        return waiting.isEmpty ? 'Bet in. Dealing…' : 'Bet in. Waiting for ${namesOf(waiting)} to bet…';
      }
      if (broke) return brokeLine;
      return 'Place a bet: ${money(table.min)} to ${money(table.max)}, then Deal.';
    }
    if (phase == BjPhase.insurance && !canInsure) {
      final waiting = _stillTo('answers');
      return waiting.isEmpty
          ? 'Insurance? One moment…'
          : 'Insurance? Waiting for ${namesOf(waiting)} to say…';
    }
    return super.commentary();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _relisten?.cancel();
    _ticker?.cancel();
    _due?.cancel();
    Absent.notifier.removeListener(_tick);
    removeListener(_expect);
    IdleWatch.expect(this, false);
    super.dispose();
  }
}
