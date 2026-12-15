part of 'referee.dart';

/// Who plays Duel, without accounts: each phone is an anonymous Firebase
/// user (uid). The referee keeps one document per player, `players/{uid}`
/// (only the referee writes it; only its owner reads it):
///
/// - `name`, `face` (Avatar JSON), `version`, `platform` (android / ios /
///   web): from the app's hello;
/// - `seen` (ms: the last hello while in the app), `away` (the app went to
///   the background), `doing` ({kind: home / party / match / cash / bj /
///   bot / menu, game?, id?});
/// - `friendCode`: how friends add you (`friendCodes/{CODE}` -> {uid});
/// - `fcm`: the phone's push token;
/// - `installId`: the install that owns this uid; `formerInstalls`: ones
///   that moved away (their hello answers `owner: false`);
/// - `restoreHash`: sha256 of the phone's restore key (a reinstall gets its
///   uid back with the key, [restore]);
/// - `created` (ms), `moveCode` (a move in progress).
///
/// Moving to a new phone: the old phone uploads its account
/// (`transfers/{CODE}`, 10 minutes, [moveStart]); the new one claims it
/// ([moveClaim]) and signs in as the same uid with a custom token.
extension Players on Referee {
  static final _minters = Expando<TokenMinter>();

  /// Makes the custom tokens for [restore] and [moveClaim] (none: both off).
  TokenMinter get tokens => _minters[this] ?? const NoMinter();
  set tokens(TokenMinter m) => _minters[this] = m;

  /// A hello with nothing new only writes once `seen` is this old (the app
  /// says hello every two minutes while it's open).
  static const fresh = Duration(seconds: 100);

  static const doingKinds = {'home', 'party', 'match', 'cash', 'bj', 'bot', 'menu'};
  static const platforms = {'android', 'ios', 'web'};

  /// A move code works this long.
  static const moveLife = Duration(minutes: 10);

  /// Wrong codes (or keys) allowed per player in [guessWindow].
  static const maxGuesses = 5;
  static const guessWindow = Duration(minutes: 10);

  /// Biggest account a phone can move (Firestore's document limit is 1 MiB).
  static const maxMoveData = 900000;

  static String hashKey(String key) => sha256.convert(utf8.encode(key)).toString();

  /// The app is open (or just went away): who you are, what you're doing.
  /// Writes only when something changed, or `seen` is over [fresh] old.
  /// Answers {owner, friendCode}; `owner: false` means this install moved
  /// its player to another phone (the app starts afresh).
  Future<Doc> hello(Player p, Doc b) => store.transaction((tx) async {
    final path = 'players/${p.uid}';
    final old = await tx.get(path);
    final install = _text(b['installId'], 64);
    final former = ((old?['formerInstalls'] as List?) ?? const []).cast<String>();
    if (install != null && former.contains(install)) return {'owner': false};
    final next = <String, Object?>{...?old};
    if (old == null) {
      next['created'] = _now;
      next['friendCode'] = await _newCode(tx, 'friendCodes', 7, {'uid': p.uid});
    }
    next['name'] = Referee.cleanName(b['name'] is String ? b['name']! as String : p.name);
    if (b['face'] is Map) next['face'] = (b['face']! as Map).cast<String, Object?>();
    if (_text(b['version'], 20) case final v?) next['version'] = v;
    if (platforms.contains(b['platform'])) next['platform'] = b['platform'];
    next['away'] = b['away'] == true;
    next['doing'] = _doing(b['doing']);
    if (install != null) next['installId'] = install;
    if (_text(b['fcm'], 4096) case final token?) next['fcm'] = token;
    if (_text(b['restoreKey'], 200) case final key? when key.length >= 16) next['restoreHash'] = hashKey(key);
    final seen = old?['seen'];
    final stale = seen is! int || _now - seen >= fresh.inMilliseconds;
    if (stale || _canon({...?old}..remove('seen')) != _canon({...next}..remove('seen'))) {
      next['seen'] = _now;
      tx.set(path, next);
    }
    return {'owner': true, 'friendCode': next['friendCode']};
  });

  /// A reinstalled phone asks for its old player back ([uid]) with the
  /// restore key it kept (Android's backup of the app's settings). Answers
  /// {uid, token}: a custom token to sign in as [uid].
  Future<Doc> restore(Player p, String uid, String key) async {
    await _checkGuesses(p.uid);
    final player = await store.get('players/$uid');
    final hash = player?['restoreHash'];
    if (hash is! String || hash != hashKey(key)) {
      await _wrongGuess(p.uid);
      throw const RefereeError(403, "That key doesn't match");
    }
    return {'uid': uid, 'token': await tokens.customToken(uid)};
  }

  /// Moving to a new phone, on the old one: keeps [data] (the account the
  /// phone saved, as JSON text) under a fresh 8-character code for
  /// [moveLife]. A new code replaces the last one.
  Future<Doc> moveStart(Player p, String data) => store.transaction((tx) async {
    if (data.length > maxMoveData) throw const RefereeError(413, 'Too much to move in one go');
    final path = 'players/${p.uid}';
    final player = await tx.get(path);
    if (player == null || player['installId'] == null) {
      throw const RefereeError(409, 'Duel is still connecting. Try again in a moment.');
    }
    if (player['moveCode'] case final String old) tx.delete('transfers/$old');
    final until = _now + moveLife.inMilliseconds;
    final code = await _newCode(tx, 'transfers', 8, {
      'uid': p.uid,
      'data': data,
      'until': until,
      'expireAt': _clock().toUtc().add(moveLife),
    });
    tx.set(path, {...player, 'moveCode': code});
    return {'code': code, 'until': until};
  });

  /// Moving to a new phone, on the new one: [code] from the old phone.
  /// This install ([installId], with its new [restoreKey]) owns the player
  /// from now on; the old install's next hello hears it moved. Answers
  /// {uid, token, data}: sign in with the token, load the data.
  Future<Doc> moveClaim(Player p, String code, {String? installId, String? restoreKey}) async {
    final c = code.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    await _checkGuesses(p.uid);
    final t = c.length == 8 ? await store.get('transfers/$c') : null;
    if (t == null || (t['until']! as int) < _now) {
      await _wrongGuess(p.uid);
      throw const RefereeError(404, 'No move with that code. Codes last 10 minutes.');
    }
    final uid = t['uid']! as String;
    if (uid == p.uid) throw const RefereeError(409, "That's this phone's own code");
    final token = await tokens.customToken(uid);
    await store.transaction((tx) async {
      if (await tx.get('transfers/$c') == null) throw const RefereeError(409, 'That code was just used');
      tx.delete('transfers/$c');
      final player = await tx.get('players/$uid') ?? {};
      final was = player['installId'] as String?;
      final former = {...((player['formerInstalls'] as List?) ?? const []).cast<String>(), ?was}
        ..remove(installId);
      tx.set(
        'players/$uid',
        {
          ...player,
          'installId': installId,
          'formerInstalls': former.skip(max(0, former.length - 5)).toList(),
          if (restoreKey != null && restoreKey.length >= 16) 'restoreHash': hashKey(restoreKey),
          'movedAt': _now,
        }..removeWhere((k, _) => k == 'fcm' || k == 'moveCode'),
      );
    });
    return {'uid': uid, 'token': token, 'data': t['data']};
  }

  /// Too many wrong codes or keys lately: wait.
  Future<void> _checkGuesses(String uid) async {
    final l = await store.get('limits/$uid');
    if (l == null || _now - (l['since']! as int) > guessWindow.inMilliseconds) return;
    if ((l['wrong']! as int) >= maxGuesses) {
      throw const RefereeError(429, 'Too many wrong codes. Wait a few minutes and try again.');
    }
  }

  Future<void> _wrongGuess(String uid) => store.transaction((tx) async {
    final l = await tx.get('limits/$uid');
    final fresh = l == null || _now - (l['since']! as int) > guessWindow.inMilliseconds;
    tx.set('limits/$uid', {
      'since': fresh ? _now : l['since'],
      'wrong': fresh ? 1 : (l['wrong']! as int) + 1,
      'expireAt': _clock().toUtc().add(const Duration(days: 1)),
    });
  });

  /// A code not in use in [collection]: written there with [doc].
  Future<String> _newCode(Tx tx, String collection, int length, Doc doc) async {
    for (;;) {
      final code = List.generate(
        length,
        (_) => Referee._codeChars[_rng.nextInt(Referee._codeChars.length)],
      ).join();
      if (await tx.get('$collection/$code') != null) continue;
      tx.set('$collection/$code', doc);
      return code;
    }
  }

  static String? _text(Object? v, int most) => v is String && v.isNotEmpty && v.length <= most ? v : null;

  static Doc _doing(Object? d) {
    if (d is! Map) return {'kind': 'home'};
    return {
      'kind': doingKinds.contains(d['kind']) ? d['kind'] : 'home',
      if (_text(d['game'], 40) case final g?) 'game': g,
      if (_text(d['id'], 80) case final id?) 'id': id,
    };
  }

  /// JSON with sorted keys, to compare documents.
  static String _canon(Object? o) => jsonEncode(_sorted(o));

  static Object? _sorted(Object? o) => switch (o) {
    Map() => {for (final k in (o.keys.map((k) => '$k').toList()..sort())) k: _sorted(o[k])},
    List() => [for (final x in o) _sorted(x)],
    _ => o,
  };

  // --- Notifications about games --------------------------------------------

  /// Short names for the games, in notifications.
  static const gameNames = {
    'connect4': 'Four in a Row',
    'holdem': "Hold'em",
    'crazy8': 'Crazy Eights',
    'gofish': 'Go Fish',
    'spades': 'Spades',
    'blitz': 'Blitz',
    'gops': 'Goofspiel',
    'bank': 'Bank!',
    'liars': "Liar's Dice",
    'sunk': 'Sunk',
    'bs': 'BS',
  };

  /// A party game has started: tell the people in it who aren't in the app.
  void _startPushes(Tx tx, Doc match) {
    final bots = match['bots']! as List;
    final game = gameNames[match['game']] ?? 'a game';
    for (final (i, uid) in (match['seats']! as List).cast<String>().indexed) {
      if (bots[i] != null) continue;
      Outbox.queue(
        tx,
        Push(
          uid: uid,
          title: 'Your party started $game',
          body: 'Tap to jump in.',
          data: {'kind': 'start', 'party': '${match['party']}', 'match': '${match['id']}'},
          onlyIfAway: true,
        ),
      );
    }
  }

  /// The turn has just passed to a person: if their app is away, tell them
  /// (once per turn: only when the turn changes hands).
  void _turnPush(Tx tx, Doc match, Object? was) {
    final turn = match['turn'];
    // A new game's first turn: the start notification covers it.
    if (turn is! int || turn == was || match['status'] != 'live' || (match['version']! as int) <= 1) return;
    final bots = match['bots']! as List;
    final gone = (match['gone'] as List?) ?? const [];
    if (bots[turn] != null || Referee._standIns(match).containsKey('$turn') || gone.contains(turn)) return;
    if (Referee._left(match).contains(turn)) return;
    Outbox.queue(
      tx,
      Push(
        uid: (match['seats']! as List)[turn]! as String,
        title: 'Your turn',
        body: 'Your move in ${gameNames[match['game']] ?? 'your game'}.',
        data: {'kind': 'turn', 'party': '${match['party']}', 'match': '${match['id']}'},
        onlyIfAway: true,
      ),
    );
  }
}
