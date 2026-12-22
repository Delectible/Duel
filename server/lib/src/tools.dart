part of 'referee.dart';

/// A party's shared Tabletop helpers: `tools/{party}`, one entry per tool,
/// plus `n`, counting its changes.
/// - The dice tray, coin, spinner and team picker: the host's phone sends
///   its state (`{tool, state}`); only the host writes, nothing is checked:
///   it is the host's table, like a scorepad on the host's side of it.
/// - Bank!'s helper (`bank`): moves (`{tool: bank, op}`) go through the
///   engine's [BankTable.apply], which checks who may do what (the host
///   everything; a member banks their own entry while the bank they saw
///   stands, claims an entry with no phone, or gives theirs up before the
///   first roll), so every phone sees the same game. Entry `bank` is
///   {table, n}; a move's `id` makes a resend count once.
extension Tools on Referee {
  static const tools = {'dice', 'coin', 'wheel', 'teams'};

  /// [op]: `tool` and `state` (the host's), `tool: bank` and `op` (a Bank!
  /// move), or nothing to just read.
  Future<Doc> toolTable(Player p, String partyId, Doc op) => store.transaction((tx) async {
    final party = await tx.get('parties/$partyId');
    if (party == null) throw const RefereeError(404, 'No such party');
    final members = (party['members']! as List).cast<String>();
    if (!members.contains(p.uid)) throw const RefereeError(403, "You're not in this party");
    final doc = await tx.get('tools/$partyId');
    final out = <String, Object?>{...?doc, 'party': partyId, 'members': members, 'host': party['host']};
    var write = doc == null || doc['host'] != party['host'] || '${doc['members']}' != '$members';
    final tool = op['tool'];
    if (tool == 'bank') {
      final move = op['op'];
      if (move is! Map) throw const RefereeError(400, 'What happened?');
      final was = doc?['bank'] is Map ? doc!['bank']! as Map : const {};
      final table = was['table'] is Map ? BankTable.fromJson(was['table']! as Map) : BankTable();
      final m = {...move.cast<String, Object?>()};
      // A new game: only the party's members can be given an entry.
      if (m['op'] == 'new' && m['uids'] is List) {
        m['uids'] = [for (final u in m['uids']! as List) members.contains(u) ? u : null];
      }
      try {
        table.apply(TextScreen.screen(m), by: p.uid, host: party['host'] == p.uid);
      } on BankTableError catch (e) {
        throw RefereeError(409, e.message);
      }
      out['bank'] = {'table': table.toJson(), 'n': ((was['n'] as int?) ?? 0) + 1};
      write = true;
    } else if (tool != null) {
      if (tool is! String || !tools.contains(tool)) throw const RefereeError(400, 'No such tool');
      if (party['host'] != p.uid) throw const RefereeError(403, 'Only the host can do that');
      final state = op['state'];
      if (state is! Map) throw const RefereeError(400, 'What happened?');
      if (jsonEncode(state).length > 20000) throw const RefereeError(400, 'Too much to share');
      final was = doc?[tool] is Map ? doc![tool]! as Map : const {};
      out[tool] = {...TextScreen.screen(state), 'n': ((was['n'] as int?) ?? 0) + 1};
      write = true;
    }
    if (write) _put(tx, 'tools/$partyId', out);
    return out;
  });
}
