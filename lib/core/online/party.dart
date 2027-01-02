import 'dart:async';
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../debug/oops.dart';
import '../account/account.dart';
import '../account/stake.dart';
import '../app_info.dart';
import '../avatars/faces.dart';
import '../session/away.dart';
import '../session/live_scope.dart';
import 'doing.dart';
import 'join_link.dart';
import 'screen_kind.dart';

typedef Doc = Map<String, Object?>;

/// Something the server (or the network) turned down, in plain words.
class OnlineError implements Exception {
  const OnlineError(this.message, {this.status, this.said = false});

  /// The referee's own words (not a gateway's page).
  final bool said;
  final String message;

  /// The referee's HTTP status (404: gone, 409: out of date…), if it said.
  final int? status;

  /// What every screen says when a call didn't get through at all (no
  /// connection, or the server couldn't be reached): one wording.
  static const unreachable = "Couldn't reach the server. Check your connection and try again.";

  @override
  String toString() => message;
}

/// A gateway answered, not the referee (it's starting, or being replaced):
/// like no answer at all, so what must be heard is said again.
class NoAnswer implements Exception {
  const NoAnswer();

  @override
  String toString() => OnlineError.unreachable;
}

/// What the app needs from the online side: who you are, live documents,
/// and calls to the referee. [FirebaseBackend] in the app; tests use the
/// real referee in memory.
abstract interface class OnlineBackend {
  /// Signs in (anonymously, first time only) and returns your uid.
  Future<String> signIn();

  /// A document as it changes (null while it doesn't exist or you may not
  /// see it).
  Stream<Doc?> watch(String path);

  /// POSTs [body] to the referee at [path]; throws [OnlineError].
  Future<Doc> call(String path, [Doc body = const {}]);
}

/// A backend whose referee can be woken without asking it anything
/// (Cloud Run starts an instance on the first request after a quiet
/// spell, which takes seconds): [wake] completes once it's up, and throws
/// if it couldn't be reached. No sign-in, nothing read or written.
abstract interface class Wakeable {
  Future<void> wake();
}

/// Someone in your party.
class PartyMember {
  const PartyMember({
    required this.uid,
    required this.persona,
    required this.host,
    required this.you,
    this.away = false,
    this.screen,
  });

  final String uid;
  final Persona persona;
  final bool host;
  final bool you;

  /// Their phone has clearly gone (the referee leaves them out of new games).
  final bool away;

  /// What their app runs on (null: an app from before it said).
  final ScreenKind? screen;
}

/// The Tabletop helper the party has open (one at a time; the host opens,
/// moves and closes it): [kind] ('bank', 'chips', 'scorer'…), the [panel]
/// the host is on (Bank!'s setup or its game, say), the session's [id]
/// (a new one each time it's opened) and who opened it ([by]).
class PartyHelper {
  const PartyHelper({required this.kind, required this.id, this.panel, this.by});

  final String kind;
  final String id;
  final String? panel;
  final String? by;

  static PartyHelper? fromJson(Object? j) {
    if (j is! Map || j['kind'] is! String || j['id'] is! String) return null;
    return PartyHelper(
      kind: j['kind']! as String,
      id: j['id']! as String,
      panel: j['panel'] as String?,
      by: j['by'] as String?,
    );
  }
}

/// A bot sitting in with the party (the host adds them, each with its own
/// difficulty).
class PartyBot {
  const PartyBot({required this.name, required this.look, required this.difficulty});

  final String name;
  final Look look;
  final Difficulty difficulty;

  Persona get persona => Persona.bot(name, look);

  Doc toJson() => {'name': name, 'look': look.name, 'difficulty': difficulty.name};

  static PartyBot fromJson(Map<Object?, Object?> j) => PartyBot(
    name: '${j['name'] ?? 'Bot'}',
    look: Look.values.asNameMap()[j['look']] ?? Look.cap,
    difficulty: Difficulty.parse(j['difficulty']),
  );

  PartyBot copyWith({Difficulty? difficulty}) =>
      PartyBot(name: name, look: look, difficulty: difficulty ?? this.difficulty);
}

/// Your party and the game it's playing: live from the server. Moves and
/// party changes go to the referee; everything shown comes back through
/// the live documents (or the referee's answer, whichever is newer).
class PartyService extends ChangeNotifier {
  PartyService(
    OnlineBackend backend, {
    required this.account,
    DateTime Function()? clock,
    ValueListenable<bool>? absent,
    ValueListenable<bool>? away,
  }) : _clock = clock ?? DateTime.now,
       _away = away ?? Away.notifier,
       _absent = absent ?? Absent.notifier {
    this.backend = _Heard(backend, this);
    _waker = backend is Wakeable ? backend as Wakeable : null;
    account.addListener(_accountChanged);
    _away.addListener(_awayChanged);
    _absent.addListener(_absentChanged);
    Doing.notifier.addListener(_doingChanged);
    JoinLink.pending.addListener(_linkArrived);
    FriendLink.pending.addListener(_linkArrived);
    // The app has just opened: the referee starts waking now, before the
    // sign-in and the first real call are ready to go.
    warm();
    final saved = account.partyId;
    if (saved != null) {
      unawaited(_resume(saved));
    } else {
      unawaited(_signIn().then((_) {}, onError: (Object _) {}));
    }
  }

  /// The online side. Every call through it is heard here: one that
  /// doesn't get through sets [trouble], the next that does clears it,
  /// whichever screen or service made it (tables, friends, helpers).
  late final OnlineBackend backend;
  final Account account;
  final DateTime Function() _clock;

  /// This phone's time, as the service keeps it (tests: the test clock).
  DateTime get clockNow => _clock();

  /// The app is in the background ([Away]; tests with several phones give
  /// each its own).
  final ValueListenable<bool> _away;

  /// Away from the table while the app runs ([Absent]: a hidden desktop
  /// tab, "Are you still here?"): a bot holds your seat meanwhile.
  final ValueListenable<bool> _absent;

  /// Not at the table though the app is open ("Are you still here?").
  ValueListenable<bool> get absent => _absent;

  String? uid;
  Doc? party;
  Doc? match;

  /// This install (one player can play on several linked devices): sent
  /// with check-ins and stepping away, so the referee never lets one device
  /// sit you out while another is still playing. Set by [Social].
  String? device;

  /// A call is on its way (buttons wait).
  bool busy = false;

  /// A game screen is showing (or being opened), so a new one isn't pushed
  /// on top. Openers set it; each screen says [showing] / [hidden] itself,
  /// with [screenGame] the game it's for: if the party moves on to another
  /// game, the stale screen is closed and the new one opened.
  bool get onScreen => _opening || _screen != null;
  set onScreen(bool v) => _opening = v;
  var _opening = false;
  Object? _screen;
  String? screenGame;

  void showing(Object screen, String game) {
    _screen = screen;
    screenGame = game;
    _opening = false;
    warm();
    _expect();
    _scheduleClaim();
    // While a game is on screen (live or finished), the watchdog runs
    // every second whatever the screen itself does.
    _screenTick ??= awakeTimer(const Duration(seconds: 1), (_) => watchdog());
  }

  Timer? _screenTick;

  /// [screen] closed (only counts if it's still the one showing: an old
  /// screen can finish closing after the next has opened).
  void hidden(Object screen) {
    if (!identical(_screen, screen)) return;
    _screen = null;
    screenGame = null;
    _screenTick?.cancel();
    _screenTick = null;
    _claimTimer?.cancel();
    _expect();
  }

  StreamSubscription<Doc?>? _partySub;
  StreamSubscription<Doc?>? _matchSub;
  StreamSubscription<Doc?>? _mineSub;
  String? _matchId;
  var _disposed = false;

  bool get inParty => party != null;
  String? get code => party?['code'] as String?;
  String? get partyId => party?['id'] as String?;
  bool get isHost => party != null && party!['host'] == uid;

  /// Everyone in the party, host first.
  List<PartyMember> get members {
    final p = party;
    if (p == null) return const [];
    final names = (p['names'] as Map?) ?? const {};
    final faces = (p['avatars'] as Map?) ?? const {};
    final away = (p['away'] as List?) ?? const [];
    final screens = (p['screens'] as Map?) ?? const {};
    final list = [
      for (final m in (p['members']! as List).cast<String>())
        PartyMember(
          uid: m,
          host: m == p['host'],
          you: m == uid,
          away: m != uid && away.contains(m),
          screen: ScreenKind.parse(screens[m]),
          persona: Persona(
            name: m == uid ? 'You' : '${names[m] ?? 'Player'}',
            look: Look.headband,
            avatar: faces[m] is Map
                ? Avatar.fromJson((faces[m] as Map).cast<String, dynamic>())
                : const Avatar(),
          ),
        ),
    ];
    list.sort((a, b) => a.host == b.host ? 0 : (a.host ? -1 : 1));
    return list;
  }

  /// The newest app version in the party when it's a newer x.Y than yours
  /// (playing old against new may go wrong), else null.
  String? get newerVersion {
    String? newest;
    for (final v in ((party?['versions'] as Map?) ?? const {}).values) {
      if (v is String && AppInfo.behind(v) && (newest == null || !_atLeast(newest, v))) newest = v;
    }
    return newest;
  }

  static bool _atLeast(String a, String b) {
    final x = a.split('.').map(int.tryParse).toList(), y = b.split('.').map(int.tryParse).toList();
    for (var i = 0; i < 3; i++) {
      final p = i < x.length ? x[i] ?? 0 : 0, q = i < y.length ? y[i] ?? 0 : 0;
      if (p != q) return p > q;
    }
    return true;
  }

  /// The newer version you've already been told about (Ignore).
  String? versionNoticeSeen;

  /// Bots sitting in with the party.
  List<PartyBot> get bots => [
    for (final b in ((party?['bots'] as List?) ?? const [])) PartyBot.fromJson(b as Map),
  ];

  /// Everyone at the table: people and bots.
  int get size => members.length + bots.length;

  /// Most people and bots at one table.
  static const maxTable = 6;

  /// How this party picks games: 'host', 'vote' or 'first' (come).
  String get mode => party?['mode'] as String? ?? 'host';

  /// Votes so far (vote mode): uid -> the game they picked.
  Map<String, String> get votes => {
    for (final e in ((party?['votes'] as Map?) ?? const {}).entries)
      '${e.key}': '${(e.value as Map)['game']}',
  };

  /// Your vote, if you've cast one.
  String? get myVote => votes[uid];

  /// The last vote's outcome: {game, tally, tossed}.
  Map<Object?, Object?>? get lastVote => party?['lastVote'] as Map?;

  /// You can start a game yourself (host picks: the host; first come:
  /// anyone; a vote: nobody, you vote).
  bool get canStart => switch (mode) {
    'first' => true,
    'vote' => false,
    _ => isHost,
  };

  String get hostName => members.where((m) => m.host).map((m) => m.persona.name).firstOrNull ?? 'The host';

  /// The game the party is on, while it's being played.
  bool get playing => match != null && match!['status'] == 'live';

  /// Seats whose person left the game (a bot may be sitting in).
  List<int> get leftSeats => [
    ...((match?['left'] as List?) ?? const []).cast<int>(),
    // (Yours, though the referee hasn't heard it yet.)
    if (_walkedOut != null && _walkedOut == match?['id'] && seat >= 0) seat,
  ];

  /// You're seated in the live game and playing (not left).
  bool get inGame => playing && seat >= 0 && !leftSeats.contains(seat);

  /// You left the live game: you can come back ([rejoin]).
  bool get leftGame => playing && seat >= 0 && leftSeats.contains(seat);

  /// Knocked out (no chips, dice or lives) before you left it: nothing to
  /// play on, the rest is there to watch.
  bool get wentOut => leftGame && ((match?['outFirst'] as List?) ?? const []).contains(seat);

  /// In the party but not seated in its live game (you joined after it
  /// started): you can watch it, and you're in the next one. (The party's
  /// members may read its match; older apps just say it's on.)
  bool get watching => playing && seat < 0;

  /// The seat a watcher sees the table from: the host's, else the first
  /// person's (never a bot's), else 0.
  int get viewSeat {
    final m = match;
    if (m == null) return 0;
    final seats = (m['seats'] as List?) ?? const [];
    final bots = (m['bots'] as List?) ?? const [];
    bool person(int i) => i >= bots.length || bots[i] == null;
    final host = seats.indexOf(party?['host']);
    if (host >= 0 && person(host)) return host;
    for (var i = 0; i < seats.length; i++) {
      if (person(i)) return i;
    }
    return 0;
  }

  /// You left the live game, and not on this device (on another of yours,
  /// or your seat timed out).
  bool get leftElsewhere => leftGame && _quitHere != match?['id'];

  /// The game left on this device ([forfeit]).
  String? _quitHere;

  /// The game waits while the host decides about someone who left:
  /// {seats, decider (uid), at, until (server ms)}.
  Map<Object?, Object?>? get paused => playing ? match!['paused'] as Map? : null;

  /// It's your call (bot or end) while [paused].
  bool get deciding => paused?['decider'] == uid;

  /// A bot is playing [seat] (server seat) for someone who left.
  bool standIn(int seat) => ((match?['standIns'] as Map?) ?? const {}).containsKey('$seat');

  /// The live game is waiting on you: your turn (or your clock running),
  /// nobody playing your seat, not paused.
  bool get waitingOnYou => inGame && paused == null && match!['turn'] == seat && !standIn(seat);

  /// A bot holds your seat while you're away from the table.
  bool get _awayStandIn {
    final s = seat;
    final standIn = (match?['standIns'] as Map?)?['$s'];
    return s >= 0 && standIn is Map && standIn['away'] != null;
  }

  /// Tells [IdleWatch] whether the game on screen waits on you.
  void _expect() => IdleWatch.expect(this, !_disposed && _screen != null && waitingOnYou && !_absent.value);

  /// Away from the table ([Absent]): a bot takes your seat now; back: it
  /// gets up.
  void _absentChanged() {
    if (_disposed) return;
    _expect();
    if (_absent.value) {
      _asideAt = null;
      _standAsideIdle();
    } else if (inGame && _awayStandIn) {
      _backAt = _clock();
      unawaited(_matchCall('rejoin', quiet: true));
    }
  }

  /// A bot keeps your seat while you're [Absent] (asked again now and then
  /// by the watchdog, for a new game or a lost call; the referee says no
  /// while another of your devices plays it, so not often).
  void _standAsideIdle() {
    if (!inGame || _awayStandIn) return;
    final now = _clock(), last = _asideAt;
    if (last != null && now.difference(last).inSeconds < 20) return;
    _asideAt = now;
    unawaited(_matchCall('away', body: {'idle': true, 'device': ?device}, quiet: true));
  }

  DateTime? _asideAt;

  /// The name at server [seat] of the current match.
  String nameAt(int seat) => '${((match?['names'] as List?) ?? const [])[seat] ?? 'Player'}';

  Doc get _me => {
    'name': account.name == 'You' ? 'Player' : account.name,
    'avatar': account.shownFace,
    'version': AppInfo.version,
    'screen': ScreenKind.here.name,
  };

  // --- Tabletop helpers ------------------------------------------------------

  /// The helper the party has open, if any.
  PartyHelper? get helper => PartyHelper.fromJson(party?['helper']);

  /// How the last one ended: {kind, id, by (the host's name), why: closed |
  /// left | game, at}.
  Map<Object?, Object?>? get helperEnded => party?['helperEnded'] as Map?;

  /// A member asked the host to open one: {by, kind, at}.
  Map<Object?, Object?>? get helperAsk => party?['helperAsk'] as Map?;

  /// Host: opens [kind] for the party (on [panel]), moves it to another
  /// panel, or (kind null) closes the session [id]. Member: `ask` asks the
  /// host for one. Returns an error to show, or null.
  Future<String?> helperCall({String? kind, String? panel, String? id, String? ask}) => _run(() async {
    final pid = partyId;
    if (pid == null) throw const OnlineError('Make or join a party first.');
    await _signIn();
    final asked = _clock();
    final p = await backend.call('/v1/parties/$pid/helper', {
      if (ask != null) 'ask': ask else ...{'kind': kind, 'panel': panel, 'id': ?id},
    });
    if (_olderParty(p, asked)) return;
    if (p['id'] == partyId && (p['members'] as List?)?.contains(uid) == true) _takeParty(p);
  }, quiet: true);

  // --- Party -----------------------------------------------------------------

  /// Makes a party with you as host. Returns an error to show, or null.
  /// [mode]: who picks the games ('host', 'vote' or 'first').
  Future<String?> create({String mode = 'host'}) => _run(() async {
    await _signIn();
    await _into(() => backend.call('/v1/parties', {..._me, 'mode': mode}));
  });

  Future<String?> join(String code) => _run(() async {
    final c = code.trim().toUpperCase();
    if (c.length != 6) throw const OnlineError('Codes are 6 letters and numbers.');
    await _signIn();
    await _into(() => backend.call('/v1/parties/join', {..._me, 'code': c}));
  });

  /// Into the party [call] answers with. No answer at all: it may have got
  /// through, and the referee have you in a party this phone knows nothing
  /// of ([onUnsure] finds out).
  Future<void> _into(Future<Doc> Function() call) async {
    try {
      final p = await call();
      _left = null;
      _follow(p);
    } on OnlineError {
      rethrow;
    } on Object {
      if (!_disposed) onUnsure?.call();
      rethrow;
    }
  }

  /// Finds out from the referee which party you're in, as soon as it can be
  /// reached (set by [Social]: a hello's answer says, see [adopt]).
  VoidCallback? onUnsure;

  /// Leaves the party (and the game, if you're in one: the server sees to
  /// that).
  Future<String?> leave() => _run(() async {
    if (returning) return _forgetParty(account.partyId!);
    final id = partyId;
    if (id == null) return;
    await backend.call('/v1/parties/$id/leave');
    _left = (id, _clock());
    _clear();
  });

  /// The party this phone last left, and when: an answer already on its way
  /// ([adopt]) mustn't bring it back.
  (String, DateTime)? _left;

  /// Out of a party this phone never got back into ([returning]): at once
  /// (it may be long gone, or out of reach), the referee told when it can
  /// be.
  void _forgetParty(String id) {
    _clear();
    unawaited(() async {
      // Until the referee hears it: it'd keep your seat there otherwise.
      for (var wait = _firstWait; !_disposed && partyId != id; wait = _longer(wait)) {
        _left = (id, _clock());
        try {
          await _signIn();
          await backend.call('/v1/parties/$id/leave');
          return;
        } on OnlineError {
          return;
        } on Object {
          await Future<void>.delayed(wait);
        }
      }
    }());
  }

  /// Host: ends the party for everyone (a game still going ends too).
  Future<String?> endParty() => _run(() async {
    final id = partyId;
    if (id == null) return;
    await backend.call('/v1/parties/$id/end');
    _clear();
  });

  /// Host: how the next games are picked (`host`, `vote` or `first`).
  Future<String?> setMode(String mode) => _run(() async {
    final id = partyId;
    if (id == null) return;
    // Shown at once (the choice lights up, votes clear); the referee's
    // answer is the truth a moment later, and a refusal takes it back.
    await _hoping('mode', (p) => {...p, 'mode': mode, 'votes': const <String, Object?>{}}, () async {
      final asked = _clock();
      final p = await backend.call('/v1/parties/$id/mode', {'mode': mode});
      if (p['id'] == id) _heardParty(p, asked: asked);
    });
  });

  /// Host: the bots that sit in (replaces the list).
  Future<String?> setBots(List<PartyBot> bots) => _run(() async {
    final id = partyId;
    if (id == null) return;
    // Extra Hard is yours to bring, or it isn't: not one left over from
    // another host (the referee turns those down too).
    final list = [
      for (final b in bots)
        (b.difficulty == Difficulty.extraHard && !account.hasExtraHard
                ? b.copyWith(difficulty: Difficulty.hard)
                : b)
            .toJson(),
    ];
    await _hoping('bots', (p) => {...p, 'bots': list}, () async {
      final asked = _clock();
      final p = await backend.call('/v1/parties/$id/bots', {'bots': list});
      if (p['id'] == id) _heardParty(p, asked: asked);
    });
  });

  /// Your own cards in the current game (card games), live.
  Doc? mine;

  /// The same as your last move's answer brought it (it can beat the live
  /// document): for the table, which keeps whichever is further on.
  Doc? mineAnswered;

  /// Host: starts [gameId] for everyone, with each player putting in [stake].
  Future<String?> start(String gameId, {int stake = 0, Doc options = const {}}) => _run(() async {
    final id = partyId;
    if (id == null) throw const OnlineError('Make or join a party first.');
    _take(
      await backend.call('/v1/parties/$id/start', {'game': gameId, 'stake': stake, 'options': options}),
      adopt: true,
    );
  });

  /// Vote mode: your pick. Once everyone has voted the winner starts.
  Future<String?> vote(String gameId, {int stake = 0, Doc options = const {}}) => _run(() async {
    final id = partyId;
    if (id == null) throw const OnlineError('Make or join a party first.');
    final me = uid;
    // Your vote shows at once (the last one in starts the game instead).
    await _hoping(
      'vote',
      (p) => me == null
          ? p
          : {
              ...p,
              'votes': {
                ...?(p['votes'] as Map?),
                me: {'game': gameId, 'stake': stake, 'options': options},
              },
            },
      () async {
        final asked = _clock();
        final p = await backend.call('/v1/parties/$id/vote', {
          'game': gameId,
          'stake': stake,
          'options': options,
        });
        final match = p['match'];
        if (match is Map) {
          _take(match.cast<String, Object?>(), adopt: true);
        } else if (p['id'] == id) {
          _heardParty(p, asked: asked);
        }
      },
    );
  });

  // --- Shown before the referee answers ---------------------------------------

  /// The party as the referee last had it (its live document, or a call's
  /// answer); [party] is that with what this phone has asked for and not
  /// yet heard back about laid over it ([_hopes]).
  Doc? _partyTruth;
  final _hopes = <String, Doc Function(Doc)>{};

  /// What's on its way to the referee, by what it is ('mode', 'bots',
  /// 'vote'): shown already, not yet confirmed.
  bool sending(String what) => _hopes.containsKey(what);

  /// The party's truth is now [p]: shown with this phone's hopes over it.
  void _heardParty(Doc p, {required DateTime asked}) {
    if (partyId != p['id'] || _olderParty(p, asked)) return;
    _partyTruth = p;
    party = _hoped(p);
    _notify();
  }

  /// Whether [p], the answer to something [asked] then, is older than what
  /// this phone has heard since: by the party's own count (`v`), or (an
  /// older referee) if live news came while it was on its way.
  bool _olderParty(Doc p, DateTime asked) =>
      _before(p) ?? (_partyTruth != null && _partyHeard.isAfter(asked));

  /// Whether [p] is an older state of the party than the one here (null:
  /// it doesn't say).
  bool? _before(Doc p) {
    final had = _partyTruth, was = had?['v'], now = p['v'];
    return had != null && had['id'] == p['id'] && was is int && now is int ? now < was : null;
  }

  Doc _hoped(Doc p) {
    var out = p;
    for (final h in _hopes.values) {
      out = h(out);
    }
    return out;
  }

  /// Shows [change] on the party now, sends it ([call], which takes the
  /// answer), and takes the change back if the referee says no or can't be
  /// reached. A live document arriving meanwhile (still the old party)
  /// doesn't undo it on screen.
  Future<void> _hoping(String what, Doc Function(Doc) change, Future<void> Function() call) async {
    final truth = _partyTruth ?? party;
    if (truth == null) return call();
    _partyTruth = truth;
    _hopes[what] = change;
    party = _hoped(truth);
    _notify();
    try {
      await call();
    } finally {
      _hopes.remove(what);
      final now = _partyTruth;
      if (now != null && party != null && !_disposed) {
        party = _hoped(now);
        _notify();
      }
    }
  }

  /// The party this player is in, as the referee says (joined on another
  /// of their devices): followed here too, unless this one is in a party.
  /// [live]: from the player's own live document, just now: the one this
  /// phone left a moment ago may be joined again (on the other device).
  void adopt(String id, {bool live = false}) {
    if (_disposed || partyId != null || _partyWatched != null || account.partyId != null) return;
    final left = live ? null : _left;
    if (left != null && left.$1 == id && _clock().difference(left.$2) < _longestWait * 2) return;
    account.partyId = id;
    unawaited(_resume(id));
  }

  /// On the way back into the party this player was in ([Account.partyId]),
  /// not there yet: its live document and the referee are still to answer.
  bool get returning => party == null && account.partyId != null;

  /// Getting back in is tried again until it works, it's said to be over,
  /// or the player leaves it: the first answer can be lost (a slow phone
  /// browser), and nothing else would ask again.
  void _keepReturning(String id) {
    _returnAgain?.cancel();
    final wait = _returnWait;
    // (Eight tries are some two minutes: then it's a phone left without a
    // line, and up to a minute apart will do.)
    final most = ++_returnTries > 8 ? _longestWait : _returnMost;
    _returnWait = _longer(wait) > most ? most : _longer(wait);
    _returnAgain = Timer(wait, () {
      if (_disposed || !returning || account.partyId != id) return;
      // (In the background: coming back to the front tries at once.)
      if (_away.value) return _keepReturning(id);
      if (_partyWatched == id && uid != null) {
        unawaited(hello(force: true));
        _keepReturning(id);
      } else {
        unawaited(_resume(id));
      }
    });
  }

  Timer? _returnAgain;
  Duration _returnWait = _firstWait;
  var _returnTries = 0;

  /// The longest between those tries at first: someone's looking at
  /// "getting you back in".
  static const _returnMost = Duration(seconds: 15);

  Future<void> _resume(String id) async {
    _keepReturning(id);
    try {
      await _signIn();
      // Left, or into another one, while signing in.
      if (_disposed || account.partyId != id || party != null) return;
      _watchParty(id);
      // Say hello: your version, name and face if they changed, and the
      // referee says if the party has ended meanwhile (forgotten then).
      unawaited(hello(force: true));
    } on Object {
      // Offline at launch: tried again when the app comes back to the front.
      _resumeLater = id;
    }
  }

  String? _resumeLater;

  Future<void> _signIn() async {
    uid ??= await backend.signIn();
    _watchWallet();
    unawaited(_countMissed());
  }

  /// Signed in (anonymously) for the other online parts (cash tables).
  Future<String> signedIn() async {
    await _signIn();
    return uid!;
  }

  // --- Pips ------------------------------------------------------------------

  /// Your pips live on the server (`wallets/{uid}`): the phone's balance is
  /// carried over the first time, bot games are reported as they settle
  /// (kept until the server has them, so offline play counts too), and
  /// online stakes and pots are moved by the referee. The account shows
  /// the server's number.
  StreamSubscription<Doc?>? _walletSub;
  var _syncing = false;

  /// Becoming another player ([Social.become]): no pips move meanwhile.
  var switching = false;

  Timer? _walletAgain;
  var _walletBreaks = 0;

  void _watchWallet() {
    if (_walletSub != null || uid == null || _disposed) return;
    _walletSub = backend
        .watch('wallets/$uid')
        .listen(
          (w) {
            if (w == null) return;
            _walletBreaks = 0;
            account.walletHeard(w);
          },
          onError: (Object _) {
            // Broke: listened to again, later each time.
            final broke = _walletSub;
            unawaited(broke?.cancel());
            _walletAgain = Timer(Duration(seconds: min(3 << min(_walletBreaks++, 5), 60)), () {
              if (_walletSub != broke) return;
              _walletSub = null;
              _watchWallet();
            });
          },
        );
    // (Listening again after a break says how it stands by itself.)
    if (_walletBreaks == 0) unawaited(syncWallet());
  }

  void _accountChanged() {
    if (_disposed) return;
    // A new name or face: the party sees it.
    if (party != null && _helloDue) unawaited(hello());
    if (!account.walletDue) return;
    if (uid == null) {
      unawaited(_signIn().then((_) {}, onError: (Object _) {}));
    } else {
      unawaited(syncWallet());
    }
  }

  /// Sends what the server hasn't heard (see [Account.walletReport]).
  /// Offline: it waits for the next change, or the next launch.
  Future<void> syncWallet() async {
    if (_syncing || uid == null || _disposed || switching) return;
    _syncing = true;
    final me = uid;
    try {
      for (var i = 0; i < 6 && account.walletDue && !_disposed; i++) {
        final w = await backend.call('/v1/wallet', account.walletReport());
        // (Someone else by now: that was the last player's.)
        if (switching || uid != me) return;
        account.walletHeard(w);
      }
    } on Object {
      // Try again later.
    } finally {
      _syncing = false;
    }
  }

  /// The stake for [m] (online: the referee takes it and pays the pot; the
  /// ticket keeps your stats and shows the result). One a game: a table
  /// opened again doesn't count it twice.
  StakeTicket ticket(Account account, Doc m) {
    final id = '${m['id']}';
    if (account.leftStake(id) != null &&
        m['status'] == 'live' &&
        !((m['left'] as List?) ?? const []).contains(_seat(m)) &&
        !((m['outFirst'] as List?) ?? const []).contains(_seat(m))) {
      // Left, and back in by another way (another device, an answer lost).
      playsOn(id, quiet: true);
    }
    final had = _ticket;
    if (had != null && had.id == m['id'] && identical(had.ticket.account, account)) return had.ticket;
    final t = _newTicket(account, m);
    // (Counted before the app was last closed, or only watched since.)
    final lost = account.leftStake(id), counted = (account.deviceNote(_countedNote) ?? '').split(' ');
    if (lost != null) {
      t.result = -lost;
    } else if (counted.length == 2 && counted.first == id) {
      t.result = int.parse(counted.last);
    } else {
      _setOpen(id, game: '${m['game']}');
    }
    _ticket = (id: m['id'], ticket: t);
    return t;
  }

  ({Object? id, StakeTicket ticket})? _ticket;

  /// Device notes: the last match counted here ("id net"), and those this
  /// device had a table of that aren't counted yet ("id game played", the
  /// record's games of that kind when the table opened).
  static const _countedNote = 'counted', _openNote = 'uncounted';

  Map<String, ({String game, int played})> get _open => {
    for (final e in (account.deviceNote(_openNote) ?? '').split(';'))
      if (e.split(' ') case [final id, final game, final n]) id: (game: game, played: int.parse(n)),
  };

  /// Notes match [id] as not counted yet ([game]), or as settled (null).
  void _setOpen(String id, {String? game}) {
    final open = _open..remove(id);
    if (game != null) open[id] = (game: game, played: account.stats(game).played);
    while (open.length > 3) {
      open.remove(open.keys.first);
    }
    account.setDeviceNote(
      _openNote,
      open.isEmpty
          ? null
          : [for (final e in open.entries) '${e.key} ${e.value.game} ${e.value.played}'].join(';'),
      quiet: true,
    );
  }

  /// The loss you took for leaving match [id] (or for being out of it) is
  /// undone: it goes on, or the host gave the stakes back. [quiet]: asked
  /// while a screen is being built.
  void playsOn(String id, {bool quiet = false}) {
    final game = account.takeBack(id, quiet: quiet);
    if ((account.deviceNote(_countedNote) ?? '').split(' ').first == id) {
      account.setDeviceNote(_countedNote, null, quiet: true);
    }
    if (game != null) _setOpen(id, game: game);
    _ticket = null;
  }

  /// How [m], over, went for you, as the referee has it.
  Outcome outcomeOf(Doc m) {
    final s = _seat(m), r = (m['result'] as Map?) ?? const {};
    final stake = m['stake'] as int? ?? 0;
    // (You'd left: a loss, however it went on. A tournament plays your chips on.)
    if (m['game'] != 'tourney' && ((m['left'] as List?) ?? const []).contains(s)) return Outcome.loss;
    if (m['game'] == 'tourney' && stake > 0) {
      final paid = (r['payouts'] as Map?)?['$s'] as int? ?? 0;
      return paid > stake ? Outcome.win : (paid == stake ? Outcome.tie : Outcome.loss);
    }
    final won = (r['winners'] as List?)?.cast<int>() ?? [?r['winner'] as int?];
    return r['reason'] == 'ended' || r['reason'] == 'draw' || won.length > 1 && won.contains(s)
        ? Outcome.tie
        : won.contains(s)
        ? Outcome.win
        : Outcome.loss;
  }

  /// A match you had a table of on this device is over and no table showed
  /// it (left, the app closed, the next one started): it counts all the same.
  void _countUnseen(Doc m) {
    final id = '${m['id']}', was = _open[id];
    if (was == null || m['status'] != 'over' || _seat(m) < 0) return;
    // (Another of your devices saw it end, and its count has come here.)
    if (account.stats(was.game).played > was.played) return _setOpen(id);
    final t = _ticket?.id == id ? _ticket!.ticket : _newTicket(account, m);
    if (!t.settled) t.settle(outcomeOf(m));
  }

  /// Matches that ended while this device wasn't looking (closed, offline,
  /// out of the party): each is looked up once, and counted if it's over.
  Future<void> _countMissed() async {
    for (final id in _open.keys) {
      if (id == _matchId || !_lookedUp.add(id)) continue;
      try {
        final m = await _once('matches/$id');
        if (_disposed) return;
        m == null ? _setOpen(id) : _countUnseen(m);
      } on Object {
        _lookedUp.remove(id);
      }
    }
  }

  final _lookedUp = <String>{};

  /// The document at [path] as it is now.
  Future<Doc?> _once(String path) async {
    final got = Completer<Doc?>();
    final sub = backend.watch(path).listen((d) {
      if (!got.isCompleted) got.complete(d);
    }, onError: (Object e) => got.isCompleted ? null : got.completeError(e));
    try {
      return await got.future.timeout(const Duration(seconds: 20));
    } finally {
      unawaited(sub.cancel());
    }
  }

  StakeTicket _newTicket(Account account, Doc m) {
    final id = m['id'], stake = m['stake'] as int? ?? 0;
    final n = (m['seats']! as List).length;
    return StakeTicket(
      account: account,
      gameId: '${m['game']}',
      stake: stake,
      opponents: n - 1,
      difficulty: Difficulty.normal,
      paid: (outcome) {
        final now = match?['id'] == id ? match! : m;
        final payouts = (now['result'] as Map?)?['payouts'] as Map?;
        final net = payouts != null
            ? ((payouts['${_seat(m)}'] as int?) ?? 0) - stake
            : switch (outcome) {
                Outcome.win => stake * (n - 1),
                Outcome.tie => 0,
                Outcome.loss => -stake,
              };
        // (Remembered, so the table opened again after a restart doesn't
        // count it again.)
        _setOpen('$id');
        account.setDeviceNote(_countedNote, '$id $net', quiet: true);
        if (outcome == Outcome.loss) account.leftGame('$id', '${m['game']}', -net);
        return net;
      },
    );
  }

  /// A party the referee made or found for you elsewhere (an invite you
  /// sent): followed live from now on.
  void followParty(Doc p) => _follow(p);

  /// Signed in as someone else now (moved here from another phone, or this
  /// phone's player moved away): starts over as whoever is signed in.
  Future<void> restart() async {
    _clear();
    unawaited(_walletSub?.cancel());
    _walletSub = null;
    account.walletAnew();
    uid = null;
    switching = false;
    await _signIn();
  }

  void _follow(Doc p) {
    _returnAgain?.cancel();
    // Straight from another party: its game stays behind with it.
    final was = party?['id'];
    if (was != null && was != p['id']) _dropMatch();
    _partyTruth = p;
    party = _hoped(p);
    account.partyId = p['id'] as String?;
    _watchParty(p['id']! as String);
    _notify();
  }

  /// Off in tests that don't put the party away ([dispose]) at the end.
  static var watchesLobby = true;

  void _watchParty(String id) {
    unawaited(_partySub?.cancel());
    _partyWatched = id;
    if (watchesLobby) _lobbyTick ??= Timer.periodic(const Duration(seconds: 10), (_) => _lobbyWatchdog());
    _partySub = backend
        .watch('parties/$id')
        .listen(
          (p) {
            if (p == null || !(p['members'] as List? ?? const []).contains(uid)) {
              // Closed, or you're not in it any more? The referee says (a
              // dropped connection is no reason to leave a party).
              unawaited(_partyGone(id));
              return;
            }
            _partyHeard = _clock();
            trouble = false;
            // (An answer was quicker: the live news of that is still to come.)
            if (_before(p) ?? false) return;
            _takeParty(p, live: true);
          },
          // The listener broke (the connection, say): ask, then listen again.
          onError: (Object _) => unawaited(_partyGone(id)),
          onDone: () {
            if (_partyWatched == id && !_disposed) unawaited(_partyGone(id));
          },
        );
  }

  String? _partyWatched;

  /// When the party's live document last arrived (this phone's clock).
  late DateTime _partyHeard = _clock();

  /// The party as it is now: from its live document ([live]), or from the
  /// referee's answer to a call (a hello, a check). The party's game is
  /// followed: a new one is watched. An answer can cross a newer live
  /// update on the way, so it only moves this phone off a game that's
  /// over (never off a live one onto an older one).
  void _takeParty(Doc p, {bool live = false}) {
    _returnAgain?.cancel();
    _returnWait = _firstWait;
    _returnTries = 0;
    _partyTruth = p;
    party = _hoped(p);
    _nudge();
    final m = p['matchId'] as String?;
    if (m != null && m != _matchId && (live || match == null || match!['status'] != 'live')) {
      _watchMatch(m);
      // Heard from a call: its listener may be as quiet as the party's.
      if (!live) unawaited(refresh());
    }
    _notify();
  }

  /// Someone left the party (or their phone has gone) and that leaves
  /// everyone voted, or everyone asking for the rematch: the referee only
  /// counts on a call, so one phone (the first still here) says its own
  /// again.
  void _nudge() {
    final p = party, m = match;
    if (p == null || _nudging || playing) return;
    final away = (p['away'] as List?) ?? const [];
    final here = ((p['members'] as List?) ?? const []).where((u) => !away.contains(u)).toList();
    if (here.length < 2 || here.first != uid) return;
    final votes = (p['votes'] as Map?) ?? const {};
    if (p['mode'] == 'vote' && here.every(votes.containsKey)) {
      final v = votes[uid]! as Map;
      _again(
        // (Not when each was cast: saying it again gives it a new time.)
        '${p['id']} ${[
          for (final u in here) '$u ${{...votes[u]! as Map}..remove('at')}',
        ]}',
        () => vote(
          '${v['game']}',
          stake: v['stake'] as int? ?? 0,
          options: (v['options'] as Map?)?.cast<String, Object?>() ?? const {},
        ),
      );
    } else if (m != null &&
        m['status'] == 'over' &&
        m['next'] == null &&
        m['id'] == p['matchId'] &&
        !asksHost(m)) {
      final bots = (m['bots'] as List?) ?? const [], asked = (m['rematch'] as List?) ?? const [];
      final left = (m['left'] as List?) ?? const [];
      final waits = [
        for (final (i, s) in ((m['seats'] as List?) ?? const []).indexed)
          if ((i >= bots.length || bots[i] == null) && !left.contains(i) && here.contains(s)) s,
      ];
      if (waits.length > 1 && waits.contains(uid) && waits.every(asked.contains)) {
        _again('${m['id']} $waits', rematch);
      }
    }
  }

  var _nudging = false;
  String? _nudged;

  /// [say] once for [what], in a moment (the referee may be on it already).
  void _again(String what, Future<String?> Function() say) {
    if (_nudged == what) return;
    _nudging = true;
    Timer(const Duration(seconds: 2), () {
      _nudging = false;
      if (_disposed || _nudged == what) return;
      _nudged = what;
      if (!playing && party != null) unawaited(say());
    });
  }

  void _watchMatch(String id, {bool again = false}) {
    _matchId = id;
    if (!again) {
      _matchHeard = _clock();
      _pollWon = 0;
      _relistenedAt = null;
    }
    unawaited(_matchSub?.cancel());
    _matchSub = backend.watch('matches/$id').listen(
      (m) {
        if (m != null && m['id'] == _matchId) _take(m, live: true);
      },
      // Broke: fetch it now, and listen again in a moment.
      onError: (Object _) => _matchBroke(id),
    );
    if (!again) mine = mineAnswered = null;
    unawaited(_mineSub?.cancel());
    _mineSub = backend.watch('matches/$id/hands/$uid').listen((d) {
      if (_matchId != id) return;
      mine = d;
      _notify();
    }, onError: (Object _) {});
  }

  /// Keeps the newest version of the current match ([adopt]: a new one).
  /// True if [m] is now the match. [live]: it came from the listener (not
  /// a call's answer). [serverNow]: the referee's time as it answered.
  bool _take(Doc m, {bool adopt = false, bool live = false, int? serverNow}) {
    final id = m['id'] as String?;
    if (id == null) return false;
    if (id != _matchId) {
      if (!adopt) return false; // an answer about a match we've moved on from
      _watchMatch(id);
    } else if (match != null &&
        match!['id'] == id &&
        (match!['version'] as int? ?? 0) > (m['version'] as int? ?? 0)) {
      return false;
    }
    final news = match?['version'] != m['version'] || match?['id'] != id;
    if (news) _matchHeard = _clock();
    // The listener brought it first: it's alive.
    if (live && news) _pollWon = 0;
    if (match case final was? when was['id'] != id) _countUnseen(was);
    match = m;
    if (!onScreen) _countUnseen(m);
    _turnClock(m, serverNow);
    trouble = false;
    _scheduleClaim();
    _notify();
    unawaited(_countMissed());
    return true;
  }

  // --- The turn clock, and claiming what's due -----------------------------------

  /// When (this phone's clock) the turn on the table began, as near as
  /// this phone can tell: when it first heard of it, or earlier when the
  /// referee said how far in it was (a game opened or fetched mid-turn).
  /// Kept here, not by each table: a table rebuilt mid-turn (back from
  /// the background, a refused move) must not start the clock again.
  DateTime? _turnHeard;
  Object? _turnKey;

  void _turnClock(Doc m, int? serverNow) {
    // (Paused: when the pause began.)
    final at = (m['paused'] as Map?)?['at'] ?? m['turnAt'];
    final key = '${m['id']}|$at';
    final now = _clock();
    var heard = now;
    if (serverNow != null && at is int && serverNow > at) {
      heard = now.subtract(Duration(milliseconds: serverNow - at));
    }
    if (key != _turnKey) {
      _turnKey = key;
      _turnHeard = heard;
    } else if (_turnHeard == null || heard.isBefore(_turnHeard!)) {
      _turnHeard = heard;
    }
  }

  /// When this phone heard of the turn (or step) the live game is on.
  DateTime? get turnHeard => _turnHeard;

  /// This phone's place among the people playing (not bots, not left),
  /// counted from the seat after [from]: phones claim what's due in that
  /// order, [claimStep] apart.
  int claimRank(int from) {
    final m = match;
    final s = seat;
    if (m == null || s < 0) return 0;
    final n = ((m['seats'] as List?) ?? const []).length;
    final bots = (m['bots'] as List?) ?? const [];
    var rank = 0;
    for (var k = 1; k <= n; k++) {
      final i = (from + k) % n;
      if (i == s) break;
      if ((i >= bots.length || bots[i] == null) && !standIn(i) && !leftSeats.contains(i)) rank++;
    }
    return rank;
  }

  /// Milliseconds left on the turn (or the bots' wait) of the live game:
  /// the referee's allowance counted from when this phone heard of it, so
  /// never early. Negative once it has run out. Null: no clock running.
  int? get turnMsLeft {
    final m = match;
    final d = m?['deadline'], at = m?['turnAt'], heard = _turnHeard;
    if (m == null || d is! int || at is! int || heard == null || m['status'] != 'live') return null;
    return (d - at) - _clock().difference(heard).inMilliseconds;
  }

  /// Milliseconds left for the one who decides while [paused], counted the
  /// same way; negative once it has run out (the bot can be asked for).
  int get pauseMsLeft {
    final p = paused, heard = _turnHeard;
    if (p == null || heard == null) return 0;
    return (p['until']! as int) - (p['at']! as int) - _clock().difference(heard).inMilliseconds;
  }

  /// How long after a person's clock runs out it's claimed: their own
  /// move, sent in the last second, gets there first.
  static const claimGrace = 1500;

  /// How long after a bot's wait is up it's claimed (Bank!'s bots roll
  /// when a phone asks): at once, give or take.
  static const botGrace = 150;

  /// Each phone further down the table waits this much longer before it
  /// claims, so one phone asks and the rest see the answer (they all ask
  /// only if the first ones' phones have gone).
  static const claimStep = 700;

  int? _claimedVersion;
  DateTime? _claimedAt;
  Timer? _claimTimer;

  /// Milliseconds until this phone should claim what's due at the table,
  /// or null when there's nothing for it to claim.
  int? get _claimIn {
    final m = match;
    final left = turnMsLeft;
    if (m == null || left == null || _disposed) return null;
    if (m['paused'] != null) return null;
    final turn = m['turn'];
    final s = seat;
    // Only the players claim; a game on its own clock (the tournament)
    // has no turn and claims for itself.
    if (turn is! int || s < 0 || leftSeats.contains(s)) return null;
    final bots = (m['bots'] as List?) ?? const [];
    final gone = (m['gone'] as List?) ?? const [];
    bool person(int i) => (i >= bots.length || bots[i] == null) && !standIn(i) && !leftSeats.contains(i);
    final waited = !person(turn) || gone.contains(turn);
    return left + (waited ? botGrace : claimGrace) + claimRank(turn) * claimStep;
  }

  /// A timer for the moment the claim falls due (the watchdog's tick is
  /// the fallback, and asks again if nothing came of it).
  void _scheduleClaim() {
    _claimTimer?.cancel();
    _claimTimer = null;
    final wait = _claimIn;
    if (wait == null || _screen == null) return;
    _claimTimer = Timer(Duration(milliseconds: max(0, wait)), _claimIfDue);
  }

  void _claimIfDue() {
    final wait = _claimIn;
    if (wait == null || wait > 0 || _away.value) return;
    final v = match?['version'] as int?;
    final now = _clock(), last = _claimedAt;
    // Once per version; again every few seconds if nothing came of it (a
    // lost call).
    if (_claimedVersion == v && last != null && now.difference(last).inSeconds < 4) return;
    _claimedVersion = v;
    _claimedAt = now;
    unawaited(claimTimeout());
  }

  /// The referee says the party's over, or you're not in it. You may be in
  /// another by now (a join whose answer got lost, another device's): asked.
  void _over() {
    _clear();
    onUnsure?.call();
  }

  /// Lets go of the match being followed.
  void _dropMatch() {
    unawaited(_matchSub?.cancel());
    unawaited(_mineSub?.cancel());
    _matchSub = _mineSub = null;
    match = mine = mineAnswered = null;
    _matchId = null;
  }

  void _clear() {
    _lobbyTick?.cancel();
    _lobbyTick = null;
    _partyWatched = null;
    unawaited(_partySub?.cancel());
    _partySub = party = null;
    _dropMatch();
    _partyTruth = null;
    _hopes.clear();
    _returnAgain?.cancel();
    _returnWait = _firstWait;
    _returnTries = 0;
    _resumeLater = null;
    account
      ..partyId = null
      ..partyScreen = false;
    _notify();
  }

  // --- The game --------------------------------------------------------------

  /// Your seat in [m], or -1.
  int _seat(Doc m) => (m['seats'] as List? ?? const []).indexOf(uid);
  int get seat => match == null ? -1 : _seat(match!);

  /// Plays [move]. A dropped connection is tried again (every few seconds,
  /// [moveTries] times: about a minute and a half) while the move still
  /// stands: the game hasn't moved on. If it has, the move itself may be
  /// why, its answer lost: the referee knows it by its number ([newMove])
  /// and says whether it's in. Else the error says so and the table
  /// resyncs.
  Future<String?> move(Doc move) => _run(() async {
    final m = match;
    if (m == null || watching) return;
    final version = m['version'], once = newMove();
    for (var attempt = 0; ; attempt++) {
      final late = match?['version'] != version;
      try {
        await _matchSend(m, 'move', {'version': version, 'move': move, 'once': once, if (late) 'late': true});
        return;
      } on OnlineError {
        rethrow;
      } on Object {
        _troubled();
        if (attempt >= moveTries || _disposed) rethrow;
        await Future<void>.delayed(Duration(milliseconds: min(800 << min(attempt, 3), 5000)));
        if (_disposed || match?['id'] != m['id']) {
          throw const OnlineError('Out of date: the game moved on', status: 409);
        }
      }
    }
  });

  /// A call that would do its thing twice if sent twice, with a number of
  /// its own (`once`) the referee knows it by: said again, up to three
  /// times more, when its answer is lost.
  Future<Doc> callOnce(String path, Doc body) async {
    final numbered = {...body, 'once': newMove()};
    for (var tries = 1; ; tries++) {
      try {
        return await backend.call(path, numbered);
      } on OnlineError {
        rethrow;
      } on Object {
        if (tries == 4 || _disposed) rethrow;
        await Future<void>.delayed(Duration(seconds: tries));
      }
    }
  }

  /// The table you got up from that the referee hasn't heard about yet.
  String? _owed;

  /// Sits you down at a shared table; first out of the last one, if that
  /// never arrived (the referee would say you're still there).
  Future<Doc> sitDown(String path, Doc body) async {
    if (_owed case final owed?) {
      try {
        await backend.call(owed);
      } on OnlineError {
        // Not there any more: that'll do.
      }
      if (_owed == owed) _owed = null;
    }
    return backend.call(path, body);
  }

  /// Back at a table you got up from: stays.
  void stay(String path) {
    if (_owed == path) _owed = null;
  }

  /// Gets up from a shared table. Without an answer the caller hears so at
  /// once, and it's said again by itself (some two minutes at most) until
  /// the referee has heard: it'd keep the seat, and turn you away
  /// everywhere else.
  Future<Doc> getUp(String path) async {
    try {
      final d = await backend.call(path);
      if (_owed == path) _owed = null;
      return d;
    } on OnlineError {
      if (_owed == path) _owed = null;
      rethrow;
    } on Object {
      if (_owed != path) {
        _owed = path;
        unawaited(_owe(path));
      }
      rethrow;
    }
  }

  Future<void> _owe(String path) async {
    for (var wait = 2; wait <= 64; wait *= 2) {
      await Future<void>.delayed(Duration(seconds: wait));
      if (_disposed || _owed != path) return;
      try {
        await backend.call(path);
      } on OnlineError {
        // Not there any more: that'll do.
      } on Object {
        continue;
      }
      if (_owed == path) _owed = null;
      return;
    }
  }

  /// A number for one move, sent with it each time it's tried: the referee
  /// answers a move it already has as if it had just come in.
  static int newMove() => _numbers.nextInt(1 << 31);
  static final _numbers = Random();

  /// How often a move is resent through a dropped connection.
  static const moveTries = 20;

  /// A turn ran out: anyone may claim it (in the background: no busy
  /// buttons, no errors shown; a refused claim fetches the match).
  Future<String?> claimTimeout() => _matchCall('timeout', quiet: true);

  /// Rematch of the game that's over. Normally a vote: it starts once
  /// everyone still in has asked. Stopped early, or the host isn't playing
  /// in it ([asksHost]): it asks the host, whose own press starts it
  /// afresh for the party. [start]: the host starts it now, whoever asked.
  Future<String?> rematch({bool start = false}) async {
    // Heard at once: the button says Waiting… (or Asked Sam, or Starting…)
    // before the referee answers, and says Rematch again if it says no.
    final id = match?['id'] as String?;
    _rematchAsked = id;
    _rematchStarts = start;
    _notify();
    try {
      return await _matchCall('rematch', body: {if (start) 'start': true});
    } finally {
      if (_rematchAsked == id) _rematchAsked = null;
      _notify();
    }
  }

  /// The match this phone has just asked a rematch of (its call is on its
  /// way), and whether that was the host starting it.
  String? _rematchAsked;
  var _rematchStarts = false;

  /// Whether a rematch of [m] (over) waits on the host's say rather than a
  /// vote: stopped early (ended, left, timed out), too few still in, or
  /// the host isn't playing in it. The referee's rule.
  bool asksHost(Doc m) {
    final reason = (m['result'] as Map?)?['reason'];
    if (reason != 'won' && reason != 'draw') return true;
    final seats = (m['seats'] as List? ?? const []).cast<String>();
    final bots = (m['bots'] as List?) ?? const [];
    final members = (party?['members'] as List?) ?? seats;
    final left = {
      ...((m['left'] as List?) ?? const []).cast<int>(),
      // Out of the party since.
      for (final (i, s) in seats.indexed)
        if ((i >= bots.length || bots[i] == null) && !members.contains(s)) i,
    };
    final n = seats.length - left.length;
    if (n < 2 || (m['game'] == 'spades' && n.isOdd)) return true;
    final host = seats.indexOf('${party?['host']}');
    return host < 0 || left.contains(host) || (host < bots.length && bots[host] != null);
  }

  /// The Rematch button under [m] (a game on screen: the party's, or one
  /// it has moved on from): its label and what a press does (null:
  /// nothing to press). [onError] hears a refusal. [hostStarts]: a game
  /// whose rematch is always the host's to start (Blackjack Showdown).
  ({String label, VoidCallback? press}) rematchButton(
    Doc? m, {
    void Function(String error)? onError,
    bool hostStarts = false,
  }) {
    if (m == null || m['status'] != 'over') return (label: 'Still playing…', press: null);
    if (m['next'] != null) return (label: 'Starting…', press: null);
    if (m['id'] != match?['id']) return (label: 'Rematch', press: null);
    void send({bool start = false}) => unawaited(
      rematch(start: start).then((e) {
        if (e != null) onError?.call(e);
      }),
    );
    final asking = _rematchAsked != null && _rematchAsked == m['id'];
    if (asking && _rematchStarts) return (label: 'Starting…', press: null);
    final asked = asking || ((m['rematch'] as List?) ?? const []).contains(uid);
    if (isHost && (hostStarts || asksHost(m))) return (label: 'Rematch', press: () => send(start: true));
    // Watched it (joined during it): in the next one, not a vote here.
    if (_seat(m) < 0) return (label: 'Rematch', press: null);
    // Left it: not yours to ask.
    final out = ((m['left'] as List?) ?? const []).contains(_seat(m));
    if (asksHost(m)) {
      if (asked) return (label: 'Asked $hostName', press: null);
      return out ? (label: 'Rematch', press: null) : (label: 'Ask for a rematch', press: send);
    }
    if (out) return (label: 'Rematch', press: null);
    return asked ? (label: 'Waiting…', press: null) : (label: 'Rematch', press: send);
  }

  /// Host: who's asking for a rematch of the party's game that stopped
  /// early ([asksHost]; their names; empty if nobody, or once it's
  /// started). [everyone]: all the others still in the party asked.
  ({List<String> names, bool everyone}) get rematchAsks {
    const none = (names: <String>[], everyone: false);
    final m = match;
    if (!isHost || m == null || m['status'] != 'over' || m['next'] != null || !asksHost(m)) return none;
    if (party?['matchId'] != m['id']) return none;
    final asked = ((m['rematch'] as List?) ?? const []).cast<String>();
    if (asked.contains(uid)) return none;
    final seats = (m['seats'] as List? ?? const []).cast<String>();
    final bots = (m['bots'] as List?) ?? const [];
    final members = ((party?['members'] as List?) ?? const []).cast<String>();
    final names = [
      for (final (i, s) in seats.indexed)
        if (asked.contains(s)) nameAt(i),
    ];
    final others = [
      for (final (i, s) in seats.indexed)
        if (s != uid && (i >= bots.length || bots[i] == null) && members.contains(s)) s,
    ];
    return (names: names, everyone: names.length > 1 && others.every(asked.contains));
  }

  /// Leaves the game. [stake] went with it (it counts again if you [rejoin]).
  /// [of]: the match asked about: if it's over and another has started, that
  /// one stays. With the line down you're out all the same, and the referee
  /// is told as soon as it can be.
  Future<String?> forfeit({int? stake, String? of}) {
    final m = match, id = m?['id'] as String?;
    if (m == null || (of != null && of != id)) return Future.value();
    _quitHere = id;
    if (stake != null) account.leftGame(id!, '${m['game']}', stake);
    return _run(() async {
      if (watching) return;
      try {
        await _matchSend(m, 'forfeit', const {});
      } on OnlineError {
        rethrow;
      } on Object {
        if (!playing || match?['id'] != id) return;
        _troubled();
        _walkedOut = id;
        unawaited(_tellLeft(m));
      }
    });
  }

  /// The game this player walked out of with the line down.
  String? _walkedOut;

  /// Done the moment the referee's heard again ([_reached]).
  Completer<void>? _lineBack;

  Future<void> _tellLeft(Doc m) async {
    final id = m['id'];
    bool still() => !_disposed && _walkedOut == id && playing && match?['id'] == id;
    for (var wait = _firstWait; still(); wait = _longer(wait)) {
      final back = _lineBack = Completer();
      final late = Timer(wait, () => back.isCompleted ? null : back.complete());
      await back.future;
      late.cancel();
      if (!still()) break;
      try {
        await _matchSend(m, 'forfeit', const {});
        break;
      } on OnlineError {
        break;
      } on Object {
        _troubled();
      }
    }
    if (_walkedOut == id) _walkedOut = null;
    _notify();
  }

  /// Back into the game you left: your seat as it stands.
  Future<String?> rejoin() async {
    final id = match?['id'] as String?;
    if (_walkedOut != null && _walkedOut == id) {
      _walkedOut = null;
      if (!leftSeats.contains(seat)) {
        // The referee never knew.
        playsOn(id!);
        _notify();
        return null;
      }
    }
    final out = wentOut;
    final error = await _matchCall('rejoin');
    // (Playing on: it counts again. Only to watch: it stays lost.)
    if (error == null && id != null && !out) {
      playsOn(id);
    }
    return error;
  }

  /// Not coming to the table just now (busy elsewhere in the app): a bot
  /// keeps your seat until you're back (opening the game takes it back).
  Future<String?> standAside() => _matchCall('away', quiet: true);

  /// While [paused] (you're [deciding], or the time is up): `bot` or `end`.
  /// [quiet]: the phone asking by itself once the time is up.
  Future<String?> decide(String choice, {bool quiet = false}) =>
      _matchCall('decide', body: {'choice': choice}, quiet: quiet);

  /// Host: ends the live game for everyone (stakes back for those still in).
  Future<String?> endGame() => _matchCall('end');

  Future<String?> _matchCall(String what, {Doc body = const {}, bool quiet = false}) => _run(() async {
    final m = match;
    if (m == null) return;
    // Watching (not seated): nothing to do at the table; the host may still
    // end it.
    if (watching && what != 'end') return;
    await _matchSend(m, what, body);
  }, quiet: quiet);

  /// Sends [what] about [m] and takes the answer. Turned down (out of
  /// date, still time, over): this phone may be behind, so it fetches the
  /// match afresh.
  Future<void> _matchSend(Doc m, String what, Doc body) async {
    try {
      final r = await backend.call('/v1/matches/${m['id']}/$what', body);
      final own = r.remove('mine');
      if (own is Map && m['id'] == _matchId) mineAnswered = own.cast<String, Object?>();
      _take(r);
      // Everyone asked for a rematch: on to the next game.
      final next = r['next'] as String?;
      if (next != null && next != _matchId) _watchMatch(next);
    } on OnlineError {
      unawaited(refresh());
      rethrow;
    }
  }

  /// [quiet]: a call the app makes by itself (claims, check-ins, fetches):
  /// buttons don't wait on it.
  Future<String?> _run(Future<void> Function() f, {bool quiet = false}) async {
    if (!quiet) {
      busy = true;
      _notify();
    }
    try {
      await f();
      return null;
    } on OnlineError catch (e) {
      return e.message;
    } on Object {
      _troubled();
      return OnlineError.unreachable;
    } finally {
      if (!quiet) {
        busy = false;
        _notify();
      }
    }
  }

  // --- The referee awake before it's needed --------------------------------------

  /// The referee counts as awake this long after it last answered
  /// anything (Cloud Run keeps an idle instance for up to 15 minutes, and
  /// promises nothing): past it, [warm] pings.
  static const warmFor = Duration(minutes: 5);

  /// A wake that takes longer than this is said ("Waking the tables…":
  /// [waking]); a quicker one is nobody's business.
  static const wakeSaid = Duration(milliseconds: 1500);

  /// When the referee last answered (a call's answer, a refusal, a ping).
  DateTime? _answeredAt;
  DateTime? _wakingSince;
  Timer? _wakeNote;
  Wakeable? _waker;

  /// The referee is taking its time to wake up: a ping has been out for
  /// [wakeSaid] and nothing has answered yet. Screens that wait on it say
  /// so; nothing is said for a wake quicker than that.
  bool get waking {
    final since = _wakingSince;
    return since != null && _clock().difference(since) >= wakeSaid;
  }

  /// Wakes the referee if it may have gone to sleep (nothing heard from
  /// it for [warmFor]): one unsigned request that reads nothing
  /// (`GET /health`). Called when the app opens or comes back to the
  /// front, when a party / table / game screen opens, when a join or
  /// friend link arrives, and by [keepWarm]. Never in the background, and
  /// not for a player still on the welcome screen (never online yet)
  /// unless [asked] (a link they tapped).
  void warm({bool asked = false}) {
    if (_disposed || _away.value || _wakingSince != null) return;
    if (!asked && account.newPlayer) return;
    final waker = _waker;
    if (waker == null) return;
    final now = _clock(), last = _answeredAt;
    if (last != null && now.difference(last) < warmFor) return;
    _wakingSince = now;
    _wakeNote = Timer(wakeSaid, () {
      if (_wakingSince != null) _notify();
    });
    unawaited(
      waker.wake().then<void>((_) => _reached(), onError: (Object _) {}).whenComplete(() {
        final said = waking;
        _wakingSince = null;
        _wakeNote?.cancel();
        if (said) _notify();
      }),
    );
  }

  /// While a party, table or game screen is in front: [warm], so the
  /// referee doesn't nod off between check-ins (the hello is every ten
  /// minutes). No timer of its own: [Social]'s heartbeat calls it.
  void keepWarm() {
    if (_screen != null || _tableScreens.contains(Doing.now.kind)) warm();
  }

  /// The party's screen and the shared tables (a party game says
  /// [showing] itself).
  static const _tableScreens = {'party', 'cash', 'bj'};

  /// A screen opened: the party's, a shared table's, or (in a party) any
  /// menu on the way to a game.
  void _doingChanged() {
    final kind = Doing.now.kind;
    if (_tableScreens.contains(kind) || (kind == 'menu' && (inParty || account.partyId != null))) warm();
  }

  /// A join or friend link was tapped: the referee is about to be asked.
  void _linkArrived() {
    if (JoinLink.pending.value != null || FriendLink.pending.value != null) warm(asked: true);
  }

  // --- Staying in step ------------------------------------------------------

  /// Something online isn't getting through (a dropped call, a broken
  /// listener): online screens show "Reconnecting…" ([Reconnecting]). The
  /// next answer from the referee (to any call, from any screen) or live
  /// update clears it.
  bool trouble = false;

  void _troubled() {
    if (trouble || _disposed) return;
    trouble = true;
    _notify();
  }

  /// The referee answered (a "no" is an answer too).
  void _reached() {
    _answeredAt = _clock();
    if (!trouble || _disposed) return;
    trouble = false;
    if (_lineBack case final back? when !back.isCompleted) back.complete();
    // The line's back: into the party at once, not at the next try.
    final id = account.partyId;
    if (id != null && returning && !_helloing && (_returnAgain?.isActive ?? false)) {
      _returnWait = _firstWait;
      _returnTries = 0;
      scheduleMicrotask(() {
        if (!_disposed && returning && account.partyId == id) unawaited(_resume(id));
      });
    }
    _notify();
  }

  /// When the match last changed (this phone's clock), and when it was
  /// last fetched.
  DateTime _matchHeard = DateTime.now();
  DateTime? _fetchedAt;
  DateTime? _backAt;
  Timer? _relistenMatch, _relistenParty;

  /// Fetches the match afresh (the match and your own part), for when the
  /// live documents may have missed something.
  Future<void> refresh() async {
    // The match being followed (it may not have arrived yet: a new game
    // heard of from the party).
    final id = _matchId ?? match?['id'], m = match;
    if (id == null || _disposed) return;
    _fetchedAt = _clock();
    try {
      final r = await backend.call('/v1/matches/$id/get');
      final got = (r['match'] as Map?)?.cast<String, Object?>();
      // (As it stands now: the listener may have brought it meanwhile.)
      final has = match;
      final had = has != null && has['id'] == got?['id'] ? has['version'] as int? : null;
      final now = r['now'];
      if (got != null && _take(got, serverNow: now is int ? now : null)) {
        // News the listener should have brought: it may have died.
        if (had != null && (got['version'] as int? ?? 0) > had) _pollWon++;
        mine = (r['mine'] as Map?)?.cast<String, Object?>() ?? mine;
        _notify();
      }
      // Over (heard by fetching, so the party's listener may be quiet
      // too): the party may have moved on to another game already.
      if (got?['status'] == 'over' && m?['status'] == 'live') _askParty();
    } on OnlineError {
      // Not yours to see, or gone: the party's documents say what's next.
    } on Object {
      _troubled();
    }
  }

  /// The game on screen calls this every second. If the match should have
  /// moved by now (a turn or a pause ran out a while ago and nothing came),
  /// or calls are failing, it's fetched afresh. A seat a bot kept warm
  /// while this phone was away is taken back.
  void watchdog() {
    final m = match;
    if (m == null || _disposed || _away.value) return;
    final now = _clock();
    if (m['status'] != 'live') {
      // A finished game on screen: if the party's listener has gone quiet,
      // ask the party now and then (the next game may have started).
      if (now.difference(_partyHeard) > partyQuiet) _askParty();
      return;
    }
    final paused = m['paused'] as Map?;
    final at = (paused?['at'] ?? m['turnAt']) as int?;
    final until = (paused?['until'] ?? m['deadline']) as int?;
    final quiet = now.difference(_matchHeard).inMilliseconds;
    final overdue = at != null && until != null && quiet > (until - at) + 8000;
    final fetched = _fetchedAt;
    final since = fetched == null ? 1 << 30 : now.difference(fetched).inMilliseconds;
    // A listener can stall without a word (a browser on an iPhone): while
    // nothing comes, the match is fetched after a few quiet seconds, then
    // less and less often (every half the quiet time, at most 20 s apart).
    final stalled =
        quiet > quietFetch.inMilliseconds &&
        since > (quiet ~/ 2).clamp(quietFetch.inMilliseconds, quietMost.inMilliseconds);
    // The listener has died (fetching found what it never brought): the
    // game is followed by asking, and the listener started afresh now and
    // then, until it brings something first again. Not on your own turn:
    // nothing moves then but you.
    final deaf = listenerDead && !waitingOnYou && since > deafFetch.inMilliseconds;
    if (listenerDead && (_relistenedAt == null || now.difference(_relistenedAt!) > deafRelisten)) {
      _relistenedAt = now;
      final id = _matchId;
      if (id != null) _watchMatch(id, again: true);
    }
    // And the party's with it, no doubt (the crown, who's joined).
    if (listenerDead && now.difference(_partyHeard) > partyQuiet) _askParty();
    if ((overdue || trouble) && since > 5000 || stalled || deaf) unawaited(refresh());
    _claimIfDue();
    // Away from the table: the bot keeps playing for you.
    if (_absent.value) return _standAsideIdle();
    final s = seat;
    final standIn = (m['standIns'] as Map?)?['$s'];
    if (s >= 0 && standIn is Map && standIn['away'] != null && !leftSeats.contains(s)) {
      final back = _backAt;
      if (back == null || now.difference(back).inSeconds >= 5) {
        _backAt = now;
        unawaited(_matchCall('rejoin', quiet: true));
      }
    }
  }

  /// Quiet this long in a live match: fetch it, in case the listener stalled.
  static const quietFetch = Duration(seconds: 4);

  /// The longest between those fetches while it stays quiet.
  static const quietMost = Duration(seconds: 10);

  /// News that came by fetching before the listener brought it, in a row
  /// (the listener bringing something first clears it).
  var _pollWon = 0;

  /// The match's listener isn't delivering: the watchdog follows the game
  /// by fetching every [deafFetch] and listens afresh every [deafRelisten].
  bool get listenerDead => _pollWon > 0;
  static const deafFetch = Duration(milliseconds: 2500);
  static const deafRelisten = Duration(seconds: 30);
  DateTime? _relistenedAt;

  /// The party's listener can stall without a word too, and then nobody
  /// here would hear that the host started a game: between games (or with
  /// the game not on screen) a party that's been quiet a while is asked
  /// for, less and less often (at most a minute apart).
  Timer? _lobbyTick;
  void _lobbyWatchdog() {
    if (_disposed || party == null || _away.value || _absent.value || _screen != null) return;
    final now = _clock(), asked = _partyAskedAt;
    final quiet = now.difference(_partyHeard).inSeconds;
    if (quiet < lobbyQuiet.inSeconds) return;
    // (A minute at most: a phone whose listener has died sees an old party
    // that long. Tried at five, to save calls: it showed.)
    final wait = (quiet ~/ 2).clamp(lobbyQuiet.inSeconds, 60);
    if (asked != null && now.difference(asked).inSeconds < wait) return;
    _partyAskedAt = now;
    unawaited(hello(force: true));
    // Its game goes on (or is over by now) without this phone hearing.
    if (playing) unawaited(refresh());
  }

  static const lobbyQuiet = Duration(seconds: 20);

  /// On a finished game, the party is asked at most this often (and only
  /// while its listener has been quiet this long).
  static const partyQuiet = Duration(seconds: 30);
  DateTime? _partyAskedAt;

  /// Asks the referee about the party (a hello: it writes only what
  /// changed), at most every [partyQuiet].
  void _askParty() {
    final now = _clock(), asked = _partyAskedAt;
    if (asked != null && now.difference(asked) < partyQuiet) return;
    _partyAskedAt = now;
    unawaited(hello(force: true));
  }

  /// How long a broken listener waits before listening again: 3 s at
  /// first, doubling each time it breaks again soon after (at most a
  /// minute); one that stayed up a couple of minutes starts at 3 s again.
  /// A listener that keeps breaking (offline for hours, say, or refused
  /// right after the phone's cached copy) mustn't ask the referee every
  /// 3 s all that time.
  static const _firstWait = Duration(seconds: 3);
  static const _longestWait = Duration(minutes: 1);
  Duration _matchWait = _firstWait, _partyWait = _firstWait;
  DateTime? _matchBrokeAt, _partyBrokeAt;

  /// The wait after a break, given the last wait and when it last broke.
  Duration _backoff(Duration wait, DateTime? brokeAt) {
    if (brokeAt == null || _clock().difference(brokeAt) > _longestWait * 2) return _firstWait;
    return _longer(wait);
  }

  static Duration _longer(Duration wait) => wait * 2 > _longestWait ? _longestWait : wait * 2;

  /// The match's listener broke: fetch it now, listen again shortly.
  void _matchBroke(String id) {
    _troubled();
    unawaited(refresh());
    _relistenMatch?.cancel();
    final wait = _matchWait = _backoff(_matchWait, _matchBrokeAt);
    _matchBrokeAt = _clock();
    _relistenMatch = Timer(wait, () {
      if (!_disposed && _matchId == id) _watchMatch(id, again: true);
    });
  }

  /// The party's listener says it's gone, or broke: ask the referee.
  /// Ended, or you're not in it: forgotten. Can't reach it: listen again
  /// in a moment (a dropped connection is no reason to leave a party).
  Future<void> _partyGone(String id) async {
    if (_disposed || _partyWatched != id || _asking) return;
    _asking = true;
    try {
      final p = await backend.call('/v1/parties/$id/check', _me);
      if (_partyWatched == id && (p['members'] as List?)?.contains(uid) == true) _takeParty(p);
    } on OnlineError catch (e) {
      if (e.status == 404 || e.status == 403) {
        if (_partyWatched == id) _over();
        return;
      }
    } on Object {
      _troubled();
    } finally {
      _asking = false;
    }
    _relistenParty?.cancel();
    final wait = _partyWait = _backoff(_partyWait, _partyBrokeAt);
    _partyBrokeAt = _clock();
    _relistenParty = Timer(wait, () {
      if (!_disposed && _partyWatched == id) _watchParty(id);
    });
  }

  var _asking = false;

  /// What the party is playing, from the party itself (so someone not
  /// seated, who joined mid-game, sees it): {match, game, names, at}.
  Map<Object?, Object?>? get nowPlaying => party?['playing'] as Map?;

  /// Says hello to your party (launch, back to the front, a new name or
  /// face), only when it's due: the party doesn't show your version, name
  /// and face as they are, the host has gone (the crown is handed on), or
  /// it's been a while. [force]: always (launch: the referee also says if
  /// the party has ended meanwhile, and it's forgotten).
  Future<void> hello({bool force = false}) async {
    final id = partyId ?? account.partyId;
    if (id == null || uid == null || _disposed || _helloing) return;
    if (!force && !_helloDue) return;
    _helloing = true;
    final asked = _helloAt = _clock();
    try {
      final p = await backend.call('/v1/parties/$id/check', _me);
      if (_olderParty(p, asked)) return;
      if ((partyId ?? account.partyId) == id && (p['members'] as List?)?.contains(uid) == true) {
        // News the listener should have brought a while ago: it has died.
        final had = _partyTruth;
        final deaf =
            _clock().difference(_partyHeard) > lobbyQuiet && had != null && !_same(_told(had), _told(p));
        _takeParty(p);
        if (deaf && _partyWatched == id) _watchParty(id);
      }
    } on OnlineError catch (e) {
      if ((e.status == 404 || e.status == 403) && (partyId ?? account.partyId) == id) _over();
    } on Object {
      // Offline: next time.
    } finally {
      _helloing = false;
    }
  }

  /// What a party document says, but for who was seen when (and who's
  /// clearly gone): a hello itself may have just written those.
  static Doc _told(Doc p) => {...p}
    ..remove('seen')
    ..remove('away')
    ..remove('v')
    ..remove('expireAt');

  var _helloing = false;
  DateTime? _helloAt;

  bool get _helloDue {
    final p = party;
    if (p == null || uid == null) return false;
    final me = _me;
    if (((p['versions'] as Map?) ?? const {})[uid] != AppInfo.version) return true;
    if (((p['names'] as Map?) ?? const {})[uid] != _cleanName('${me['name']}')) return true;
    if (!_same(((p['avatars'] as Map?) ?? const {})[uid], me['avatar'])) return true;
    final at = _helloAt;
    final since = at == null ? null : _clock().difference(at);
    // A window made bigger (a computer, a tablet): the party shows it. At
    // most once a minute, as with the crown.
    if (((p['screens'] as Map?) ?? const {})[uid] != me['screen'] &&
        (since == null || since > const Duration(minutes: 1))) {
      return true;
    }
    // The host has gone: a hello hands the crown on. At most once a minute:
    // if nobody here can take it, it stays due, and the account changes
    // all the time (every game settles) — each mustn't call the referee.
    if (((p['away'] as List?) ?? const []).contains(p['host']) &&
        (since == null || since > const Duration(minutes: 1))) {
      return true;
    }
    return since == null || since > const Duration(minutes: 30);
  }

  /// As the referee keeps names.
  static String _cleanName(String name) {
    final n = name.trim();
    if (n.isEmpty) return 'Player';
    return n.length > 14 ? n.substring(0, 14) : n;
  }

  /// The same JSON, whatever order the keys come in.
  static bool _same(Object? a, Object? b) {
    if (a is Map && b is Map) {
      return a.length == b.length && a.keys.every((k) => b.containsKey(k) && _same(a[k], b[k]));
    }
    if (a is List && b is List) {
      return a.length == b.length && [for (var i = 0; i < a.length; i++) i].every((i) => _same(a[i], b[i]));
    }
    return a == b;
  }

  /// Back in front: say hello if it's due, and catch up on the game.
  void _awayChanged() {
    if (_away.value || _disposed) return;
    final later = _resumeLater;
    if (later != null && party == null) {
      _resumeLater = null;
      unawaited(_resume(later));
      return;
    }
    warm();
    unawaited(hello());
    if (playing) unawaited(refresh());
    // A listener waiting to try again (maybe a long wait by now): at once.
    final watchedParty = _partyWatched, watchedMatch = _matchId;
    if (_relistenParty?.isActive ?? false) {
      _relistenParty!.cancel();
      _partyBrokeAt = null;
      if (watchedParty != null) _watchParty(watchedParty);
    }
    if (_relistenMatch?.isActive ?? false) {
      _relistenMatch!.cancel();
      _matchBrokeAt = null;
      if (watchedMatch != null) _watchMatch(watchedMatch, again: true);
    }
  }

  void _notify() {
    if (_disposed) return;
    _expect();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _returnAgain?.cancel();
    _lobbyTick?.cancel();
    _claimTimer?.cancel();
    _screenTick?.cancel();
    IdleWatch.expect(this, false);
    _absent.removeListener(_absentChanged);
    Doing.notifier.removeListener(_doingChanged);
    JoinLink.pending.removeListener(_linkArrived);
    FriendLink.pending.removeListener(_linkArrived);
    _wakeNote?.cancel();
    _relistenMatch?.cancel();
    _relistenParty?.cancel();
    _away.removeListener(_awayChanged);
    account.removeListener(_accountChanged);
    _walletAgain?.cancel();
    unawaited(_walletSub?.cancel());
    unawaited(_partySub?.cancel());
    unawaited(_matchSub?.cancel());
    unawaited(_mineSub?.cancel());
    super.dispose();
  }
}

/// [PartyService.backend]: the real one, with every call's fate told to
/// the service (see [PartyService.trouble]).
class _Heard implements OnlineBackend {
  _Heard(this._inner, this._party);

  final OnlineBackend _inner;
  final PartyService _party;

  @override
  Future<String> signIn() => _inner.signIn();

  @override
  Stream<Doc?> watch(String path) => _inner.watch(path);

  @override
  Future<Doc> call(String path, [Doc body = const {}]) async {
    try {
      final answer = await _inner.call(path, body);
      _party._reached();
      return answer;
    } on OnlineError catch (e) {
      // A gateway's 502 / 503 / 504 isn't the referee; "not signed in
      // yet" (401) never left the phone. Anything else is its answer.
      final status = e.said ? null : e.status;
      if (status == 502 || status == 503 || status == 504) {
        _party._troubled();
      } else if (status != 401) {
        _party._reached();
      }
      Oops.callFailed(path, e);
      if (status == 502 || status == 503 || status == 504) throw const NoAnswer();
      rethrow;
    } on Object catch (e) {
      _party._troubled();
      Oops.callFailed(path, e);
      rethrow;
    }
  }
}

/// The party, for every screen (null when this build can't go online).
class PartyScope extends LiveScope<PartyService> {
  const PartyScope({super.key, required PartyService? party, super.live, required super.child})
    : super(notifier: party);

  static PartyService? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PartyScope>()?.notifier;

  static PartyService? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PartyScope>()?.notifier;
}
