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
/// never retries because of it).
extension Oopses on Referee {
  static const life = Duration(days: 14);
  static const perUidHour = 6;
  static const perInstanceHour = 240;
  static const maxError = 300, maxStack = 4000, maxLog = 20, maxLine = 240, maxKeys = 24;

  static final _sent = Expando<Map<String, List<int>>>('oops');

  /// Under the limits for [who] (and counted)?
  bool _oopsRoom(String who) {
    final sent = _sent[this] ??= {};
    final since = _now - Duration.millisecondsPerHour;
    sent.removeWhere((_, at) => (at..removeWhere((t) => t < since)).isEmpty);
    final all = sent.values.fold<int>(0, (n, at) => n + at.length);
    final mine = sent[who] ??= [];
    if (mine.length >= perUidHour || all >= perInstanceHour) return false;
    mine.add(_now);
    return true;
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
    );
    return {'ok': true};
  }

  /// The referee's own unexpected error at [where] (a route): never
  /// throws, and the same limits keep a broken route from writing forever.
  Future<void> oopsServer(Object e, StackTrace st, String where) async {
    try {
      if (!_oopsRoom('server')) return;
      await _oopsSave(
        source: 'server',
        error: _cut('$e', maxError),
        stack: _cut('$st', maxStack),
        version: Platform.environment['K_REVISION'] ?? '',
        build: '',
        platform: 'referee',
        screen: _cut(where.replaceAll(RegExp(r'[A-Za-z0-9]{16,}'), '…'), 40),
        log: const [],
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
  }) {
    final path = 'oops/${hashOf(error, stack)}';
    Map<String, Object?> counted(Object? old, String key) {
      final m = {...((old as Map?) ?? const {}).cast<String, Object?>()};
      if (key.isEmpty || (!m.containsKey(key) && m.length >= maxKeys)) return m;
      m[key] = ((m[key] as int?) ?? 0) + 1;
      return m;
    }

    return store.transaction((tx) async {
      final old = await tx.get(path);
      tx.set(path, {
        'source': source,
        'error': error,
        'stack': stack,
        'first': old?['first'] ?? _now,
        'last': _now,
        'count': ((old?['count'] as int?) ?? 0) + 1,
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
