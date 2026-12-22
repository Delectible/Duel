part of 'referee.dart';

/// A party's chip bank (Tabletop's chips on everyone's phone): one table
/// per party, `chips/{party}` (the [ChipTable] JSON in `table`, null until
/// the host sets it up; the party's `members` and `host` for reading rights;
/// a `version`). Nothing is secret. Seats follow the members: newcomers sit
/// down with the starting stack, leavers' chips stay until they're back or
/// the host takes the seat away. Every move goes through [ChipTable.apply]
/// in a transaction, so two phones moving chips at once both count; a
/// move's `id` makes a resend after a lost answer harmless.
extension Chips on Referee {
  Future<Doc> chipTable(Player p, String partyId, Doc op) => store.transaction((tx) async {
    final party = await tx.get('parties/$partyId');
    if (party == null) throw const RefereeError(404, 'No such party');
    final members = (party['members']! as List).cast<String>();
    if (!members.contains(p.uid)) throw const RefereeError(403, "You're not in this party");
    final names = {for (final e in ((party['names'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'};
    final host = party['host'] == p.uid;
    final doc = await tx.get('chips/$partyId');
    var table = doc?['table'] is Map ? ChipTable.fromJson(doc!['table']! as Map) : null;
    var changed = table != null && table.syncMembers(members, names);
    if (op['op'] != null) {
      final t = table ?? ChipTable();
      final move = {...op};
      // A new game seats the party (plus anyone named who has no phone).
      if (op['op'] == 'setup') {
        move['players'] = [
          for (final m in members) {'name': names[m] ?? 'Player', 'uid': m},
          for (final x in (op['extra'] as List?) ?? const [])
            if ('$x'.trim().isNotEmpty) {'name': '$x'.trim()},
        ];
      } else if (table == null) {
        throw const RefereeError(409, 'Set up the chips first');
      }
      try {
        t.apply(TextScreen.screen(move), by: p.uid, host: host);
      } on ChipError catch (e) {
        throw RefereeError(403, e.message);
      }
      table = t;
      changed = true;
    }
    final moved = doc != null && (doc['host'] != party['host'] || '${doc['members']}' != '$members');
    final write = table != null && (changed || moved || doc == null);
    final out = <String, Object?>{
      'party': partyId,
      'table': table?.toJson(),
      'members': members,
      'host': party['host'],
      'version': ((doc?['version'] as int?) ?? 0) + (write ? 1 : 0),
    };
    if (write) _put(tx, 'chips/$partyId', out);
    return out;
  });
}
