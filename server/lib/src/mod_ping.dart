part of 'referee.dart';

/// A new report tells the moderators (1.13): a notification to each
/// moderator's devices through the ordinary pipeline ([Outbox]), saying
/// where, never who. At most one every [every] from this instance, so a
/// burst of reports is one buzz; the desk's Reports tab has the rest.
///
/// Cost: the moderators' list is read once every [every] at most (one
/// query, a document each), and a ping is the usual inbox write a
/// moderator. Nothing when no report comes in.
extension ModPing on Referee {
  /// The switch.
  static bool on = true;

  static const every = Duration(minutes: 10);
  static const most = 20;

  static final _state = Expando<({List<String> mods, int read, int pinged})>('mod ping');

  /// The moderators (read at most once every [every]; none if they can't be).
  Future<List<String>> _mods() async {
    final lister = this.lister;
    if (lister == null) return const [];
    var s = _state[this] ?? (mods: const <String>[], read: 0, pinged: 0);
    if (s.read == 0 || _now - s.read >= every.inMilliseconds) {
      try {
        final found = await lister.list(const DocQuery('mods', orderBy: 'since', limit: most));
        s = (mods: [for (final m in found) m.id], read: _now, pinged: s.pinged);
      } on Object {
        return const [];
      }
      _state[this] = s;
    }
    return s.mods;
  }

  /// Who to tell about a report by [from] (not themselves), or nobody if
  /// they were told a moment ago. Call before the report's transaction.
  Future<List<String>> _modsToPing(String from) async {
    if (!on) return const [];
    final pinged = _state[this]?.pinged ?? 0;
    if (pinged != 0 && _now - pinged < every.inMilliseconds) return const [];
    return [
      for (final m in await _mods())
        if (m != from) m,
    ];
  }

  /// Inside the report's transaction, once it's a new report.
  void _pingMods(Tx tx, List<String> mods, String where) {
    if (mods.isEmpty) return;
    final s = _state[this]!;
    _state[this] = (mods: s.mods, read: s.read, pinged: _now);
    for (final uid in mods) {
      Outbox.queue(
        tx,
        Push(
          uid: uid,
          title: 'New report',
          body: 'A player was reported ($where). The moderator desk has it.',
          data: const {'kind': 'report'},
          tag: 'report',
        ),
      );
    }
  }
}

/// One error is spreading (1.14): once the same error (`oops/{hash}`) has
/// come in more than [passes] times within [window], every moderator's
/// devices get one notification: at most one per error every [again], and
/// [mostADay] a day over all errors, whichever instance hears them. (An
/// app sends the referee at most six reports an hour, so it takes several
/// devices, or the referee's own errors.)
///
/// Cost: nothing until an error passes the mark (its document's own write
/// carries the times, `recent`); then one read more a report, and for the
/// notification itself the moderators' list, one write here and an inbox
/// write a moderator. `sweeps/oops` {at: [...]} keeps when the last ones
/// went out.
extension ErrorPing on Referee {
  /// The switch.
  static bool on = true;

  static const passes = 20;
  static const window = Duration(hours: 1);
  static const again = Duration(hours: 6);
  static const mostADay = 3;
  static const path = 'sweeps/oops';

  /// The times in [recent] still inside [window], the newest that matter.
  List<int> _lately(Iterable<int> recent) {
    final since = _now - window.inMilliseconds;
    final kept = recent.where((t) => t > since).toList()..sort();
    return kept.skip(max(0, kept.length - passes - 1)).toList();
  }

  /// Inside a report's transaction, before it writes: tells the moderators
  /// about [error] if it's time to (true: it did). [recent]: when it came
  /// in ([_lately]); [last]: when they were last told of this one.
  Future<bool> _tellTrouble(
    Tx tx, {
    required String hash,
    required String error,
    required List<int> recent,
    required Object? last,
  }) async {
    if (!on || recent.length <= passes) return false;
    if (last is int && _now - last < again.inMilliseconds) return false;
    final told = [
      for (final t in ((await tx.get(path))?['at'] as List?) ?? const [])
        if (t is int && _now - t < Duration.millisecondsPerDay) t,
    ];
    if (told.length >= mostADay) return false;
    final mods = await _mods();
    if (mods.isEmpty) return false;
    tx.set(path, {
      'at': [...told, _now],
    });
    final line = error.split('\n').first;
    for (final uid in mods) {
      Outbox.queue(
        tx,
        Push(
          uid: uid,
          title: 'An error is spreading',
          body:
              'More than $passes times in the last hour: '
              '${line.length > 90 ? '${line.substring(0, 90)}…' : line} (moderator desk, Admin > Errors)',
          data: const {'kind': 'oops'},
          tag: 'oops-$hash',
        ),
      );
    }
    return true;
  }
}
