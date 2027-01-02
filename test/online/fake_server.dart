import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:duel/core/app_info.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel_server/duel_server.dart' as server;
import 'package:shelf/shelf.dart' as shelf;

/// The real referee and its HTTP routes, in memory, with Firestore's live
/// documents and read rules played by hand. Each [player] is one phone.
class FakeServer {
  FakeServer({int seed = 1, bool outbox = false}) {
    // [outbox]: notifications go out (to [pusher]) and land in `inbox/`.
    final s = outbox ? server.Outbox(store, pusher, clock: () => now) : store;
    referee = server.Referee(s, rng: Random(seed), clock: () => now, gates: gates);
    // (The limit on calls runs on this server's clock, like everything else.)
    // Many tests stop that clock, so spent calls never come back: room for a
    // long game on a slow machine, whose phone asks about late turns.
    handler = server.api(
      referee,
      const server.TrustingVerifier(),
      rate: server.RateLimit(burst: 5000, clock: () => now),
    );
  }

  /// The app under test counts as new enough for every game: a gate can be
  /// ahead of [AppInfo.version], which moves only with the release.
  static final gates = server.PartyPresence.gameSince.map((game, since) {
    final v = [for (final x in AppInfo.version.split('.')) int.parse(x)];
    final app = (v[0], v[1], v[2]);
    final ahead = since.$1 != app.$1
        ? since.$1 > app.$1
        : (since.$2 != app.$2 ? since.$2 > app.$2 : since.$3 > app.$3);
    return MapEntry(game, ahead ? app : since);
  });

  final store = server.MemoryStore();
  final pusher = server.FakePusher();
  late final server.Referee referee;
  late final shelf.Handler handler;

  /// The referee's time: set by hand, or (with [ticking]) a running clock.
  DateTime get now => ticking?.call() ?? _now;
  set now(DateTime v) => _now = v;
  DateTime _now = DateTime.utc(2026, 10, 16, 12);

  /// A clock the referee's time follows instead (the test's fake clock).
  DateTime Function()? ticking;

  /// How long a call takes to reach the referee, and its answer to come
  /// back, for each phone (by uid; [lagAll] for the rest).
  final lag = <String, Duration>{};
  Duration lagAll = Duration.zero;

  /// How long a live document takes to reach each phone (by uid;
  /// [listenLagAll] for the rest).
  final listenLag = <String, Duration>{};
  Duration listenLagAll = Duration.zero;

  /// Calls from these phones (by uid) never answer: a socket gone stale.
  /// The phone gives up after [hangFor] (the app's own time-out).
  final hung = <String>{};
  Duration hangFor = const Duration(seconds: 20);

  /// The referee has gone to sleep: the next call (and any that arrive
  /// while it wakes) waits this long first. Set by [sleep].
  Duration cold = Duration.zero;
  Future<void>? _waking;
  bool _asleep = false;
  void sleep() => _asleep = true;

  /// The referee nods off when nothing has asked it anything for this
  /// long (Cloud Run: about fifteen minutes), if set.
  Duration? sleepAfter;
  DateTime? _askedAt;

  /// Wake-up pings (`GET /health`): who, and when each reached the referee.
  final pings = <({String uid, DateTime at})>[];

  /// As an app from before the wake-up ping: it's never sent.
  var noPings = false;

  Future<void> _wake() {
    final quiet = sleepAfter, last = _askedAt;
    if (quiet != null && last != null && _waking == null && now.difference(last) > quiet) _asleep = true;
    _askedAt = now;
    if (_asleep) {
      _asleep = false;
      _waking = Future<void>.delayed(cold).then((_) => _waking = null);
    }
    return _waking ?? Future<void>.value();
  }

  /// Every call made, in order: (uid, path, when it reached the referee).
  final calls = <({String uid, String path, DateTime at})>[];

  /// An older referee: its answers don't say it understands `beat`.
  var older = false;

  final _watchers = <_Watcher>[];

  /// The network is down (calls fail).
  bool offline = false;

  /// The next this many calls fail as if the network dropped them.
  int dropCalls = 0;

  /// Live documents stop arriving (a stalled listener); calls still work.
  bool frozen = false;

  /// One phone's network is down (by uid): its calls fail and its live
  /// documents stop arriving until it's back (then they catch up, as
  /// Firestore's do on reconnecting).
  final cut = <String>{};

  /// One phone's listeners stall without a word (by uid); calls still work.
  final stalled = <String>{};

  /// The next this many calls reach the referee but their answers are lost.
  int loseAnswers = 0;

  /// The next call from each of these phones (by uid) whose path ends with
  /// the given word ("move", "mode"…) is turned down by the referee (409,
  /// as when the table has moved on), after the usual time on the line.
  final refuse = <String, String>{};

  /// Answers to this phone (by uid) take this long, while its live
  /// documents arrive at once (as a slow call over Firestore's quick
  /// listeners).
  final slowAnswers = <String, Duration>{};

  /// Phones (by uid) playing an app from before the cash tables' rules
  /// number: their calls go without `rules`.
  final oldApps = <String>{};

  /// Every listener fails (as Firestore's do when the connection breaks):
  /// they end with an error.
  void breakListeners() {
    for (final w in [..._watchers]) {
      if (!w.out.isClosed) {
        w.out.addError(StateError('listener broke'));
        unawaited(w.out.close());
      }
    }
    _watchers.clear();
  }

  FakeBackend player(String uid) => FakeBackend(this, uid);

  /// Pushes every watched document to whoever may read it (the rules:
  /// parties to members, games to players).
  Future<void> publish() async {
    if (frozen) return;
    for (final w in [..._watchers]) {
      if (w.out.isClosed) {
        _watchers.remove(w);
        continue;
      }
      if (cut.contains(w.uid) || stalled.contains(w.uid)) continue;
      final doc = await store.get(w.path);
      // Rules: parties to members, games to players and their party, hands, wallets,
      // profiles, players and inboxes to their owner.
      final bool visible;
      if (w.path.contains('/hands/') ||
          w.path.startsWith('wallets/') ||
          w.path.startsWith('profiles/') ||
          w.path.startsWith('players/') ||
          w.path.startsWith('inbox/')) {
        visible = doc != null && w.path.endsWith('/${w.uid}');
      } else if (w.path.startsWith('cash/') || w.path.startsWith('bj/') || w.path == 'config/notice') {
        visible = doc != null;
      } else {
        final key =
            w.path.startsWith('parties/') ||
                w.path.startsWith('boards/') ||
                w.path.startsWith('chips/') ||
                w.path.startsWith('tools/') ||
                w.path.startsWith('deck/')
            ? 'members'
            : 'seats';
        visible =
            doc != null &&
            ((doc[key]! as List).contains(w.uid) ||
                // A game: its party too (someone not seated watches it).
                (key == 'seats' && await _inParty(doc['party'], w.uid)));
      }
      final json = visible ? jsonEncode(doc) : null;
      if (json == w.last || w.out.isClosed) continue;
      w.last = json;
      final doc2 = visible ? (jsonDecode(json!) as Map).cast<String, Object?>() : null;
      final late = listenLag[w.uid] ?? listenLagAll;
      if (late == Duration.zero) {
        w.out.add(doc2);
      } else {
        // In order: every document to this phone is as late as the last.
        unawaited(
          Future<void>.delayed(late).then((_) {
            if (!w.out.isClosed && !cut.contains(w.uid) && !stalled.contains(w.uid)) w.out.add(doc2);
          }),
        );
      }
    }
  }

  Future<bool> _inParty(Object? party, String uid) async =>
      party is String &&
      (((await store.get('parties/$party'))?['members'] as List?) ?? const []).contains(uid);
}

class _Watcher {
  _Watcher(this.path, this.uid, this.out);
  final String path;
  final String uid;
  final StreamController<Doc?> out;
  String? last = '';
}

class FakeBackend implements OnlineBackend, Wakeable {
  FakeBackend(this.server, this.uid);

  final FakeServer server;
  final String uid;

  /// `GET /health`: no sign-in, nothing read; waits for a sleeping referee.
  @override
  Future<void> wake() async {
    if (server.noPings || server.offline || server.cut.contains(uid)) throw StateError('offline');
    final each = server.lag[uid] ?? server.lagAll;
    if (each > Duration.zero) await Future<void>.delayed(each);
    await server._wake();
    server.pings.add((uid: uid, at: server.now));
    if (each > Duration.zero) await Future<void>.delayed(each);
  }

  @override
  Future<String> signIn() async => uid;

  @override
  Stream<Doc?> watch(String path) {
    late final StreamController<Doc?> out;
    out = StreamController<Doc?>(
      onListen: () => scheduleMicrotask(server.publish),
      onCancel: () => out.close(),
    );
    server._watchers.add(_Watcher(path, uid, out));
    return out.stream;
  }

  @override
  Future<Doc> call(String path, [Doc body = const {}]) async {
    if (server.oldApps.contains(uid)) body = {...body}..remove('rules');
    if (server.offline || server.cut.contains(uid)) throw StateError('offline');
    if (server.dropCalls > 0) {
      server.dropCalls--;
      throw StateError('dropped');
    }
    if (server.hung.contains(uid)) {
      await Future<void>.delayed(server.hangFor);
      throw TimeoutException('no answer');
    }
    final each = server.lag[uid] ?? server.lagAll;
    if (each > Duration.zero) await Future<void>.delayed(each);
    await server._wake();
    server.calls.add((uid: uid, path: path, at: server.now));
    if (server.refuse[uid] case final what? when path.endsWith('/$what')) {
      server.refuse.remove(uid);
      if (each > Duration.zero) await Future<void>.delayed(each);
      throw const OnlineError('Out of date: the game moved on', status: 409);
    }
    final res = await server.handler(
      shelf.Request(
        'POST',
        Uri.parse('http://referee$path'),
        headers: {'authorization': 'Bearer $uid'},
        body: jsonEncode(body),
      ),
    );
    final json = (jsonDecode(await res.readAsString()) as Map).cast<String, Object?>();
    if (server.older) json.remove('beats');
    await server.publish();
    if (server.slowAnswers[uid] case final late?) await Future<void>.delayed(late);
    if (each > Duration.zero) await Future<void>.delayed(each);
    if (server.loseAnswers > 0) {
      server.loseAnswers--;
      throw StateError('answer lost');
    }
    if (res.statusCode != 200) throw OnlineError('${json['error']}', status: res.statusCode, said: true);
    return json;
  }
}
