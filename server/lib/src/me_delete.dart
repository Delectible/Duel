part of 'referee.dart';

/// "Delete my data" (`POST /v1/me/delete`): a player removes everything
/// the referee keeps against their uid, themselves, with no moderator and
/// no email. What goes, in order:
///
/// 1. their seat at a shared table (chips back first) and their party
///    (as if they'd left: a game they're in is given up);
/// 2. `players/{uid}` (name, face, devices and their push tokens, restore
///    hashes, friend code, block list), `friendCodes/{CODE}`,
///    `wallets/{uid}`, `profiles/{uid}`, `friends/{uid}` and their entry in
///    each friend's list (and on presents still wrapped), `invites/{uid}`, `inbox/{uid}`, `limits/{uid}`,
///    a link or move code in progress, `mods/{uid}`, `backups/{link}` (what
///    ties them to Play Games or Game Center);
/// 3. reports they sent and reports about them (when a [lister] is set:
///    the referee's [Store] only reads by path);
/// 4. their Firebase sign-in ([eraser]; the app deletes it too).
///
/// What stays: `deleted/{uid}` {at, expireAt}: a marker with the random id
/// and the time, nothing else, for [tombLife] (Firestore's TTL), so the
/// player's other devices start afresh too instead of making the player
/// again ([hello] answers `owner: false, deleted: true`; a wallet, profile
/// or restore for that uid is refused 410). A suspension still running
/// stays in `config/moderation` (the uid and until when, no name) with
/// its device hold, or deleting would be the way round it; the moderators'
/// log keeps what was done for its usual 90 days. Games already played
/// expire as they always do (a day).
extension Deletion on Referee {
  static final _listers = Expando<Browser>();
  static final _erasers = Expando<AuthEraser>();

  /// Finds documents by a field (reports by who sent them). None: skipped.
  Browser? get lister => _listers[this];
  set lister(Browser? b) => _listers[this] = b;

  /// Deletes the Firebase sign-in itself (none: only the app does).
  AuthEraser get eraser => _erasers[this] ?? const NoEraser();
  set eraser(AuthEraser e) => _erasers[this] = e;

  /// How long `deleted/{uid}` stays.
  static const tombLife = Duration(days: 30);

  /// [uid] deleted their data (within [tombLife]).
  Future<bool> _tomb(Tx tx, String uid) async => await tx.get('deleted/$uid') != null;

  static const _gone = RefereeError(410, 'This player was deleted', {'deleted': true});

  /// See [Deletion]. Answers {deleted: true, reports: n}. Asking twice is
  /// fine.
  Future<Doc> deleteMe(Player p) async {
    final uid = p.uid;
    final player = await store.get('players/$uid');
    // Up from the table and out of the party first: both move pips and
    // other people's games, through the same steps as leaving.
    await _takeAway(uid, player, party: true);
    final friends = await store.get('friends/$uid');
    final others = ((friends?['list'] as Map?) ?? const {}).keys.map((k) => '$k').toList();
    await store.transaction((tx) async {
      final now = await tx.get('players/$uid');
      final theirs = {for (final o in others) o: await tx.get('friends/$o')};
      // (A present of theirs still wrapped stays, from nobody.)
      final given = {for (final o in others) o: await tx.get('players/$o')};
      await Backups.dropLinks(tx, uid, {...Backups.linksOf(player).values, ...Backups.linksOf(now).values});
      for (final path in const ['players', 'wallets', 'profiles', 'friends', 'invites', 'inbox', 'limits']) {
        tx.delete('$path/$uid');
      }
      tx.delete('mods/$uid');
      for (final doc in [player, now]) {
        if (doc?['friendCode'] case final String code) tx.delete('friendCodes/$code');
        if (doc?['linkCode'] case final String code) tx.delete('links/$code');
        if (doc?['moveCode'] case final String code) tx.delete('transfers/$code');
      }
      for (final MapEntry(key: o, value: d) in theirs.entries) {
        final list = d?['list'];
        if (list is Map && list.containsKey(uid)) {
          tx.set('friends/$o', {
            ...d!,
            'list': {...list}..remove(uid),
          });
        }
      }
      for (final MapEntry(key: o, value: d) in given.entries) {
        final waiting = Gifts._waiting(d);
        final from = {
          for (final MapEntry(:key, :value) in waiting.entries)
            if (value is Map && value['uid'] == uid)
              key: {'item': value['item'], 'name': 'A friend', 'at': value['at']},
        };
        if (from.isNotEmpty) {
          tx.set('players/$o', {
            ...d!,
            'gifts': {...waiting, ...from},
          });
        }
      }
      tx.set('deleted/$uid', {'at': _now, 'expireAt': _clock().toUtc().add(tombLife)});
    });
    await _forgetHeldName(uid);
    var reports = 0;
    if (lister case final find?) {
      final ids = <String>{};
      for (final field in const ['by', 'about']) {
        for (final f in await find.list(DocQuery('reports', where: [(field, '==', uid)], limit: 200))) {
          ids.add(f.id);
        }
      }
      if (ids.isNotEmpty) {
        await store.transaction((tx) async {
          for (final id in ids) {
            tx.delete('reports/$id');
          }
        });
      }
      reports = ids.length;
    }
    try {
      await eraser.erase(uid);
    } on Object catch (e) {
      // The data's gone either way; the sign-in is an id with nothing behind it.
      // ignore: avoid_print
      print('Delete: sign-in for $uid not erased ($e)');
    }
    return {'deleted': true, 'reports': reports};
  }

  /// A suspension outlives the delete, without their name; a name reset
  /// has nobody left to apply to.
  Future<void> _forgetHeldName(String uid) async {
    await modConfig();
    final entry = ((_modConfigs[this]?.doc['players'] as Map?) ?? const {})[uid];
    if (entry is! Map) return;
    await store.transaction((tx) async {
      final config = {...?await tx.get(Sanctions.configPath)};
      final players = Sanctions._held(config);
      final mine = players[uid];
      if (mine == null) return;
      mine.remove('name');
      if (mine['sus'] case final Map<Object?, Object?> sus) {
        mine['sus'] = {...sus.cast<String, Object?>()}..remove('who');
      }
      if (mine.isEmpty) players.remove(uid);
      config['players'] = players;
      config['at'] = _now;
      tx.set(Sanctions.configPath, config);
      _takeConfig(config);
    });
  }
}
