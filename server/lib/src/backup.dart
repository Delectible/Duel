part of 'referee.dart';

/// "Back up my player": a player tied to who they are in Play Games
/// (Android) or Game Center (iPhone), so a new or wiped phone can have
/// them back with one tap, no code and no sign-up.
///
/// - `backups/{link}` {uid, service, at}: `link` is a hash of the service
///   and the person's id there ([GamesPerson.link]); the id itself is never
///   kept. One person there has one player here.
/// - `players/{uid}.games` {service: link}: the same from the player's
///   side (its owner reads it: that's how the app knows it's on).
/// - `tickets/{id}` {by, link, service, found?, until, expireAt}: a phone
///   showed who it is ([GamesProof]; Google's code works once) and may now
///   act on it for [ticketLife]: tie this player ([gamesKeep]), have the
///   other back ([gamesClaim]) or add the friends it found
///   ([addFoundFriend]).
///
/// Two players are never merged and their pips never added up: the person
/// picks one.
extension Backups on Referee {
  static final _proofs = Expando<GamesProof>();

  /// Asks Google and Apple (none: backing up is off).
  GamesProof get games => _proofs[this] ?? const NoGamesProof();
  set games(GamesProof g) => _proofs[this] = g;

  static const ticketLife = Duration(minutes: 10);

  static const _off = RefereeError(503, "That isn't switched on yet");

  /// `players/{uid}.games`, as service -> link.
  static Map<String, String> linksOf(Doc? player) => {
    for (final e in ((player?['games'] as Map?) ?? const {}).entries)
      if (e.value is String) '${e.key}': e.value as String,
  };

  Future<GamesPerson> _prove(Player p, Doc proof, {bool friends = false}) async {
    if (!games.has('${proof['service']}')) throw _off;
    await _checkGuesses(p.uid);
    final GamesPerson? who;
    try {
      who = await games.check(proof, friends: friends);
    } on Object catch (e) {
      // ignore: avoid_print
      print('Games: could not check (${e.runtimeType}: ${e is StateError ? e.message : ''})');
      throw const RefereeError(502, "Couldn't check that just now. Try again in a moment.");
    }
    if (who == null) {
      await _wrongGuess(p.uid);
      throw const RefereeError(403, "Couldn't tell who you are there. Try again.");
    }
    return who;
  }

  Future<String> _ticket(Player p, GamesPerson who, {List<String>? found}) => store.transaction(
    (tx) => _newCode(tx, 'tickets', 24, {
      'by': p.uid,
      'link': who.link,
      'service': who.service,
      'found': ?found,
      'until': _now + ticketLife.inMilliseconds,
      'expireAt': _clock().toUtc().add(ticketLife),
    }),
  );

  /// The ticket [id], if it's [p]'s and still good.
  Future<Doc> _useTicket(Tx? tx, Player p, String id) async {
    final ok = RegExp(r'^[A-Z0-9]{24}$').hasMatch(id);
    final path = 'tickets/$id';
    final t = !ok
        ? null
        : tx == null
        ? await store.get(path)
        : await tx.get(path);
    if (t == null || t['by'] != p.uid || (t['until']! as int) < _now) {
      throw const RefereeError(409, 'That took too long. Try again.');
    }
    return t;
  }

  /// Who [proof] shows, and whether they have a player: {ticket, service,
  /// player?: {name, face, pips?, friends, mine}}. `mine`: it's the one
  /// asking.
  Future<Doc> gamesLook(Player p, Doc proof) async {
    final who = await _prove(p, proof);
    final uid = (await store.get('backups/${who.link}'))?['uid'] as String?;
    final them = uid == null ? null : await store.get('players/$uid');
    final ticket = await _ticket(p, who);
    return {
      'ticket': ticket,
      'service': who.service,
      if (them != null)
        'player': {
          'name': them['name'] ?? 'Player',
          'face': them['face'] ?? const <String, Object?>{},
          'pips': ?(await store.get('wallets/$uid'))?['balance'],
          'friends': (await _list(null, uid!)).length,
          'mine': uid == p.uid,
        },
    };
  }

  /// Backs up the player asking with the person in [ticket]. A player that
  /// person had before stays as it is, no longer backed up; so does the
  /// one this player was backed up with. Answers {service, link}.
  Future<Doc> gamesKeep(Player p, String ticket) => store.transaction((tx) async {
    final t = await _useTicket(tx, p, ticket);
    final link = t['link']! as String, service = t['service']! as String;
    final me = await tx.get('players/${p.uid}');
    if (me == null) throw const RefereeError(409, 'Duel is still connecting. Try again in a moment.');
    final before = (await tx.get('backups/$link'))?['uid'];
    final other = before is String && before != p.uid ? await tx.get('players/$before') : null;
    final links = linksOf(me);
    if (links[service] case final old? when old != link) tx.delete('backups/$old');
    if (other != null) {
      tx.set('players/$before', _withLinks(other, linksOf(other)..removeWhere((_, l) => l == link)));
    }
    tx.set('backups/$link', {'uid': p.uid, 'service': service, 'at': _now});
    tx.set('players/${p.uid}', _withLinks(me, links..[service] = link));
    tx.delete('tickets/$ticket');
    return {'service': service, 'link': link};
  });

  /// Has the player in [ticket] back on this phone: this install joins
  /// their devices, as when linking with a code ([linkClaim]). Answers
  /// {uid, token, service, link}: sign in with the token.
  Future<Doc> gamesClaim(
    Player p,
    String ticket, {
    String? installId,
    String? restoreKey,
    String? label,
    String? platform,
  }) async {
    final install = Players._text(installId, 64);
    if (install == null) throw const RefereeError(400, 'Send {ticket, installId}');
    final t = await _useTicket(null, p, ticket);
    final uid = (await store.get('backups/${t['link']}'))?['uid'] as String?;
    if (uid == null) throw const RefereeError(404, 'No player is backed up there');
    if (uid == p.uid) throw const RefereeError(409, "You're already playing as them");
    final token = await tokens.customToken(uid);
    await store.transaction((tx) async {
      await _useTicket(tx, p, ticket);
      final player = await tx.get('players/$uid');
      final now = (await tx.get('backups/${t['link']}'))?['uid'];
      if (player == null || now != uid) throw const RefereeError(404, 'No player is backed up there');
      tx.delete('tickets/$ticket');
      _addDevice(tx, uid, player, install, restoreKey: restoreKey, label: label, platform: platform);
    });
    return {'uid': uid, 'token': token, 'service': t['service'], 'link': t['link']};
  }

  /// Stops backing up the player asking (everywhere). The player stays.
  Future<Doc> gamesOff(Player p) => store.transaction((tx) async {
    final me = await tx.get('players/${p.uid}');
    final links = linksOf(me);
    if (me == null || links.isEmpty) return {};
    await dropLinks(tx, p.uid, links.values);
    tx.set('players/${p.uid}', _withLinks(me, const {}));
    return {};
  });

  /// Deletes `backups/` for [links] that are still [uid]'s.
  static Future<void> dropLinks(Tx tx, String uid, Iterable<String> links) async {
    final mine = {for (final l in links) l: await tx.get('backups/$l')};
    for (final MapEntry(key: l, value: d) in mine.entries) {
      if (d?['uid'] == uid) tx.delete('backups/$l');
    }
  }

  static Doc _withLinks(Doc player, Map<String, String> links) =>
      links.isEmpty ? ({...player}..remove('games')) : {...player, 'games': links};

  // --- Friends from Play Games -------------------------------------------------

  /// Which of the person's Play Games friends have a backed-up player:
  /// {ticket, friends: [{uid, name, face}]}, leaving out friends you
  /// already have and anyone blocked either way. The list from Google is
  /// used here and never kept.
  Future<Doc> gamesFriends(Player p, Doc proof) async {
    final who = await _prove(p, proof, friends: true);
    final theirs = who.friends;
    if (theirs == null) {
      throw const RefereeError(
        403,
        "Play Games didn't share your friends list. Allow it there and try again.",
      );
    }
    final me = await store.get('players/${p.uid}');
    final mine = await _list(null, p.uid);
    final docs = await Future.wait([
      for (final id in theirs.toSet().take(LiveGamesProof.maxFriends))
        store.get('backups/${GamesPerson.linkOf(who.service, id)}'),
    ]);
    final uids = {
      for (final d in docs)
        if (d?['uid'] case final String uid when uid != p.uid && !mine.containsKey(uid)) uid,
    };
    final found = <Doc>[];
    await Future.wait([
      for (final uid in uids)
        store.get('players/$uid').then((them) {
          if (them == null) return;
          if (Blocks.of(me).containsKey(uid) || Blocks.of(them).containsKey(p.uid)) return;
          found.add({
            'uid': uid,
            'name': them['name'] ?? 'Player',
            'face': them['face'] ?? const <String, Object?>{},
          });
        }),
    ]);
    found.sort((a, b) => '${a['name']}'.toLowerCase().compareTo('${b['name']}'.toLowerCase()));
    final ticket = await _ticket(p, who, found: [for (final f in found) f['uid']! as String]);
    return {'ticket': ticket, 'friends': found};
  }

  /// [uid] is one of the friends [ticket] found for [p] (so [addFriend]
  /// may add them).
  Future<bool> _wasFound(Player p, String uid, String ticket) async {
    final t = await _useTicket(null, p, ticket);
    return ((t['found'] as List?) ?? const []).contains(uid);
  }
}
