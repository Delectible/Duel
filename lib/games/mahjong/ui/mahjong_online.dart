part of 'mahjong_controller.dart';

/// Where a phone stands with the referee's table.
class _Net {
  /// The last choice sent: how long the log was, and what it was.
  int sentAt = -1;
  Map<String, Object?>? sentMove;

  /// Your own turn's moves, played here before the referee's log has
  /// them: where in the log they go, and how they'll read.
  final Map<int, String> ahead = {};

  /// Everything's shown; the next news from the referee moves the table.
  bool idle = false;

  /// What's set up for you already (the log's length then), so news that
  /// changes nothing doesn't start it over.
  int offered = -1;

  /// Milliseconds you have to call, for the clock.
  int callMs = 9000;

  /// Your pass was picked for you (out of time).
  bool pickedForYou = false;

  /// When this hand's scores came up.
  DateTime? scoresAt;

  /// A second hand for clocks on show, and how long a tile's been awaited.
  Timer? tick;
  int short = 0;
}

/// Mahjong with friends: the table is the referee's ([MjPhone] plays its
/// log here), your choices go to it, and whenever the table waits it says
/// for whom.
extension MahjongOnlinePart on MahjongController {
  List<String> get _log => ((link!.state['log'] as List?) ?? const []).cast<String>();

  /// Your own document: the newest of what the game sent and what your
  /// last move's answer brought.
  Map<String, Object?> get _mine {
    final docs = [?link!.party.mine, ?link!.party.mineAnswered];
    int size(Map<String, Object?> d) => '${d['gets'] ?? ''}'.length + '${d['gave'] ?? ''}'.length;
    if (docs.isEmpty) return const {};
    return docs.reduce((a, b) => size(b) > size(a) ? b : a);
  }

  /// Your choice is in; the table is waiting for the others.
  bool get sent => online && _phone != null && _net.sentAt == _phone!.heard;

  /// Names of the others the table is waiting for (not while a discard's on
  /// offer: who could call it is a secret).
  List<String> get waitingNames {
    final seats = ((link!.state['waiting'] as List?) ?? const []).cast<int>();
    return [
      for (final s in seats)
        if (link!.local(s) != 0) personas[link!.local(s)].name,
    ];
  }

  void _startOnline() {
    final l = link!;
    personas = l.personas(you);
    _seed = 0;
    _startedAs = MjStart.full;
    _bots = [for (var p = 0; p < 4; p++) null];
    _helper = MahjongBot(difficulty: Difficulty.normal, rng: _rng);
    _banter = Banter(_rng, gap: 12);
    final phone = _phone = MjPhone(
      me: l.pos(0),
      first: l.state['first'] as int? ?? 0,
      rules: MahjongRules(hands: hands),
    );
    game = phone.game;
    l
      ..farBehind = (() => _log.length - phone.heard >= 5)
      ..waitingFor = _whoElse;
    l.party.addListener(_heard);
    _net.tick = awakeTimer(const Duration(seconds: 1), (_) => _second());
    _takeMine();
    final log = _log;
    if (log.length <= 1) {
      // The start: the deal plays as soon as your tiles are here.
      intro = wantsIntro?.call() ?? false;
      _net.idle = true;
      if (log.isNotEmpty && phone.ready(log.first)) {
        phone.hear(log.first);
        _beginHand();
      }
      return;
    }
    // Back at a table that's under way: everything so far, at once.
    while (phone.heard < log.length && phone.ready(log[phone.heard])) {
      phone.hear(log[phone.heard]);
    }
    _auto = options.start == MjStart.skip;
    final chose = _mine['chose'];
    final gone = <int>[];
    if (chose is Map && chose['at'] == phone.heard) {
      _net.sentAt = phone.heard;
      if (chose['what'] case final List<Object?> tiles) gone.addAll(tiles.cast<int>());
    }
    rack = [
      for (final t in sortTiles(game.concealed[0]))
        if (!gone.remove(t)) RackTile(_nextId++, t),
    ];
    round++;
    dealStep = MahjongController.dealSteps;
    stage = game.passingPhase ? MjStage.charleston : MjStage.playing;
    _after(300, _step);
  }

  void _stopOnline() {
    _net.tick?.cancel();
    link?.party.removeListener(_heard);
  }

  void _takeMine() {
    final mine = _mine;
    final gets = MjPhone.groups(mine['gets']), gave = MjPhone.groups(mine['gave']);
    if (gets.length >= _phone!.gets.length) _phone!.gets = gets;
    if (gave.length >= _phone!.gave.length) _phone!.gave = gave;
  }

  /// Something new from the referee.
  void _heard() {
    if (_disposed) return;
    final log = _log;
    final phone = _phone!;
    // What you played before the referee had it is there now, or the table
    // went another way (your time ran out first): start again from it.
    for (final e in [..._net.ahead.entries]) {
      if (e.key >= log.length) continue;
      _net.ahead.remove(e.key);
      final same = e.value[0] == 'w' ? log[e.key][0] == 'w' : log[e.key] == e.value;
      if (!same) return link!.onReset?.call();
    }
    _takeMine();
    if (game.hand < 0) {
      if (log.isEmpty || !phone.ready(log.first)) return;
      phone.hear(log.first);
      _beginHand();
      _notify();
      return;
    }
    if (_net.idle && stage != MjStage.opening) {
      _step();
    } else {
      _notify();
    }
  }

  void _second() {
    if (_disposed) return;
    final log = _log;
    final phone = _phone!;
    // A move that gave you tiles is here and they aren't: ask.
    if (link!.live && phone.heard < log.length && !phone.ready(log[phone.heard])) {
      if (_net.short++ % 5 == 2) unawaited(link!.party.refresh());
    } else {
      _net.short = 0;
    }
    // The scores' countdown, and your own time running short.
    if ((stage == MjStage.handOver && !game.isOver) || clockLeft != null) _notify();
  }

  List<String> _whoElse() => switch (game.phase) {
    // (Between hands the scores say it themselves.)
    _ when stage == MjStage.opening || stage == MjStage.calling || stage == MjStage.handOver => const [],
    MjPhase.claims || MjPhase.over => const [],
    MjPhase.turn => game.turn == 0 || link!.isBot(game.turn) ? const [] : [personas[game.turn].name],
    _ => sent ? waitingNames : const [],
  };

  // --- What you send --------------------------------------------------------------

  /// Sends a choice of yours (everyone's choosing): it stays yours alone
  /// until they all have.
  void _answer(Map<String, Object?> m) {
    final at = _phone!.heard;
    _net
      ..sentAt = at
      ..sentMove = m
      ..pickedForYou = false;
    unawaited(
      link!.party
          .move({
            ...m,
            'at': at,
            'pins': [...pins],
          })
          .then((e) {
            if (e == null || _disposed) return;
            // Too late: the table has gone on, and the log says how. Else it
            // didn't land: start again from the referee's table.
            if (_log.length <= at) link!.onReset?.call();
          }),
    );
  }

  void _chose(Map<String, Object?> m) {
    _answer(m);
    _notify();
    _step();
  }

  void _called(MjCall? c) {
    calls = const [];
    _chose({'k': 'c', 'c': c?.code});
  }

  /// A move on your own turn: on the table here at once, and sent.
  void _ownOnline(Map<String, Object?> m) {
    final phone = _phone!;
    final at = phone.heard;
    final move = {...m};
    if (m['k'] == 'j') {
      final kind = game.exposed[m['s']! as int][m['e']! as int].kind;
      move['r'] = game.concealed[0].firstWhere((t) => kindOf(t) == kind);
    }
    final entry = phone.entryFor(move);
    _net
      ..ahead[at] = entry
      ..idle = false;
    if (move['s'] case final int s) move['s'] = link!.pos(s);
    link!.ask({
      ...move..remove('p'),
      'at': at,
      'pins': [...pins],
    });
    final before = game.events.length;
    phone.hear(entry);
    _played(before);
  }

  void _readyForNext() {
    if (sent) return;
    _chose({'k': 'n'});
  }

  // --- What comes back ---------------------------------------------------------------

  void _stepOnline() {
    final l = link!;
    final phone = _phone!;
    final log = _log;
    _net.idle = false;
    // Stopped for someone who left: the table waits as it is.
    if (l.party.paused != null) {
      _net.idle = true;
      return _notify();
    }
    if (phone.heard < log.length && phone.ready(log[phone.heard])) return _next(log[phone.heard]);
    _net.idle = true;
    // (What came with the next move is still on its way.)
    if (phone.heard < log.length) return _notify();
    final fresh = _net.offered != phone.heard;
    _net.offered = phone.heard;
    final g = game;
    switch (g.phase) {
      case MjPhase.handOver || MjPhase.over:
        if (stage == MjStage.over) return;
        _scoresUp();
      case MjPhase.passing || MjPhase.voting || MjPhase.courtesy || MjPhase.courtesyPass:
        stage = MjStage.charleston;
        // (Nothing of yours to swap across: the other two may.)
        final yours = g.phase != MjPhase.courtesyPass || g.courtesyCount(0) > 0;
        if (_auto && yours && !sent) return _autoChoice();
      case MjPhase.turn:
        stage = MjStage.playing;
        _auto = false;
        if (g.turn == 0 && fresh) {
          lifted = null;
          if (g.canDeclare(0)) {
            Sound.play(Sfx.yourTurn);
            Haptics.confirm();
          }
        }
      case MjPhase.claims:
        if (stage == MjStage.calling) return;
        stage = MjStage.playing;
        if (!sent && _mine['ask'] == phone.heard) _offerCalls();
    }
    _notify();
  }

  void _scoresUp() {
    if (stage != MjStage.handOver) _net.scoresAt = link!.party.clockNow;
    stage = MjStage.handOver;
  }

  /// The discard could be yours: the call buttons, for as long as the
  /// referee waits.
  void _offerCalls() {
    final g = game;
    callWhy = null;
    final helps = <MjCall>[];
    for (final c in g.claimOptions(0)) {
      if (c.mahjong) {
        helps.add(c);
        continue;
      }
      final why = _callHelps(c.size);
      if (why == null) continue;
      helps.add(c);
      if (callWhy == null || why.$2) callWhy = why.$1;
    }
    calls = helps.isEmpty ? g.claimOptions(0) : helps;
    // A moment short of the referee's: letting it go gets there first.
    final left = (link!.party.turnMsLeft ?? 9000) - 1200;
    if (calls.isEmpty || left < 600) return _called(null);
    stage = MjStage.calling;
    _net.callMs = left;
    callId++;
    Sound.play(Sfx.yourTurn);
    Haptics.confirm();
    _after(left, letGo);
  }

  /// Skip: this choice made the way a careful player would.
  void _autoChoice() {
    final g = game;
    switch (g.phase) {
      case MjPhase.passing || MjPhase.courtesyPass:
        final courtesy = g.phase == MjPhase.courtesyPass;
        final own = courtesy ? _helper.courtesyTiles(g, 0) : _helper.passTiles(g, 0);
        _answer({'k': courtesy ? 'y' : 'x', 't': own});
        final gone = [...own];
        rack = [
          for (final r in rack)
            if (!gone.remove(r.tile)) r,
        ];
      case MjPhase.voting:
        _answer({'k': 'v', 'go': false});
      default:
        _answer({'k': 'q', 'n': 0});
    }
    _notify();
  }

  /// The log's next entry, in its own time: a bot's move after a moment's
  /// thought, a person's as it comes (they've done the thinking), quicker
  /// when this phone has fallen behind.
  void _next(String entry) {
    final behind = _log.length - _phone!.heard;
    int think(int ms) => behind > 16 ? 60 : (behind > 9 ? ms ~/ 2 : ms);
    final bot = game.phase == MjPhase.turn && link!.isBot(game.turn);
    switch (entry[0]) {
      case 'h':
        // Everyone's ready, or time's up. Fallen behind: at least a look at
        // the scores first.
        _scoresUp();
        final seen = link!.party.clockNow.difference(_net.scoresAt!).inMilliseconds;
        _notify();
        _after(sent ? 150 : max(150, 4000 - seen), () {
          _hear(entry);
          _beginHand();
          _notify();
        });
      case 'x' || 'y':
        final from = game.passFrom(0);
        final mine = entry[0] == 'x' || game.courtesyCount(0) > 0;
        _net.pickedForYou = mine && !sent;
        stage = MjStage.charleston;
        _after(sent ? 250 : 0, () {
          _hear(entry);
          _syncRack(from: from);
          Sound.play(Sfx.tile, gain: 0.8);
          _notify();
          _after(think(650), _step);
        });
      case 'v' || 'q':
        final offered = _net.sentMove?['n'] as int? ?? 0;
        final asked = sent;
        _hear(entry);
        if (entry[0] == 'v') {
          final stopped = [
            for (final p in game.events.whereType<Voted>().last.stoppedBy)
              if (p != 0) p,
          ];
          for (final p in stopped) {
            _say(p, 'Let\'s stop there.');
          }
          if (stopped.isEmpty) Sound.play(Sfx.tile, gain: 0.6);
          _notify();
          _after(think(stopped.isEmpty ? 200 : 900), _step);
        } else {
          final agreed = game.courtesy[0];
          if (asked && offered > 0) {
            _say(
              2,
              agreed == 0 ? 'None for me, thanks.' : (agreed < offered ? 'I can do $agreed.' : 'Deal.'),
            );
          }
          _notify();
          _after(think(offered > 0 ? 800 : 200), _step);
        }
      default:
        stage = MjStage.playing;
        calls = const [];
        _notify();
        final ms = switch (entry[0]) {
          'c' => entry.length > 1 ? 500 : 380,
          _ => bot ? 620 + _rng.nextInt(420) : 80,
        };
        _after(think(ms), () {
          final before = game.events.length;
          _hear(entry);
          _played(before);
        });
    }
  }

  void _hear(String entry) {
    _phone!.hear(entry);
    _hintKey = null;
  }

  // --- Words ----------------------------------------------------------------------------

  /// Seconds you have left, once they're few.
  int? get clockLeft {
    if (!online || !yourMove || stage == MjStage.calling) return null;
    final left = link!.secondsLeft;
    return left > 0 && left <= 20 ? left : null;
  }

  /// Seconds until the next hand is dealt whoever's ready.
  int get nextIn => link!.secondsLeft;

  /// Who the table's waiting for between hands ("Waiting for Ana…").
  String get waitWords {
    final names = waitingNames;
    return names.isEmpty ? 'Just a moment…' : 'Waiting for ${namesOf(names)}…';
  }

  /// The strip, where online differs (null: as against bots).
  String? _onlineWords() {
    final g = game;
    if (g.hand < 0) return 'Your tiles are on their way…';
    switch (stage) {
      case MjStage.charleston:
        if (_busy) return null;
        if (sent) {
          final did = switch (g.phase) {
            MjPhase.voting => 'Your vote is in.',
            MjPhase.courtesy => 'Your offer is in.',
            _ => 'Your tiles are ready to go.',
          };
          return '$did $waitWords';
        }
        if (g.phase == MjPhase.courtesyPass && g.courtesyCount(0) == 0) {
          return 'The others swap their tiles. $waitWords';
        }
        if (_net.pickedForYou) return 'Time ran out, so that pass was picked for you. Now this one.';
        return null;
      case MjStage.playing when g.phase == MjPhase.claims:
        final what = '${name(g.discarder)} discarded ${tileName(g.discard!)}.';
        if (!_net.idle) return what;
        final call = _net.sentMove?['c'];
        if (sent && call != null) return '$what You called it. Does anyone else want it?';
        return sent ? '$what You let it go. Someone else may want it…' : '$what Someone may want it…';
      default:
        return null;
    }
  }
}
