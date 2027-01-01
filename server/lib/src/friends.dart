part of 'referee.dart';

/// Friends, without accounts: kept by uid in `friends/{uid}` ({list: {uid:
/// {name, face, since}}}, written by the referee, read by its owner).
/// Adding is mutual at once (no asking first) and tells the other person.
/// You add someone by their friend code, or with one tap on someone you're
/// in a party (or a game) with. Friends see each other's presence and what
/// they're doing through [friendsOf] (nobody reads anyone else's
/// `players` document), and can invite each other to their party.
extension Friends on Referee {
  static const maxFriends = 100;

  /// How long an invite stands (`invites/{uid}`; the doc itself is kept an
  /// hour, so a second invite to the same party doesn't notify again).
  static const inviteLife = Duration(minutes: 5);
  static const _invitesKept = Duration(hours: 1);

  /// Your friends, each with what their phone last said: {code (yours),
  /// friends: [{uid, name, face, since, online, away, seen, doing: {kind,
  /// game?}}]}.
  Future<Doc> friendsOf(Player p) async {
    final me = await store.get('players/${p.uid}');
    final list = await _list(null, p.uid);
    final now = _clock();
    final friends = await Future.wait([
      for (final MapEntry(key: uid, value: saved) in list.entries)
        store.get('players/$uid').then((them) {
          final s = (saved as Map?) ?? const {};
          final doing = (them?['doing'] as Map?) ?? const {};
          return <String, Object?>{
            'uid': uid,
            'name': them?['name'] ?? s['name'] ?? 'Player',
            'face': them?['face'] ?? s['face'] ?? const <String, Object?>{},
            'since': s['since'],
            'online': Outbox.present(them, now),
            'away': them?['away'] == true,
            'seen': them?['seen'],
            'doing': {'kind': doing['kind'] ?? 'home', if (doing['game'] != null) 'game': doing['game']},
          };
        }),
    ]);
    friends.sort((a, b) => '${a['name']}'.toLowerCase().compareTo('${b['name']}'.toLowerCase()));
    return {'code': me?['friendCode'], 'friends': friends, 'invites': await _invites(p.uid), 'now': _now};
  }

  /// Invites to [uid] still standing (younger than [inviteLife], the party
  /// still there with whoever sent it), newest first: [{uid, from, face,
  /// party, code, at}].
  Future<List<Doc>> _invites(String uid) async {
    final d = await store.get('invites/$uid');
    final since = _now - inviteLife.inMilliseconds;
    final out = <Doc>[];
    for (final MapEntry(key: from, value: v) in ((d?['list'] as Map?) ?? const {}).entries) {
      if (v is! Map || v['at'] is! int || (v['at'] as int) < since) continue;
      final party = await store.get('parties/${v['party']}');
      if (!((party?['members'] as List?) ?? const []).contains(from)) continue;
      if (((party?['members'] as List?) ?? const []).contains(uid)) continue;
      out.add({'uid': from, ...v.cast<String, Object?>()});
    }
    out.sort((a, b) => (b['at']! as int).compareTo(a['at']! as int));
    return out;
  }

  /// Adds a friend: by their friend [code], or by [uid] if you're both in
  /// [party] (or both played in [match]), or Play Games found them (its
  /// [ticket], see [Backups.gamesFriends]). Both lists change; they hear
  /// about it.
  Future<Doc> addFriend(
    Player p, {
    String? code,
    String? uid,
    String? party,
    String? match,
    String? ticket,
  }) async {
    String target;
    if (code != null) {
      final c = code.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
      await _checkGuesses(p.uid);
      final f = c.isEmpty ? null : await store.get('friendCodes/$c');
      if (f == null) {
        await _wrongGuess(p.uid);
        throw const RefereeError(404, 'No one has that friend code');
      }
      target = f['uid']! as String;
    } else if (uid != null) {
      bool both(Doc? d, String key) {
        final who = (d?[key] as List?) ?? const [];
        return who.contains(p.uid) && who.contains(uid);
      }

      final together =
          (party != null && both(await store.get('parties/$party'), 'members')) ||
          (match != null && both(await store.get('matches/$match'), 'seats')) ||
          (ticket != null && await _wasFound(p, uid, ticket));
      if (!together) throw const RefereeError(403, "You can add people you're playing with in a party");
      target = uid;
    } else {
      throw const RefereeError(400, 'Send {code} or {uid, party}');
    }
    if (target == p.uid) throw const RefereeError(409, "That's your own code");
    return store.transaction((tx) async {
      final me = await tx.get('players/${p.uid}');
      final them = await tx.get('players/$target');
      if (them == null) throw const RefereeError(404, 'No such player');
      if (Blocks.of(me).containsKey(target)) {
        throw const RefereeError(409, "You've blocked them. Unblock them in Settings first.");
      }
      if (Blocks.of(them).containsKey(p.uid)) throw Blocks.hiddenAdd;
      final mine = await _list(tx, p.uid);
      final theirs = await _list(tx, target);
      final doing = (them['doing'] as Map?) ?? const {};
      final entry = {
        'uid': target,
        'name': them['name'],
        'face': them['face'],
        'online': Outbox.present(them, _clock()),
        'seen': them['seen'],
        'doing': {'kind': doing['kind'] ?? 'home', if (doing['game'] != null) 'game': doing['game']},
      };
      if (mine.containsKey(target) && theirs.containsKey(p.uid)) return {'friend': entry, 'already': true};
      if (mine.length >= maxFriends || theirs.length >= maxFriends) {
        throw const RefereeError(409, 'Friend lists hold $maxFriends');
      }
      final myName = me?['name'] ?? Referee.cleanName(p.name);
      mine[target] = {'name': them['name'], 'face': them['face'], 'since': _now};
      theirs[p.uid] = {'name': myName, 'face': me?['face'] ?? p.avatar, 'since': _now};
      tx.set('friends/${p.uid}', {'list': mine});
      tx.set('friends/$target', {'list': theirs});
      Outbox.queue(
        tx,
        Push(
          uid: target,
          title: 'New friend',
          body: '$myName added you as a friend',
          data: {'kind': 'friend', 'uid': p.uid},
          ttl: const Duration(days: 1),
        ),
      );
      return {'friend': entry};
    });
  }

  /// Unfriends [uid] (both ways).
  Future<Doc> removeFriend(Player p, String uid) => store.transaction((tx) async {
    final mine = await _list(tx, p.uid);
    final theirs = await _list(tx, uid);
    if (mine.remove(uid) != null) tx.set('friends/${p.uid}', {'list': mine});
    if (theirs.remove(p.uid) != null) tx.set('friends/$uid', {'list': theirs});
    return {};
  });

  /// Invites friend [to] to your party ([party]; a new one if you're not in
  /// one): their phone gets a notification that opens Duel in the party,
  /// and the invite waits in their Friends screen for [inviteLife]. Asking
  /// again into the same party only reminds them in the app (no second
  /// notification). Answers {party}. [mode]: how a new party picks games.
  Future<Doc> invite(Player p, String to, {String? party, String mode = 'host'}) async {
    if (!(await _list(null, p.uid)).containsKey(to)) {
      throw const RefereeError(403, 'Add them as a friend first');
    }
    var doc = party == null ? null : await store.get('parties/$party');
    if (doc == null || !((doc['members'] as List?) ?? const []).contains(p.uid)) {
      doc = await createParty(p, mode: mode);
    }
    if ((doc['members']! as List).contains(to)) return {'party': doc, 'already': true};
    final me = await store.get('players/${p.uid}');
    final name = '${me?['name'] ?? Referee.cleanName(p.name)}';
    final now = _clock();
    final id = '${doc['id']}', code = '${doc['code']}';
    final again = await store.transaction((tx) async {
      final d = await tx.get('invites/$to');
      final kept = now.millisecondsSinceEpoch - _invitesKept.inMilliseconds;
      final list = {
        for (final MapEntry(:key, :value) in ((d?['list'] as Map?) ?? const {}).entries)
          if (value is Map && value['at'] is int && (value['at'] as int) >= kept) '$key': value,
      };
      final before = list[p.uid];
      list[p.uid] = {'from': name, 'face': me?['face'] ?? p.avatar, 'party': id, 'code': code, 'at': _now};
      tx.set('invites/$to', {'list': list, 'expireAt': now.toUtc().add(_invitesKept)});
      return before is Map && before['party'] == id;
    });
    final push = Push(
      uid: to,
      title: '$name invites you to play',
      body: again ? 'Still waiting for you. Tap to join their party.' : 'Tap to join their party.',
      data: {'kind': 'invite', 'code': code, 'party': id, 'from': name, 'at': '$_now'},
      inboxOnly: again,
      // An invite may wait for a phone that's out of reach, as long as
      // the invite itself lasts (tapped later it has "run out").
      ttl: inviteLife,
    );
    if (store case final Outbox out) await out.deliver([push]);
    return {'party': doc, if (again) 'reminded': true};
  }

  Future<Map<String, Object?>> _list(Tx? tx, String uid) async {
    final d = tx == null ? await store.get('friends/$uid') : await tx.get('friends/$uid');
    return {...((d?['list'] as Map?) ?? const {}).cast<String, Object?>()};
  }
}
