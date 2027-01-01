part of 'referee.dart';

/// A party's shared scoreboard (Tabletop's Score counter): one per party,
/// `boards/{partyId}` (the [ScoreBoard] JSON in `board`, the party's
/// `members` and `host` for reading rights, a `version`). Every change goes
/// through [ScoreBoard.apply], which checks who may do what: everyone adds
/// themselves once (or claims an entry with no phone) and changes their own
/// score (a party's board starts that way; the host can keep the score
/// alone, or let anyone change any); anyone rolls the board's dice or runs
/// its timer; the host does anything. `seat` gives everyone in the party an
/// entry (the referee says who that is); a new board's entries can only be
/// given to members. Answers carry the referee's `now` (the timer).
extension Boards on Referee {
  Future<Doc> board(Player p, String partyId, Doc op) => store.transaction((tx) async {
    final party = await tx.get('parties/$partyId');
    if (party == null) throw const RefereeError(404, 'No such party');
    final members = (party['members']! as List).cast<String>();
    if (!members.contains(p.uid)) throw const RefereeError(403, "You're not in this party");
    final doc = await tx.get('boards/$partyId');
    // Sent again because its answer got lost (1.18.3): it's in already.
    final sent = (doc?['sent'] as Map?) ?? const {};
    final once = op['once'];
    if (once is int && Referee._numbers(sent[p.uid]).contains(once)) return {...doc!, 'now': _now};
    // A party's board: everyone keeps their own score to begin with.
    final board = doc?['board'] is Map
        ? ScoreBoard.fromJson(doc!['board']! as Map)
        : ScoreBoard(selfScores: true);
    if (op['op'] != null) {
      final names = (party['names'] as Map?) ?? const {};
      final move = {...op}..remove('once');
      if (op['op'] == 'seat') {
        move['people'] = [
          for (final m in members) {'uid': m, 'name': '${names[m] ?? 'Player'}'},
        ];
      }
      if (op['op'] == 'new' && op['players'] is List) {
        final given = <String>{};
        move['players'] = [
          for (final x in op['players']! as List)
            if (x is Map)
              {...x, 'uid': members.contains(x['uid']) && given.add('${x['uid']}') ? x['uid'] : null},
        ];
      }
      try {
        board.apply(TextScreen.screen(move), by: p.uid, host: party['host'] == p.uid, now: _now);
      } on ScoreError catch (e) {
        throw RefereeError(403, e.message);
      }
    }
    final out = <String, Object?>{
      'party': partyId,
      'board': board.toJson(),
      'members': members,
      'host': party['host'],
      'sent': {
        for (final e in sent.entries)
          if (members.contains(e.key)) '${e.key}': e.value,
        if (once is int) p.uid: Referee._numbered(sent[p.uid], once),
      },
      'version': ((doc?['version'] as int?) ?? 0) + (op['op'] != null || doc == null ? 1 : 0),
    };
    if (op['op'] != null ||
        doc == null ||
        doc['host'] != party['host'] ||
        '${doc['members']}' != '$members') {
      _put(tx, 'boards/$partyId', out);
    }
    return {...out, 'now': _now};
  });
}
