import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;

import 'package:duel_engine/poker/poker_hand.dart' show PokerVariant;
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'auth.dart';
import 'rate_limit.dart';
import 'cors.dart';
import 'mod_desk.dart';
import 'referee.dart';
import 'social_api.dart';
import 'store.dart';

/// The referee over HTTP. Every call but /health needs a Firebase ID
/// token (`Authorization: Bearer …`); bodies and answers are JSON.
///
/// - POST /v1/parties                {name, avatar, version} -> party
/// - POST /v1/parties/join           {code, name, avatar, version} -> party
/// - POST /v1/parties/peek           {code} -> {host, face, size, full, game?} (before joining)
/// - POST /v1/parties/<id>/bots      {bots: [{name, look, difficulty}]} -> party
/// - POST /v1/parties/<id>/leave                             -> {}
/// - POST /v1/parties/<id>/check     {name, avatar, version, screen} -> party (404: it ended)
/// - POST /v1/parties/<id>/helper    {kind, panel} (host; kind null: close) | {ask: kind} -> party
/// - POST /v1/parties/<id>/start     {game, stake}           -> match
/// - POST /v1/parties/<id>/mode      {mode} (host)           -> party
/// - POST /v1/parties/<id>/end       (host: for everyone)    -> {}
/// - POST /v1/matches/<id>/move      {version, move}         -> match
/// - POST /v1/matches/<id>/timeout                           -> match
/// - POST /v1/matches/<id>/forfeit                           -> match
/// - POST /v1/matches/<id>/rematch   {start} (host: now)     -> match
/// - POST /v1/matches/<id>/get                               -> {match, mine}
/// - POST /v1/matches/<id>/away      {idle, device}          -> match (a bot keeps your seat)
/// - POST /v1/wallet                 {carry, id, delta}      -> wallet
/// - POST /v1/cash                 {game}                    -> {tables, mine}
/// - POST /v1/cash/<stake>/sit       {buyIn, seat, name, avatar, rules} -> table
/// - POST /v1/cash/<stake>/move      {version, move, rules}  -> table
/// - POST /v1/cash/<stake>/tick      {here, deal, away, device, rules, cards} -> table
///   (`cards`: + `mine`, the caller's own cards, for a phone whose listener is deaf)
///   (`rules`: the app's `cashRules`; too old for a table's: 426 update)
/// - POST /v1/cash/<stake>/leave                             -> table
/// - POST /v1/cash/<stake>/topup     {pips}                  -> table
/// - POST /v1/cash/<stake>/sitout    {out}                   -> table
/// - POST /v1/cash/<stake>/say       {line}                  -> table
/// - POST /v1/cash/<stake>/show      {no}                    -> table
/// - POST /v1/boards/<party>       {op...} (none: just read) -> board
/// - POST /v1/deck/<party>         {op...} (none: just read) -> table + mine
/// - POST /v1/chips/<party>        {op...} (none: just read) -> chip table
/// - POST /v1/tools/<party>        {tool, state} (host; none: just read) -> shared helpers
/// - POST /v1/bj                    {party}                 -> {tables, mine, elsewhere, home}
/// - POST /v1/bj/<table>/sit         {seat, name, avatar, home} -> table
/// - POST /v1/bj/<table>/bet         {amount}                -> table
/// - POST /v1/bj/<table>/insure      {yes}                   -> table
/// - POST /v1/bj/<table>/move        {version, move}         -> table
/// - POST /v1/bj/<table>/tick        {here, away, device}    -> table
/// - POST /v1/bj/<table>/leave                               -> table
/// - POST /v1/bj/<table>/refill  (home tables)               -> table
/// - POST /v1/report                {uid, reason, where: {kind, id}} -> {ok} (see [Reports])
/// - POST /v1/block {uid, on}                                -> {blocked: [{uid, name, at}]} (see [Blocks])
/// - POST /v1/oops {error, stack, version, build, platform, screen, log} -> {ok} (see [Oopses])
/// - POST /v1/me/delete                                      -> {deleted} (see [Deletion])
/// - POST /v1/mod/<what>                                     -> see [ModDesk]
/// - POST /v1/sweep (signed in; also runs on its own hourly)  -> see [ModDesk.sweep]
///
/// Who you are, friends and invites: see [socialRoutes].
///
/// Errors: {error: "…"} with 400 (bad move), 401 (sign in), 403, 404, 409.
Handler api(Referee referee, TokenVerifier verifier, {ModDesk? mod, RateLimit? rate}) {
  final limit = rate ?? RateLimit();
  final r = Router()..get('/health', (Request _) => Response.ok('ok'));
  if (mod != null) {
    r.post('/v1/mod/<what>', (Request q, String what) => mod.handle(q, what, verifier));
    // Idle parties and games close: harmless to call, it runs at most
    // hourly whoever asks (it also runs by itself, see [_sweeps]).
    // (Signed in, since 1.13: nobody outside the app has a reason to ask.)
    r.post('/v1/sweep', (Request q) async {
      final auth = q.headers['authorization'] ?? '';
      if (await verifier.uid(auth.startsWith('Bearer ') ? auth.substring(7) : '') == null) {
        return _json(401, {'error': 'Sign in first'});
      }
      try {
        return _json(200, await mod.sweep());
      } on Object catch (e) {
        return _json(500, {'error': '$e'});
      }
    });
  }

  Future<Response> call(Request req, Future<Object?> Function(Player p, Doc body) body) async {
    final auth = req.headers['authorization'] ?? '';
    final token = auth.startsWith('Bearer ') ? auth.substring(7) : '';
    final uid = await verifier.uid(token);
    if (uid == null) return _json(401, {'error': 'Sign in first'});
    // Far faster than play needs: turned down calmly ([RateLimit]).
    if (!limit.allow(uid)) return _json(429, {'error': 'One moment: that was a lot at once', 'slow': true});
    Doc json;
    try {
      final text = await req.readAsString();
      json = text.isEmpty ? {} : (jsonDecode(text) as Map).cast<String, Object?>();
    } on Object {
      return _json(400, {'error': 'Body must be JSON'});
    }
    final avatar = json['avatar'];
    final player = Player(
      uid: uid,
      name: json['name'] is String ? json['name']! as String : 'Player',
      avatar: avatar is Map ? avatar.cast<String, Object?>() : const {},
      version: json['version'] is String ? (json['version']! as String) : '',
      screen: json['screen'] is String ? (json['screen']! as String) : '',
    );
    try {
      // Suspended, or a name a moderator reset: see [Sanctions.screened].
      return _json(200, await body(await referee.screened(player, json, req.url.path), json) ?? {});
    } on RefereeError catch (e) {
      return _json(e.status, {...?e.extra, 'error': e.message});
    }
  }

  r
    ..post(
      '/v1/parties',
      (Request q) => call(q, (p, b) => referee.createParty(p, mode: '${b['mode'] ?? 'host'}')),
    )
    ..post('/v1/parties/join', (Request q) => call(q, (p, b) => referee.joinParty(p, '${b['code'] ?? ''}')))
    ..post('/v1/parties/peek', (Request q) => call(q, (p, b) => referee.peekParty(p, '${b['code'] ?? ''}')))
    ..post(
      '/v1/parties/<id>/bots',
      (Request q, String id) => call(q, (p, b) {
        final bots = b['bots'];
        if (bots is! List) throw const RefereeError(400, 'Send {bots: [...]}');
        return referee.setBots(p, id, bots);
      }),
    )
    ..post('/v1/parties/<id>/leave', (Request q, String id) => call(q, (p, _) => referee.leaveParty(p, id)))
    ..post('/v1/parties/<id>/check', (Request q, String id) => call(q, (p, _) => referee.checkParty(p, id)))
    ..post(
      '/v1/parties/<id>/helper',
      (Request q, String id) => call(q, (p, b) => referee.partyHelper(p, id, b)),
    )
    ..post(
      '/v1/parties/<id>/mode',
      (Request q, String id) => call(q, (p, b) => referee.setMode(p, id, '${b['mode'] ?? ''}')),
    )
    ..post('/v1/parties/<id>/end', (Request q, String id) => call(q, (p, _) => referee.endParty(p, id)))
    ..post(
      '/v1/parties/<id>/start',
      (Request q, String id) => call(
        q,
        (p, b) => referee.startMatch(
          p,
          id,
          '${b['game'] ?? ''}',
          stake: b['stake'] is int ? b['stake']! as int : 0,
          options: b['options'] is Map ? (b['options']! as Map).cast<String, Object?>() : const {},
        ),
      ),
    )
    ..post(
      '/v1/parties/<id>/vote',
      (Request q, String id) => call(
        q,
        (p, b) => referee.vote(
          p,
          id,
          '${b['game'] ?? ''}',
          stake: b['stake'] is int ? b['stake']! as int : 0,
          options: b['options'] is Map ? (b['options']! as Map).cast<String, Object?>() : const {},
        ),
      ),
    )
    ..post(
      '/v1/matches/<id>/move',
      (Request q, String id) => call(q, (p, b) async {
        final version = b['version'];
        final move = b['move'];
        if (version is! int || move is! Map) throw const RefereeError(400, 'Send {version, move}');
        return Referee.answer(
          p,
          await referee.move(
            p,
            id,
            version,
            move.cast<String, Object?>(),
            once: _once(b),
            late: b['late'] == true,
          ),
        );
      }),
    )
    ..post(
      '/v1/matches/<id>/timeout',
      (Request q, String id) => call(q, (p, _) => referee.claimTimeout(p, id)),
    )
    ..post('/v1/matches/<id>/forfeit', (Request q, String id) => call(q, (p, _) => referee.forfeit(p, id)))
    ..post(
      '/v1/matches/<id>/rematch',
      (Request q, String id) => call(q, (p, b) => referee.rematch(p, id, start: b['start'] == true)),
    )
    ..post('/v1/matches/<id>/rejoin', (Request q, String id) => call(q, (p, _) => referee.rejoin(p, id)))
    ..post('/v1/matches/<id>/end', (Request q, String id) => call(q, (p, _) => referee.endMatch(p, id)))
    ..post('/v1/matches/<id>/get', (Request q, String id) => call(q, (p, _) => referee.getMatch(p, id)))
    ..post(
      '/v1/matches/<id>/away',
      (Request q, String id) => call(
        q,
        (p, b) => referee.standAside(
          p,
          id,
          idle: b['idle'] == true,
          device: b['device'] is String ? b['device']! as String : null,
        ),
      ),
    )
    ..post(
      '/v1/cash',
      (Request q) => call(
        q,
        (p, b) =>
            referee.cashLobbyFor(p, game: PokerVariant.values.asNameMap()[b['game']] ?? PokerVariant.holdem),
      ),
    )
    ..post(
      '/v1/cash/<stake>/sit',
      (Request q, String stake) => call(
        q,
        (p, b) => referee.cashSit(
          p,
          stake,
          b['buyIn'] is int ? b['buyIn']! as int : 0,
          seat: b['seat'] is int ? b['seat']! as int : null,
          checksIn: b['checksIn'] == true,
          rules: b['rules'] is int ? b['rules']! as int : 0,
        ),
      ),
    )
    ..post(
      '/v1/cash/<stake>/move',
      (Request q, String stake) => call(q, (p, b) {
        final version = b['version'];
        final move = b['move'];
        if (version is! int || move is! Map) throw const RefereeError(400, 'Send {version, move}');
        return referee.cashMove(
          p,
          stake,
          version,
          move.cast<String, Object?>(),
          rules: b['rules'] is int ? b['rules']! as int : 0,
          once: _once(b),
        );
      }),
    )
    ..post(
      '/v1/cash/<stake>/tick',
      (Request q, String stake) => call(
        q,
        (p, b) => referee.cashTick(
          p,
          stake,
          here: b['here'] == true,
          deal: b['deal'] != false,
          away: b['away'] == true,
          device: b['device'] is String ? b['device']! as String : null,
          rules: b['rules'] is int ? b['rules']! as int : 0,
          beat: Presence.beatOf(b['beat']),
          cards: b['cards'] == true,
        ),
      ),
    )
    ..post(
      '/v1/cash/<stake>/leave',
      (Request q, String stake) => call(q, (p, _) => referee.cashLeave(p, stake)),
    )
    ..post(
      '/v1/cash/<stake>/topup',
      (Request q, String stake) => call(
        q,
        (p, b) => referee.cashTopUp(p, stake, b['pips'] is int ? b['pips']! as int : 0, once: _once(b)),
      ),
    )
    ..post(
      '/v1/cash/<stake>/sitout',
      (Request q, String stake) => call(q, (p, b) => referee.cashSitOut(p, stake, b['out'] == true)),
    )
    ..post(
      '/v1/cash/<stake>/say',
      (Request q, String stake) =>
          call(q, (p, b) => referee.cashSay(p, stake, b['line'] is int ? b['line']! as int : -1)),
    )
    ..post(
      '/v1/cash/<stake>/show',
      (Request q, String stake) =>
          call(q, (p, b) => referee.cashShow(p, stake, b['no'] is int ? b['no']! as int : -1)),
    )
    ..post('/v1/boards/<party>', (Request q, String party) => call(q, (p, b) => referee.board(p, party, b)))
    ..post('/v1/deck/<party>', (Request q, String party) => call(q, (p, b) => referee.deckTable(p, party, b)))
    ..post(
      '/v1/tools/<party>',
      (Request q, String party) => call(q, (p, b) => referee.toolTable(p, party, b)),
    )
    ..post(
      '/v1/chips/<party>',
      (Request q, String party) => call(q, (p, b) => referee.chipTable(p, party, b)),
    )
    ..post(
      '/v1/bj',
      (Request q) => call(
        q,
        (p, b) => referee.bjLobbyFor(p, party: b['party'] is String ? b['party']! as String : null),
      ),
    )
    ..post(
      '/v1/bj/<table>/sit',
      (Request q, String table) => call(
        q,
        (p, b) => referee.bjSit(
          p,
          table,
          seat: b['seat'] is int ? b['seat']! as int : null,
          checksIn: b['checksIn'] == true,
          home: b['home'],
        ),
      ),
    )
    ..post(
      '/v1/bj/<table>/bet',
      (Request q, String table) =>
          call(q, (p, b) => referee.bjBet(p, table, b['amount'] is int ? b['amount']! as int : 0)),
    )
    ..post(
      '/v1/bj/<table>/insure',
      (Request q, String table) => call(q, (p, b) => referee.bjInsure(p, table, b['yes'] == true)),
    )
    ..post(
      '/v1/bj/<table>/move',
      (Request q, String table) => call(q, (p, b) {
        final version = b['version'];
        final move = b['move'];
        if (version is! int || move is! String) throw const RefereeError(400, 'Send {version, move}');
        return referee.bjMove(p, table, version, move, once: _once(b));
      }),
    )
    ..post(
      '/v1/bj/<table>/tick',
      (Request q, String table) => call(
        q,
        (p, b) => referee.bjTick(
          p,
          table,
          here: b['here'] == true,
          away: b['away'] == true,
          device: b['device'] is String ? b['device']! as String : null,
          beat: Presence.beatOf(b['beat']),
        ),
      ),
    )
    ..post('/v1/bj/<table>/leave', (Request q, String table) => call(q, (p, _) => referee.bjLeave(p, table)))
    ..post(
      '/v1/bj/<table>/refill',
      (Request q, String table) => call(q, (p, _) => referee.bjRefill(p, table)),
    )
    ..post(
      '/v1/wallet',
      (Request q) => call(
        q,
        (p, b) => referee.wallet(
          p,
          carry: b['carry'] is int ? b['carry']! as int : null,
          id: b['id'] is String ? b['id']! as String : null,
          delta: b['delta'] is int ? b['delta']! as int : 0,
        ),
      ),
    )
    ..post('/v1/report', (Request q) => call(q, referee.report))
    ..post(
      '/v1/block',
      (Request q) => call(q, (p, b) => referee.block(p, '${b['uid'] ?? ''}', on: b['on'] != false)),
    )
    ..post('/v1/oops', (Request q) => call(q, referee.oops))
    ..post('/v1/me/delete', (Request q) => call(q, (p, _) => referee.deleteMe(p)))
    ..post(
      '/v1/matches/<id>/decide',
      (Request q, String id) => call(q, (p, b) => referee.decide(p, id, '${b['choice'] ?? ''}')),
    );

  socialRoutes(r, referee, call);
  // CORS outermost, so even a 500 reaches the browser readable.
  final pipeline = const Pipeline()
      .addMiddleware(cors())
      .addMiddleware(_errors(referee))
      .addMiddleware(_numbers(referee));
  // Gzip innermost, so the dashboard's count of bytes sent is what went
  // out.
  return (mod == null ? pipeline : pipeline.addMiddleware(mod.stats.middleware).addMiddleware(_sweeps(mod)))
      .addMiddleware(gzipAnswers())
      .addHandler(r.call);
}

/// Gzips answers of [atLeast] bytes for callers that accept it (the app's
/// HTTP client and browsers both do, and unzip by themselves). A game
/// late on is a few kilobytes of JSON that shrinks five to ten times, and
/// every move's answer carries the whole game. Cloud Run sends on what the
/// container sends; it doesn't compress by itself.
Middleware gzipAnswers({int atLeast = 256}) =>
    (inner) => (req) async {
      final res = await inner(req);
      final accepts = (req.headers['accept-encoding'] ?? '').toLowerCase().split(',').any((e) {
        final parts = e.trim().split(';');
        return parts.first.trim() == 'gzip' && !parts.skip(1).any((q) => q.replaceAll(' ', '') == 'q=0');
      });
      final length = res.contentLength;
      if (!accepts || length == null || length < atLeast || res.headers.containsKey('content-encoding')) {
        return res;
      }
      final zipped = gzip.encode(await res.read().expand((chunk) => chunk).toList());
      return res.change(
        body: zipped,
        headers: {
          'content-encoding': 'gzip',
          'content-length': '${zipped.length}',
          'vary': 'Accept-Encoding',
        },
      );
    };

Response _json(int status, Object? body) => Response(
  status,
  body: jsonEncode(body, toEncodable: encodeTime),
  headers: {'content-type': 'application/json'},
);

/// Anything unexpected: log it, answer 500 without details.
/// (And counted with the apps' own reports, for the desk: [Oopses].)
Middleware _errors(Referee referee) =>
    (inner) => (req) async {
      try {
        return await inner(req);
      } on Object catch (e, st) {
        // Cloud Run collects stderr into Cloud Logging.
        // ignore: avoid_print
        print('ERROR ${req.method} ${req.url}: $e\n$st');
        unawaited(referee.oopsServer(e, st, '${req.method} ${req.url.path}'));
        return _json(500, {'error': 'Something went wrong'});
      }
    };

/// The daily counts are saved on the back of whichever call comes once
/// they're due (at most every five minutes an instance: [Numbers]).
/// Waited for, but not for long: Cloud Run stops the CPU once a call is
/// answered.
Middleware _numbers(Referee referee) =>
    (inner) => (req) async {
      final res = await inner(req);
      await referee.saveNumbers().timeout(const Duration(seconds: 2), onTimeout: () {});
      return res;
    };

/// The hourly sweep rides on calls that already happen and aren't waited
/// on: a phone's background hello and the moderator's desk. No scheduler,
/// nothing to pay for while nobody plays (and then there's nothing to
/// sweep either).
Middleware _sweeps(ModDesk mod) =>
    (inner) => (req) async {
      final path = req.url.path;
      if (req.method == 'POST' && path.startsWith('v1/mod/')) {
        await mod.maybeSweep();
      } else if (req.method == 'POST' && path == 'v1/hello') {
        // A big clear-out finishes after the answer rather than hold it up.
        await mod.maybeSweep().timeout(const Duration(seconds: 2), onTimeout: () {});
      }
      return inner(req);
    };

/// A move's own number, if the app gives them one (1.18.3: [Referee.move]).
int? _once(Map<String, Object?> b) => b['once'] is int ? b['once']! as int : null;
