part of 'referee.dart';

/// What the moderators hold against a player, and the words they block
/// in names. One private document, `config/moderation` (the dashboard
/// reads it through the referee):
///
/// - `words`, `allow`: more names to block or to let through
///   ([NameScreen]);
/// - `players`: uid -> {`sus`: {until, at, by, byName, reason}, `name`:
///   {as, was, until, at, by, byName}}. `until` is a time in ms, or 0:
///   until a moderator lifts it.
///
/// **Suspended** (`sus`): no playing with other people: making or joining
/// a party, sitting at a shared table, inviting, adding friends,
/// reporting ([_withOthers]). Bot games, pips, devices and everything
/// offline carry on. **Name reset** (`name`): everyone sees `as` instead
/// of the name their phone sends, until it's lifted.
///
/// No scheduler: both are checked when the player next calls
/// ([screened], on every call through [api]), against this instance's
/// copy of the document (read at most every [configFresh], so a move
/// never costs a read), and simply stop counting once `until` has passed.
/// The player's own `players/{uid}.held` ({play, name, nameUntil}) says
/// the same to their app.
extension Sanctions on Referee {
  static const configPath = 'config/moderation';

  /// How long an instance trusts its copy of [configPath]. An instance
  /// that didn't make a change itself hears of it within this.
  static const configFresh = Duration(minutes: 2);

  /// Most words in each of the moderators' lists.
  static const maxWords = 300;

  /// The moderators' document as this instance has it (never null).
  Future<Doc> modConfig({bool fresh = false}) async {
    final c = _modConfigs[this];
    if (!fresh && c != null && _now - c.at < configFresh.inMilliseconds) return c.doc;
    _takeConfig(await store.get(configPath) ?? const {});
    return _modConfigs[this]!.doc;
  }

  void _takeConfig(Doc doc) {
    _modConfigs[this] = (doc: doc, at: _now);
    NameScreen.shared = NameScreen(block: _strings(doc['words']), allow: _strings(doc['allow']));
  }

  static List<String> _strings(Object? v) => [...((v as List?) ?? const []).whereType<String>()];

  static Map<String, Doc> _held(Doc config) => {
    for (final e in ((config['players'] as Map?) ?? const {}).entries)
      if (e.value is Map) '${e.key}': {...(e.value as Map).cast<String, Object?>()},
  };

  /// [part] (a `sus` or `name` entry) if it still counts.
  Doc? _stillOn(Object? part) {
    if (part is! Map) return null;
    final until = part['until'];
    if (until is int && until != 0 && until <= _now) return null;
    return part.cast<String, Object?>();
  }

  /// What's held against [uid] right now, from this instance's copy (call
  /// [modConfig] first for a fresh one): {sus?, name?}, empty for nothing.
  Doc heldAgainst(String uid) {
    final e = ((_modConfigs[this]?.doc['players'] as Map?) ?? const {})[uid];
    if (e is! Map) return const {};
    return {'sus': ?_stillOn(e['sus']), 'name': ?_stillOn(e['name'])};
  }

  /// Everyone with something held against them now: uid -> {sus?, name?}.
  Map<String, Doc> get heldNow => {
    for (final uid in _held(_modConfigs[this]?.doc ?? const {}).keys)
      if (heldAgainst(uid) case final h when h.isNotEmpty) uid: h,
  };

  /// Calls that put you with other people: what a suspension refuses.
  static final _sits = RegExp(r'^v1/(cash|bj)/[^/]+/sit$');
  static bool _withOthers(String path) =>
      const {'v1/parties', 'v1/parties/join', 'v1/invite', 'v1/friends/add', 'v1/report'}.contains(path) ||
      _sits.hasMatch(path);

  /// "for 3 more hours", "for now" (until a moderator lifts it).
  static String _span(int until, int now) {
    if (until == 0) return 'for now';
    final min = ((until - now) / 60000).ceil();
    if (min < 90) return 'for $min more ${min == 1 ? 'minute' : 'minutes'}';
    final hours = (min / 60).round();
    if (hours < 48) return 'for $hours more hours';
    return 'for ${(hours / 24).round()} more days';
  }

  /// Every call through [api] comes past here first, as [p] with its JSON
  /// [body] to [path] (`v1/…`). A suspended player is turned down for
  /// anything with other people (403, in plain words; `suspended: {until}`
  /// beside it for apps that know); a player whose name was reset comes
  /// out with that name (in [body] too). Also the place the notice's own
  /// end is noticed. Costs nothing but the read every [configFresh].
  Future<Player> screened(Player p, Doc body, String path) async {
    try {
      await modConfig();
    } on Object {
      // Firestore hiccup: carry on with the copy we have, ask again soon.
      final c = _modConfigs[this];
      _modConfigs[this] = (
        doc: c?.doc ?? const {},
        at: _now - configFresh.inMilliseconds + const Duration(seconds: 20).inMilliseconds,
      );
    }
    final until = _notices[this]?.doc?['until'];
    if (until is int && until <= _now) await notice(fresh: true);
    await _featureGate(path);
    final held = heldAgainst(p.uid);
    if (held.isEmpty) return p;
    if (held['sus'] case final Doc sus when _withOthers(path)) {
      final until = sus['until'] is int ? sus['until']! as int : 0;
      throw RefereeError(
        403,
        'A moderator has paused your games with other people ${_span(until, _now)}. '
        'You can still play the bots.',
        {
          'suspended': {'until': until},
        },
      );
    }
    final name = (held['name'] as Doc?)?['as'];
    if (name is! String) return p;
    if (body.containsKey('name')) body['name'] = name;
    return Player(uid: p.uid, name: name, avatar: p.avatar, version: p.version, screen: p.screen);
  }

  /// Changes what's held against [uid] ([change] edits their entry) in
  /// the document and on their own `players/{uid}.held`; entries that have
  /// run out are dropped on the way. Answers the entry and their player
  /// (as it was before).
  Future<({Doc entry, Doc? player})> _hold(
    String uid,
    void Function(Doc entry, Doc? player) change, {
    void Function(Doc config)? also,
    void Function(Tx tx, Doc? player, Doc entry)? after,
  }) => store.transaction((tx) async {
    final config = {...?await tx.get(configPath)};
    final player = await tx.get('players/$uid');
    final players = _held(config);
    final entry = players[uid] ?? <String, Object?>{};
    change(entry, player);
    players[uid] = entry;
    for (final e in players.values) {
      e.removeWhere((k, v) => _stillOn(v) == null);
    }
    players.removeWhere((_, e) => e.isEmpty);
    config['players'] = players;
    also?.call(config);
    config['at'] = _now;
    tx.set(configPath, config);
    final left = players[uid] ?? const <String, Object?>{};
    if (player != null) {
      final sus = left['sus'] as Doc?, name = left['name'] as Doc?;
      final next = {...player}..remove('held');
      if (sus != null || name != null) {
        next['held'] = {
          if (sus != null) 'play': sus['until'] ?? 0,
          if (name != null) ...{'name': name['as'], 'nameUntil': name['until'] ?? 0},
        };
      }
      after?.call(tx, next, left);
      tx.set('players/$uid', next);
    }
    _takeConfig(config);
    return (entry: left, player: player);
  });

  int _until(int hours) => hours <= 0 ? 0 : _now + Duration(hours: hours).inMilliseconds;

  /// Suspends [uid] for [hours] (0: until lifted): see [Sanctions]. They
  /// leave their party and their seat at a shared table as if they'd left
  /// (chips back). Answers {uid, name, until, left: [...]}.
  Future<Doc> modSuspend(
    String uid, {
    required int hours,
    required String by,
    required String byName,
    String? reason,
  }) async {
    final until = _until(hours);
    final r = await _hold(uid, (entry, player) {
      entry['sus'] = {
        'until': until,
        'at': _now,
        'by': by,
        'byName': byName,
        'reason': ?reason,
        'who': ?player?['name'],
        // Their installs: a new player from one of them is held too.
        if (_installsOf(player) case final ids when ids.isNotEmpty) 'devices': ids,
      };
    });
    return {
      'uid': uid,
      'name': r.player?['name'],
      'until': until,
      'hours': hours,
      'left': await _takeAway(uid, r.player, party: true),
    };
  }

  /// Out of their shared-table seat (and, with [party], their party):
  /// where from.
  Future<List<String>> _takeAway(String uid, Doc? player, {bool party = false}) async {
    final left = <String>[];
    final at = player?['at'];
    if (at is Map && at['kind'] is String && at['id'] is String) {
      try {
        await modStandUp('${at['kind']}:${at['id']}', uid);
        left.add('${at['kind']}:${at['id']}');
      } on RefereeError {
        // Not there any more.
      }
    }
    final id = player?['party'];
    if (party && id is String) {
      try {
        await modKick(id, uid);
        left.add('party:$id');
      } on RefereeError {
        // Not in it any more.
      }
    }
    return left;
  }

  /// Lifts [uid]'s suspension (404 if there's none).
  Future<Doc> modUnsuspend(String uid) async {
    await modConfig(fresh: true);
    if (heldAgainst(uid)['sus'] == null) throw const RefereeError(404, "They're not suspended");
    // (And whoever shares it through a device: [DeviceHold].)
    final family = _family(uid);
    final r = await _hold(uid, (entry, _) => entry.remove('sus'));
    for (final other in family) {
      await _hold(other, (entry, _) => entry.remove('sus'));
    }
    return {'uid': uid, 'name': r.player?['name'], if (family.isNotEmpty) 'also': family};
  }

  /// Resets [uid]'s name: everyone sees a neutral one for [days] (0: until
  /// lifted), whatever their phone sends. It changes at once for friends
  /// and in their party; at a shared table they're stood up (chips back),
  /// and sit down again under the new name. With [block] the old name
  /// joins the blocked words, for everyone. Answers {uid, was, name,
  /// until, left}.
  Future<Doc> modResetName(
    String uid, {
    required int days,
    required String by,
    required String byName,
    bool block = false,
    String? reason,
  }) async {
    final until = _until(days * 24);
    final name = NameScreen.neutral(uid);
    String? was;
    final r = await _hold(
      uid,
      (entry, player) {
        // A second reset keeps the name it first replaced.
        final before = _stillOn(entry['name'])?['was'];
        was = before is String ? before : player?['name'] as String?;
        entry['name'] = {
          'as': name,
          'was': ?was,
          'until': until,
          'at': _now,
          'by': by,
          'byName': byName,
          'reason': ?reason,
        };
      },
      also: (config) {
        final word = NameScreen.letters(was ?? '');
        if (!block || word.length < 3) return;
        config['words'] = {..._strings(config['words']), word}.take(maxWords).toList();
      },
      after: (tx, player, _) => player?['name'] = name,
    );
    final partyId = r.player?['party'];
    if (partyId is String) {
      await store.transaction((tx) async {
        final party = await tx.get('parties/$partyId');
        final names = party?['names'];
        if (party == null || names is! Map || !names.containsKey(uid)) return;
        names[uid] = name;
        _put(tx, 'parties/$partyId', party);
      });
    }
    return {
      'uid': uid,
      'was': was,
      'name': name,
      'until': until,
      'days': days,
      'blocked': block,
      'left': await _takeAway(uid, r.player),
    };
  }

  /// Gives [uid] their own name back (404 if it wasn't reset).
  Future<Doc> modUnlockName(String uid) async {
    await modConfig(fresh: true);
    final lock = heldAgainst(uid)['name'] as Doc?;
    if (lock == null) throw const RefereeError(404, "Their name isn't reset");
    await _hold(
      uid,
      (entry, _) => entry.remove('name'),
      // Their phone sends it again with its next hello anyway.
      after: (tx, player, _) {
        if (player != null && player['name'] == lock['as'] && lock['was'] is String) {
          player['name'] = Referee.cleanName(lock['was']! as String);
        }
      },
    );
    return {'uid': uid, 'name': lock['was'], 'was': lock['as']};
  }

  /// Adds to and takes from the moderators' words: [block] / [unblock]
  /// the names to catch, [allow] / [unallow] the ones to let through.
  /// Answers both lists.
  Future<Doc> modWords({
    Iterable<String> block = const [],
    Iterable<String> unblock = const [],
    Iterable<String> allow = const [],
    Iterable<String> unallow = const [],
  }) => store.transaction((tx) async {
    final config = {...?await tx.get(configPath)};
    List<String> edit(Object? list, Iterable<String> add, Iterable<String> drop) {
      String word(String w) => NameScreen.letters(w);
      final gone = drop.map(word).toSet();
      final all = {
        ..._strings(list),
        ...add.map(word).where((w) => w.length >= 2 && w.length <= 20),
      }.where((w) => !gone.contains(w)).toList()..sort();
      if (all.length > maxWords) throw const RefereeError(409, 'That list holds $maxWords words');
      return all;
    }

    config['words'] = edit(config['words'], block, unblock);
    config['allow'] = edit(config['allow'], allow, unallow);
    config['at'] = _now;
    tx.set(configPath, config);
    _takeConfig(config);
    return {'words': config['words'], 'allow': config['allow']};
  });

  /// What a name would show as, and why: {name, shown, ok, caught}.
  Future<Doc> modNameCheck(String name) async {
    await modConfig();
    final tidy = NameScreen.tidy(name);
    return {
      'name': tidy,
      'shown': Referee.cleanName(tidy),
      'ok': NameScreen.shared.ok(tidy),
      'caught': NameScreen.shared.caught(tidy),
    };
  }
}

final _modConfigs = Expando<({Doc doc, int at})>('moderation');
