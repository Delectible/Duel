part of 'referee.dart';

/// The error beacon (`POST /v1/oops`, 1.13): an app that hit an error it
/// didn't expect says so, and the same error from many devices is one
/// document with a count (`oops/{hash}`), for the moderators' desk. The
/// referee's own unexpected errors land in the same place ([oopsServer]).
///
/// What's kept: the error's text and stack (trimmed), the app's version,
/// build and platform, the kind of screen, the last few lines of the
/// app's own debug log, how often and when. **No uid, name or address is
/// stored**: the uid is only this instance's memory of who has sent how
/// many this hour ([perUidHour]). Each document lasts [life] past the last
/// time it was seen (Firestore's TTL on `expireAt`).
///
/// Cost: one read and one write for a report that's taken; nothing for
/// one over the limits (answered `{ok, limited}` all the same, so an app
/// never retries because of it). The referee's own errors are all counted
/// but not each written: see [_ownDue]. One that keeps coming buzzes the
/// moderators ([ErrorPing]).
extension Oopses on Referee {
  static const life = Duration(days: 14);
  static const perUidHour = 6;
  static const perInstanceHour = 240;

  /// Writes an hour for the referee's own errors (per instance).
  static const perServerHour = 40;
  static const maxError = 300, maxStack = 4000, maxLog = 20, maxLine = 240, maxKeys = 24;

  static final _sent = Expando<Map<String, List<int>>>('oops');

  /// Under the limits for [who] (and counted)?
  bool _oopsRoom(String who, {int most = perUidHour}) {
    final sent = _sent[this] ??= {};
    final since = _now - Duration.millisecondsPerHour;
    sent.removeWhere((_, at) => (at..removeWhere((t) => t < since)).isEmpty);
    final all = sent.values.fold<int>(0, (n, at) => n + at.length);
    final mine = sent[who] ??= [];
    if (mine.length >= most || all >= perInstanceHour) return false;
    mine.add(_now);
    return true;
  }

  static final _own = Expando<Map<String, _OwnError>>('own oops');

  /// The referee's own error [hash] happened: the times to write down now
  /// (all since the last write), or none yet. Written the 1st, 2nd, 4th,
  /// 8th… time in an hour, and when it passes the mark for telling the
  /// moderators: a broken route called a thousand times is ten writes, and
  /// the count is still right.
  ({int count, List<int> times})? _ownDue(String hash) {
    final own = _own[this] ??= {};
    final hourAgo = _now - Duration.millisecondsPerHour;
    if (own.length > 100) own.removeWhere((_, e) => e.since < hourAgo);
    if (own.length > 100) own.clear();
    final e = own[hash] ??= _OwnError(_now);
    if (e.since < hourAgo) {
      e
        ..since = _now
        ..seen = 0;
    }
    e
      ..seen += 1
      ..held += 1
      ..times = _lately([...e.times, _now]);
    final due = e.seen & (e.seen - 1) == 0 || e.seen == ErrorPing.passes + 1;
    if (!due || !_oopsRoom('server', most: perServerHour)) return null;
    final now = (count: e.held, times: e.times);
    e
      ..held = 0
      ..times = const [];
    return now;
  }

  static String _cut(Object? v, int max) {
    final s = v is String ? v : '';
    return s.length <= max ? s : s.substring(0, max);
  }

  /// The same error from anywhere: its first line without numbers that
  /// change (ids, sizes, addresses) and the top of its stack without line
  /// and column numbers (they move between builds).
  static String hashOf(String error, String stack) {
    final what = error.split('\n').first.replaceAll(RegExp(r'[0-9]+'), '#');
    final frames = stack
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .take(6)
        .map((l) => l.replaceAll(RegExp(r'[:#]?[0-9]+'), '').replaceAll(RegExp(r'\s+'), ' ').trim());
    return sha1.convert(utf8.encode('$what\n${frames.join('\n')}')).toString().substring(0, 20);
  }

  /// An app's report: {error, stack, version, build, platform, screen, log}.
  Future<Doc> oops(Player p, Doc b) async {
    final error = _cut(b['error'], maxError), stack = _cut(b['stack'], maxStack);
    if (error.isEmpty) throw const RefereeError(400, 'Send {error}');
    if (!_oopsRoom(p.uid)) return {'ok': true, 'limited': true};
    final log = [
      for (final l in ((b['log'] as List?) ?? const []).whereType<String>().take(maxLog)) _cut(l, maxLine),
    ];
    await _oopsSave(
      source: 'app',
      error: error,
      stack: stack,
      version: _cut(b['version'], 20),
      build: _cut(b['build'], 12),
      platform: _cut(b['platform'], 12),
      screen: _cut(b['screen'], 12),
      log: log,
      times: [_now],
    );
    return {'ok': true};
  }

  /// The referee's own unexpected error at [where] (a route): never
  /// throws, and [_ownDue] keeps a broken route from writing forever.
  Future<void> oopsServer(Object e, StackTrace st, String where) async {
    try {
      final error = _cut('$e', maxError), stack = _cut('$st', maxStack);
      final due = _ownDue(hashOf(error, stack));
      if (due == null) return;
      await _oopsSave(
        source: 'server',
        error: error,
        stack: stack,
        version: Platform.environment['K_REVISION'] ?? '',
        build: '',
        platform: 'referee',
        screen: _cut(where.replaceAll(RegExp(r'[A-Za-z0-9]{16,}'), '…'), 40),
        log: const [],
        times: due.times,
        count: due.count,
      );
    } on Object {
      // The store is what's broken: stderr has it.
    }
  }

  Future<void> _oopsSave({
    required String source,
    required String error,
    required String stack,
    required String version,
    required String build,
    required String platform,
    required String screen,
    required List<String> log,
    required List<int> times,
    int count = 1,
  }) {
    final hash = hashOf(error, stack), path = 'oops/$hash';
    Map<String, Object?> counted(Object? old, String key) {
      final m = {...((old as Map?) ?? const {}).cast<String, Object?>()};
      if (key.isEmpty || (!m.containsKey(key) && m.length >= maxKeys)) return m;
      m[key] = ((m[key] as int?) ?? 0) + count;
      return m;
    }

    return store.transaction((tx) async {
      final old = await tx.get(path);
      final recent = _lately([...((old?['recent'] as List?) ?? const []).whereType<int>(), ...times]);
      final told = await _tellTrouble(tx, hash: hash, error: error, recent: recent, last: old?['told']);
      tx.set(path, {
        'source': source,
        'error': error,
        'stack': stack,
        'first': old?['first'] ?? _now,
        'last': _now,
        'count': ((old?['count'] as int?) ?? 0) + count,
        // When the last few came in, and when the moderators were told.
        'recent': recent,
        'told': ?(told ? _now : old?['told']),
        'versions': counted(old?['versions'], version),
        'platforms': counted(old?['platforms'], platform),
        'screens': counted(old?['screens'], screen),
        if (build.isNotEmpty) 'build': build,
        // The newest report's last lines (an older one's if this has none).
        'log': log.isNotEmpty ? log : old?['log'] ?? const <String>[],
        'expireAt': _clock().toUtc().add(life),
      });
    });
  }
}

/// One of the referee's own errors, between writes ([Oopses._ownDue]).
class _OwnError {
  _OwnError(this.since);

  /// This hour's start, and how often since.
  int since;
  var seen = 0;

  /// Not written yet: how many, and when the latest were.
  var held = 0;
  var times = const <int>[];
}
