import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:duel_engine/blackjack/bj_tables.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:shelf/shelf.dart';

import 'auth.dart';
import 'browse.dart';
import 'mod_password.dart';
import 'mod_who.dart';
import 'push.dart';
import 'referee.dart';
import 'store.dart';
import 'usage.dart';

/// The moderator dashboard's side of the referee: `POST /v1/mod/<what>`
/// (wired in [api]). Every call needs a signed-in player; all but
/// `register` need them in `mods/{uid}` (checked here, cached a few
/// minutes). Answers are cached too (Firestore reads cost), and every
/// action is logged to `modlog/{id}`.
///
/// - register {password, name}  -> {mod, since, name}   (rate-limited)
/// - me                          -> {mod, since, name}
/// - overview                    -> what needs attention, the main counts,
///                                  the free tier in a line each, the last
///                                  sweep, who's online
/// - parties {hours}             -> each party, its members and live game
/// - usage                       -> each number against the free tier
///                                  (and, under `server`, what `server` says)
/// - numbers                     -> is it working: new players, how far
///                                  they get, who comes back, the games
///                                  ([Numbers.report])
/// - server                      -> this instance, every instance, errors
/// - live                        -> who's online and what they're doing
///                                  (older apps; the overview has it)
/// - players {q, after}          -> 50 players a page (newest seen first)
/// - player {uid}                -> one player, their wallet, where they are
/// - tables {hours, lean}        -> the shared tables (and, unless lean, the
///                                  parties and live games, for older apps)
/// - player {uid}                -> … and what's held against them, what
///                                  moderators did and noted, reports
/// - reports                     -> the open reports, a group per player
/// - log {after} | {about}       -> the log, 50 a page, or one player's
/// - search {q}                  -> players (name, friend code, uid) and
///                                  parties (code, id)
/// - names {test}                -> what a name would show as, and why
/// - admin {after, lean}         -> the log (unless lean), the moderators,
///                                  the notice, blocked words, who's held
/// - action {kind, …, reason}    -> does it, logs it
///
/// Documents: `mods/{uid}` {since, name}; `modlog/{id}` {at, by, byName,
/// kind, target, about, aboutName, detail, reason} (`about`: the player
/// it was done to; a `note` is a moderator's note on them). Neither is
/// readable from the app, nor are `reports/` and `config/moderation`
/// (see [Reports], [Sanctions]).
class ModDesk {
  ModDesk({
    required this.referee,
    required this.browser,
    ServerStats? stats,
    this.usage,
    String? passwordHash,
    DateTime Function()? clock,
    AttemptLimiter? limiter,
    this.autoSweep = true,
  }) : stats = stats ?? ServerStats(clock: clock),
       _hash = PasswordHash.parse(passwordHash ?? modPasswordHash),
       _clock = clock ?? DateTime.now,
       limiter = limiter ?? AttemptLimiter(clock: clock) {
    // Deleting a player's data finds the reports they sent through it.
    referee.lister ??= browser;
  }

  /// From the environment: `MOD_PASSWORD_HASH` overrides the built-in hash.
  factory ModDesk.fromEnv({
    required Referee referee,
    required Browser browser,
    required ServerStats stats,
    UsageSource? usage,
  }) => ModDesk(
    referee: referee,
    browser: browser,
    stats: stats,
    usage: usage,
    passwordHash: Platform.environment['MOD_PASSWORD_HASH'],
  );

  final Referee referee;
  final Browser browser;

  /// Whether [maybeSweep] does anything (tests that move the clock by
  /// hours turn it off).
  final bool autoSweep;
  final ServerStats stats;
  final UsageSource? usage;
  final PasswordHash _hash;
  final AttemptLimiter limiter;
  final DateTime Function() _clock;

  Store get store => referee.store;
  int get _now => _clock().millisecondsSinceEpoch;

  /// Someone's phone counts as online if it was in the foreground this
  /// recently.
  static const onlineWindow = Duration(minutes: 2);

  /// A live game with no move for this long is flagged as stuck.
  static const stuckAfter = Duration(minutes: 10);

  /// A shared table whose clock ran out this long ago is flagged as stuck.
  static const tableStuckAfter = Duration(minutes: 2);

  static const modCache = Duration(minutes: 3);

  // --- Who's a moderator -------------------------------------------------------

  final _mods = <String, ({Doc? doc, int at})>{};

  Future<Doc?> _mod(String uid) async {
    final c = _mods[uid];
    if (c != null && _now - c.at < modCache.inMilliseconds) return c.doc;
    final doc = await store.get('mods/$uid');
    if (_mods.length > 200) _mods.clear();
    _mods[uid] = (doc: doc, at: _now);
    return doc;
  }

  // --- Answers, cached -------------------------------------------------------------

  final _cache = <String, ({Doc value, int at})>{};

  Future<Doc> _cached(String key, Duration life, Future<Doc> Function() make) async {
    final c = _cache[key];
    if (c != null && _now - c.at < life.inMilliseconds) {
      return {...c.value, 'cached': true, 'age': _now - c.at};
    }
    final before = _reads;
    final value = {...await make(), 'reads': _reads - before, 'at': _now};
    if (_cache.length > 200) _cache.clear();
    _cache[key] = (value: value, at: _now);
    return {...value, 'cached': false, 'age': 0};
  }

  int get _reads => stats.days.values.fold(0, (s, d) => s + d.reads);

  // --- HTTP ---------------------------------------------------------------------------

  Future<Response> handle(Request req, String what, TokenVerifier verifier) async {
    final auth = req.headers['authorization'] ?? '';
    final uid = await verifier.uid(auth.startsWith('Bearer ') ? auth.substring(7) : '');
    if (uid == null) return _json(401, {'error': 'Sign in first'});
    Doc body;
    try {
      final text = await req.readAsString();
      body = text.isEmpty ? {} : (jsonDecode(text) as Map).cast<String, Object?>();
    } on Object {
      return _json(400, {'error': 'Body must be JSON'});
    }
    try {
      if (what == 'register') return _json(200, await register(uid, body));
      final me = await _mod(uid);
      if (me == null) return _json(403, {'error': 'Moderators only'});
      final answer = switch (what) {
        'me' => Future.value({'mod': true, 'uid': uid, ...me}),
        'overview' => overviewTab(),
        'parties' => partiesTab(hours: _int(body['hours']) ?? 6),
        'usage' => usageTab().then((u) async => {...u, 'server': await serverTab()}),
        'server' => serverTab(),
        'numbers' => numbersTab(),
        'live' => liveTab(),
        'players' => playersTab(
          q: _str(body['q']),
          after: body['after'],
          who: Who.named(body['who']),
          platform: Players.platforms.contains(body['platform']) ? '${body['platform']}' : null,
        ),
        'player' => playerDetail(_need(body, 'uid')),
        'tables' => tablesTab(hours: _int(body['hours']) ?? 6, lean: body['lean'] == true),
        'reports' => reportsTab(),
        'log' => logTab(after: body['after'], about: _str(body['about'])),
        'search' => search(_need(body, 'q')),
        'names' => referee.modNameCheck(_need(body, 'test')),
        'admin' => adminTab(after: body['after'], lean: body['lean'] == true),
        'action' => action(uid, me, body),
        _ => throw const RefereeError(404, 'No such moderator call'),
      };
      return _json(200, await answer);
    } on RefereeError catch (e) {
      return _json(e.status, {'error': e.message});
    }
  }

  static Response _json(int status, Object? body) => Response(
    status,
    body: jsonEncode(body, toEncodable: encodeTime),
    headers: {'content-type': 'application/json'},
  );

  static String? _str(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
  static int? _int(Object? v) => v is int ? v : (v is num ? v.round() : null);
  static String _need(Doc body, String key) => _str(body[key]) ?? (throw RefereeError(400, 'Send {$key}'));

  // --- Becoming a moderator ------------------------------------------------------

  /// Checks [body]'s password; right, and [uid] is a moderator for good.
  Future<Doc> register(String uid, Doc body) async {
    final already = await _mod(uid);
    if (already != null) return {'mod': true, 'uid': uid, ...already};
    final password = body['password'];
    if (password is! String || password.isEmpty || password.length > 200) {
      throw const RefereeError(400, 'Send {password}');
    }
    final wait = limiter.begin(uid);
    if (wait != null) {
      throw RefereeError(429, 'Too many tries. Wait ${max(1, wait.inSeconds)} s and try again.');
    }
    var ok = false;
    try {
      ok = await _hash.check(password);
    } finally {
      limiter.done(uid, ok: ok);
    }
    if (!ok) throw const RefereeError(403, "That's not the password");
    final mod = {'since': _now, 'name': Referee.cleanName(_str(body['name']) ?? 'Moderator')};
    await store.transaction((tx) async => tx.set('mods/$uid', mod));
    _mods[uid] = (doc: mod, at: _now);
    await _log(uid, mod, 'register', target: uid, detail: 'became a moderator');
    return {'mod': true, 'uid': uid, ...mod};
  }

  // --- Usage ---------------------------------------------------------------------

  Doc? _fleet;
  String? _fleetNote;

  Future<Doc> usageTab() => _cached('usage', const Duration(minutes: 5), () async {
    final now = _clock();
    final since = _clock().difference(stats.startedAt);
    final ago = since.inHours >= 1 ? '${since.inHours} h' : '${since.inMinutes} min';
    var note =
        "Cloud Monitoring isn't set up here, so these are this server's own counts from the last $ago "
        '(one instance only): estimates.';
    final source = usage;
    if (source != null) {
      try {
        final use = await source.fetch(now);
        _fleet = use.fleet;
        _fleetNote = null;
        return usageReport(
          now: now,
          use: use,
          exact: true,
          note: 'From Google Cloud Monitoring (a few minutes behind).',
        );
      } on Object catch (e) {
        _fleet = null;
        _fleetNote = "$e";
        note =
            "Couldn't read Cloud Monitoring ($e). These are this server's own counts from the last $ago "
            '(one instance only): estimates.';
      }
    }
    return usageReport(now: now, use: stats.estimate(), exact: false, note: note);
  });

  // --- Is it working? --------------------------------------------------------------

  /// The Launch tab ([Numbers.report]): one read (and one write, if this
  /// instance had counts waiting).
  Future<Doc> numbersTab() => _cached('numbers', const Duration(minutes: 1), () async {
    await referee.saveNumbers(force: true);
    return Numbers.report(await store.get(Numbers.path), _clock());
  });

  // --- Server -----------------------------------------------------------------------

  Future<Doc> serverTab() async {
    // Every instance's numbers come with the usage (Monitoring, cached).
    await usageTab();
    return {
      'at': _now,
      'instance': stats.toJson(),
      'fleet': _fleet,
      'fleetNote': _fleetNote ?? (usage == null ? 'Cloud Monitoring is off here: only this instance' : null),
      'errors': [...stats.errors],
      'reads': 0,
    };
  }

  // --- Players ---------------------------------------------------------------------

  /// A player for the lists (from the identity part's `players/{uid}`;
  /// every field optional).
  static Doc _player(Found f) {
    final d = f.doc;
    final friends = d['friends'];
    return {
      'uid': f.id,
      'name': d['name'] is String ? d['name'] : 'Player',
      'face': d['face'] is Map ? d['face'] : (d['avatar'] is Map ? d['avatar'] : null),
      'platform': d['platform'],
      'version': d['version'],
      'seen': d['seen'] is int ? d['seen'] : null,
      'away': d['away'] == true,
      'doing': d['doing'] is Map ? d['doing'] : null,
      'created': d['created'] is int ? d['created'] : null,
      'friendCode': d['friendCode'],
      'friends': friends is List ? friends.length : (d['friendCount'] is int ? d['friendCount'] : null),
      'push': Outbox.tokens(d).isNotEmpty,
      if (d['human'] is int) 'human': d['human'],
    };
  }

  // --- Overview ---------------------------------------------------------------------

  /// The first tab: what needs attention in a line, the main counts, the
  /// free tier in a line per resource, the last sweep, and who's online.
  /// Reads: one per person online and per live game (each list at most
  /// 100 / 50), a few counts (one read per 1,000), the shared tables (one
  /// each) and the last sweep; the lists are shared with the other tabs'
  /// caches, and usage comes from its own (Cloud Monitoring, no reads).
  Future<Doc> overviewTab() => _cached('overview', const Duration(seconds: 30), () async {
    final now = _now;
    final live = await liveTab();
    final games = await _games();
    final tables = await _sharedTables();
    final usage = await usageTab();
    final notice = await referee.notice();
    final sweep = await store.get('sweeps/last');
    await referee.modConfig();
    final held = referee.heldNow;
    final suspended = held.values.where((h) => h['sus'] != null).length;
    final reports = await browser.count(const DocQuery('reports', where: [('open', '==', true)]));
    final matches = (games['matches']! as List).cast<Doc>();
    final online = (live['online']! as List).cast<Doc>();
    final stuckGames = matches.where((m) => m['stuck'] == true).length;
    final stuckTables = [
      for (final kind in const ['cash', 'bj']) ...(tables[kind]! as List).cast<Doc>(),
    ].where((t) => t['stuck'] == true).length;
    final errors = stats.errors.where((e) => now - ((e['at'] as int?) ?? 0) < _hour).length;
    // Wallet reports cut to the bounds ([WalletCaps]) in the last day.
    final walletFlags = await browser.count(DocQuery('wallets', where: [('flagAt', '>=', now - 24 * _hour)]));

    // Each free limit: today's (or this month's) share so far, and where
    // it's heading. The main ones always; the rest once they matter.
    final free = <Doc>[];
    for (final m in ((usage['metrics'] as List?) ?? const []).cast<Doc>()) {
      final used = m['used'], limit = m['limit'];
      if (used is! num || limit is! num || limit <= 0) continue;
      final ahead = m['projected'] is num ? m['projected']! as num : used;
      final line = {
        'id': m['id'],
        'label': m['label'],
        'period': m['period'],
        'used': used,
        'limit': limit,
        'unit': m['unit'],
        'share': used / limit,
        'heading': ahead / limit,
        'exact': m['exact'] == true,
      };
      if (const {'reads', 'writes', 'stored', 'requests'}.contains(m['id']) || ahead / limit >= 0.4) {
        free.add(line);
      }
    }

    // Each with the tab that deals with it (newer apps open it on a tap).
    final attention = <Doc>[
      if (notice?['paused'] == true)
        {'text': 'New games paused: ${'${notice?['message'] ?? ''}'.trim()}', 'level': 'red', 'tab': 'admin'},
      if (stuckGames > 0)
        {'text': '$stuckGames stuck ${stuckGames == 1 ? 'game' : 'games'}', 'level': 'red', 'tab': 'parties'},
      if (stuckTables > 0)
        {
          'text': '$stuckTables stuck ${stuckTables == 1 ? 'table' : 'tables'}',
          'level': 'red',
          'tab': 'tables',
        },
      if (reports > 0)
        {'text': '$reports open ${reports == 1 ? 'report' : 'reports'}', 'level': 'orange', 'tab': 'reports'},
      for (final f in free)
        if ((f['heading']! as num) >= 1)
          {'text': 'Over the free tier on ${'${f['label']}'.toLowerCase()}', 'level': 'red', 'tab': 'usage'}
        else if ((f['heading']! as num) >= 0.8)
          {'text': '${f['label']} near the free limit', 'level': 'orange', 'tab': 'usage'},
      if (walletFlags > 0)
        {
          'text': '$walletFlags wallet ${walletFlags == 1 ? 'report' : 'reports'} over the limits today',
          'level': 'orange',
          'tab': 'people',
        },
      if (errors > 0)
        {
          'text': '$errors server ${errors == 1 ? 'error' : 'errors'} in the last hour',
          'level': 'orange',
          'tab': 'usage',
        },
    ];

    final lastSweep = sweep?['at'];
    return {
      'attention': attention,
      'notice': notice == null || notice['paused'] == true ? null : notice['message'],
      'noticeUntil': notice?['until'],
      'reportsOpen': reports,
      'suspended': suspended,
      'namesReset': held.values.where((h) => h['name'] != null).length,
      'online': online.length,
      'playing': online.where((p) => const {'match', 'cash', 'bj', 'bot'}.contains(_kind(p))).length,
      'parties': await browser.count(const DocQuery('parties')),
      'liveGames': games['liveCount'],
      'stuckGames': stuckGames,
      'playedToday': await browser.count(
        DocQuery('matches', where: [('createdAt', '>=', pacificMidnight(_clock()).millisecondsSinceEpoch)]),
      ),
      'total': live['total'],
      'seenToday': live['seenToday'],
      'free': free,
      'freeExact': usage['exact'] == true,
      'outlook': usage['outlook'],
      'sweep': lastSweep is int ? {'at': lastSweep, 'result': sweep?['result']} : null,
      'nextSweep': lastSweep is int ? lastSweep + sweepEvery.inMilliseconds : null,
      'players': online,
      'byKind': live['byKind'],
      'byGame': live['byGame'],
      'versions': live['versions'],
      'platforms': live['platforms'],
      'seenDay': live['seenDay'],
    };
  });

  static const _hour = 3600000;

  static Object? _kind(Doc player) => (player['doing'] as Map?)?['kind'];

  Future<Doc> liveTab() => _cached('live', const Duration(seconds: 30), () async {
    final now = _now;
    final online = [
      for (final f in await browser.list(
        DocQuery(
          'players',
          // (As far back as the slowest heartbeat reaches; each is then
          // judged by its own.)
          where: [('seen', '>=', now - onlineWindow.inMilliseconds - Outbox.slackMost)],
          orderBy: 'seen',
          descending: true,
          limit: 100,
        ),
      ))
        if (f.doc['away'] != true &&
            now - ((f.doc['seen'] as int?) ?? 0) < onlineWindow.inMilliseconds + Outbox.slack(f.doc))
          _player(f),
    ];
    final byKind = <String, int>{}, byGame = <String, int>{};
    for (final p in online) {
      final doing = (p['doing'] as Map?) ?? const {};
      byKind.update('${doing['kind'] ?? 'home'}', (n) => n + 1, ifAbsent: () => 1);
      if (doing['game'] case final String g) byGame.update(g, (n) => n + 1, ifAbsent: () => 1);
    }
    final recent = await _recent();
    return {'online': online, 'byKind': byKind, 'byGame': byGame, ...recent};
  });

  /// Versions and platforms among the people seen in the last day (the
  /// 200 most recent), and how many players there are: cached longer.
  Future<Doc> _recent() => _cached('recent', const Duration(minutes: 10), () async {
    final now = _now;
    final day = await browser.list(
      DocQuery(
        'players',
        where: [('seen', '>=', now - const Duration(days: 1).inMilliseconds)],
        orderBy: 'seen',
        descending: true,
        limit: 200,
      ),
    );
    final versions = <String, int>{}, platforms = <String, int>{};
    for (final f in day) {
      versions.update('${f.doc['version'] ?? '?'}', (n) => n + 1, ifAbsent: () => 1);
      platforms.update('${f.doc['platform'] ?? '?'}', (n) => n + 1, ifAbsent: () => 1);
    }
    return {
      'versions': versions,
      'platforms': platforms,
      'seenDay': day.length,
      'seenToday': await browser.count(
        DocQuery('players', where: [('seen', '>=', pacificMidnight(_clock()).millisecondsSinceEpoch)]),
      ),
      'total': await browser.count(const DocQuery('players')),
    };
  });

  /// [_player] with whether there seems to be a person behind it: `who`
  /// ([Who]) and why (`signs`). Two more reads each (see [_behind]).
  Future<Doc> _judged(Found f) async {
    final (friends, profile) = await _behind(f.id);
    return {
      ..._player(f),
      'who': Who.of(f.doc, _now, friends: friends, profile: profile).name,
      'signs': Who.signsOf(f.doc, friends: friends, profile: profile),
      'confidence': Who.confidence(f.doc, friends: friends, profile: profile),
    };
  }

  /// What [Who] goes by besides the player: have they friends, and their
  /// synced account (for what they [Played]).
  Future<(bool, Doc?)> _behind(String uid) => (_hasFriends(uid), store.get('profiles/$uid')).wait;

  /// Whether [uid] did anything at all against bots ([Played.something]):
  /// then nothing forgets them unasked. No synced account: whether they
  /// have more pips than opening Duel gives.
  Future<bool> _didSomething(String uid, Doc? profile) async {
    if (profile != null) return Played.of(profile).something;
    final balance = (await store.get('wallets/$uid'))?['balance'];
    return balance is int && balance > 150;
  }

  Future<bool> _hasFriends(String uid) async =>
      ((await store.get('friends/$uid'))?['list'] as Map?)?.isNotEmpty ?? false;

  /// A filtered list looks through at most this many players a page (Next
  /// goes on from there).
  static const filterLook = 300;

  /// The players, last seen first, 50 a page; [q] searches instead. [who]
  /// and [platform] filter, by looking through more of them (`looked`: how
  /// many), so those answers are kept longer.
  Future<Doc> playersTab({String? q, Object? after, Who? who, String? platform}) => _cached(
    'players:$q:${jsonEncode(after)}:${who?.name}:$platform',
    Duration(minutes: q == null && (who != null || platform != null) ? 10 : 2),
    () async {
      if (q == null && (who != null || platform != null)) {
        final found = <Doc>[];
        var cursor = after is Map && after['id'] is String ? (after['seen'], after['id']! as String) : null;
        var looked = 0, more = true;
        while (more && looked < filterLook && found.length < 50) {
          final page = await browser.list(
            DocQuery('players', orderBy: 'seen', descending: true, limit: 100, after: cursor),
          );
          more = page.length == 100;
          for (final f in page) {
            looked++;
            cursor = (f.doc['seen'], f.id);
            if (platform != null && f.doc['platform'] != platform) continue;
            final p = await _judged(f);
            if (who != null && p['who'] != who.name) continue;
            found.add(p);
          }
        }
        return {
          'players': found,
          'looked': looked,
          'next': more && cursor != null ? {'seen': cursor.$1, 'id': cursor.$2} : null,
        };
      }
      if (q == null) {
        final cursor = after is Map && after['id'] is String ? (after['seen'], after['id']! as String) : null;
        final page = await browser.list(
          DocQuery('players', orderBy: 'seen', descending: true, limit: 50, after: cursor),
        );
        final last = page.length < 50 ? null : page.last;
        return {
          'players': [for (final f in page) await _judged(f)],
          'next': last == null ? null : {'seen': last.doc['seen'], 'id': last.id},
        };
      }
      // Name (as typed and Capitalised), friend code, or the start of a uid.
      final found = <String, Found>{};
      Future<void> add(DocQuery query) async {
        for (final f in await browser.list(query)) {
          found[f.id] = f;
        }
      }

      final cap = q[0].toUpperCase() + q.substring(1);
      for (final name in {q, cap}) {
        await add(
          DocQuery(
            'players',
            where: [('name', '>=', name), ('name', '<', '$name')],
            orderBy: 'name',
            limit: 50,
          ),
        );
      }
      if (RegExp(r'^[A-Za-z0-9-]{4,12}$').hasMatch(q)) {
        await add(DocQuery('players', where: [('friendCode', '==', q.toUpperCase())], limit: 5));
      }
      if (q.length >= 4 && !q.contains(' ')) {
        await add(DocQuery('players', where: [('__id__', '>=', q), ('__id__', '<', '$q')], limit: 20));
      }
      final players = [for (final f in found.values) await _judged(f)]
        ..sort((a, b) => ((b['seen'] as int?) ?? 0).compareTo((a['seen'] as int?) ?? 0));
      return {'players': players, 'next': null};
    },
  );

  Future<Doc> playerDetail(String uid) async {
    final doc = await store.get('players/$uid');
    final wallet = await store.get('wallets/$uid');
    final mod = await store.get('mods/$uid');
    final player = await _judged(Found(uid, doc ?? const {}));
    final doing = (player['doing'] as Map?) ?? const {};
    String? party, table;
    switch (doing['kind']) {
      case 'party':
        party = doing['id'] as String?;
      case 'match':
        final m = doing['id'] is String ? await store.get('matches/${doing['id']}') : null;
        party = m?['party'] as String?;
      case 'cash' || 'bj':
        if (doing['id'] is String) table = '${doing['kind']}:${doing['id']}';
    }
    await referee.modConfig();
    final against = await browser.list(DocQuery('reports', where: [('about', '==', uid)], limit: 100))
      ..sort((a, b) => _at(b.doc).compareTo(_at(a.doc)));
    return {
      'player': {...player, 'known': doc != null},
      'held': referee.heldAgainst(uid),
      'history': await _history(uid),
      'reports': {
        'total': against.length,
        'open': against.where((f) => f.doc['open'] == true).length,
        'made': await browser.count(DocQuery('reports', where: [('by', '==', uid)])),
        'latest': [for (final f in against.take(10)) _report(f)],
      },
      'balance': wallet?['balance'],
      'walletUpdated': wallet?['updatedAt'],
      'walletFlag': ?WalletCaps.flagOf(wallet),
      'mod': mod != null,
      'party': party,
      'table': table,
      'devices': [
        for (final MapEntry(key: id, value: v) in ((doc?['devices'] as Map?) ?? const {}).entries)
          if (v is Map)
            {
              'id': '$id',
              'label': v['label'],
              'platform': v['platform'],
              'version': v['version'],
              'added': v['added'],
              'seen': v['seen'],
              'push': v['fcm'] is String,
            },
      ],
      'at': _now,
    };
  }

  static int _at(Doc d) => d['at'] is int ? d['at']! as int : 0;

  /// What moderators did to [uid] and noted about them, newest first (the
  /// 30 latest). Entries from before the log kept `about` are found by
  /// their target.
  Future<List<Doc>> _history(String uid) async {
    final found = <String, Found>{
      for (final field in const ['about', 'target'])
        for (final f in await browser.list(DocQuery('modlog', where: [(field, '==', uid)], limit: 100)))
          f.id: f,
    };
    final all = found.values.toList()..sort((a, b) => _at(b.doc).compareTo(_at(a.doc)));
    return [
      for (final f in all.take(30)) {'id': f.id, ...f.doc}..remove('expireAt'),
    ];
  }

  // --- Reports -----------------------------------------------------------------------

  static Doc _report(Found f) => {'id': f.id, ...f.doc}..remove('expireAt');

  /// The open reports (up to 200), a group per reported player, the
  /// player reported last first: {uid, name (as last reported), names,
  /// count, reasons: {name, play, other}, latest, first, where, reporters,
  /// ids, held}.
  Future<Doc> reportsTab() => _cached('reports', const Duration(seconds: 30), () async {
    await referee.modConfig();
    final open = await browser.list(const DocQuery('reports', where: [('open', '==', true)], limit: 200))
      ..sort((a, b) => _at(b.doc).compareTo(_at(a.doc)));
    final groups = <String, Doc>{};
    for (final f in open) {
      final r = f.doc;
      final uid = '${r['about']}';
      final g = groups[uid] ??= {
        'uid': uid,
        'name': r['aboutName'],
        'names': <Object?>[],
        'count': 0,
        'reasons': <String, Object?>{},
        'latest': r['at'],
        'where': <Object?>[],
        'reporters': <Object?>[],
        'ids': <Object?>[],
        'held': referee.heldAgainst(uid),
      };
      g['count'] = (g['count']! as int) + 1;
      g['first'] = r['at'];
      final names = g['names']! as List;
      if (!names.contains(r['aboutName'])) names.add(r['aboutName']);
      final reasons = g['reasons']! as Map<String, Object?>;
      reasons['${r['reason']}'] = ((reasons['${r['reason']}'] as int?) ?? 0) + 1;
      final where = g['where']! as List;
      final label = (r['where'] as Map?)?['label'];
      if (label != null && !where.contains(label) && where.length < 4) where.add(label);
      (g['reporters']! as List).add({
        'uid': r['by'],
        'name': r['byName'],
        'reason': r['reason'],
        'at': r['at'],
      });
      (g['ids']! as List).add(f.id);
    }
    return {'groups': groups.values.toList(), 'open': open.length, 'full': open.length >= 200};
  });

  /// [uid]'s open reports are dealt with ([how]): their ids.
  Future<List<String>> _closeReports(String uid, String by, String how) async {
    final ids = [
      for (final f in await browser.list(DocQuery('reports', where: [('about', '==', uid)], limit: 200)))
        if (f.doc['open'] == true) f.id,
    ];
    if (ids.isNotEmpty) await referee.closeReports(ids, by: by, how: how);
    return ids;
  }

  // --- Search -------------------------------------------------------------------------

  /// Players by name, friend code or uid (see [playersTab]), and a party
  /// by its code or id.
  Future<Doc> search(String q) => _cached('search:$q', const Duration(seconds: 30), () async {
    final players = [...((await playersTab(q: q))['players']! as List).cast<Doc>()];
    if (q.length >= 20 && !q.contains(' ') && !q.contains('/') && players.every((p) => p['uid'] != q)) {
      if (await store.get('players/$q') case final doc?) players.add(_player(Found(q, doc)));
    }
    final parties = <Doc>[];
    Future<void> party(String? id) async {
      if (id == null || parties.any((p) => p['id'] == id)) return;
      if (await store.get('parties/$id') case final doc?) {
        parties.add(_party(Found(id, doc), _now, _lingerMs(6), const {}, const {}));
      }
    }

    if (RegExp(r'^[A-Za-z0-9]{6}$').hasMatch(q)) {
      await party((await store.get('codes/${q.toUpperCase()}'))?['party'] as String?);
    }
    if (RegExp(r'^[a-z0-9]{20}$').hasMatch(q)) await party(q);
    return {'q': q, 'players': players, 'parties': parties};
  });

  // --- Parties, games and tables ------------------------------------------------------

  static int? _ms(Object? v) => v is int ? v : DateTime.tryParse('${v ?? ''}')?.millisecondsSinceEpoch;

  /// When a party or game last changed: its expiry less its life.
  static int? _last(Doc d, Duration life) {
    final at = _ms(d['expireAt']);
    return at == null ? null : at - life.inMilliseconds;
  }

  /// Live games (the 50 latest) and how many there are; the overview and
  /// the parties share it.
  Future<Doc> _games() => _cached('games', const Duration(seconds: 30), () async {
    final now = _now;
    return {
      'matches': [
        for (final f in await browser.list(
          const DocQuery('matches', where: [('status', '==', 'live')], limit: 50),
        ))
          _match(f, now),
      ]..sort((a, b) => ((b['last'] as int?) ?? 0).compareTo((a['last'] as int?) ?? 0)),
      'liveCount': await browser.count(const DocQuery('matches', where: [('status', '==', 'live')])),
    };
  });

  /// The cash and blackjack tables: one read each.
  Future<Doc> _sharedTables() => _cached('shared', const Duration(seconds: 30), () async {
    final now = _now;
    return {
      'cash': [
        for (final stake in CashStake.values) _cash(stake, await store.get('cash/${stake.name}'), now),
      ],
      'bj': [for (final t in bjTables) _bj(t, await store.get('bj/${t.id}'), now)],
    };
  });

  /// The newest change a party or game may be this old and still not linger.
  static int _lingerMs(int hours) => Duration(hours: hours.clamp(1, 24 * 30)).inMilliseconds;

  /// Parties whose expiry says they're untouched for [linger].
  DocQuery _lingering(String collection, int now, int linger) => DocQuery(
    collection,
    where: [
      (
        'expireAt',
        '<',
        DateTime.fromMillisecondsSinceEpoch(now + Referee.partyLife.inMilliseconds - linger, isUtc: true),
      ),
    ],
  );

  Future<Doc> tablesTab({int hours = 6, bool lean = false}) =>
      _cached('tables:$hours:$lean', const Duration(seconds: 60), () async {
        final now = _now;
        final linger = _lingerMs(hours);
        return {
          'hours': hours,
          if (!lean) ...await _partiesAndGames(now, linger, online: const {}),
          ...await _sharedTables(),
          'here': [
            for (final f in await browser.list(const DocQuery('here', limit: 50)))
              {
                'id': f.id,
                'phones': {
                  for (final e in f.doc.entries)
                    // (`uid+` is how long they may stay quiet, not a time.)
                    if (e.value is int && !e.key.endsWith('+')) e.key: now - (e.value! as int),
                },
              },
          ],
          'decks': [
            for (final f in await browser.list(const DocQuery('deck', limit: 50))) _shared(f, now, linger),
          ],
          'boards': [
            for (final f in await browser.list(const DocQuery('boards', limit: 50))) _shared(f, now, linger),
          ],
        };
      });

  /// Every party (the 50 changed last) with its members and live game, the
  /// live games whose party isn't among them, and the counts. Who's doing
  /// what comes from the overview's list of who's online (no extra reads
  /// while that's cached).
  Future<Doc> partiesTab({int hours = 6}) => _cached('parties:$hours', const Duration(seconds: 30), () async {
    final online = {
      for (final p in (((await liveTab())['online'] as List?) ?? const [])) (p as Map)['uid']: p,
    };
    return {'hours': hours, ...await _partiesAndGames(_now, _lingerMs(hours), online: online)};
  });

  Future<Doc> _partiesAndGames(int now, int linger, {required Map<Object?, Object?> online}) async {
    final games = await _games();
    final matches = [
      for (final m in (games['matches']! as List).cast<Doc>())
        {...m, 'lingering': m['last'] is int && now - (m['last']! as int) > linger},
    ];
    final liveIn = {for (final m in matches) m['party']: m};
    final parties = [
      for (final f in await browser.list(
        const DocQuery('parties', orderBy: 'expireAt', descending: true, limit: 50),
      ))
        _party(f, now, linger, liveIn, online),
    ];
    final partyCount = await browser.count(const DocQuery('parties'));
    // Parties the ordered list can't see (no expiry to sort by): listed
    // unordered, so the count and the list agree.
    if (parties.length < 50 && partyCount > parties.length) {
      final seen = {for (final p in parties) p['id']};
      for (final f in await _unsorted()) {
        if (!seen.contains(f.id)) parties.add(_party(f, now, linger, liveIn, online));
      }
    }
    final listed = {for (final p in parties) p['id']};
    return {
      'parties': parties,
      'partyCount': partyCount,
      'lingeringParties': await browser.count(_lingering('parties', now, linger)),
      'matches': matches,
      'others': [
        for (final m in matches)
          if (!listed.contains(m['party'])) m,
      ],
      'liveCount': games['liveCount'],
      'matchCount': await browser.count(const DocQuery('matches')),
    };
  }

  static Doc _party(Found f, int now, int linger, Map<Object?, Doc> liveIn, Map<Object?, Object?> online) {
    final d = f.doc;
    Map<Object?, Object?> map(String key) => (d[key] as Map?) ?? const {};
    final names = map('names'), avatars = map('avatars'), versions = map('versions'), seen = map('seen');
    final away = ((d['away'] as List?) ?? const []).toSet();
    final members = ((d['members'] as List?) ?? const []).whereType<String>();
    final bots = ((d['bots'] as List?) ?? const []).whereType<Map<Object?, Object?>>();
    final last = _last(d, Referee.partyLife);
    final playing = d['playing'] is Map ? d['playing']! as Map : null;
    final game =
        liveIn[f.id] ??
        (playing?['match'] is String
            ? {'id': playing!['match'], 'game': playing['game'], 'party': f.id}
            : null);
    return {
      'id': f.id,
      'code': d['code'],
      'host': d['host'],
      'hostName': names[d['host']],
      'members': [
        for (final m in members)
          {
            'uid': m,
            'name': names[m] ?? 'Player',
            'face': avatars[m],
            'version': versions[m],
            'host': m == d['host'],
            'away': away.contains(m),
            'seen': seen[m],
            if (online[m] case final Map<Object?, Object?> p) ...{
              'online': true,
              'doing': p['doing'],
              'platform': p['platform'],
            },
          },
      ],
      'bots': bots.length,
      'botNames': [for (final b in bots) b['name']],
      'mode': d['mode'],
      'createdAt': d['createdAt'],
      'last': last,
      'matchId': d['matchId'],
      'live': game?['game'],
      'game': game,
      'lingering': last == null || now - last > linger,
    };
  }

  /// Every party, in no order (reads one each): the only way to find the
  /// ones with no expiry, which ordered or filtered queries skip.
  Future<List<Found>> _unsorted() => browser.list(const DocQuery('parties', limit: maxClear));

  /// Parties with no expiry to go by (an older referee's, say): Firestore's
  /// auto-delete and the expiry queries never see them, so they'd stay
  /// open for good. Two counts when there are none.
  Future<List<Found>> _unstamped() async {
    final all = await browser.count(const DocQuery('parties'));
    final stamped = await browser.count(DocQuery('parties', where: [('expireAt', '>=', DateTime.utc(2000))]));
    if (all <= stamped) return const [];
    return [
      for (final f in await _unsorted())
        if (_last(f.doc, Referee.partyLife) == null) f,
    ];
  }

  static Doc _match(Found f, int now) {
    final d = f.doc;
    final names = ((d['names'] as List?) ?? const []).map((n) => '$n').toList();
    final bots = (d['bots'] as List?) ?? const [];
    final turn = d['turn'];
    final last = _last(d, Referee.gameLife) ?? _ms(d['turnAt']);
    return {
      'id': f.id,
      'game': d['game'],
      'party': d['party'],
      'names': names,
      'people': bots.where((b) => b == null).length,
      'bots': bots.where((b) => b != null).length,
      'left': ((d['left'] as List?) ?? const []).length,
      'turn': turn is int && turn < names.length ? names[turn] : null,
      'stake': d['stake'],
      'paused': d['paused'] != null,
      'createdAt': d['createdAt'],
      'last': last,
      'stuck': last != null && now - last > stuckAfter.inMilliseconds,
    };
  }

  static Doc _cash(CashStake stake, Doc? d, int now) {
    final seats = (d?['seats'] as List?) ?? const [];
    final people = [
      for (final s in seats)
        if (s is Map && !'${s['id']}'.startsWith('bot:'))
          {
            'uid': s['id'],
            'name': s['name'],
            'stack': s['stack'],
            'away': s['away'] == true,
            'out': s['outSince'] != null,
          },
    ];
    final hand = d?['hand'] as Map?;
    final live = hand != null && hand['won'] == null;
    final deadline = d?['deadline'] as int?;
    return {
      'table': 'cash:${stake.name}',
      'name': stake.isDraw ? '${stake.label} (five-card)' : stake.label,
      'people': people,
      'bots': seats.whereType<Map<Object?, Object?>>().length - people.length,
      'hands': d?['hands'] ?? 0,
      'handLive': live,
      'deadline': deadline,
      'last': d?['turnAt'] ?? d?['endedAt'] ?? d?['at'],
      'stuck': live && deadline != null && now - deadline > tableStuckAfter.inMilliseconds,
    };
  }

  static Doc _bj(BjTable t, Doc? d, int now) {
    final seats = (d?['seats'] as List?) ?? const [];
    final people = [
      for (final s in seats)
        if (s is Map && s['id'] != null) {'uid': s['id'], 'name': s['name']},
    ];
    final phase = '${d?['phase'] ?? 'idle'}';
    final deadline = d?['deadline'] as int?;
    final busy = const {'betting', 'insurance', 'playing'}.contains(phase);
    return {
      'table': 'bj:${t.id}',
      'name': t.name,
      'people': people,
      'bots': seats.whereType<Map<Object?, Object?>>().length - people.length,
      'phase': phase,
      'round': d?['no'] ?? 0,
      'deadline': deadline,
      'last': d?['turnAt'] ?? d?['endedAt'],
      'stuck': busy && deadline != null && now - deadline > tableStuckAfter.inMilliseconds,
    };
  }

  static Doc _shared(Found f, int now, int linger) {
    final last = _last(f.doc, Referee.partyLife);
    return {
      'id': f.id,
      'members': ((f.doc['members'] as List?) ?? const []).length,
      'last': last,
      'lingering': last != null && now - last > linger,
    };
  }

  // --- The log, moderators, the notice ----------------------------------------------------

  /// [lean]: without the log (newer apps have it on its own tab).
  Future<Doc> adminTab({Object? after, bool lean = false}) =>
      _cached('admin:$lean:${jsonEncode(after)}', const Duration(seconds: 30), () async {
        final mods = await browser.list(const DocQuery('mods', orderBy: 'since', limit: 100));
        final config = await referee.modConfig(fresh: true);
        return {
          if (!lean) ...await logTab(after: after),
          'mods': [
            for (final f in mods) {'uid': f.id, ...f.doc},
          ],
          'notice': await referee.notice(fresh: true),
          'features': {...await referee.features(fresh: true), ...await referee.featuresForApps()},
          // Errors apps and the referee ran into, the newest thirty (1.13).
          'oops': [
            for (final f in await browser.list(
              const DocQuery('oops', orderBy: 'last', descending: true, limit: 30),
            ))
              {'id': f.id, ...f.doc}
                ..remove('expireAt')
                ..remove('recent'),
          ],
          'words': config['words'] ?? const <Object?>[],
          'allow': config['allow'] ?? const <Object?>[],
          'held': [
            for (final MapEntry(key: uid, value: h) in referee.heldNow.entries) {'uid': uid, ...h},
          ],
        };
      });

  /// The log, newest first, 50 a page; with [about], everything done to
  /// (and noted about) that player.
  Future<Doc> logTab({Object? after, String? about}) =>
      _cached('log:$about:${jsonEncode(after)}', const Duration(seconds: 30), () async {
        if (about != null) return {'log': await _history(about), 'next': null, 'about': about};
        final cursor = after is Map && after['id'] is String ? (after['at'], after['id']! as String) : null;
        final log = await browser.list(
          DocQuery('modlog', orderBy: 'at', descending: true, limit: 50, after: cursor),
        );
        return {
          'log': [
            for (final f in log) {'id': f.id, ...f.doc}..remove('expireAt'),
          ],
          'next': log.length < 50 ? null : {'at': log.last.doc['at'], 'id': log.last.id},
        };
      });

  /// How long the moderators' log keeps an entry.
  static const logLife = Duration(days: 90);

  Future<void> _log(
    String uid,
    Doc me,
    String kind, {
    String? target,
    Object? detail,
    String? reason,
    String? about,
    String? aboutName,
  }) async {
    final at = _now;
    final id = '${at.toString().padLeft(14, '0')}-${Random().nextInt(1 << 30).toRadixString(36)}';
    await store.transaction(
      (tx) async => tx.set('modlog/$id', {
        'at': at,
        'by': uid,
        'byName': me['name'] ?? 'Moderator',
        'kind': kind,
        'target': ?target,
        'about': ?about,
        'aboutName': ?aboutName,
        'detail': ?detail,
        'reason': ?reason,
        // Firestore's TTL deletes it then (online.yml).
        'expireAt': DateTime.fromMillisecondsSinceEpoch(at, isUtc: true).add(logLife),
      }),
    );
  }

  // --- Actions -------------------------------------------------------------------------

  /// The most a single wallet change may move.
  static const maxAdjust = 1000000;

  /// Clearing lingering games and parties stops after this many of each.
  static const maxClear = 200;

  /// Suspensions on offer, in hours (0: until lifted).
  static const suspendHours = {1, 24, 24 * 7, 0};

  /// Name resets on offer, in days (0: until lifted).
  static const resetDays = {1, 7, 30, 0};

  Future<Doc> action(String uid, Doc me, Doc body) async {
    final kind = _need(body, 'kind');
    final reason = _str(body['reason']);
    final by = '${me['name'] ?? 'Moderator'}';
    String who() => _need(body, 'uid');
    // The player it's done to, for the log and their history.
    String? about;
    final (String target, Doc result) = switch (kind) {
      'endParty' => (_need(body, 'party'), await referee.modEndParty(_need(body, 'party'))),
      'endMatch' => (_need(body, 'match'), await referee.modEndMatch(_need(body, 'match'))),
      'standUp' => (
        '${_need(body, 'table')} ${about = who()}',
        await referee.modStandUp(_need(body, 'table'), who()),
      ),
      'resetTable' => (_need(body, 'table'), await referee.modResetTable(_need(body, 'table'))),
      'kick' => (
        '${_need(body, 'party')} ${about = who()}',
        await referee.modKick(_need(body, 'party'), who()),
      ),
      'clearLingering' => (
        'older than ${_int(body['hours']) ?? 6} h',
        await _clear(_int(body['hours']) ?? 6),
      ),
      'forgetUnnamed' => ('unnamed players', await _forgetUnnamed()),
      'forgetPlayer' => (about = who(), await _forgetPlayer(who())),
      'forgetBots' => ('likely bots', await _forgetBots(_words(body['uids'], most: maxClear))),
      'revokeMod' => (about = who(), await _revoke(who())),
      'notice' => (
        'notice',
        {
          'notice': await referee.setNotice(
            message: _str(body['message']) ?? '',
            paused: body['paused'] == true,
            by: by,
            minutes: _int(body['minutes']),
          ),
        },
      ),
      'features' => (
        'features',
        {
          'features': await referee.setFeatures(
            sharedTables: body['sharedTables'] is bool ? body['sharedTables']! as bool : null,
            minVersion: body['minVersion'] is String ? (body['minVersion']! as String).trim() : null,
            latestVersion: body['latestVersion'] is String ? (body['latestVersion']! as String).trim() : null,
            by: by,
          ),
        },
      ),
      'wallet' => (about = who(), await _wallet(body, reason)),
      'suspend' => (about = who(), await _suspend(uid, by, body, reason)),
      'unsuspend' => (about = who(), await referee.modUnsuspend(who())),
      'resetName' => (about = who(), await _resetName(uid, by, body, reason)),
      'unlockName' => (about = who(), await referee.modUnlockName(who())),
      'note' => (about = who(), await _note(body)),
      'dismissReports' => (
        about = who(),
        {'uid': who(), 'ids': await _closeReports(who(), uid, 'dismissed')},
      ),
      'reopenReports' => (
        about = who(),
        {
          'uid': who(),
          'reopened': await referee.closeReports(
            ((body['ids'] as List?) ?? const []).whereType<String>().take(200),
            by: uid,
            how: 'reopened',
            open: true,
          ),
        },
      ),
      'words' => (
        'blocked words',
        await referee.modWords(
          block: _words(body['block']),
          unblock: _words(body['unblock']),
          allow: _words(body['allow']),
          unallow: _words(body['unallow']),
        ),
      ),
      _ => throw RefereeError(400, 'No such action: $kind'),
    };
    _cache.clear();
    final name = about == null ? null : result['name'] ?? (await store.get('players/$about'))?['name'];
    await _log(
      uid,
      me,
      kind,
      target: target,
      detail: kind == 'words' ? body : result,
      reason: reason,
      about: about,
      aboutName: name is String ? name : null,
    );
    return {'ok': true, 'kind': kind, ...result};
  }

  static List<String> _words(Object? v, {int most = 50}) => [
    ...((v as List?) ?? const []).whereType<String>().take(most),
  ];

  Future<void> _notMod(String uid) async {
    if (await _mod(uid) != null) throw const RefereeError(409, 'Revoke them as a moderator first');
  }

  Future<Doc> _suspend(String by, String byName, Doc body, String? reason) async {
    final uid = _need(body, 'uid');
    final hours = _int(body['hours']) ?? 24;
    if (!suspendHours.contains(hours)) {
      throw const RefereeError(400, 'For 1 h, 1 day, 7 days, or until lifted');
    }
    if (reason == null) throw const RefereeError(400, 'Say why (it goes in the log)');
    await _notMod(uid);
    final r = await referee.modSuspend(uid, hours: hours, by: by, byName: byName, reason: reason);
    return {...r, 'reports': await _closeReports(uid, by, 'suspend')};
  }

  Future<Doc> _resetName(String by, String byName, Doc body, String? reason) async {
    final uid = _need(body, 'uid');
    final days = _int(body['days']) ?? 7;
    if (!resetDays.contains(days)) throw const RefereeError(400, 'For 1, 7 or 30 days, or until lifted');
    await _notMod(uid);
    final r = await referee.modResetName(
      uid,
      days: days,
      by: by,
      byName: byName,
      block: body['block'] == true,
      reason: reason,
    );
    return {...r, 'reports': await _closeReports(uid, by, 'resetName')};
  }

  /// A moderator's note on a player: kept in the log (so for 90 days),
  /// shown in their history.
  Future<Doc> _note(Doc body) async {
    final text = _need(body, 'text');
    if (text.length > 280) throw const RefereeError(400, 'Notes are up to 280 characters');
    return {'uid': _need(body, 'uid'), 'text': text};
  }

  Future<Doc> _wallet(Doc body, String? reason) {
    final delta = _int(body['delta']) ?? 0;
    if (delta == 0 || delta.abs() > maxAdjust) {
      throw const RefereeError(400, 'Change it by 1 to 1,000,000 (minus to take)');
    }
    if (reason == null) throw const RefereeError(400, 'Say why (it goes in the log)');
    return referee.modWallet(_need(body, 'uid'), delta);
  }

  Future<Doc> _revoke(String uid) async {
    final mod = await store.get('mods/$uid');
    if (mod == null) throw const RefereeError(404, "They're not a moderator");
    await store.transaction((tx) async => tx.delete('mods/$uid'));
    _mods.remove(uid);
    return {'uid': uid, 'name': mod['name']};
  }

  /// Players who never chose a name (shown as "Player": Play's pre-launch
  /// robots, installs left on the welcome screen) are forgotten: their
  /// player, friend code, wallet and profile. Anyone seen in the last
  /// [unnamedQuiet], in a game or at a table, with friends or with a
  /// game behind them is kept.
  Future<Doc> _forgetUnnamed() async {
    final now = _now;
    final found = await browser.list(
      const DocQuery('players', where: [('name', '==', 'Player')], limit: maxClear),
    );
    var forgotten = 0, kept = 0;
    for (final f in found) {
      final p = f.doc;
      final seen = p['seen'];
      final doing = (p['doing'] as Map?)?['kind'];
      final busy = seen is int && now - seen < unnamedQuiet.inMilliseconds;
      final friends = ((await store.get('friends/${f.id}'))?['list'] as Map?)?.isNotEmpty ?? false;
      if (busy ||
          friends ||
          Backups.linksOf(p).isNotEmpty ||
          await _didSomething(f.id, await store.get('profiles/${f.id}')) ||
          const {'party', 'match', 'cash', 'bj'}.contains(doing)) {
        kept++;
        continue;
      }
      await _forget(f.id, p);
      forgotten++;
    }
    return {'forgotten': forgotten, 'kept': kept};
  }

  /// Forgets those of [uids] who still look like a bot ([Who.bot]:
  /// looked at again now) and are nowhere at the moment.
  Future<Doc> _forgetBots(List<String> uids) async {
    var forgotten = 0, kept = 0;
    for (final uid in uids) {
      final p = await store.get('players/$uid');
      if (p == null) continue;
      final (friends, profile) = await _behind(uid);
      final seen = p['seen'];
      if (Who.of(p, _now, friends: friends, profile: profile) != Who.bot ||
          (seen is int && _now - seen < unnamedQuiet.inMilliseconds) ||
          await store.get('mods/$uid') != null ||
          await _somewhere(uid, p)) {
        kept++;
        continue;
      }
      await _forget(uid, p);
      forgotten++;
    }
    return {'forgotten': forgotten, 'kept': kept};
  }

  /// Whether [uid] is still in the party or at the table their player
  /// says. (A phone that vanished never says it left: the party ends or
  /// the table stands them up, and the note can stay behind.)
  Future<bool> _somewhere(String uid, Doc p) async {
    if (p['party'] case final String id) {
      if (((await store.get('parties/$id'))?['members'] as List?)?.contains(uid) ?? false) return true;
    }
    if (p['at'] case {'kind': final String kind, 'id': final String id}) {
      final seats = ((await store.get('$kind/$id'))?['seats'] as List?) ?? const [];
      if (seats.any((s) => s is Map && s['id'] == uid)) return true;
    }
    return false;
  }

  /// A visit this short, then nothing for [visitorGone], is a one-off:
  /// Play's pre-launch robots (a new one each build, typing a name), or
  /// someone who tried Duel once and left.
  static const oneVisit = Duration(hours: 1);
  static const visitorGone = Duration(days: 7);

  /// Forgets one-visit players (see [oneVisit]) with no friends, party,
  /// seat or moderator role, who never finished a game or came back. Each player is read once, a week after they
  /// were last seen: `sweeps/visitors` keeps how far it has got.
  Future<int> _oneVisitors() async {
    final now = _now;
    // (`v` 2, from 1.16: everyone looked at once more, as the first rule kept
    // whoever had vanished from a party or table for good.)
    final at = await store.get('sweeps/visitors');
    final upTo = at?['v'] == 2 ? (at!['upTo'] as int?) ?? 0 : 0;
    final until = now - visitorGone.inMilliseconds;
    if (upTo >= until) return 0;
    final page = await browser.list(
      DocQuery(
        'players',
        where: [('seen', '>=', upTo), ('seen', '<', until)],
        orderBy: 'seen',
        limit: maxClear,
      ),
    );
    var forgotten = 0;
    for (final f in page) {
      final p = f.doc;
      final seen = p['seen'];
      final devices = ((p['devices'] as Map?) ?? const {}).values.whereType<Map<Object?, Object?>>();
      final added = [
        if (p['created'] is int) p['created']! as int,
        for (final d in devices)
          if (d['added'] is int) d['added']! as int,
      ];
      if (seen is! int || added.isEmpty) continue;
      final first = added.reduce((a, b) => a < b ? a : b);
      if (seen - first >= oneVisit.inMilliseconds) continue;
      if (p['mod'] == true || await _somewhere(f.id, p)) continue;
      // Backed up: they mean to come back.
      if (Backups.linksOf(p).isNotEmpty) continue;
      if (await store.get('mods/${f.id}') != null) continue;
      final (friends, profile) = await _behind(f.id);
      if (Who.of(p, now, friends: friends, profile: profile) != Who.bot) continue;
      // More than a visit, whatever the number says.
      if (await _didSomething(f.id, profile)) continue;
      if (p['human'] case final int human when human >= 60) continue;
      await _forget(f.id, p);
      forgotten++;
    }
    final next = page.length < maxClear ? until : (page.last.doc['seen']! as int);
    await store.transaction((tx) async => tx.set('sweeps/visitors', {'upTo': next, 'v': 2}));
    return forgotten;
  }

  /// A player gone for good: their player, friend code, wallet, profile
  /// and friends list (and they leave their friends' lists).
  Future<void> _forget(String uid, Doc p) async {
    final friends = await store.get('friends/$uid');
    final others = ((friends?['list'] as Map?) ?? const {}).keys.map((k) => '$k').toList();
    await store.transaction((tx) async {
      final theirs = {for (final o in others) o: await tx.get('friends/$o')};
      await Backups.dropLinks(tx, uid, Backups.linksOf(p).values);
      tx.delete('players/$uid');
      tx.delete('wallets/$uid');
      tx.delete('profiles/$uid');
      tx.delete('friends/$uid');
      if (p['friendCode'] case final String code) tx.delete('friendCodes/$code');
      for (final MapEntry(key: o, value: d) in theirs.entries) {
        final list = d?['list'];
        if (list is Map && list.containsKey(uid)) {
          tx.set('friends/$o', {
            ...d!,
            'list': {...list}..remove(uid),
          });
        }
      }
    });
  }

  /// Removes one player for good (a robot with a name, a test player).
  /// Refused for a moderator, or someone in a party, game or at a table.
  Future<Doc> _forgetPlayer(String uid) async {
    final p = await store.get('players/$uid');
    if (p == null) throw const RefereeError(404, 'No such player');
    if (await store.get('mods/$uid') != null) {
      throw const RefereeError(409, 'Revoke them as a moderator first');
    }
    final doing = (p['doing'] as Map?)?['kind'];
    final seen = p['seen'];
    if (const {'party', 'match', 'cash', 'bj'}.contains(doing) &&
        seen is int &&
        _now - seen < unnamedQuiet.inMilliseconds) {
      throw const RefereeError(409, "They're in a party, game or at a table right now");
    }
    await _forget(uid, p);
    return {'uid': uid, 'name': p['name']};
  }

  /// Unnamed players seen this recently are left alone.
  static const unnamedQuiet = Duration(minutes: 30);

  /// Ends live games and closes parties untouched for [hours] (stakes
  /// back as when a host ends a game).
  Future<Doc> _clear(int hours) async {
    final now = _now;
    final linger = Duration(hours: hours.clamp(1, 24 * 30)).inMilliseconds;
    var games = 0, parties = 0;
    // Which parties linger is read first: ending their games below touches
    // them (the party's now-playing line), which would make them look fresh.
    final old = await browser.list(
      DocQuery(
        'parties',
        where: [
          (
            'expireAt',
            '<',
            DateTime.fromMillisecondsSinceEpoch(now + Referee.partyLife.inMilliseconds - linger, isUtc: true),
          ),
        ],
        orderBy: 'expireAt',
        limit: maxClear,
      ),
    );
    final unstamped = await _unstamped();
    (Object?, String)? after;
    for (var seen = 0; seen < maxClear * 5 && games < maxClear;) {
      final page = await browser.list(
        DocQuery('matches', where: const [('status', '==', 'live')], after: after),
      );
      if (page.isEmpty) break;
      seen += page.length;
      for (final f in page) {
        final last = _last(f.doc, Referee.gameLife);
        if (last != null && now - last > linger && games < maxClear) {
          await referee.modEndMatch(f.id);
          games++;
        }
      }
      if (page.length < 50) break;
      after = (null, page.last.id);
    }
    var kept = 0;
    for (final f in [...old, ...unstamped]) {
      if (await _inUse(f.id, linger)) {
        kept++;
        continue;
      }
      try {
        await referee.modEndParty(f.id);
        parties++;
      } on RefereeError {
        // Gone meanwhile.
      }
    }
    // Scoreboards, chip banks and shared decks whose party has gone.
    var tools = 0;
    for (final kind in const ['boards', 'deck', 'chips']) {
      final stale = await browser.list(
        DocQuery(
          kind,
          where: [
            (
              'expireAt',
              '<',
              DateTime.fromMillisecondsSinceEpoch(
                now + Referee.partyLife.inMilliseconds - linger,
                isUtc: true,
              ),
            ),
          ],
          orderBy: 'expireAt',
          limit: maxClear,
        ),
      );
      for (final f in stale) {
        if (await store.get('parties/${f.id}') != null) continue;
        await referee.forgetPartyTools(f.id, f.doc);
        tools++;
      }
    }
    return {'games': games, 'parties': parties, 'kept': kept, 'tools': tools};
  }

  /// Cards left at cash tables by people no longer sitting there.
  Future<int> _staleHands() async {
    var n = 0;
    for (final stake in CashStake.values) {
      final hands = await browser.list(DocQuery('cash/${stake.name}/hands', limit: maxClear));
      if (hands.isEmpty) continue;
      n += await referee.forgetCashHands(stake, [for (final f in hands) f.id]);
    }
    return n;
  }

  /// A party someone is still using: its game had a move within [linger],
  /// or a member is looking at it (or its game) right now.
  Future<bool> _inUse(String id, int linger) async {
    final party = await store.get('parties/$id');
    if (party == null) return false;
    // A helper on the table (chips, scores, cards, the home Blackjack
    // table): those never touch the party itself.
    final helpers = await Future.wait([
      for (final path in ['chips/$id', 'boards/$id', 'deck/$id', 'tools/$id', 'bj/${homeTableId(id)}'])
        store.get(path),
    ]);
    for (final (i, h) in helpers.indexed) {
      final last = h == null ? null : _last(h, i == 4 ? Referee.gameLife : Referee.partyLife);
      if (last != null && _now - last <= linger) return true;
    }
    final matchId = party['matchId'];
    // Its game and its members, asked for together: one wait for a party
    // of eight, where it was nine in a row.
    final uids = ((party['members'] as List?) ?? const []).whereType<String>().toList();
    final (match, players) = await (
      matchId is String ? store.get('matches/$matchId') : Future<Doc?>.value(),
      Future.wait([for (final uid in uids) store.get('players/$uid')]),
    ).wait;
    if (match != null) {
      final last = _last(match, Referee.gameLife);
      if (match['status'] == 'live' && last != null && _now - last <= linger) return true;
    }
    for (final p in players) {
      final seen = p?['seen'];
      final doing = (p?['doing'] as Map?) ?? const {};
      final here = doing['id'] == id || (matchId is String && doing['id'] == matchId);
      if (here &&
          p?['away'] != true &&
          seen is int &&
          _now - seen < lookingFor.inMilliseconds + Outbox.slack(p)) {
        return true;
      }
    }
    return false;
  }

  /// A member seen this recently, on the party's screen or in its game,
  /// keeps it open.
  static const lookingFor = Duration(minutes: 10);

  // --- The regular sweep ---------------------------------------------------------

  /// How idle a party or game may sit before the sweep closes it.
  static const idleFor = Duration(hours: 1);

  /// The sweep runs at most this often (across all instances).
  static const sweepEvery = Duration(hours: 1);

  /// When this instance next tries a sweep (no Firestore read before then).
  int _nextSweep = 0;

  /// Sweeps if this instance hasn't tried within [sweepEvery]: called on
  /// traffic that already happens (a phone's background hello, the
  /// moderator's desk), so there's no scheduler to pay for. Never throws.
  Future<void> maybeSweep() async {
    if (!autoSweep || _now < _nextSweep) return;
    _nextSweep = _now + sweepEvery.inMilliseconds;
    try {
      await sweep();
    } on Object catch (e) {
      stderr.writeln('Sweep failed: $e');
    }
  }

  /// `POST /v1/sweep` or [maybeSweep] (anyone may call it; it runs at most
  /// every [sweepEvery] across instances): ends games and closes parties
  /// idle for [idleFor], forgets their scoreboards and decks, catches up
  /// the shared tables with people at them (those gone too long are stood
  /// up, chips back: `tables`), and cards left at cash tables by people
  /// who've gone.
  Future<Doc> sweep() async {
    final now = _now;
    final go = await store.transaction((tx) async {
      final last = (await tx.get('sweeps/last'))?['at'];
      if (last is int && now - last < sweepEvery.inMilliseconds - 60000) return false;
      tx.set('sweeps/last', {'at': now});
      return true;
    });
    if (!go) return {'swept': false};
    final result = {
      ...await _clear(idleFor.inHours),
      'tables': await referee.tidyCashTables() + await referee.tidyBjTables(),
      'hands': await _staleHands(),
      'visitors': await _oneVisitors(),
    };
    // What it did, for the overview (the claim above stays as it was).
    await store.transaction((tx) async => tx.set('sweeps/last', {'at': now, 'result': result}));
    _cache.clear();
    if (result.entries.any((e) => e.key != 'kept' && e.value != 0)) {
      await _log(
        'sweep',
        const {'name': 'Sweep'},
        'sweep',
        target: 'idle ${idleFor.inHours} h',
        detail: result,
      );
    }
    return {'swept': true, ...result};
  }
}
