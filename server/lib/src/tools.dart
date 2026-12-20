part of 'referee.dart';

/// A party's shared Tabletop helpers (dice tray, coin flip, spinner, team
/// picker, Bank!'s helper): `tools/{party}`, one entry per tool (its state
/// as the host's phone sent it, plus `n`, counting changes). Only the host
/// writes; every member watches, so the host rolls or scores and everyone
/// sees it. Nothing is secret and the referee doesn't check the state: it
/// is the host's table, like a scorepad on the host's side of the table.
extension Tools on Referee {
  static const tools = {'dice', 'coin', 'wheel', 'teams', 'bank'};

  /// [op]: `tool` and `state` (the host's), or nothing to just read.
  Future<Doc> toolTable(Player p, String partyId, Doc op) => store.transaction((tx) async {
    final party = await tx.get('parties/$partyId');
    if (party == null) throw const RefereeError(404, 'No such party');
    final members = (party['members']! as List).cast<String>();
    if (!members.contains(p.uid)) throw const RefereeError(403, "You're not in this party");
    final doc = await tx.get('tools/$partyId');
    final out = <String, Object?>{...?doc, 'party': partyId, 'members': members, 'host': party['host']};
    var write = doc == null || doc['host'] != party['host'] || '${doc['members']}' != '$members';
    final tool = op['tool'];
    if (tool != null) {
      if (tool is! String || !tools.contains(tool)) throw const RefereeError(400, 'No such tool');
      if (party['host'] != p.uid) throw const RefereeError(403, 'Only the host can do that');
      final state = op['state'];
      if (state is! Map) throw const RefereeError(400, 'What happened?');
      if (jsonEncode(state).length > 20000) throw const RefereeError(400, 'Too much to share');
      final was = doc?[tool] is Map ? doc![tool]! as Map : const {};
      out[tool] = {...state.cast<String, Object?>(), 'n': ((was['n'] as int?) ?? 0) + 1};
      write = true;
    }
    if (write) _put(tx, 'tools/$partyId', out);
    return out;
  });
}
