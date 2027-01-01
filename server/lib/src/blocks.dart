part of 'referee.dart';

/// Blocking another player (`POST /v1/block`): the stores' rule for apps
/// where strangers meet. Kept on the blocker's own `players/{uid}` as
/// `blocked` {uid: {name, at}} (at most [maxBlocked]), so it's read with a
/// document the referee reads anyway: no call costs more because of it but
/// a join (the members' documents, once) and the block itself.
///
/// What a block does:
/// - the two stop being friends, and neither can add the other
///   ([Friends.addFriend]); with no friendship there's no invite either;
/// - neither can join a party the other is in ([Referee.joinParty]); in
///   one together already, the blocker's the one who moves: a host puts the
///   other out, anyone else leaves;
/// - the blocked player is never told: the refusals read the same as any
///   other ([hidden]), and `blocked` sits only where its owner can read it;
/// - at a shared table both may still sit (one table a stake: the lobby
///   has nowhere else to put them), and the blocker's own app shows the
///   other as "Player" with a plain face and no speech.
extension Blocks on Referee {
  static const maxBlocked = 100;

  /// What someone you can't join or add is told: nothing about why.
  static const hiddenJoin = RefereeError(403, "Couldn't join that party");
  static const hiddenAdd = RefereeError(403, "Couldn't add that player");

  /// Who [player] (a `players/` document) has blocked.
  static Map<String, Object?> of(Doc? player) => switch (player?['blocked']) {
    final Map<Object?, Object?> m => m.map((k, v) => MapEntry('$k', v)),
    _ => {},
  };

  static List<Doc> _listed(Map<String, Object?> blocked) => [
    for (final e in blocked.entries)
      {'uid': e.key, 'name': (e.value as Map?)?['name'] ?? 'Player', 'at': (e.value as Map?)?['at'] ?? 0},
  ]..sort((a, b) => (b['at']! as int).compareTo(a['at']! as int));

  /// [id], if it's a live game with a stake between just these two (the
  /// other seats are bots).
  Future<String?> _duel(Tx tx, String id, String a, String b) async {
    final m = await tx.get('matches/$id');
    if (m == null || m['status'] != 'live') return null;
    final bots = (m['bots'] as List?) ?? const [], left = ((m['left'] as List?) ?? const []).cast<int>();
    final people = {
      for (final (i, s) in (m['seats']! as List).indexed)
        if (i >= bots.length || bots[i] == null)
          if (!left.contains(i)) s,
    };
    return people.length == 2 && people.containsAll([a, b]) ? id : null;
  }

  /// Blocks ([on]) or unblocks [uid]. Answers {blocked: [{uid, name, at}]},
  /// newest first; `left`: the party you left because they're in it.
  Future<Doc> block(Player p, String uid, {bool on = true}) async {
    if (uid.isEmpty || uid.length > 128 || uid.contains('/')) throw const RefereeError(400, 'Send {uid}');
    if (uid == p.uid) throw const RefereeError(409, "You can't block yourself");
    String? shared;
    var host = false;
    String? game;
    final answer = await store.transaction((tx) async {
      final me = await tx.get('players/${p.uid}');
      if (me == null) throw const RefereeError(409, 'Say hello first');
      final them = on ? await tx.get('players/$uid') : null;
      final mine = on ? await _list(tx, p.uid) : null;
      final theirs = on ? await _list(tx, uid) : null;
      final party = on && me['party'] is String ? await tx.get('parties/${me['party']}') : null;
      final blocked = of(me);
      if (on) {
        if (!blocked.containsKey(uid) && blocked.length >= maxBlocked) {
          throw const RefereeError(409, 'Your block list holds $maxBlocked. Unblock someone first.');
        }
        blocked[uid] = {'name': Referee.cleanName('${them?['name'] ?? ''}'), 'at': _now};
        if (mine!.remove(uid) != null) tx.set('friends/${p.uid}', {'list': mine});
        if (theirs!.remove(p.uid) != null) tx.set('friends/$uid', {'list': theirs});
        if (party != null && ((party['members'] as List?) ?? const []).contains(uid)) {
          shared = party['id'] as String? ?? me['party'] as String?;
          host = party['host'] == p.uid;
          game = host && party['matchId'] is String
              ? await _duel(tx, '${party['matchId']}', p.uid, uid)
              : null;
        }
      } else if (blocked.remove(uid) == null) {
        return {'blocked': _listed(blocked)};
      }
      tx.set('players/${p.uid}', {...me, 'blocked': blocked});
      return {'blocked': _listed(blocked)};
    });
    if (shared case final id?) {
      // Two of you at a game: it's off, stakes back. Putting them out would
      // be a win for whoever blocks.
      if (game case final m?) await endMatch(p, m);
      // The host's party stays theirs; anyone else steps out of it.
      await leaveParty(host ? Player(uid: uid, name: '') : p, id);
      return {...answer, host ? 'removed' : 'left': id};
    }
    return answer;
  }

  /// [p] is about to join a party of [members]: refused, without saying
  /// why, if they've blocked a member or a member has blocked them.
  Future<void> _blockedJoin(Tx tx, String uid, Doc? player, List<String> members) async {
    if (members.isEmpty) return;
    final mine = of(player);
    if (members.any(mine.containsKey)) throw hiddenJoin;
    await Referee._warm(tx, [for (final m in members) 'players/$m']);
    for (final m in members) {
      if (of(await tx.get('players/$m')).containsKey(uid)) throw hiddenJoin;
    }
  }
}
