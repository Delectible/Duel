part of 'referee.dart';

/// A party's deck of cards (Tabletop's card dealer, engine [DeckTable]):
/// `deck/{party}` is what everyone sees ([DeckTable.public]: how many
/// cards each holds, what's face up, the log), `deck/{party}/hands/{uid}`
/// each person's own cards ([DeckTable.handDoc]), and `deckSecrets/{party}`
/// the whole table (deck order, hands, undo). Seats follow the party's
/// members; the host deals and runs the table, everyone moves their own
/// cards. Every move goes through [DeckTable.apply] in a transaction, so
/// phones never disagree; a move's `id` makes a resend harmless. Hands are
/// written only when they change.
extension Decks on Referee {
  Future<Doc> deckTable(Player p, String partyId, Doc op) => store.transaction((tx) async {
    final party = await tx.get('parties/$partyId');
    if (party == null) throw const RefereeError(404, 'No such party');
    final members = (party['members']! as List).cast<String>();
    if (!members.contains(p.uid)) throw const RefereeError(403, "You're not in this party");
    final names = {for (final e in ((party['names'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'};
    final secret = await tx.get('deckSecrets/$partyId');
    final saved = secret?['table'] is Map ? DeckTable.fromJson(secret!['table']! as Map) : null;
    final table = saved ?? DeckTable(seed: _rng.nextInt(1 << 30));
    String handKey(String id) => jsonEncode(table.seat(id) == null ? null : table.handDoc(id));
    // A member back after leaving had their hand taken off their phone.
    final before = {
      for (final m in members) m: saved == null || (table.seat(m)?.gone ?? false) ? null : handKey(m),
    };
    var changed = table.syncMembers(members, names) || saved == null;
    if (op['op'] != null) {
      try {
        table.apply(TextScreen.screen(op), by: p.uid, host: party['host'] == p.uid);
      } on DeckError catch (e) {
        throw RefereeError(403, e.message);
      }
      // Undo can bring back a seat list from before someone came or went.
      table.syncMembers(members, names);
      changed = true;
    }
    final old = await tx.get('deck/$partyId');
    final moved = old == null || old['host'] != party['host'] || '${old['members']}' != '$members';
    final version = ((secret?['version'] as int?) ?? 0) + (changed || moved ? 1 : 0);
    final out = {
      ...table.public(),
      'party': partyId,
      'members': members,
      'host': party['host'],
      'version': version,
    };
    if (changed || moved) {
      _put(tx, 'deckSecrets/$partyId', {'table': table.toJson(), 'version': version});
      _put(tx, 'deck/$partyId', out);
      for (final m in members) {
        if (before[m] != handKey(m) || before[m] == null) {
          _put(tx, 'deck/$partyId/hands/$m', {...table.handDoc(m), 'version': version});
        }
      }
      // Whoever left keeps their seat (and cards) till the next deal, but
      // not their copy of the hand.
      for (final m in ((old?['members'] as List?) ?? const []).whereType<String>()) {
        if (!members.contains(m)) tx.delete('deck/$partyId/hands/$m');
      }
    }
    return {...out, 'mine': table.handDoc(p.uid)};
  });
}
