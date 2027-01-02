part of 'poker_controller.dart';

/// Texas Hold'em with your party, online: the referee deals and keeps the
/// deck; this table replays its moves through the same engine, so it looks
/// and paces like a bot game. You sit at seat 0 (the server's seats are
/// turned round so you're at the bottom); your own cards come privately,
/// the board as it's turned, other hands only when shown down.
class OnlinePokerController extends PokerController {
  OnlinePokerController._(
    this.party, {
    required this.mySeat,
    required this.serverSeats,
    required this.matchId,
    required super.you,
    required super.seats,
    required super.button,
    super.pace,
    super.variant,
    this.onReset,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       super._seated(difficulty: Difficulty.normal, resultTimeout: const Duration(seconds: 10));

  /// The table for the party's current match (null if you're not in it).
  static OnlinePokerController? forMatch(
    PartyService party, {
    required Persona you,
    double pace = 1,
    VoidCallback? onReset,
    DateTime Function()? clock,
  }) {
    final m = party.match;
    final me = party.seat;
    if (m == null || me < 0) return null;
    final seats = (m['seats']! as List).cast<String>();
    final n = seats.length;
    final names = (m['names']! as List).cast<Object?>();
    final bots = (m['bots'] as List?) ?? List.filled(n, null);
    final standIns = (m['standIns'] as Map?) ?? const {};
    Persona at(int server) {
      if (server == me) return you;
      final bot = bots[server];
      if (bot is Map) return PartyBot.fromJson(bot).persona;
      // Someone who left, played by a bot until they're back.
      final standIn = standIns['$server'];
      if (standIn is Map) {
        return Persona.bot('${names[server] ?? 'Player'} (bot)', PartyBot.fromJson(standIn).look);
      }
      final member = party.members.where((x) => x.uid == seats[server]).firstOrNull;
      return Persona(
        name: '${names[server] ?? 'Player'}',
        look: Look.headband,
        avatar: member?.persona.avatar ?? const Avatar(color: AvatarColor.lilac),
      );
    }

    final state = (m['state']! as Map).cast<String, Object?>();
    final c = OnlinePokerController._(
      party,
      mySeat: me,
      serverSeats: n,
      matchId: m['id']! as String,
      you: you,
      seats: [for (var l = 0; l < n; l++) at((l + me) % n)],
      button: ((state['button']! as int) - me) % n,
      pace: pace,
      variant: PokerVariant.values.asNameMap()[state['game']] ?? PokerVariant.holdem,
      onReset: onReset,
      clock: clock,
    );
    c._catchUp();
    // Opened mid-hand (or back after a while): what's already happened in
    // it plays straight through, no thinking.
    c._rushHand = c._handIdx;
    c._rushTo = c._moves.length;
    // Shows from hands before now aren't news.
    for (final (k, hand) in c._hands.indexed) {
      for (final s in (hand['showed'] as List?) ?? const []) {
        c._lateShows.add((k, s as int));
      }
    }
    party.addListener(c._onData);
    Away.notifier.addListener(c._awayChanged);
    return c;
  }

  final PartyService party;
  final int mySeat;
  final int serverSeats;
  final String matchId;

  /// Something went wrong between this table and the server: the screen
  /// builds a fresh one from the server's state.
  final VoidCallback? onReset;
  final DateTime Function() _clock;

  /// The move we're on in the current hand (index into its log).
  int _cursor = 0;

  /// Log index of the hand being played.
  int get _handIdx => game.handsPlayed;

  Timer? _tick;

  int _local(int server) => (server - mySeat) % serverSeats;
  int _server(int local) => (local + mySeat) % serverSeats;

  Doc? get _match => party.match?['id'] == matchId ? party.match : null;
  bool get matchOver => _match?['status'] == 'over';
  Doc get _state => ((_match?['state'] as Map?) ?? const {}).cast<String, Object?>();
  List<Map<Object?, Object?>> get _hands =>
      ((_state['hands'] as List?) ?? const []).cast<Map<Object?, Object?>>();
  Map<Object?, Object?>? get _thisHand => _handIdx < _hands.length ? _hands[_handIdx] : null;
  List<List<Object?>> get _moves => ((_thisHand?['moves'] as List?) ?? const []).cast<List<Object?>>();

  /// Hands the referee has folded for you (out of time, or a bot holding
  /// your seat while you're away): told when you're back.
  int get autoFolds => _playedFor('af');

  /// Turns it has checked for you.
  int get autoChecks => _playedFor('ac');

  /// Turns a bot put chips in for you (a call, a raise).
  int get autoBets => _playedFor('ap');

  int _playedFor(String key) {
    final n = _state[key];
    return n is List && mySeat < n.length ? n[mySeat] as int? ?? 0 : 0;
  }

  @override
  bool isBotSeat(int seat) => seat != 0 && _isBot(seat);

  @override
  bool get online => true;

  /// Is [seat] (local) a bot? (Bots think a moment; people's moves land at once.)
  bool _isBot(int seat) {
    final bots = (_match?['bots'] as List?) ?? const [];
    final s = _server(seat);
    return s < bots.length && bots[s] != null || party.standIn(s);
  }

  /// Nobody moves while the host decides about someone who left.
  @override
  bool get yourTurn => super.yourTurn && party.paused == null;

  /// The server has finished the current hand (dealt the next or ended).
  bool get _handClosed => _hands.length > _handIdx + 1 || matchOver;

  static const _blank = PlayingCard(2, Suit.clubs);

  // --- Replaying the server's moves ------------------------------------------

  @override
  bool get _youDeal => false;

  @override
  bool _canDeal() {
    if (_thisHand == null) return false;
    // Your cards, unless you're out of chips.
    return game.players[0].stack == 0 || _myCards(_handIdx) != null;
  }

  /// Your cards in hand [idx] as dealt; [drawn]: since your swap (once
  /// they've come).
  List<PlayingCard>? _myCards(int idx, {bool drawn = false}) {
    final hands = (party.mine?[drawn ? 'drawn' : 'hands'] as Map?) ?? const {};
    final cards = hands['$idx'];
    return cards is List ? [for (final c in cards) PlayingCard.parse('$c')] : null;
  }

  @override
  Deck? _nextDeck() {
    final idx = _handIdx;
    final dealt = game.active.length * variant.cards;
    // After the hole cards: burn, flop x3, burn, turn, burn, river.
    const boardAt = {1: 0, 2: 1, 3: 2, 5: 3, 7: 4};
    return Deck.lazy((i) {
      // Five-card draw: new cards nobody here can see (yours come soon).
      if (isDraw) return i < dealt ? _blank : PlayingCard.hidden;
      if (i < dealt) return _blank;
      final k = boardAt[i - dealt];
      final board = idx < _hands.length ? (_hands[idx]['board'] as List?) ?? const [] : const [];
      return k != null && k < board.length ? PlayingCard.parse('${board[k]}') : _blank;
    });
  }

  @override
  void _dealt(PokerHand h) {
    _cursor = 0;
    final mine = _myCards(_handIdx);
    final me = handIndex(0);
    if (mine != null && me != null) {
      h.players[me].hole
        ..clear()
        ..addAll(mine);
    }
    _showCards(h);
  }

  /// Turns up the hands the server has shown for this hand.
  void _showCards(PokerHand h) {
    // Five-card draw: what's shown is what they had after the swap.
    if (isDraw && (h.drawing || h.street == Street.preflop)) return;
    final shown = (_thisHand?['shown'] as Map?) ?? const {};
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
    // A runout or the showdown needs the cards turned up; a street its card.
    if (isDraw && h.street == Street.preflop) return true;
    if (h.isAllInRunout || h.street == Street.river) return _handClosed;
    final needed = switch (h.street) {
      Street.preflop => 3,
      Street.flop => 4,
      _ => 5,
    };
    return ((_thisHand?['board'] as List?) ?? const []).length >= needed;
  }

  @override
  void _beforeAdvance(PokerHand h) => _showCards(h);

  Move? _logged() {
    final moves = _moves;
    if (_cursor >= moves.length) return null;
    final m = moves[_cursor];
    return _toMove(MoveKind.values[m[0]! as int], m[1]! as int);
  }

  /// The next logged move's thinking time (bots, 0..1), if the server
  /// sent one.
  double? get _loggedTempo {
    final moves = _moves;
    if (_cursor >= moves.length || moves[_cursor].length < 3) return null;
    return (moves[_cursor][2]! as int) / 100;
  }

  static Move _toMove(MoveKind kind, int amount) => switch (kind) {
    MoveKind.fold => const Move.fold(),
    MoveKind.check => const Move.check(),
    MoveKind.call => const Move.call(),
    MoveKind.raise => Move.raiseTo(amount),
    MoveKind.swap => Move.swap(amount),
  };

  /// Your new cards, once you've swapped and they've come.
  void _newCards() {
    final mine = isDraw && hand != null ? _myCards(_handIdx, drawn: true) : null;
    final me = handPlayer(0);
    if (mine == null || me == null || (me.swapped ?? 0) == 0 || !me.hole.any((c) => c.isHidden)) return;
    me.hole
      ..clear()
      ..addAll(mine);
  }

  @override
  void _play(PokerHand h, Move m) {
    super._play(h, m);
    _newCards();
  }

  @override
  void _actFor(int seat, PokerHand h) {
    final m = _logged();
    if (m == null) {
      // Yours: the buttons are up (if your time runs out, the server's
      // move for you comes next). Someone else's: wait for the server.
      _park(_step);
      return;
    }
    // Bots take their time (and give their tells) while you're in the
    // hand; once you've folded the table moves along.
    final tempo = _loggedTempo;
    final think = seat == 0 || (_rushHand == _handIdx && _cursor < _rushTo)
        ? 0
        : _isBot(seat)
        ? (!youAreIn
              ? 250 + _rng.nextInt(200)
              : tempo != null
              ? onlineThinkMs(tempo)
              : 600 + _rng.nextInt(600))
        : 250;
    _after(think, () {
      _cursor++;
      _play(h, m);
      _afterMove();
    });
  }

  @override
  void act(Move move) {
    if (!yourTurn || _logged() != null) return;
    _cursor++;
    _play(hand!, move);
    _afterMove();
    final send = {'kind': move.kind.name, 'amount': move.amount};
    unawaited(
      party.move(send).then((e) {
        if (e != null && !_disposed) onReset?.call();
      }),
    );
  }

  @override
  void _handEnded() => _cursor = 0;

  // --- Coming back to the app -------------------------------------------------

  /// Moves of hand [_rushHand] up to [_rushTo] play at once: they happened
  /// while this phone was away.
  int? _rushHand;
  int _rushTo = 0;
  DateTime? _awayAt;

  /// Back from the background: hands that finished meanwhile aren't played
  /// through. The table's a hand or more past the one being shown: a fresh
  /// table at the current hand. Otherwise the moves made meanwhile play at
  /// once.
  void _awayChanged() {
    if (_disposed) return;
    if (Away.now) {
      _awayAt = _clock();
      return;
    }
    if (_awayAt == null) return;
    _awayAt = null;
    // What happened meanwhile may still be on its way: watch a few seconds.
    _backAt = _clock();
    _rushHand = _handIdx;
    _rushTo = _moves.length;
    _jumpIfBehind();
  }

  /// When the app came back after a while (null: long enough ago).
  DateTime? _backAt;

  /// Just back, and the table's past the hand this phone is showing: a
  /// fresh one at the current hand. Otherwise what's new plays at once.
  void _jumpIfBehind() {
    final back = _backAt;
    if (back == null) return;
    if (_clock().difference(back) > const Duration(seconds: 6)) {
      _backAt = null;
      return;
    }
    // A whole hand or more went by: straight to the current one. (Only the
    // hand being shown finished: its end plays at once.)
    if (_hands.length - 1 > _handIdx + 1 && !matchOver) {
      _backAt = null;
      onReset?.call();
      return;
    }
    if (_rushHand == _handIdx) _rushTo = max(_rushTo, _moves.length);
  }

  /// New moves, cards or a new hand from the server: carry on.
  void _onData() {
    if (_disposed) return;
    final m = _match;
    if (m == null) return;
    _newCards();
    if (phase == TablePhase.payout) _refreshShows();
    _lateShow();
    _jumpIfBehind();
    final parked = _parked;
    if (parked != null) {
      _parked = null;
      parked();
    } else {
      _notify();
    }
  }

  /// The people who lost this showdown and kept their cards down.
  @override
  Set<int> _mucked(PokerHand h) => {
    for (final s in (_thisHand?['mucked'] as List?) ?? const []) ?handIndex(_local(s as int)),
  };

  /// Someone turned their cards up after the hand: show them here too.
  void _refreshShows() {
    final h = hand;
    final r = h?.result;
    if (h == null || r == null) return;
    final mucked = _mucked(h);
    final showed = [
      for (final s in (_thisHand?['showed'] as List?) ?? const []) ?handIndex(_local(s as int)),
    ];
    final up = [
      for (final i in r.shown.keys)
        if (!mucked.contains(i)) i,
      ...showed,
    ];
    _showCards(h);
    for (final i in up) {
      if (showed.contains(i)) {
        _lateShows.add((_handIdx, _server(game.handSeats[i])));
        _othersShowed(h, i);
      } else {
        final seat = game.handSeats[i];
        if (seat == 0 || revealed.contains(seat)) continue;
        revealed.add(seat);
        reads.reveal(h, game.handSeats, i);
      }
    }
  }

  @override
  void _atPayout() => _refreshShows();

  /// Everyone folded to a person (not you, not a bot): they may show.
  @override
  bool _othersMayShow(PokerHand h) {
    final w = h.showable;
    if (w == null || h.result?.showdown != false) return false;
    final seat = game.handSeats[w];
    return seat != 0 && !_isBot(seat);
  }

  /// Shows for hands this phone has already moved past: [hand, seat]
  /// already said.
  final _lateShows = <(int, int)>{};

  /// Someone showed after this phone moved on from that hand: a bubble by
  /// their seat with the cards, so nobody misses it.
  void _lateShow() {
    for (var k = max(0, _handIdx - 2); k < min(_handIdx, _hands.length); k++) {
      final hand = _hands[k];
      final shown = (hand['shown'] as Map?) ?? const {};
      for (final s in (hand['showed'] as List?) ?? const []) {
        final server = s as int;
        if (server == mySeat || !_lateShows.add((k, server))) continue;
        final cards = shown['$server'];
        if (cards is! List) continue;
        _showLine(
          _local(server),
          PokerController.shownLine([for (final c in cards) PlayingCard.parse('$c')]),
          real: true,
        );
      }
    }
  }

  @override
  void _shown(int i) {
    final hand = _handIdx;
    unawaited(
      party.move({'kind': 'show', 'hand': hand}).then((e) {
        // The table moved on under us: once more with the newest version.
        if (e != null && !_disposed) unawaited(party.move({'kind': 'show', 'hand': hand}));
      }),
    );
  }

  @override
  void start() {
    _tick = awakeTimer(const Duration(seconds: 1), (_) => _second());
    if (game.isOver || game.players[0].stack == 0 || matchOver && _hands.length <= game.handsPlayed) {
      phase = TablePhase.finished;
      _notify();
      return;
    }
    _newHand();
  }

  /// Plays every finished hand straight through (opening the table, or
  /// coming back to it), so the animated hand is the one being played.
  void _catchUp() {
    while (_handIdx < _hands.length - 1 && !game.isOver) {
      final h = game.startHand(deck: _nextDeck());
      _dealt(h);
      reads.startHand(h, game.handSeats);
      handNumber++;
      for (final raw in _moves) {
        _advance(h);
        _play(h, _toMove(MoveKind.values[raw[0]! as int], raw[1]! as int));
      }
      _advance(h);
      reads.endHand(h, game.handSeats, number: handNumber, mucked: _mucked(h));
      for (final s in (_thisHand?['showed'] as List?) ?? const []) {
        if (handIndex(_local(s as int)) case final i?) reads.reveal(h, game.handSeats, i);
      }
      game.finishHand();
    }
  }

  void _advance(PokerHand h) {
    while (h.result == null && h.toAct == null) {
      _showCards(h);
      h.nextStreet();
    }
  }

  // --- The final standings ---------------------------------------------------

  /// Everyone placed so far, best first (all of them once it's over).
  @override
  List<({int place, Persona who, bool you})> get lineup {
    final places = (_state['places'] as Map?) ?? const {};
    final list = [
      for (final e in places.entries)
        (
          place: e.value as int,
          who: personas[_local(int.parse('${e.key}'))],
          you: _local(int.parse('${e.key}')) == 0,
        ),
    ]..sort((a, b) => a.place.compareTo(b.place));
    return list;
  }

  /// It ended with only bots left: they were ranked by their chances.
  bool get simulated => _state['simulated'] == true;

  /// Once it's over, the server says how each bot played.
  @override
  List<BotStyle?> get styles {
    final known = (_state['styles'] as Map?) ?? const {};
    return [for (var l = 0; l < serverSeats; l++) BotStyle.values.asNameMap()[known['${_server(l)}']]];
  }

  // --- The turn clock --------------------------------------------------------

  /// As the party counts it: from when this phone heard of the turn (a
  /// table rebuilt mid-turn carries on the same clock).
  int get _msLeft => (_match?['id'] == party.match?['id'] ? party.turnMsLeft : null) ?? 0;

  @override
  int get turnSeconds => 45;

  /// Seconds left for the person whose turn it is on the server.
  @override
  int? get turnSecondsLeft {
    final m = _match;
    if (m == null || m['status'] != 'live' || m['turn'] == null || m['paused'] != null) return null;
    // The server allows extra while phones show the bots' moves; the
    // clock shows a person's 45 seconds.
    return (_msLeft / 1000).ceil().clamp(0, 45);
  }

  /// Their first go of a new hand, and no longer than a result stays up.
  @override
  bool stillReading(int seat) {
    final m = _match, i = handIndex(seat), heard = party.turnHeard;
    if (_handIdx == 0 || m == null || m['turn'] != _server(seat) || i == null || heard == null) return false;
    if (hand!.street != Street.preflop) return false;
    final last = hand!.players[i].lastAction?.label;
    if (last != null && last != ActionLabel.smallBlind && last != ActionLabel.bigBlind) return false;
    return _clock().difference(heard) < resultTimeout!;
  }

  /// The clock ticks; the party's watchdog claims a turn that ran out
  /// (the referee moves for them).
  void _second() {
    if (_disposed) return;
    final m = _match;
    if (m == null || m['status'] != 'live') return;
    _notify();
    party.watchdog();
  }

  @override
  void dispose() {
    Away.notifier.removeListener(_awayChanged);
    party.removeListener(_onData);
    _tick?.cancel();
    super.dispose();
  }
}
