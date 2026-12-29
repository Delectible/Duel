part of 'bj_controller.dart';

/// Blackjack Showdown with the party, played through the referee: the
/// same table, everyone on the same chips for a set number of rounds,
/// each playing their own hands against the dealer side by side (nobody
/// plays against anybody else); the most chips at the end takes the pot.
/// The match has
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
    // Back to the app a round or more behind: straight to the current one.
    link.farBehind = () => _log.length > _shown + 1;
    _seatUp(_shownStacks);
    // The host's Rematch starts the next game for everyone.
    link.hostStarts = true;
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

  /// A party's game: the home table, not the casino.
  @override
  bool get homeLook => true;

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
  List<BjMove> get moves => _sending && _sentMove == null ? const [] : super.moves;

  /// The move just tapped, until the referee answers.
  BjMove? _sentMove;

  @override
  BjMove? get sent => _sending ? _sentMove : null;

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
    // How everyone bet this round (for the end's notes on their play).
    for (final (i, s) in seats.indexed) {
      final b = s.bet;
      if (b == null || s.open) continue;
      session.betMade(i == youSeat ? null : s.persona, b, table.max);
      if (i == youSeat) session.yourBet(b, 0);
    }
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
    if (_sending || !moves.contains(m)) return;
    final r = round!, allowed = moves;
    session.decided(r.current, r.upCard, allowed, m, rules: rules);
    _sentMove = m;
    _send({'k': 'move', 'm': m.name});
  }

  void _send(Doc move, {VoidCallback? then}) {
    _sending = true;
    _notify();
    party.move(move).then((error) {
      _sending = false;
      _sentMove = null;
      if (_disposed) return;
      if (error == null) then?.call();
      _sync();
      _notify();
    });
  }

  @override
  String commentary() {
    if (over) return 'Game over: everyone\'s final chips are in.';
    final secs = secondsLeft;
    final clock = secs != null && secs <= 10 ? ' ($secs s)' : '';
    if (phase == BjPhase.betting) {
      final left = stillToBet;
      final who = namesOf([for (final s in left) nameOf(s)]);
      if (_yourStack <= 0) {
        return left.isEmpty
            ? "You're out of chips: watching the others."
            : "You're out of chips. Waiting for $who to bet…";
      }
      if (betIn || _sending) {
        return left.isEmpty ? 'Bets are in: dealing…' : 'Your bet\'s in. Waiting for $who to bet…';
      }
      final waiting = _waitingForYou;
      final ask =
          'Round $roundNo of $roundCount: bet ${money(_minBet)} to ${money(maxBet)}, then Deal.$clock';
      if (waiting.isEmpty) return ask;
      final them = namesOf([for (final s in waiting) nameOf(s)]);
      return '$them ${waiting.length == 1 ? 'is' : 'are'} waiting for your bet. $ask';
    }
    if (yourTurn) {
      final r = round!, t = r.turn!;
      final h = r.current;
      final split = r.hands[youSeat].length > 1 ? ' (hand ${t.$2 + 1} of ${r.hands[youSeat].length})' : '';
      return 'Your turn$split, the table\'s waiting: ${totalLabel(h.cards, fromSplit: h.fromSplit)} against the '
          'dealer\'s ${bjValue(r.upCard) == 11 ? 'Ace' : bjValue(r.upCard)}. Hit or stand?$clock';
    }
    if (phase == BjPhase.playing) {
      final t = round?.turn;
      if (t != null && t.$1 != youSeat) {
        final who = seats[t.$1].persona.name;
        if (_yoursToCome) return '$who is playing against the dealer. You\'re after.';
        final done = round!.hands[youSeat].isEmpty ? '' : 'Your hands are done. ';
        return '${done}Waiting for $who to play…';
      }
    }
    if (phase == BjPhase.paid && resultsUp) return _roundResults();
    return super.commentary();
  }

  /// The round against the dealer, seat by seat: yours, then the others'.
  String _roundResults() {
    final r = round!;
    String change(int n) => n > 0 ? '+${chips(n)}' : (n < 0 ? '−${chips(-n)}' : 'even');
    final others = [
      for (var s = 0; s < players; s++)
        if (s != youSeat && r.hands[s].isNotEmpty) '${seats[s].persona.name} ${change(r.net(s))}',
    ];
    final mine = r.hands[youSeat].isEmpty ? 'Round over.' : super.commentary();
    return others.isEmpty ? mine : '$mine ${others.join(' · ')}.';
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
      notes: const ShowdownNotes(),
      skill: _skill(places),
      players: [
        for (final i in order)
          RecapPlayer(
            who: seats[i].persona,
            place: places[i],
            line: money(stacks[i]),
            traits: {
              ...(i == youSeat
                  ? {...session.you, ...session.ending}
                  : session.others[seats[i].persona.name]?.traits ?? const {}),
              'games': 1,
              if (places[i] == 1) 'wins': 1,
            },
            you: i == youSeat,
            bot: i != youSeat && !seats[i].person,
          ),
      ],
    );
  }

  /// For your rank: mostly how you played, partly who you finished ahead
  /// of (a short race is mostly the cards).
  ({double worth, double weight}) _skill(List<int> places) {
    final others = [
      for (var i = 0; i < players; i++)
        if (i != youSeat) i,
    ];
    double rank(int i) =>
        (seats[i].person
                ? seats[i].persona.avatar.ranks[bjGameId] ?? Ratings.start
                : Ratings.bot(bjGameId, Difficulty.normal))
            .toDouble();
    final t = session.tally;
    if (others.isEmpty) return (worth: t.worth, weight: t.weight);
    var level = 0.0, ahead = 0.0;
    for (final i in others) {
      level += rank(i) / others.length;
      ahead +=
          (places[youSeat] < places[i]
              ? 1.0
              : places[youSeat] == places[i]
              ? 0.5
              : 0.0) /
          others.length;
    }
    final race = level + 600 * (ahead - 0.5);
    return (worth: 0.75 * t.worth + 0.25 * race, weight: t.weight);
  }

  GameRecap? _recap;

  // --- Rematch: the host's call ----------------------------------------------

  /// The match's seats and who has left it.
  ({List<String> seats, List<int> left})? get _people {
    final m = party.match;
    if (m == null) return null;
    return (
      seats: ((m['seats'] as List?) ?? const []).cast<String>(),
      left: ((m['left'] as List?) ?? const []).cast<int>(),
    );
  }

  /// The host is still in this game: only they start a rematch (at once,
  /// for everyone still in the party). Not so (the host left): the others
  /// ask the host for one ([PartyService.rematchButton]).
  bool get hostDecides {
    final host = party.party?['host'], p = _people;
    if (host == null || p == null) return false;
    final i = p.seats.indexOf(host as String);
    return i >= 0 && !p.left.contains(i);
  }

  /// You're the one who starts a rematch (or anyone may).
  bool get startsRematch => party.isHost || !hostDecides;

  /// The host's name (for "Waiting for Luca…").
  String get hostName {
    final host = party.party?['host'];
    return party.members.where((m) => m.uid == host).firstOrNull?.persona.name ?? 'the host';
  }

  // --- Who's waiting on whom ------------------------------------------------

  /// What [seat] is called here.
  String nameOf(int seat) => seat == youSeat ? 'you' : seats[seat].persona.name;

  /// Betting: the seats (not you) whose bets aren't in yet.
  List<int> get stillToBet {
    if (over || _playing || _s['phase'] != 'betting' || _shown < _log.length) return const [];
    final ready = ((_s['ready'] as List?) ?? const []).cast<int>();
    final chips = _chips;
    return [
      for (var s = 0; s < players; s++)
        if (s != youSeat && s < chips.length && chips[s] > 0 && !ready.contains(s)) s,
    ];
  }

  /// Whether [seat] is still to bet (its seat shows it).
  bool betting(int seat) => phase == BjPhase.betting && stillToBet.contains(seat);

  /// Others whose bets are in and who are waiting on yours.
  List<int> get _waitingForYou {
    final ready = ((_s['ready'] as List?) ?? const []).cast<int>();
    return [
      for (final s in ready)
        if (s != youSeat && s < seats.length && seats[s].person) s,
    ];
  }

  /// Whether you still have hands to play this round (after whoever's on).
  bool get _yoursToCome {
    final r = round, t = r?.turn;
    if (r == null || t == null || r.hands[youSeat].isEmpty) return false;
    return t.$1 < youSeat;
  }

  @override
  String? get waitLine {
    if (over) return 'Game over';
    if (phase == BjPhase.betting) {
      final left = stillToBet;
      if (left.isEmpty) return 'Dealing…';
      return 'Waiting for ${namesOf([for (final s in left) nameOf(s)])} to bet…';
    }
    if (phase == BjPhase.playing) {
      final t = round?.turn;
      if (t == null || t.$1 == youSeat) return null;
      return _yoursToCome ? '${nameOf(t.$1)} is playing. You\'re after.' : 'Waiting for ${nameOf(t.$1)}…';
    }
    if (phase == BjPhase.paid) return 'Next round coming up…';
    return null;
  }

  @override
  void dispose() {
    party.removeListener(_sync);
    _clock.cancel();
    super.dispose();
  }
}
