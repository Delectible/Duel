import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/app_info.dart';
import 'package:duel/core/online/online_link.dart' show OnlineLink;
import 'package:duel/core/online/party.dart';
import 'package:duel/core/online/referee_http.dart';
import 'package:duel_server/duel_server.dart' as ref;
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:shelf/shelf.dart' as shelf;

/// Made-up evenings on bad connections: the real [PartyService] on every
/// phone against the real referee and its routes, on a made-up clock, with
/// people who join, leave, lock their phones, close the app, lose the
/// network, tap twice and wander off. Everything comes from [Storm.seed],
/// so an evening that went wrong can be played again:
/// `STORM_SEED=123 flutter test test/online/storm_test.dart`.
///
/// While it blows ([Storm.watch], every second) and once everyone's line is
/// good again ([Storm.calm]), what must always hold:
/// - a game waits no longer than its clock while anyone at it is there;
/// - everyone with a good line sees what the referee has;
/// - the referee never falls over (500);
/// - every pip is accounted for ([Storm.pips]);
/// - the party can always finish or end its game and start another.

/// Firestore as the referee meets it: a transaction whose documents someone
/// else changed is thrown away and run again, after theirs.
class StormStore implements ref.Store {
  StormStore(this.rng);

  final Random rng;
  final raw = <String, String>{};

  /// Every document ever written under `matches/` stays here, whatever is
  /// deleted later (for counting pips).
  final matches = <String, String>{};
  double contention = 0;
  var changes = 0;
  Future<void> _queue = Future.value();

  static ref.Doc decode(String s) => (jsonDecode(s) as Map).cast<String, Object?>();
  ref.Doc? doc(String path) => raw[path] == null ? null : decode(raw[path]!);

  @override
  Future<ref.Doc?> get(String path) async => doc(path);

  @override
  Future<T> transaction<T>(Future<T> Function(ref.Tx tx) body) async {
    while (true) {
      final again = rng.nextDouble() < contention;
      final run = _queue.then((_) async {
        final tx = _Tx(this);
        final T result;
        try {
          result = await body(tx);
        } on Object {
          if (again) return null;
          rethrow;
        }
        if (again) return null;
        tx.commit();
        return (result,);
      });
      _queue = run.then((_) {}, onError: (_) {});
      final done = await run;
      if (done != null) return done.$1;
    }
  }
}

class _Tx implements ref.Tx {
  _Tx(this.store);
  final StormStore store;
  final writes = <String, String?>{};

  @override
  Future<ref.Doc?> get(String path) async {
    if (writes.containsKey(path)) return writes[path] == null ? null : StormStore.decode(writes[path]!);
    return store.doc(path);
  }

  @override
  void set(String path, ref.Doc doc) => writes[path] = jsonEncode(doc, toEncodable: ref.encodeTime);
  @override
  void delete(String path) => writes[path] = null;

  void commit() {
    store.changes++;
    for (final e in writes.entries) {
      if (e.value == null) {
        store.raw.remove(e.key);
      } else {
        store.raw[e.key] = e.value!;
        if (e.key.startsWith('matches/') && !e.key.contains('/hands/')) store.matches[e.key] = e.value!;
      }
    }
  }
}

/// One phone's connection.
class Line {
  /// Nothing gets through, either way.
  var cut = false;

  /// Live documents have stopped without a word; calls still work.
  var deaf = false;

  /// Calls never answer (a socket gone stale): the app gives up by itself.
  var hung = false;

  /// There, and back (ms, give or take half).
  var lag = 120;

  /// How much later than the referee's writing a live document comes.
  var late = 150;

  /// Calls dropped on the way there; answers lost on the way back; calls
  /// that arrive a second time, later.
  double drop = 0, lose = 0, twice = 0;

  /// (A deaf line is good enough: calls work, and the app must notice.)
  bool get good => !cut && !hung && lag <= 1000 && late <= 1500 && drop == 0 && lose == 0;

  void mend() {
    cut = deaf = hung = false;
    lag = 120;
    late = 150;
    drop = lose = twice = 0;
  }
}

class _Listener {
  _Listener(this.path, this.phone, this.out);
  final String path;
  final Phone phone;
  final StreamController<Doc?> out;
  String? last = '';
}

class _Backend implements OnlineBackend, Wakeable {
  _Backend(this.storm, this.phone);
  final Storm storm;
  final Phone phone;
  Line get line => phone.line;

  Future<void> _lag(int ms) =>
      Future<void>.delayed(Duration(milliseconds: ms ~/ 2 + storm.net.nextInt(max(1, ms))));

  @override
  Future<void> wake() async {
    if (line.cut) throw StateError('offline');
    await _lag(line.lag * 2);
  }

  @override
  Future<String> signIn() async {
    await _lag(line.lag);
    if (line.cut) throw StateError('offline');
    return phone.uid;
  }

  @override
  Stream<Doc?> watch(String path) {
    // ignore: close_sinks (it lives as long as the phone)
    late final StreamController<Doc?> out;
    late final _Listener l;
    out = StreamController<Doc?>(
      onListen: () => storm._publish(only: l),
      onCancel: () => storm.listeners.remove(l),
    );
    l = _Listener(path, phone, out);
    storm.listeners.add(l);
    return out.stream;
  }

  @override
  Future<Doc> call(String path, [Doc body = const {}]) async {
    final tries = RefereeHttp.repeatable(path) ? 3 : 1;
    for (var i = 1; ; i++) {
      try {
        return await _once(path, body).timeout(const Duration(seconds: 20));
      } on OnlineError {
        rethrow;
      } on TimeoutException {
        rethrow;
      } on Object {
        if (i >= tries) rethrow;
        await _lag(i == 1 ? 200 : 600);
      }
    }
  }

  Future<Doc> _once(String path, Doc body) async {
    if (line.cut) throw StateError('offline');
    await _lag(line.lag);
    if (line.hung) await Completer<void>().future;
    if (line.cut || storm.net.nextDouble() < line.drop) throw StateError('dropped');
    if (storm.net.nextDouble() < line.twice && RefereeHttp.repeatable(path)) {
      unawaited(_lag(6000).then((_) => storm.serve(phone, path, body)));
    }
    final (status, json) = await storm.serve(phone, path, body);
    await _lag(line.lag);
    if (line.hung) await Completer<void>().future;
    if (line.cut || storm.net.nextDouble() < line.lose) throw StateError('answer lost');
    if (status != 200) throw OnlineError('${json['error']}', status: status);
    return json;
  }
}

/// One device in somebody's hand.
class Phone {
  Phone(this.storm, this.uid, {String? install})
    : install = install ?? uid,
      rng = Random(storm.rng.nextInt(1 << 31));

  final Storm storm;
  final String uid;
  final String install;
  final Random rng;
  final line = Line();
  final away = ValueNotifier<bool>(false);
  final absent = ValueNotifier<bool>(false);
  Account? _account;
  PartyService? service;
  PartyService get party => service!;

  /// How wrong this phone's own clock is.
  var skew = Duration.zero;

  /// The app's version this phone says it runs.
  String version = AppInfo.version;

  /// An app from before moves had numbers (up to 1.18.2).
  bool get old => version == '1.18.0';

  /// The app is running.
  bool get open => service != null;

  /// In somebody's hand, with a line that works, since (storm ms).
  int? goodSince;
  bool get there => open && !away.value && !absent.value && line.good;

  /// The one of a player's devices in use: the higher (-1: put away).
  int get _inHand => !open || away.value || absent.value ? -1 : (install == uid ? 1 : 0) + (plays ? 2 : 0);

  /// Taps at a game's buttons at all (off: looks, but never moves).
  var plays = true;

  void launch() {
    if (open) return;
    final saved = _account?.partyId;
    final a = _account = Account()
      ..name = uid
      ..partyId = saved;
    away.value = false;
    absent.value = false;
    service = PartyService(
      _Backend(storm, this),
      account: a,
      clock: () => storm.now.add(skew),
      away: away,
      absent: absent,
    )..device = install;
    service!.onUnsure = () {
      _helloDue = min(_helloDue, storm.ms + 3000);
      _unsure = _helloing;
    };
    _screen = null;
    _doing = '';
    _helloDue = 0;
    _helloing = false;
  }

  void kill() {
    if (!open) return;
    service!.dispose();
    service = null;
    _screen = null;
  }

  /// The game's screen, while one is open: the match it shows.
  String? _screen;
  final _screenKey = Object();

  int _next = 0; // the next tap (storm ms)
  int _asked = 0, _claimed = 0;
  Object? _pauseAt;
  int _helloDue = 0, _finding = 3000;
  String _doing = '';
  var _helloing = false, _gone = false, _unsure = false;

  /// A fifth of a second in the app: what its screens do by themselves,
  /// and now and then a tap.
  void tick() {
    if (!open) return;
    final t = storm.ms;
    _hello(t);
    _follow();
    if (away.value) return;
    final m = party.match;
    // The party's game opens by itself (home's watcher).
    if (m != null && m['status'] == 'live' && _screen != m['id'] && (party.inGame || party.watching)) {
      if (_screen != null) party.hidden(_screenKey);
      _screen = m['id'] as String?;
      party.showing(_screenKey, '${m['game']}');
      _next = t + 300 + rng.nextInt(1500);
    }
    if (_screen != null && party.party == null) _close();
    if (m == null || _screen == null || m['id'] != _screen) return;
    final paused = party.paused;
    if (paused != null) return _paused(t, paused);
    if (m['status'] == 'live' && m['turn'] == null && m['deadline'] is int) _clocked(t, m);
    if (t < _next || party.busy) return;
    if (m['status'] == 'live') {
      _play(t, m);
    } else if (m['next'] == null) {
      _over(t, m);
    }
  }

  void _close() {
    _screen = null;
    party.hidden(_screenKey);
  }

  /// The game's on its screen.
  bool get watches => _screen != null && _screen == party.match?['id'];

  /// As `MyDevices` does: a party another device of theirs is in now is
  /// followed here too, as soon as this phone hears of it.
  void _follow() {
    if (party.uid == null) return;
    if (_mine != service) {
      _mine = service;
      _inParty = _lastParty = null;
      unawaited(_player?.cancel());
      _player = null;
    }
    _player ??= party.backend
        .watch('players/$uid')
        .listen((d) => _inParty = d?['party'], onError: (Object _) => _player = null);
    if (_inParty == null) _lastParty = null;
    if (_inParty == _lastParty || party.busy) return;
    _lastParty = _inParty;
    if (_inParty case final String p when party.partyId == null) party.adopt(p, live: true);
  }

  PartyService? _mine;
  StreamSubscription<Doc?>? _player;
  Object? _inParty, _lastParty;

  /// As `Social` says hello: what you're doing once it has changed for a
  /// second and a half, going and coming at once, and every ten minutes (a
  /// lost one again in three seconds, then less and less often).
  void _hello(int t) {
    final doing = _screen != null
        ? {'kind': 'match', 'id': _screen}
        : {'kind': party.inParty ? 'party' : 'home'};
    final gone = away.value || absent.value;
    final key = '$doing$gone${party.partyId}';
    if (key != _doing) {
      _doing = key;
      _helloDue = min(_helloDue, gone != _gone ? t : t + 1500);
      _gone = gone;
    }
    if (_helloing || t < _helloDue || (away.value && !gone)) return;
    _helloDue = t + 600000;
    _helloing = true;
    final on = service;
    unawaited(() async {
      try {
        await party.signedIn();
        final r = await party.backend.call('/v1/hello', {
          'name': uid,
          'face': const <String, Object?>{},
          'version': version,
          'platform': 'android',
          'doing': doing,
          'away': gone,
          'beat': 600,
          'installId': install,
        });
        _finding = 3000;
        if (r['party'] case final String p when identical(on, service)) party.adopt(p);
      } on Object {
        _helloDue = min(_helloDue, storm.ms + _finding);
        _finding = min(24000, _finding * 2);
      } finally {
        _helloing = false;
        if (_unsure) _helloDue = storm.ms + 3000;
        _unsure = false;
      }
    }());
  }

  /// The pause card: the host picks (some never do), anyone asks for the
  /// bot once the time is up.
  void _paused(int t, Map<Object?, Object?> p) {
    if (p['at'] != _pauseAt) {
      _pauseAt = p['at'];
      _asked = 0;
      _next = t + 2000 + rng.nextInt(storm.calmed ? 4000 : 50000);
    }
    final left = party.pauseMsLeft;
    if (left < -1500 && t - _asked >= 4000) {
      _asked = t;
      unawaited(party.decide('bot', quiet: true));
    } else if (party.deciding && t >= _next && !party.busy) {
      _next = t + 5000;
      storm.tap(this, 'decide', party.decide(storm.calmed || rng.nextInt(3) > 0 ? 'bot' : 'end'));
    }
  }

  /// A tournament's table asks for what's due ([TourneyLink]).
  void _clocked(int t, Doc m) {
    if (party.seat < 0 || party.leftGame) return;
    final left = party.turnMsLeft;
    if (left == null || left > -100 - 700 * max(0, party.seat) || t - _claimed < 1500) return;
    _claimed = t;
    unawaited(party.claimTimeout());
  }

  void _play(int t, Doc m) {
    if (!plays || !party.inGame || absent.value) return;
    // Two devices: the eyes are on one (now and then both get a tap).
    if (rng.nextInt(20) > 0 && storm.phones.any((p) => p != this && p.uid == uid && p._inHand > _inHand)) {
      _next = t + 400;
      return;
    }
    final move = storm.moveFor(this, m);
    if (move == null) {
      _next = t + 400;
      return;
    }
    _next = t + 400 + rng.nextInt(storm.calmed ? 1500 : 6000);
    final v = m['version'], twice = rng.nextInt(12) == 0;
    storm.tap(
      this,
      'move',
      party.move(move).then((e) {
        if (e != null && !twice && !old && storm.landed.contains('${m['id']}|$v|$install')) {
          return 'REFUSED, THOUGH IT LANDED ($e)';
        }
        return e;
      }),
    );
    // A finger that taps twice.
    if (twice) storm.tap(this, 'move again', party.move(move));
  }

  void _over(int t, Doc m) {
    _next = t + 2000 + rng.nextInt(9000);
    if (storm.calmed) return;
    switch (rng.nextInt(5)) {
      case 0:
        _close();
      case 1:
        break;
      default:
        final press = party.rematchButton(m, onError: (e) => storm.said(this, 'rematch', e)).press;
        if (press != null) press();
    }
  }
}

class Storm {
  Storm(this.seed, this.time, {this.people = 3, this.log = false})
    : rng = Random(seed),
      net = Random(seed ^ 0x5bd1e995),
      store = StormStore(Random(seed ^ 77)) {
    referee = ref.Referee(store, rng: Random(seed ^ 99), clock: () => now);
    handler = ref.api(referee, const ref.TrustingVerifier(), rate: ref.RateLimit(clock: () => now));
  }

  final int seed;
  final FakeAsync time;
  final int people;
  final bool log;
  final Random rng, net;
  final StormStore store;
  late final ref.Referee referee;
  late final shelf.Handler handler;
  final phones = <Phone>[];
  final listeners = <_Listener>[];

  static final _base = DateTime.utc(2027, 1, 1, 12);
  DateTime get now => _base.add(time.elapsed);
  int get ms => time.elapsed.inMilliseconds;

  /// Everyone's line is good and they want to play.
  var calmed = false;

  final wrong = <String>[];
  final errors = <String, int>{};

  /// Moves the referee played: match, the version it was made at, who.
  final landed = <String>{};
  final seen = <String, int>{};
  final diary = <String>[];
  void note(String s) {
    final line = '${(ms / 1000).toStringAsFixed(1).padLeft(7)}  $s';
    diary.add(line);
    // ignore: avoid_print
    if (log) print(line);
  }

  void count(String what) => seen[what] = (seen[what] ?? 0) + 1;

  final _faults = <String>{};
  void fault(String what) {
    if (!_faults.add(what.replaceAll(RegExp(r'\d+ s ago'), ''))) return;
    note('!! $what');
    wrong.add('$what (at ${ms ~/ 1000} s)');
  }

  void said(Phone p, String what, String error) {
    // (A move refused on a good line: in which game?)
    final key =
        '$what: $error${what == 'move' && p.open && p.line.good && !p.line.deaf ? ' [good line, ${p.party.match?['game']}]' : ''}';
    errors[key] = (errors[key] ?? 0) + 1;
    note('${p.install} $what -> $error');
  }

  void tap(Phone p, String what, Future<String?> f) => unawaited(
    f.then((e) {
      if (e != null) said(p, what, e);
    }),
  );

  Future<(int, Doc)> serve(Phone p, String path, Doc body) async {
    final res = await handler(
      shelf.Request(
        'POST',
        Uri.parse('http://referee$path'),
        headers: {'authorization': 'Bearer ${p.uid}'},
        body: jsonEncode(
          {...body, if (body['version'] is String) 'version': p.version}
            ..removeWhere((k, _) => p.old && const {'once', 'late'}.contains(k)),
        ),
      ),
    );
    final json = (jsonDecode(await res.readAsString()) as Map).cast<String, Object?>();
    if (res.statusCode >= 500) fault('the referee fell over: $path $body -> $json');
    final what = path.split('/').last;
    if (what == 'move' && res.statusCode == 200) {
      landed.add('${path.split('/')[3]}|${body['version']}|${p.install}');
    }
    if (log && !const {'wallet'}.contains(what)) {
      note('${p.install} $what ${res.statusCode == 200 ? 'v${json['version']}' : json['error']}');
    }
    _publish();
    return (res.statusCode, json);
  }

  var _published = -1;

  /// Live documents on their way to whoever may read them, in order.
  void _publish({_Listener? only}) {
    if (only == null && _published == store.changes) return;
    if (only == null) _published = store.changes;
    for (final l in only != null ? [only] : [...listeners]) {
      if (l.phone.line.cut || l.phone.line.deaf || l.out.isClosed) continue;
      final raw = store.raw[l.path];
      if (raw == l.last) continue;
      final doc = raw == null ? null : StormStore.decode(raw);
      final json = doc != null && _mayRead(l, doc) ? raw : null;
      if (json == l.last) continue;
      l.last = json;
      // (In order: the delay of each is no shorter than the one before.)
      final at = max(
        ms + l.phone.line.late ~/ 2 + net.nextInt(max(1, l.phone.line.late)),
        _due[l.phone] ?? 0,
      );
      _due[l.phone] = at;
      Timer(Duration(milliseconds: at - ms), () {
        if (l.out.isClosed) return;
        if (l.phone.line.cut || l.phone.line.deaf) {
          l.last = '';
          return;
        }
        l.out.add(json == null ? null : StormStore.decode(json));
      });
    }
  }

  final _due = <Phone, int>{};

  bool _mayRead(_Listener l, Doc doc) {
    final path = l.path, uid = l.phone.uid;
    if (path.contains('/hands/') || path.startsWith('wallets/') || path.startsWith('players/')) {
      return path.endsWith('/$uid');
    }
    if (path.startsWith('parties/')) return (doc['members']! as List).contains(uid);
    return (doc['seats']! as List).contains(uid) ||
        ((store.doc('parties/${doc['party']}')?['members'] as List?) ?? const []).contains(uid);
  }

  /// A legal move for [p] right now as the referee has the game (null:
  /// nothing to do).
  Doc? moveFor(Phone p, Doc m) {
    final id = m['id'], seat = p.party.seat;
    final game = ref.onlineGames[m['game']]!;
    if (game is ref.ClockedGame) return null;
    final atOnce = const {'gops', 'hearts', 'mahjong', 'bs', 'spades', 'bank'}.contains(m['game']);
    if (!atOnce && !p.party.waitingOnYou) return null;
    final secret = store.doc('secrets/$id');
    if (secret == null || seat < 0) return null;
    final state = (secret['state']! as Map).cast<String, Object?>();
    try {
      if (game.result(state) != null) return null;
      if (m['game'] == 'bank' && p.rng.nextInt(3) == 0) {
        final g = ref.BankOnline.replay(state);
        if (g.canBank(seat)) return {'k': 'bank', 'at': g.rolls, 'round': g.round};
      }
      if (game.turn(state) != seat && !atOnce) return null;
      // (Everyone's only in some steps: else their phone must show their turn.)
      if (game.turn(state) == seat && m['turn'] != seat) return null;
      // (Choosing partners at Spades isn't a bot's business.)
      if (m['game'] == 'spades' && state['order'] == null && state['wants'] != null) {
        return {'kind': 'partner', 'want': -1};
      }
      final move = game.botMove(state, seat, const {'difficulty': 'easy', 'look': 'cap'}, p.rng);
      // What a person could send: would the referee take it?
      game.play(state, seat, {...move}..remove('auto'));
      return {...move}..remove('auto');
    } on ref.MoveError {
      return null;
    } on Object catch (e) {
      // (Not their turn, in a game some steps of which are everyone's.)
      if (game.turn(state) != seat) return null;
      fault('no move for seat $seat of ${m['game']}: $e');
      return null;
    }
  }

  // --- Letting time pass -----------------------------------------------------------

  void wait(int ms) {
    for (var t = 0; t < ms; t += 200) {
      time.elapse(const Duration(milliseconds: 200));
      for (final p in phones) {
        p.tick();
      }
      if (this.ms % 1000 < 200) watch();
    }
  }

  /// Waits for [f], a call some phone makes.
  T? run<T>(Future<T> f, {int most = 90000}) {
    T? out;
    var done = false;
    f.then((v) {
      out = v;
      done = true;
    });
    for (var t = 0; t < most && !done; t += 200) {
      wait(200);
    }
    return out;
  }

  // --- What must always hold ---------------------------------------------------------

  final _stuck = <String>{};
  final _sits = <String, int>{}; // match and phone -> at it since
  final _moved = <String, (int, int)>{}; // match -> version, since
  final _behind = <Phone, int>{}, _party = <Phone, int>{}, _seen = <Phone, Object?>{};

  /// Nobody is at a live game: it may wait for them.
  void watch() {
    for (final p in phones) {
      p.goodSince = p.there ? (p.goodSince ?? ms) : null;
    }
    bool settled(Phone p, int forMs) => p.goodSince != null && ms - p.goodSince! >= forMs;
    final t = now.millisecondsSinceEpoch;
    for (final path in [...store.raw.keys]) {
      if (!path.startsWith('matches/') || path.contains('/hands/')) continue;
      final m = store.doc(path)!;
      final id = m['id']! as String, v = m['version']! as int;
      if (_moved[id]?.$1 != v) _moved[id] = (v, ms);
      if (m['status'] != 'live') continue;
      final seats = (m['seats']! as List).cast<String>(), left = (m['left']! as List).cast<int>();
      final at = phones.where((p) {
        final i = seats.indexOf(p.uid);
        final sits =
            i >= 0 &&
            !left.contains(i) &&
            p.open &&
            p.party.match?['id'] == id &&
            !p.party.leftGame &&
            settled(p, 30000);
        if (!sits) _sits.remove('$id ${p.install}');
        return sits && ms - (_sits['$id ${p.install}'] ??= ms) >= 20000;
      }).toList();
      if (at.isEmpty || _stuck.contains(id)) continue;
      final due = ((m['paused'] as Map?)?['until'] ?? m['deadline']) as int?;
      if (due == null || t > due + 30000) {
        _stuck.add(id);
        fault(
          'stuck: ${m['game']} $id v$v, due ${due == null ? 'never' : '${(t - due) ~/ 1000} s ago'}, '
          'there: ${[for (final p in at) p.install]}, turn ${m['turn']}, paused ${m['paused']}, left $left, '
          'standIns ${(m['standIns'] as Map?)?.keys}',
        );
      }
    }
    _waitsForNothing();
    // Nobody is in two parties at once.
    final inParty = <String, String>{};
    for (final path in store.raw.keys) {
      if (!path.startsWith('parties/')) continue;
      for (final uid in (store.doc(path)!['members']! as List).cast<String>()) {
        if (inParty.containsKey(uid)) fault('$uid is in two parties at once');
        inParty[uid] = path;
      }
    }
    for (final p in phones) {
      if (!settled(p, 45000)) {
        _behind.remove(p);
        _party.remove(p);
        continue;
      }
      // The same game as the referee's.
      final mine = p.party.match;
      final real = mine == null ? null : store.doc('matches/${mine['id']}');
      // (Over: the rest is who'd like a rematch, and the party says what's next.)
      final on = mine?['status'] == 'live' || p.watches;
      if (real != null && on && (mine!['version']! as int) < (real['version']! as int)) {
        // (Still getting news, if late: not stuck.)
        if (_seen[p] != mine['version']) _behind.remove(p);
        _seen[p] = mine['version'];
        final since = _behind[p] ??= ms;
        // (Not on screen: asked for less often.)
        if (ms - since >=
            (!p.line.deaf
                ? 20000
                : p.watches && mine['status'] == 'live'
                ? 25000
                : 90000)) {
          fault(
            '${p.install} has been behind for ${(ms - since) ~/ 1000} s: v${mine['version']} of v${real['version']}, ${real['game']}',
          );
        }
      } else {
        _behind.remove(p);
      }
      // The same party.
      final id = p.party.partyId ?? p.party.account.partyId;
      final doc = id == null ? null : store.doc('parties/$id');
      final shown = p.party.party;
      // (Whose phone has gone is told when something else is.)
      final keys = [
        ...const ['host', 'members', 'matchId', 'mode', 'votes', 'bots', 'playing'],
        if (!p.line.deaf) 'away',
      ];
      final ok = id == null
          ? true
          : doc == null || !(doc['members']! as List).contains(p.uid)
          ? false
          : shown != null &&
                [
                  for (final k in const [
                    'host',
                    'members',
                    'matchId',
                    'mode',
                    'votes',
                    'bots',
                    'playing',
                    'away',
                  ])
                    jsonEncode(shown[k]) == jsonEncode(doc[k]) || p.party.sending(k == 'votes' ? 'vote' : k),
                ].every((x) => x);
      // (A deaf phone with its eyes on the game asks about the party after.)
      if (ok || p.line.deaf && p.watches) {
        _party.remove(p);
      } else {
        final since = _party[p] ??= ms;
        if (ms - since >= (p.line.deaf ? 100000 : 40000)) {
          _party[p] = ms + 1 << 40;
          final parts = [
            for (final k in keys)
              if (shown != null && doc != null && jsonEncode(shown[k]) != jsonEncode(doc[k]))
                '$k ${shown[k]} / ${doc[k]}',
          ];
          fault(
            '${p.install} shows another party than the referee has for 40 s: ${doc == null ? 'it has ended' : parts}',
          );
        }
      }
    }
  }

  final _ready = <String, int>{};

  /// Everyone here has voted, or asked for the rematch: it starts. And a
  /// party has one game on at a time, with its own people at it.
  void _waitsForNothing() {
    final ready = <String>{}, current = <String>{};
    for (final path in store.raw.keys.where((k) => k.startsWith('parties/'))) {
      final p = store.doc(path)!;
      final members = (p['members']! as List).cast<String>(), away = (p['away'] as List?) ?? const [];
      final here = members.where((u) => !away.contains(u)).toList();
      final m = p['matchId'] == null ? null : store.doc('matches/${p['matchId']}');
      if (m != null) current.add('${m['id']}');
      if (m?['status'] == 'live') continue;
      // (Whoever's to say so has a phone that can.)
      final first = phones.where((x) => x.uid == here.firstOrNull && x.goodSince != null && !x.line.deaf);
      if (here.length < 2 ||
          !first.any((x) => !x.old && x.party.partyId == p['id'] && ms - x.goodSince! > 45000)) {
        continue;
      }
      final votes = (p['votes'] as Map?) ?? const {};
      if (p['mode'] == 'vote' && here.every(votes.containsKey)) ready.add('vote $path');
      if (m != null && m['next'] == null && !_asksHost(m, p)) {
        final bots = m['bots']! as List,
            left = m['left']! as List,
            asked = (m['rematch'] as List?) ?? const [];
        final at = [
          for (final (i, u) in (m['seats']! as List).indexed)
            if (bots[i] == null && !left.contains(i) && here.contains(u)) u,
        ];
        if (at.length > 1 && at.contains(here.first) && at.every(asked.contains)) {
          ready.add('rematch ${m['id']}');
        }
      }
    }
    _ready.removeWhere((k, _) => !ready.contains(k));
    for (final k in ready) {
      if (ms - (_ready[k] ??= ms) >= 30000) fault('everyone has said yes, and nothing starts: $k');
    }
    for (final path in store.raw.keys) {
      if (!path.startsWith('matches/') || path.contains('/hands/') || _known.contains(path)) continue;
      _known.add(path);
      final m = store.doc(path)!;
      final members = (store.doc('parties/${m['party']}')?['members'] as List?) ?? const [];
      for (final (i, u) in (m['seats']! as List).indexed) {
        if ((m['bots']! as List)[i] == null && !members.contains(u) && m['version'] == 0) {
          fault('$u is dealt in, out of the party ($path)');
        }
      }
    }
    for (final path in _known) {
      final m = store.doc(path);
      if (m != null && m['status'] == 'live' && !current.contains(m['id'])) {
        fault('a game nobody can see is still on: ${m['game']} ${m['id']}');
      }
    }
  }

  final _known = <String>{};

  bool _asksHost(Doc m, Doc p) {
    final reason = (m['result'] as Map?)?['reason'];
    if (reason != 'won' && reason != 'draw') return true;
    final seats = m['seats']! as List, bots = m['bots']! as List, members = p['members']! as List;
    final out = {
      ...(m['left']! as List).cast<int>(),
      for (final (i, u) in seats.indexed)
        if (bots[i] == null && !members.contains(u)) i,
    };
    final host = seats.indexOf(p['host']);
    return seats.length - out.length < ref.onlineGames[m['game']]!.minPlayers ||
        host < 0 ||
        out.contains(host) ||
        bots[host] != null;
  }

  /// Every pip: what each person started with, less the stakes they put
  /// in, plus what each finished game says it paid them.
  void pips() {
    final owed = {for (final p in phones) p.uid: 5000};
    for (final raw in store.matches.values) {
      final m = StormStore.decode(raw);
      final stake = m['stake']! as int;
      final seats = (m['seats']! as List).cast<String>(), bots = m['bots']! as List;
      final result = m['result'] as Map?;
      final pay = (result?['payouts'] as Map?) ?? const {};
      if (stake > 0 && m['status'] == 'over' && m['paid'] != true) {
        fault('${m['game']} ${m['id']} never paid out');
      }
      var paid = 0;
      for (final (i, s) in seats.indexed) {
        if (bots[i] != null) continue;
        final got = (pay['$i'] as int?) ?? 0;
        paid += got;
        owed[s] = owed[s]! - stake + got;
      }
      if (paid > stake * seats.length && m['game'] != 'tourney') {
        fault('${m['game']} paid $paid of ${stake * seats.length}');
      }
    }
    for (final e in owed.entries) {
      final has = store.doc('wallets/${e.key}')?['balance'];
      if (has != e.value) fault('${e.key} has $has pips, should have ${e.value}');
    }
  }

  // --- The evening --------------------------------------------------------------------

  void begin() {
    for (var i = 0; i < people; i++) {
      final uid = const ['ana', 'ben', 'cleo', 'dan', 'eva', 'finn'][i];
      run(referee.wallet(ref.Player(uid: uid, name: uid), carry: 5000));
      phones.add(Phone(this, uid)..launch());
      if (rng.nextInt(4) == 0) phones.last.version = '1.18.0';
      if (net.nextInt(6) == 0) {
        phones.last.skew = Duration(minutes: const [-60, -7, 7, 60][net.nextInt(4)]);
      }
    }
    wait(2000);
    final mode = const ['host', 'host', 'host', 'first', 'vote'][rng.nextInt(5)];
    run(phones.first.party.create(mode: mode));
    final code = phones.first.party.code!;
    for (final p in phones.skip(1)) {
      if (rng.nextInt(6) > 0) tap(p, 'join', p.party.join(code));
    }
    wait(4000);
    // Somebody has Duel on a tablet or in a browser too.
    for (final p in [...phones]) {
      if (rng.nextInt(5) == 0) {
        phones.add(
          Phone(this, p.uid, install: '${p.uid}2')
            ..version = p.version
            ..skew = p.skew,
        );
      }
    }
    note(
      'a party of $people, $mode, devices ${[for (final p in phones) '${p.install}${p.old ? ' (old)' : ''}${p.skew == Duration.zero ? '' : ' (clock ${p.skew.inMinutes} min)'}']}',
    );
  }

  /// Everyone in one party, good lines, no surprises (for `cut_test.dart`).
  void beginPlain() {
    calmed = true;
    for (final uid in const ['ana', 'ben', 'cleo'].take(people)) {
      run(referee.wallet(ref.Player(uid: uid, name: uid), carry: 5000));
      phones.add(Phone(this, uid)..launch());
    }
    wait(1000);
    run(phones.first.party.create());
    for (final p in phones.skip(1)) {
      run(p.party.join(phones.first.party.code!));
    }
    wait(1000);
  }

  /// Plays [game] with the line of whoever it waits on (else the second
  /// one's) cut at version [at] for [seconds]; [answer]: what they then
  /// send does arrive, its answer doesn't. Returns the last version.
  int cutDuring(String game, {required int at, required bool answer, required int seconds}) {
    final e = run(phones.first.party.start(game, stake: game == 'tourney' ? 0 : 50));
    if (e != null) {
      fault('can\'t start $game: $e');
      return 0;
    }
    final id = phones.first.party.match!['id'];
    Doc now() => StormStore.decode(store.matches['matches/$id']!);
    for (var t = 0; t < 7200000 && now()['status'] == 'live' && (now()['version']! as int) < at; t += 200) {
      wait(200);
    }
    final turn = now()['turn'] as int?;
    final on = phones.where((p) => turn != null && p.uid == (now()['seats']! as List)[turn]).firstOrNull;
    final line = (on ?? phones[1]).line;
    answer ? line.lose = 1 : line.drop = 1;
    line.deaf = true;
    wait(3000);
    line.cut = true;
    wait(seconds * 1000);
    line.mend();
    _published = -1;
    _publish();
    for (var t = 0; t < 7200000 && now()['status'] == 'live'; t += 1000) {
      wait(1000);
    }
    if (now()['status'] == 'live') fault('$game never ends: v${now()['version']}');
    wait(30000);
    for (final p in phones) {
      if (p.party.match?['status'] != 'over') fault('${p.uid} doesn\'t see that it\'s over');
    }
    pips();
    return now()['version']! as int;
  }

  static const games = [
    'connect4', 'holdem', 'crazy8', 'gofish', 'spades', 'hearts', 'blitz', 'gops', 'bank', //
    'liars', 'sunk', 'bs', 'farkle', 'blackjack', 'tourney', 'mahjong',
  ];

  /// Somebody does something, or something happens to them.
  void gust() {
    final p = phones[rng.nextInt(phones.length)];
    // Nothing on: somebody picks a game.
    if (p.open && !p.away.value && p.party.inParty && !p.party.playing && rng.nextInt(3) == 0) {
      final what = pick(p);
      return note('${p.install} $what');
    }
    // Everyone puts the phone down, for some minutes; then they come back in
    // any order.
    if (net.nextInt(60) == 0) {
      for (final q in phones) {
        q.away.value = true;
      }
      note('everyone locks');
      wait(const [60000, 300000, 660000][net.nextInt(3)]);
      for (final q in [...phones]..shuffle(net)) {
        q.away.value = false;
        wait(200 + net.nextInt(4000));
      }
      return note('everyone is back');
    }
    final l = p.line;
    final x = rng.nextInt(100);
    String what;
    switch (x) {
      case < 8:
        what = l.cut ? 'back online' : 'offline';
        l.cut = !l.cut;
      case < 14:
        what = l.deaf ? 'hears again' : 'goes deaf';
        l.deaf = !l.deaf;
      case < 17:
        what = l.hung ? 'answers again' : 'hangs';
        l.hung = !l.hung;
      case < 24:
        l
          ..lag = const [50, 120, 400, 900, 2500, 6000][rng.nextInt(6)]
          ..late = const [50, 150, 600, 2000, 7000][rng.nextInt(5)];
        what = 'line ${l.lag}/${l.late}';
      case < 30:
        l
          ..drop = const [0.0, 0.0, 0.15, 0.4][rng.nextInt(4)]
          ..lose = const [0.0, 0.0, 0.15, 0.4][rng.nextInt(4)]
          ..twice = const [0.0, 0.1, 0.4][rng.nextInt(3)];
        what = 'drops ${l.drop} loses ${l.lose} twice ${l.twice}';
      case < 36:
        l.mend();
        what = 'mended';
      case < 52:
        if (!p.open) return;
        p.away.value = !p.away.value;
        what = p.away.value ? 'locks' : 'unlocks';
      case < 57:
        if (!p.open) return;
        p.absent.value = !p.absent.value;
        what = p.absent.value ? 'absent' : 'present';
      case < 65:
        what = p.open ? 'closes the app' : 'opens the app';
        p.open ? p.kill() : p.launch();
      case < 67:
        p.plays = !p.plays;
        what = p.plays ? 'plays' : 'only looks';
      default:
        if (!p.open || p.away.value) return;
        what = _deed(p, x);
    }
    if (what.isNotEmpty) note('${p.install} $what');
    // A line that's back brings what it missed.
    _published = -1;
    _publish();
  }

  String _deed(Phone p, int x) {
    final s = p.party;
    if (!s.inParty) {
      // Into a party again: the one that's on, or a new one.
      final on = [
        for (final path in store.raw.keys)
          if (path.startsWith('parties/')) store.doc(path)!['code'],
      ];
      if (on.isNotEmpty && rng.nextInt(5) > 0) {
        tap(p, 'join', s.join('${on[rng.nextInt(on.length)]}'));
        return 'joins';
      }
      tap(p, 'create', s.create());
      return 'starts a party';
    }
    if (s.playing) {
      switch (rng.nextInt(12)) {
        case < 3:
          if (!s.inGame) return '';
          tap(p, 'forfeit', s.forfeit());
          return 'leaves the game';
        case < 6:
          if (!s.leftGame) return '';
          tap(p, 'rejoin', s.rejoin());
          return 'comes back';
        case 6:
          tap(p, 'leave party', s.leave());
          return 'leaves the party';
        case 7:
          if (!s.isHost) return '';
          tap(p, 'end game', s.endGame());
          return 'ends the game';
        case 8:
          if (!s.inGame) return '';
          tap(p, 'aside', s.standAside());
          return 'not now';
        case 9:
          if (!s.isHost || rng.nextInt(4) > 0) return '';
          tap(p, 'end party', s.endParty());
          return 'ends the party';
        default:
          return '';
      }
    }
    switch (rng.nextInt(12)) {
      case 0:
        if (rng.nextBool()) return '';
        tap(p, 'leave party', s.leave());
        return 'leaves the party';
      case 1:
        if (!s.isHost) return '';
        tap(p, 'mode', s.setMode(const ['host', 'vote', 'first'][rng.nextInt(3)]));
        return 'sets who picks';
      case 2:
        if (!s.isHost) return '';
        _bots(p);
        return 'sets bots';
      default:
        return pick(p);
    }
  }

  void _bots(Phone p) {
    final room = min(3, 6 - p.party.members.length);
    final n = room <= 0 ? 0 : rng.nextInt(room + 1);
    tap(
      p,
      'bots',
      p.party.setBots([
        for (var i = 0; i < n; i++) PartyBot.fromJson({'name': 'Bot$i', 'look': 'cap', 'difficulty': 'easy'}),
      ]),
    );
  }

  /// Games [n] can sit down to.
  Iterable<String> fits(int n) => games.where((g) {
    final o = ref.onlineGames[g]!;
    return n >= o.minPlayers && n <= o.maxPlayers && (o.counts?.contains(n) ?? true);
  });

  String pick(Phone p) {
    final s = p.party;
    final fit = fits(s.size).toList();
    if (fit.isEmpty) return '';
    final game = fit[rng.nextInt(fit.length)];
    final stake = game == 'tourney' ? 0 : const [0, 0, 10, 50][rng.nextInt(4)];
    if (s.mode == 'vote') {
      tap(p, 'vote', s.vote(game, stake: stake));
      return 'votes for $game';
    }
    if (!s.canStart) return '';
    tap(p, 'start', s.start(game, stake: stake));
    // Two fingers, or two people at once.
    if (rng.nextInt(10) == 0) tap(p, 'start again', s.start(game, stake: stake));
    return 'starts $game for $stake';
  }

  void blow({int minutes = 20}) {
    store.contention = const [0.0, 0.05, 0.3][rng.nextInt(3)];
    final every = const [2000, 5000, 12000, 30000][rng.nextInt(4)];
    final end = ms + minutes * 60000;
    while (ms < end) {
      gust();
      wait(every ~/ 2 + rng.nextInt(every));
    }
  }

  /// The storm is over: everyone opens Duel with a good line. What's on
  /// gets finished, and the party plays another.
  void calm() {
    note('--- calm');
    calmed = true;
    store.contention = 0;
    _behind.clear(); // (held to the rule for a good line from here on)
    for (final p in phones) {
      p.line.mend();
      p.plays = true;
      p.launch();
      p.away.value = false;
      p.absent.value = false;
    }
    _published = -1;
    _publish();
    wait(90000);
    for (final p in phones) {
      if (p.party.party == null) {
        if (p.party.returning) fault('${p.install} never got back into its party');
      }
    }
    // Every party still on.
    for (final path in [...store.raw.keys].where((k) => k.startsWith('parties/')).toList()) {
      _finish(path);
    }
    pips();
  }

  void _finish(String path) {
    Doc? party() => store.doc(path);
    Doc? match() {
      final id = party()?['matchId'];
      return id == null ? null : store.doc('matches/$id');
    }

    bool live() => match()?['status'] == 'live';
    final members = ((party()?['members'] as List?) ?? const []).cast<String>();
    final host = phones.where((p) => p.uid == party()?['host']).firstOrNull;
    if (host == null) return fault('a party with a host who isn\'t here: ${party()}');
    final game = match()?['game'];
    final started = ms;
    for (var t = 0; t < 90 * 60000 && live(); t += 1000) {
      wait(1000);
    }
    if (live()) {
      fault('$game not over after 90 calm minutes: v${match()!['version']}');
      return;
    }
    if (game != null && ms > started) count('finished after the storm');
    if (host.party.partyId != party()?['id']) {
      return fault('the host ${host.uid} isn\'t in the party it hosts');
    }
    // And another game.
    if (host.party.mode != 'host') {
      final e = run(host.party.setMode('host'));
      if (e != null) return fault('the host can\'t set who picks: $e');
    }
    final n = members.length;
    final e0 = run(
      host.party.setBots(
        n == 1
            ? [
                PartyBot.fromJson(const {'name': 'Bo', 'look': 'cap', 'difficulty': 'easy'}),
              ]
            : const [],
      ),
    );
    if (e0 != null) fault('bots: $e0');
    wait(2000);
    final fit = fits(host.party.size).where((g) => g != 'tourney').toList();
    final next = fit[rng.nextInt(fit.length)];
    final e = run(host.party.start(next, stake: 10));
    if (e != null) return fault('can\'t start $next for ${host.party.size}: $e');
    wait(8000);
    for (final p in phones.where((p) => members.contains(p.uid))) {
      if (!p.party.inGame && !_landedSeat(match(), p)) {
        fault(
          '${p.install} isn\'t in the new game ($next): party away ${store.doc(path)?['away']}, seats ${match()?['seats']}, its phone: ${p.party.party?['matchId']} ${p.party.match?['id']} real ${party()?['matchId']}, player ${store.doc('players/${p.uid}')}',
        );
      }
    }
    for (var t = 0; t < 90 * 60000 && live(); t += 1000) {
      wait(1000);
    }
    live() ? fault('the new game ($next) never ends') : count('played another');
  }

  /// Seated in [m], and its phone has it (it may be over already).
  bool _landedSeat(Doc? m, Phone p) =>
      (m?['seats'] as List?)?.contains(p.uid) == true && p.party.match?['id'] == m!['id'];

  void close() {
    for (final p in phones) {
      p.kill();
    }
    time.elapse(const Duration(minutes: 2));
    for (final l in OnlineLink.open) {
      l.dispose();
    }
  }
}

/// One whole evening; what went wrong, if anything.
Storm evening(int seed, {bool log = false}) {
  late Storm s;
  fakeAsync((time) {
    final people = 1 + Random(seed ^ 5).nextInt(5);
    s = Storm(seed, time, people: max(2, people), log: log)
      ..begin()
      ..blow(minutes: 10 + Random(seed).nextInt(25))
      ..calm()
      ..close();
  });
  return s;
}
