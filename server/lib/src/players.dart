part of 'referee.dart';

/// Who plays Duel, without accounts: a player is an anonymous Firebase
/// user (uid), on one device or several (linked). The referee keeps one
/// document per player, `players/{uid}` (only the referee writes it; only
/// its owner reads it):
///
/// - `name`, `face` (Avatar JSON), `version`, `platform` (android / ios /
///   web): from the latest hello;
/// - `seen` (ms: the latest hello from any device), `away` (every device
///   is away or quiet), `doing` ({kind: home / party / match / cash / bj /
///   bot / menu, game?, id?});
/// - `friendCode`: how friends add you (`friendCodes/{CODE}` -> {uid});
/// - `devices`: installId -> {platform, label?, fcm?, restoreHash?, seen,
///   added, away}: each install playing as this player (at most
///   [maxDevices]); `formerInstalls`: ones removed or moved away (their
///   hello answers `owner: false`). Before devices there was one install
///   (`installId`, `fcm`, `restoreHash` at the top): the next hello turns
///   them into a device;
/// - `steps`: a new player's first two weeks, as one small number
///   ([Numbers]);
/// - `games`: service -> link, when they're backed up ([Backups]);
/// - `created` (ms), `moveCode` (a 1.7 move in progress), `linkCode`.
///
/// Linking a device: a signed-in device asks for a code (`links/{CODE}`,
/// 10 minutes, [linkStart]); the other device claims it ([linkClaim]) and
/// signs in as the same uid with a custom token. Moving (1.7 apps): the old
/// phone uploads its account (`transfers/{CODE}`, [moveStart]); the new
/// one claims it ([moveClaim]) and the old one starts afresh.
extension Players on Referee {
  static final _minters = Expando<TokenMinter>();

  /// Makes the custom tokens for [restore], [linkClaim] and [moveClaim]
  /// (none: all off).
  TokenMinter get tokens => _minters[this] ?? const NoMinter();
  set tokens(TokenMinter m) => _minters[this] = m;

  /// A hello with nothing new only writes once `seen` is this old (the app
  /// says hello every two minutes while it's open; since 1.13 every ten,
  /// and says so: `beat`, see [Outbox.slackOf]).
  static const fresh = Duration(seconds: 100);

  static const doingKinds = {'home', 'party', 'match', 'cash', 'bj', 'bot', 'menu'};
  static const platforms = {'android', 'ios', 'web'};

  /// A move or link code works this long.
  static const moveLife = Duration(minutes: 10);

  /// Wrong codes (or keys) allowed per player in [guessWindow].
  static const maxGuesses = 5;
  static const guessWindow = Duration(minutes: 10);

  /// Biggest account a phone can move (Firestore's document limit is 1 MiB).
  static const maxMoveData = 900000;

  /// Most devices one player can have: one more drops the one seen
  /// longest ago.
  static const maxDevices = 8;

  /// Removed installs remembered (so they hear they were removed).
  static const keepFormer = 20;

  static String hashKey(String key) => sha256.convert(utf8.encode(key)).toString();

  /// What a device is called when the app didn't say.
  static String labelFor(Object? platform) => switch (platform) {
    'ios' => 'iPhone',
    'web' => 'Browser',
    _ => 'Android phone',
  };

  /// [player]'s devices (installId -> device), the old single install made
  /// into one. A copy: change it freely.
  static Map<String, Doc> devicesOf(Doc? player) {
    if (player == null) return {};
    final d = player['devices'];
    if (d is Map) {
      return {
        for (final e in d.entries)
          if (e.value is Map) '${e.key}': {...(e.value as Map).cast<String, Object?>()},
      };
    }
    final install = player['installId'];
    if (install is! String) return {};
    return {
      install: {
        'platform': player['platform'] ?? 'android',
        'fcm': ?player['fcm'],
        'restoreHash': ?player['restoreHash'],
        'seen': player['seen'] ?? 0,
        'added': player['created'] ?? player['seen'] ?? 0,
        'away': player['away'] == true,
      },
    };
  }

  static List<String> _formerOf(Doc? player) => [
    ...((player?['formerInstalls'] as List?) ?? const []).whereType<String>(),
  ];

  /// [player] with [devices] and [former] in place of the old fields.
  static Doc _withDevices(Doc player, Map<String, Doc> devices, List<String> former) => {
    ...player,
    'devices': devices,
    'formerInstalls': former.skip(max(0, former.length - keepFormer)).toList(),
  }..removeWhere((k, _) => k == 'installId' || k == 'fcm' || k == 'restoreHash');

  /// Over [maxDevices]: the ones seen longest ago (never [keep]) go to
  /// [former].
  static void _trim(Map<String, Doc> devices, List<String> former, String keep) {
    while (devices.length > maxDevices) {
      final oldest =
          (devices.entries.where((e) => e.key != keep).toList()
                ..sort((a, b) => ((a.value['seen'] as int?) ?? 0).compareTo((b.value['seen'] as int?) ?? 0)))
              .first
              .key;
      devices.remove(oldest);
      former
        ..remove(oldest)
        ..add(oldest);
    }
  }

  /// The app is open (or just went away): who you are, what you're doing.
  /// Writes only when something changed, or this device's `seen` is over
  /// [fresh] old. Answers {owner, friendCode}; `owner: false` means this
  /// install was removed from its player (or moved it to another phone):
  /// the app starts afresh.
  Future<Doc> hello(Player p, Doc b) => store.transaction((tx) async {
    final path = 'players/${p.uid}';
    final old = await tx.get(path);
    final install = _text(b['installId'], 64) ?? 'phone';
    final former = _formerOf(old);
    if (former.contains(install)) return {'owner': false};
    // They deleted their data (on another device): this one starts afresh.
    if (old == null && await _tomb(tx, p.uid)) return {'owner': false, 'deleted': true};
    final devices = devicesOf(old);
    final next = <String, Object?>{...?old};
    if (old == null) {
      next['created'] = _now;
      if (Numbers.on) next['steps'] = 0;
      next['friendCode'] = await _newCode(tx, 'friendCodes', 7, {'uid': p.uid});
    }
    next['name'] = Referee.cleanName(b['name'] is String ? b['name']! as String : p.name);
    if (b['face'] is Map) next['face'] = (b['face']! as Map).cast<String, Object?>();
    if (_text(b['version'], 20) case final v?) next['version'] = v;
    // How sure their device is that a person plays (1.16, 0..100; the
    // surest of their devices): see [Who].
    if (b['human'] case final int n when n > 0) {
      final had = old?['human'];
      next['human'] = max(had is int ? had : 0, min(n, 100));
    }
    // Touched by a hand (then for good), or only by a program (1.18.2).
    if (b['touch'] case final String touch
        when touch == 'hand' || (touch == 'sent' && old?['touch'] == null)) {
      next['touch'] = touch;
    }
    final was = devices[install];
    final platform = platforms.contains(b['platform'])
        ? b['platform']! as String
        : was?['platform'] ?? 'android';
    next['platform'] = platform;
    next['doing'] = _doing(b['doing']);
    // The party this player is in, if it's still on (their other devices
    // join it too). A party that's over is forgotten.
    // (A new player off an invite can be in it before this first hello.)
    var party = old == null ? _earlyParty(p.uid, b['doing']) : old['party'] as String?;
    Doc? theirs;
    if (party != null) {
      theirs = await tx.get('parties/$party');
      if (((theirs?['members'] as List?) ?? const []).contains(p.uid)) {
        next['party'] = party;
      } else {
        next.remove('party');
        party = theirs = null;
      }
    }
    _follow(tx, p.uid, next, party: theirs, joined: old == null, open: b['away'] != true);
    final device = <String, Object?>{
      ...?was,
      'platform': platform,
      'away': b['away'] == true,
      'doing': next['doing'],
      'added': was?['added'] ?? _now,
      'seen': was?['seen'] ?? 0,
    };
    // How often this app says hello, if it says (seconds; else every two
    // minutes): "seen lately" allows for it ([Outbox.slackOf]).
    if (b['beat'] case final int beat when beat > 120) {
      device['beat'] = beat.clamp(120, Outbox.beatMost);
    } else {
      device.remove('beat');
    }
    if (_text(b['label'], 30) case final label?) device['label'] = label;
    if (_text(b['fcm'], 4096) case final token?) device['fcm'] = token;
    // Notifications switched off on this device (1.13: "Your turn").
    final mute = [
      if (b['mute'] case final List<Object?> kinds)
        for (final k in kinds)
          if (Outbox.mutable.contains(k)) k,
    ];
    if (mute.isEmpty) {
      device.remove('mute');
    } else {
      device['mute'] = mute;
    }
    if (_text(b['restoreKey'], 200) case final key? when key.length >= 16) {
      final hash = hashKey(key);
      device['restoreHash'] = hash;
      // The same phone reinstalled under a new install id: its old self goes.
      devices.removeWhere((id, d) => id != install && d['restoreHash'] == hash);
    }
    devices[install] = device;
    _trim(devices, former, install);
    final seen = was?['seen'];
    final stale = seen is! int || _now - seen >= fresh.inMilliseconds;
    // Away only if no other device is here either.
    final here = device['away'] != true || devices.entries.any((e) => e.key != install && _here(e.value));
    next['away'] = !here;
    final updated = _withDevices(next, devices, former);
    if (stale || _canon(_quiet(old)) != _canon(_quiet(updated))) {
      device['seen'] = _now;
      updated['seen'] = _now;
      tx.set(path, updated);
      // The day's counts ([Numbers]): new here, or here for the first time
      // today.
      if (old == null) _countAfter(tx, 'new');
      final last = old?['seen'];
      if (last is! int || pacificDay(DateTime.fromMillisecondsSinceEpoch(last)) != pacificDay(_clock())) {
        _countAfter(tx, 'active');
      }
    }
    // (`beats`: this referee understands a hello's `beat`.)
    return {'owner': true, 'friendCode': updated['friendCode'], 'party': ?party, 'beats': 1};
  });

  /// Settings' "Send a test": a notification to this device alone, [after]
  /// seconds from now (10 at most: time to close the app), whatever its app
  /// says about being open. One at a time per player.
  Future<Doc> testPush(Player p, {String? installId, int after = 0}) async {
    final outbox = store;
    if (outbox is! Outbox) return {'sent': 'none'};
    if (!_testing.add(p.uid)) throw const RefereeError(429, 'One is on its way already.');
    try {
      await Future<void>.delayed(Duration(seconds: after.clamp(0, 10)));
      final token = devicesOf(await store.get('players/${p.uid}'))[installId]?['fcm'];
      if (token is! String || token.isEmpty) return {'sent': 'none'};
      final sent = await outbox.sendTo(
        token,
        Push(
          uid: p.uid,
          title: 'It works',
          body: 'Invites and your turn will reach you here.',
          data: const {'kind': 'test'},
          tag: 'test',
          ttl: const Duration(minutes: 5),
        ),
      );
      return {'sent': sent.name};
    } finally {
      _testing.remove(p.uid);
    }
  }

  static final _testing = <String>{};

  /// In the app on this device right now (see [Outbox.present]).
  bool _here(Doc device) {
    final seen = device['seen'];
    return device['away'] != true &&
        seen is int &&
        _now - seen < Outbox.presentFor.inMilliseconds + Outbox.slackOf(device);
  }

  /// [player] without its `seen` times (to see whether a hello changes
  /// anything else).
  static Doc _quiet(Doc? player) {
    final p = {...?player}..remove('seen');
    if (p['devices'] case final Map<Object?, Object?> devices) {
      p['devices'] = {
        for (final e in devices.entries) e.key: {...(e.value as Map)}..remove('seen'),
      };
    }
    return p;
  }

  /// A reinstalled phone asks for its old player back ([uid]) with the
  /// restore key it kept (Android's backup of the app's settings): any of
  /// the player's devices' keys. Answers {uid, token}: a custom token to
  /// sign in as [uid].
  Future<Doc> restore(Player p, String uid, String key) async {
    await _checkGuesses(p.uid);
    final player = await store.get('players/$uid');
    if (player == null && await store.get('deleted/$uid') != null) throw Deletion._gone;
    final hash = hashKey(key);
    final known = {
      for (final d in devicesOf(player).values) d['restoreHash'],
      player?['restoreHash'],
    }.whereType<String>();
    if (!known.contains(hash)) {
      await _wrongGuess(p.uid);
      throw const RefereeError(403, "That key doesn't match");
    }
    return {'uid': uid, 'token': await tokens.customToken(uid)};
  }

  // --- Linked devices ---------------------------------------------------------

  /// Linking another device, on one already signed in: a fresh 8-character
  /// code for [moveLife] (a new code replaces the last one).
  Future<Doc> linkStart(Player p) => store.transaction((tx) async {
    final path = 'players/${p.uid}';
    final player = await tx.get(path);
    if (player == null || devicesOf(player).isEmpty) {
      throw const RefereeError(409, 'Duel is still connecting. Try again in a moment.');
    }
    if (player['linkCode'] case final String old) tx.delete('links/$old');
    final until = _now + moveLife.inMilliseconds;
    final code = await _newCode(tx, 'links', 8, {
      'uid': p.uid,
      'until': until,
      'expireAt': _clock().toUtc().add(moveLife),
    });
    tx.set(path, {...player, 'linkCode': code});
    return {'code': code, 'until': until};
  });

  /// On the device being linked: [code] from one already linked. This
  /// install ([installId], with its [restoreKey]) joins the player's
  /// devices; the others stay. Answers {uid, token}: sign in with the
  /// token. A 1.7 phone's move code works here too: then it's a move
  /// ([moveClaim]; the answer has `data` and `moved: true`).
  Future<Doc> linkClaim(
    Player p,
    String code, {
    String? installId,
    String? restoreKey,
    String? label,
    String? platform,
  }) async {
    final c = code.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    final install = _text(installId, 64);
    if (install == null) throw const RefereeError(400, 'Send {code, installId}');
    await _checkGuesses(p.uid);
    final link = c.length == 8 ? await store.get('links/$c') : null;
    if (link == null || (link['until']! as int) < _now) {
      final move = c.length == 8 ? await store.get('transfers/$c') : null;
      if (move != null && (move['until']! as int) >= _now) {
        return {...await moveClaim(p, c, installId: install, restoreKey: restoreKey), 'moved': true};
      }
      await _wrongGuess(p.uid);
      throw const RefereeError(404, 'No device with that code. Codes last 10 minutes.');
    }
    final uid = link['uid']! as String;
    if (uid == p.uid) throw const RefereeError(409, "That's this device's own code");
    final token = await tokens.customToken(uid);
    await store.transaction((tx) async {
      if (await tx.get('links/$c') == null) throw const RefereeError(409, 'That code was just used');
      tx.delete('links/$c');
      final player = await tx.get('players/$uid') ?? {};
      _addDevice(tx, uid, player, install, restoreKey: restoreKey, label: label, platform: platform);
    });
    return {'uid': uid, 'token': token};
  }

  /// [install] joins [uid]'s devices ([linkClaim], [Backups.gamesClaim]).
  void _addDevice(
    Tx tx,
    String uid,
    Doc player,
    String install, {
    String? restoreKey,
    String? label,
    String? platform,
  }) {
    final devices = devicesOf(player);
    final former = _formerOf(player)..remove(install);
    final kind = platforms.contains(platform) ? platform! : devices[install]?['platform'] ?? 'android';
    devices[install] = {
      ...?devices[install],
      'platform': kind,
      if (_text(label, 30) case final l?) 'label': l,
      if (restoreKey != null && restoreKey.length >= 16) 'restoreHash': hashKey(restoreKey),
      'added': _now,
      'seen': _now,
      'away': false,
    };
    _trim(devices, former, install);
    tx.set('players/$uid', _withDevices(player, devices, former)..remove('linkCode'));
  }

  /// Your devices, the one asking ([installId]) marked `you`, latest seen
  /// first: [{id, label, platform, seen, added, away, you}].
  Future<Doc> devices(Player p, {String? installId}) async {
    final player = await store.get('players/${p.uid}');
    return {'devices': _deviceList(player, installId)};
  }

  static List<Doc> _deviceList(Doc? player, String? installId) => [
    for (final MapEntry(key: id, value: d) in devicesOf(player).entries)
      {
        'id': id,
        'label': d['label'] ?? labelFor(d['platform']),
        'platform': d['platform'] ?? 'android',
        'seen': d['seen'] ?? 0,
        'added': d['added'] ?? 0,
        'away': d['away'] == true,
        'you': id == installId,
      },
  ]..sort((a, b) => (b['seen']! as int).compareTo(a['seen']! as int));

  /// Takes device [id] off your player: its next hello hears it, and it
  /// starts afresh as a new player. Answers the devices left.
  Future<Doc> removeDevice(Player p, String id, {String? installId}) => store.transaction((tx) async {
    final path = 'players/${p.uid}';
    final player = await tx.get(path);
    final devices = devicesOf(player);
    if (player == null || !devices.containsKey(id)) throw const RefereeError(404, 'No such device');
    devices.remove(id);
    final former = _formerOf(player)
      ..remove(id)
      ..add(id);
    final next = _withDevices(player, devices, former);
    tx.set(path, next);
    return {'devices': _deviceList(next, installId)};
  });

  // --- Moving (1.7 apps) --------------------------------------------------------

  /// Moving to a new phone, on the old one: keeps [data] (the account the
  /// phone saved, as JSON text) under a fresh 8-character code for
  /// [moveLife]. A new code replaces the last one.
  Future<Doc> moveStart(Player p, String data) => store.transaction((tx) async {
    if (data.length > maxMoveData) throw const RefereeError(413, 'Too much to move in one go');
    final path = 'players/${p.uid}';
    final player = await tx.get(path);
    if (player == null || devicesOf(player).isEmpty) {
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
  /// This install ([installId], with its new [restoreKey]) is the player's
  /// one device from now on; the others' next hello hears they moved.
  /// Answers {uid, token, data}: sign in with the token, load the data.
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
    final install = _text(installId, 64) ?? 'phone';
    await store.transaction((tx) async {
      if (await tx.get('transfers/$c') == null) throw const RefereeError(409, 'That code was just used');
      tx.delete('transfers/$c');
      final player = await tx.get('players/$uid') ?? {};
      final former = [
        for (final id in [..._formerOf(player), ...devicesOf(player).keys])
          if (id != install) id,
      ];
      final device = <String, Object?>{
        'platform': 'android',
        if (restoreKey != null && restoreKey.length >= 16) 'restoreHash': hashKey(restoreKey),
        'added': _now,
        'seen': 0,
        'away': true,
      };
      tx.set(
        'players/$uid',
        {
          ..._withDevices(player, {install: device}, former.toSet().toList()),
          'movedAt': _now,
        }..remove('moveCode'),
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
    'hearts': 'Hearts',
    'blitz': 'Blitz',
    'gops': 'Goofspiel',
    'bank': 'Bank!',
    'liars': "Liar's Dice",
    'sunk': 'Sunk',
    'bs': 'BS',
    'farkle': 'Farkle',
    'blackjack': 'Blackjack Showdown',
    'tourney': 'the poker tournament',
    'mahjong': 'Mahjong',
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
          surelyThere: true,
          // One notification per party on the phone: "your turn" takes
          // its place. Old news once the party has played on without you.
          tag: 'game-${match['party']}',
          ttl: startPushLife,
        ),
      );
    }
  }

  /// Someone asked for a rematch of [match] that the host hasn't started:
  /// the host hears who's asking, if their app is away (in the app, a
  /// notice follows the match). One notification per match on the phone
  /// (`tag`): each new ask replaces it, naming everyone so far, "Everyone"
  /// once all the others have.
  void _rematchPush(Tx tx, Doc match, Doc party) {
    final host = party['host'] as String?;
    final asked = ((match['rematch'] as List?) ?? const []).cast<String>();
    if (host == null || asked.contains(host)) return;
    final seats = (match['seats']! as List).cast<String>();
    final names = (match['names']! as List).cast<Object?>();
    final bots = (match['bots'] as List?) ?? const [];
    final members = ((party['members'] as List?) ?? const []).cast<String>();
    final others = [
      for (final (i, s) in seats.indexed)
        if (s != host && (i >= bots.length || bots[i] == null) && members.contains(s)) s,
    ];
    final askers = [
      for (final s in others)
        if (asked.contains(s)) '${names[seats.indexOf(s)] ?? 'Someone'}',
    ];
    if (askers.isEmpty) return;
    final game = gameNames[match['game']] ?? 'your game';
    final who = askers.length > 1 && askers.length == others.length
        ? 'Everyone is'
        : askers.length == 1
        ? '${askers.single} is'
        : '${askers.sublist(0, askers.length - 1).join(', ')} and ${askers.last} are';
    Outbox.queue(
      tx,
      Push(
        uid: host,
        title: 'Rematch?',
        body: '$who asking for a rematch of $game.',
        data: {'kind': 'rematch', 'party': '${party['id']}', 'match': '${match['id']}'},
        onlyIfAway: true,
        surelyThere: true,
        tag: 'rematch-${match['id']}',
        ttl: const Duration(minutes: 10),
      ),
    );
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
    // Their last turn ran out: whatever their app last said, nobody's
    // looking at this table, so this one goes out even to an app that
    // counts as open (one killed without a goodbye counts for minutes).
    final missed = ((match['timeouts'] as List?)?.elementAtOrNull(turn) as int? ?? 0) > 0;
    final deadline = match['deadline'] as int?;
    final left = deadline == null ? turnPushLeast : Duration(milliseconds: deadline - _now);
    Outbox.queue(
      tx,
      Push(
        uid: (match['seats']! as List)[turn]! as String,
        title: 'Your turn',
        body: 'Your move in ${gameNames[match['game']] ?? 'your game'}.',
        data: {'kind': 'turn', 'party': '${match['party']}', 'match': '${match['id']}'},
        onlyIfAway: !missed,
        noNote: true,
        // Replaces the last one for this party (and "started"), and isn't
        // worth having once the turn's clock has run out.
        tag: 'game-${match['party']}',
        ttl: left < turnPushLeast ? turnPushLeast : left,
      ),
    );
  }

  /// A "your turn" notification is kept for a phone that's out of reach
  /// until the turn runs out, and at least this long.
  static const turnPushLeast = Duration(seconds: 20);

  /// "Your party started…" is kept this long for a phone out of reach.
  static const startPushLife = Duration(minutes: 5);
}
