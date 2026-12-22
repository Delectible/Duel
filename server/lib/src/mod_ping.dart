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

  /// Who to tell about a report by [from] (not themselves), or nobody if
  /// they were told a moment ago. Call before the report's transaction.
  Future<List<String>> _modsToPing(String from) async {
    final lister = this.lister;
    if (!on || lister == null) return const [];
    var s = _state[this] ?? (mods: const <String>[], read: 0, pinged: 0);
    if (_now - s.pinged < every.inMilliseconds && s.pinged != 0) return const [];
    if (s.read == 0 || _now - s.read >= every.inMilliseconds) {
      try {
        final found = await lister.list(const DocQuery('mods', orderBy: 'since', limit: most));
        s = (mods: [for (final m in found) m.id], read: _now, pinged: s.pinged);
      } on Object {
        return const [];
      }
    }
    _state[this] = s;
    return [
      for (final m in s.mods)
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
