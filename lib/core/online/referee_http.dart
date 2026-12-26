import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'link_stats.dart';
import 'party.dart';
import 'referee_client.dart';

/// HTTPS calls to the referee, apart from Firebase so the wire can be
/// tested with a fake client.
///
/// A call that fails **on the way** (the connection dropped, a socket the
/// phone had kept open went stale when it changed network, Cloud Run's
/// 502 / 503 / 504 while an instance starts) is sent again at once, twice
/// at most, when asking twice can't do anything twice ([repeatable]).
/// That turns the most common hiccup (the first call after the phone
/// changed from Wi-Fi to mobile data) into a call that just takes a
/// moment longer, instead of "Couldn't reach the server". Anything else
/// (creating a party, sitting down, buying in) is sent once, as ever: its
/// caller decides.
class RefereeHttp {
  RefereeHttp(
    this.base, {
    http.Client? client,
    this.timeout = const Duration(seconds: 20),
    this.patience = const Duration(seconds: 8),
    Future<void> Function(Duration)? pause,
    Random? random,
    LinkStats? stats,
  }) : _http = client ?? refereeClient(),
       _pause = pause ?? Future<void>.delayed,
       _random = random ?? Random(),
       stats = stats ?? LinkStats.instance;

  /// The referee's address (FirebaseConfig.referee).
  final String base;

  /// How long one try may take.
  final Duration timeout;

  /// A [repeatable] call still unanswered after this long is asked a
  /// second time **alongside** the first (which isn't given up: slow isn't
  /// dropped), and whichever answers first is the answer. A request can
  /// sit on a connection that died without a word (the phone changed
  /// network a moment ago): the second goes out on a fresh one, so a move
  /// waits these seconds, not the full [timeout] and then its resend.
  final Duration patience;

  final http.Client _http;
  final Future<void> Function(Duration) _pause;
  final Random _random;
  final LinkStats stats;

  /// Second and third tries, at most.
  static const retries = 2;

  /// Only a try that failed quickly is worth another: past this (since the
  /// first try began) the caller hears of it instead.
  static const quick = Duration(seconds: 5);

  /// The pause before the second try; the third waits three times that.
  /// Each is stretched or shrunk by up to half at random, so phones that
  /// lost the same server don't all come back in the same instant.
  static const firstPause = Duration(milliseconds: 200);

  /// Whether sending [path] twice does nothing twice:
  /// - asking (the match, the lobbies, friends, devices, the profile);
  /// - saying you're here (hello, the party check, a table's tick);
  /// - what the referee guards itself: moves carry the version they were
  ///   made at (a second one is turned down as out of date, and the phone
  ///   fetches the table: it shows the move, played once), the wallet
  ///   report carries an id (applied once);
  /// - asking for the same thing again: a timeout claim, taking your seat
  ///   back, stepping away from it.
  static bool repeatable(String path) => _repeatable.any((p) => p.hasMatch(path));

  static final _repeatable = [
    for (final p in [
      r'/v1/matches/[^/]+/(get|move|timeout|rejoin|away)',
      r'/v1/parties/[^/]+/check',
      r'/v1/cash',
      r'/v1/cash/[^/]+/(tick|move)',
      r'/v1/bj',
      r'/v1/bj/[^/]+/(tick|move)',
      r'/v1/(hello|wallet|gift|gift/take|friends|devices|profile/get)',
    ])
      RegExp('^$p\$'),
  ];

  /// Wakes the referee and opens the connection the next call will use:
  /// `GET /health`, which needs no sign-in and reads nothing (so it can go
  /// out before Firebase has even started). Cloud Run starts an instance
  /// for it if none is up; the call that follows finds it awake, on a
  /// connection whose TLS handshake is already done. Throws if it didn't
  /// get through ([limit]: a cold start can take a while).
  Future<void> ping({Duration limit = const Duration(seconds: 20)}) async {
    stats.pings++;
    final res = await _http.get(Uri.parse('$base/health')).timeout(limit);
    if (res.statusCode != 200) throw StateError('The referee answered ${res.statusCode}');
  }

  /// [send]'s answer within [timeout]; past [patience] with none, a second
  /// [send] runs beside the first and the first answer of the two counts.
  /// A failure counts only once neither can answer any more.
  Future<http.Response> _patiently(Future<http.Response> Function() send) {
    final out = Completer<http.Response>();
    var open = 1;
    void follow(Future<http.Response> f) {
      f.then(
        (r) {
          if (!out.isCompleted) out.complete(r);
        },
        onError: (Object e, StackTrace s) {
          if (--open == 0 && !out.isCompleted) out.completeError(e, s);
        },
      );
    }

    follow(send());
    final second = Timer(patience, () {
      if (out.isCompleted) return;
      // (Counted even if the first has failed meanwhile and is on its way
      // to the caller: then this one is never sent.)
      if (open == 0) return;
      open++;
      stats.retried++;
      follow(send());
    });
    return out.future.timeout(timeout).whenComplete(second.cancel);
  }

  /// POSTs [body] to [path] as whoever [token] says; the referee's answer,
  /// or an [OnlineError] with its words and status. A failure on the way
  /// (after the tries above) is thrown as it came.
  Future<Doc> post(String path, Doc body, {required String token}) async {
    final again = repeatable(path) ? retries : 0;
    final started = Stopwatch()..start();
    stats.calls++;
    for (var attempt = 0; ; attempt++) {
      http.Response? res;
      Object? failure;
      StackTrace? trace;
      try {
        Future<http.Response> send() => _http.post(
          Uri.parse('$base$path'),
          headers: {'authorization': 'Bearer $token', 'content-type': 'application/json'},
          body: jsonEncode(body),
        );
        res = again > 0 && patience < timeout ? await _patiently(send) : await send().timeout(timeout);
      } on TimeoutException {
        // Slow isn't dropped: twenty seconds is long enough to have waited.
        stats.failed++;
        rethrow;
      } on Object catch (e, s) {
        failure = e;
        trace = s;
      }
      final starting = res != null && const {502, 503, 504}.contains(res.statusCode);
      if ((failure != null || starting) && attempt < again && started.elapsed < quick) {
        stats.retried++;
        final wait = firstPause * (attempt == 0 ? 1 : 3) * (0.5 + _random.nextDouble());
        await _pause(wait);
        continue;
      }
      if (failure != null) {
        stats.failed++;
        Error.throwWithStackTrace(failure, trace!);
      }
      final answer = res!;
      Object? json;
      try {
        json = jsonDecode(answer.body);
      } on FormatException {
        json = null;
      }
      if (answer.statusCode != 200 || json is! Map) {
        // The referee's "no" is an answer; a gateway's page isn't.
        if (starting || json is! Map) stats.failed++;
        final error = json is Map ? json['error'] : null;
        throw OnlineError(
          error is String ? error : 'The server had a problem (${answer.statusCode}). Try again.',
          status: answer.statusCode,
        );
      }
      stats.took(started.elapsed);
      return json.cast<String, Object?>();
    }
  }
}
