part of 'bj_controller.dart';

/// Blackjack Showdown with the party, played through the referee: the
/// same table, but everyone starts with the same chips and plays a set
/// number of rounds; most chips at the end takes the pot. The match has
/// every round played (cards, bets, moves; the dealer's hole card hidden
/// until it turns); each round is rebuilt through the same engine and
/// played back event by event, one after another. Your bets and moves go
/// to the referee, which plays the bots.
class ShowdownController extends BjController {
  ShowdownController({required this.link, required super.account, super.pace})
    : _seat = link.party.seat,
      super(table: showdownTable, bots: 0, rules: showdownRules) {
    _yourStack = _chips[_seat];
    // Rounds already over before this phone came in aren't played back.
    _shown = _log.length;
    _seatUp(_shownStacks);
    party.addListener(_sync);
    // The clock on your bet or move, counting down.
    _clock = awakeTimer(const Duration(seconds: 1), (_) {
      if (canDeal || yourTurn) _notify();
    });
    _sync();
  }

  final OnlineLink link;
  final int _seat;
  late final Timer _clock;

  PartyService get party => link.party;

  Doc get _s => link.state;
  int get players => _s['n']! as int;

  /// Rounds in the game.
  int get roundCount => _s['rounds'] as int? ?? showdownDefaultRounds;

  /// The round on the table (1-based).
  int get roundNo => min(roundCount, _shown + 1);

  List<Map<Object?, Object?>> get _log => ((_s['log'] as List?) ?? const []).cast<Map<Object?, Object?>>();
  Map<Object?, Object?>? get _cur => _s['cur'] as Map?;
  List<int> get _chips => ((_s['chips'] as List?) ?? const []).cast<int>();

  /// Rounds played back so far.
  int _shown = 0;

  /// A round is being played back (until its result has been up a moment).
  bool _playing = false;

  /// Caught up and waiting for the next move.
  bool _idle = false;
  bool _resting = false;

  /// Your chips before this round's bet.
  int _yourStack = 0;
  bool _paidUp = false;

  /// Your bet for this round is in.
  bool betIn = false;
  bool _sending = false;

  /// Played back to the end: the game's over.
  bool over = false;

  @override
  int get youSeat => _seat;

  @override
  bool get _local => false;

  @override
  bool get _pips => false;

  @override
  bool get credit => false;

  @override
  String money(int n) => '${chips(n)} ${n == 1 ? 'chip' : 'chips'}';

  /// Your chips (less what's on the table mid-round).
  @override
  int get balance {
    final r = round;
    return _playing && !_paidUp && r != null ? _yourStack - r.staked(youSeat) : _yourStack;
  }

  /// Out of chips: watching.
  bool get out => _yourStack <= 0 && !_playing;

  int get _minBet => min(table.min, _yourStack);

  @override
  int get maxBet => min(table.max, _yourStack);

  @override
  bool get canDeal =>
      phase == BjPhase.betting &&
      !over &&
      !_playing &&
      _yourStack > 0 &&
      !betIn &&
      !_sending &&
      bet >= _minBet &&
      bet <= maxBet &&
      _s['phase'] == 'betting' &&
      _shown == _log.length;

  @override
  List<BjMove> get moves => _sending ? const [] : super.moves;

  @override
  int get shoeLeft => _s['left'] as int? ?? shoeDecks * 52;

  @override
  int get shoeDecks => rules.decks;

  @override
  double get decksLeft => max(0.5, shoeLeft / 52);

  /// Seconds left on the clock while it's on you (null otherwise).
  int? get secondsLeft => canDeal || yourTurn ? link.secondsLeft : null;

  // --- Following the match ---------------------------------------------------

  /// Each seat's chips before round [k], from the rounds played.
  List<int> _stacksAt(int k) {
    final start = _s['start'] as int? ?? showdownChips;
    final stacks = List.filled(players, start);
    for (final r in _log.take(k)) {
      final played = _build(r);
      for (final s in played.inPlay) {
        if (s < players) stacks[s] += played.net(s);
      }
    }
    return stacks;
  }

  /// Before the round on show: the server's own once caught up.
  List<int> get _shownStacks => _shown >= _log.length ? _chips : _stacksAt(_shown);

  /// The seats from the match (you, people and bots), with [stacks].
  void _seatUp(List<int> stacks) {
    final faces = link.personas(account.persona);
    seats
      ..clear()
      ..addAll([
        for (var i = 0; i < BjController.seatCount; i++)
          if (i >= players)
            BjSeat.empty()
          else if (i == youSeat)
            BjSeat(account.persona, null, stacks[i])
          else
            BjSeat(
              faces[link.local(i)],
              BjBot(style: BjStyle.bookie, difficulty: table.difficulty, rng: _rng),
              stacks[i],
              person: !link.isBot(link.local(i)),
            ),
      ]);
  }

  BjRound _build(Map<Object?, Object?> r) {
    final bets = (r['bets']! as List).cast<int?>();
    return Showdown.rebuild(
      bets: [for (var s = 0; s < BjController.seatCount; s++) s < bets.length ? bets[s] : null],
      moves: [for (final m in (r['moves']! as List)) BjMove.values.byName((m as List)[1]! as String)],
      cards: [for (final c in (r['cards']! as List)) c == null ? null : PlayingCard.parse(c as String)],
      rules: rules,
    );
  }

  /// The round [k] as far as it's gone, or null while it's still betting.
  Map<Object?, Object?>? _source(int k) {
    final log = _log;
    if (k < log.length) return log[k];
    return k == log.length ? _cur : null;
  }

  /// The match changed: on with the playback, or the betting.
  void _sync() {
    if (_disposed || _resting) return;
    final src = _source(_shown);
    if (_playing) {
      if (src != null) round = _build(src);
      if (_idle && (_cursor < round!.events.length)) {
        _idle = false;
        _playBack();
      }
      _notify();
      return;
    }
    if (src != null) return _startRound(src);
    if (_s['phase'] == 'over' && _shown >= _log.length) {
      if (!over) {
        over = true;
        phase = BjPhase.paid;
        _yourStack = _chips[youSeat];
        _seatUp(_chips);
      }
      _notify();
      return;
    }
    _betting();
    _notify();
  }

  void _betting() {
    betIn = ((_s['ready'] as List?) ?? const []).contains(youSeat);
    if (phase != BjPhase.betting) {
      phase = BjPhase.betting;
      speech.clear();
      _yourStack = _chips[youSeat];
      _seatUp(_chips);
    }
    if (_yourStack > 0) bet = bet.clamp(_minBet, maxBet);
  }

  void _startRound(Map<Object?, Object?> src) {
    final stacks = _shownStacks;
    _seatUp(stacks);
    _yourStack = stacks[youSeat];
    _paidUp = false;
    _playing = true;
    round = _build(src);
    final bets = (src['bets']! as List).cast<int?>();
    for (final (i, s) in seats.indexed) {
      s.bet = i < bets.length ? bets[i] : null;
      if (i != youSeat && s.bet != null) s.chips -= s.bet!;
    }
    if (src['fresh'] == true && _shown > 0) {
      shuffles++;
      Sound.play(Sfx.shuffle);
      _say(-1, dealerLine(BjTalk.shuffle, _rng));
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
    _notify();
    _after(300, _playBack);
  }

  // --- Playback hooks --------------------------------------------------------

  @override
  void _decide() {
    final r = round!;
    _idle = true;
    final t = r.turn;
    if (t == null) return;
    phase = BjPhase.playing;
    if (t.$1 == youSeat) {
      hurrying = false;
      Sound.play(Sfx.yourTurn, gain: 0.7);
    }
    _notify();
  }

  @override
  void _paid(int staked, int net) {
    _paidUp = true;
    _yourStack += net;
  }

  @override
  void _afterRound() {
    _idle = true;
    _resting = true;
    _after(2600, () {
      _resting = false;
      _playing = false;
      _shown++;
      _sync();
    });
  }

  // --- Your side -------------------------------------------------------------

  @override
  void deal() {
    if (!canDeal) return;
    Sound.play(Sfx.chips);
    _send({'k': 'bet', 'amount': bet}, then: () => betIn = true);
  }

  @override
  void act(BjMove m) {
    if (!moves.contains(m)) return;
    final r = round!, allowed = moves;
    session.decided(r.current, r.upCard, allowed, m);
    _send({'k': 'move', 'm': m.name});
  }

  void _send(Doc move, {VoidCallback? then}) {
    _sending = true;
    _notify();
    party.move(move).then((error) {
      _sending = false;
      if (_disposed) return;
      if (error == null) then?.call();
      _sync();
      _notify();
    });
  }

  @override
  String commentary() {
    if (over) return 'Game over.';
    final secs = secondsLeft;
    final clock = secs != null && secs <= 10 ? ' ($secs s)' : '';
    if (phase == BjPhase.betting) {
      if (_yourStack <= 0) return "You're out of chips: watching the others.";
      if (betIn || _sending) return 'Bet in. Waiting for the others…';
      return 'Round $roundNo of $roundCount. Bet ${money(_minBet)} to ${money(maxBet)}, then Deal.$clock';
    }
    if (yourTurn) return '${super.commentary()}$clock';
    return super.commentary();
  }

  /// Everyone's place by chips, and how they played (once it's over).
  GameRecap? get recap {
    if (!over) return null;
    final stacks = _chips;
    final places = placesFrom(stacks);
    final order = [for (var i = 0; i < players; i++) i]..sort((a, b) => places[a].compareTo(places[b]));
    return _recap ??= GameRecap(
      gameId: bjGameId,
      title: 'Blackjack Showdown',
      online: true,
      notes: const BjNotes(),
      players: [
        for (final i in order)
          RecapPlayer(
            who: seats[i].persona,
            place: places[i],
            line: money(stacks[i]),
            traits: {
              ...(i == youSeat ? session.you : session.others[seats[i].persona.name]?.traits ?? const {}),
              'games': 1,
              if (places[i] == 1) 'wins': 1,
            },
            you: i == youSeat,
            bot: i != youSeat && !seats[i].person,
          ),
      ],
    );
  }

  GameRecap? _recap;

  @override
  void dispose() {
    party.removeListener(_sync);
    _clock.cancel();
    super.dispose();
  }
}
