part of 'referee.dart';

/// Who's really in a party, and keeping phones in step with it:
/// - a phone says hello to its party on launch and when it comes back
///   ([checkParty]): its version, name and face are updated if they
///   changed, and when it was last seen (at most once an hour: writes stay
///   lean);
/// - members whose phones have clearly gone (`players/{uid}`: `seen` /
///   `away` when the app keeps it; else the party's own `seen`; nothing
///   known = here) are listed in the party's `away`, left out of new games,
///   and hand the crown on to someone who's here;
/// - the party shows what it's playing (`playing`: match, game, names,
///   at), so someone who isn't seated (joined mid-game) still sees it;
/// - a game won't start for an app too old to play it ([_versionCheck]);
/// - a phone can fetch the game it's in, or watches ([getMatch]), when its
///   live documents have gone quiet;
/// - a person who misses two turns but was here moments ago (a locked
///   phone) gets a bot in their seat until they're back ([_graceStandIn]).
extension PartyPresence on Referee {
  /// In the background longer than this: away (left out of new games).
  static const awayFor = Duration(minutes: 10);

  /// `players/{uid}` not updated for this long (the app in front all that
  /// time, or the phone died): away.
  static const staleFor = Duration(hours: 12);

  /// No `players/{uid}` and the party hasn't seen the phone for this long:
  /// away (closed the app for good).
  static const goneFor = Duration(hours: 24);

  /// The party's `seen` for a phone is refreshed at most this often.
  static const seenEvery = Duration(hours: 1);

  /// Seen this recently and a missed turn gets a bot, not a forfeit.
  static const graceFor = Duration(minutes: 5);

  /// A phone saying hello to its party (launch, back from the background):
  /// its version, name and face if they changed; when it was last seen.
  /// Also hands the crown on if the host is clearly gone. 404 once the
  /// party has ended (the phone forgets it), 403 if you're not in it.
  Future<Doc> checkParty(Player p, String id) => store.transaction((tx) async {
    final party = await tx.get('parties/$id');
    if (party == null) throw const RefereeError(404, 'That party has ended');
    if (!(party['members']! as List).contains(p.uid)) {
      throw const RefereeError(403, "You're not in this party");
    }
    var changed = false;
    final names = party['names']! as Map;
    final name = Referee.cleanName(p.name);
    if (names[p.uid] != name) {
      names[p.uid] = name;
      changed = true;
    }
    final avatars = party['avatars']! as Map;
    if (!_sameJson(avatars[p.uid], p.avatar) && p.avatar.isNotEmpty) {
      avatars[p.uid] = p.avatar;
      changed = true;
    }
    final versions = {...((party['versions'] as Map?) ?? const {})};
    if (p.version.isNotEmpty && versions[p.uid] != p.version) {
      versions[p.uid] = p.version;
      party['versions'] = versions;
      changed = true;
    }
    if (_noteScreen(party, p)) changed = true;
    if (_seen(party, p.uid)) changed = true;
    if (await _tidyParty(tx, party, by: p.uid)) changed = true;
    if (changed) _put(tx, 'parties/$id', party);
    return party;
  });

  /// The match [p] is seated in, or watches (a member of its party who
  /// isn't seated: joined after it started), as the phones see it: {match,
  /// mine} (their own part, or null; never for a watcher). Only for a phone
  /// whose live documents went quiet; it writes nothing. `now` is the
  /// referee's time: a phone that opens the game mid-turn works out how
  /// much of the turn (`turnAt` to `deadline`) is left.
  Future<Doc> getMatch(Player p, String id) => store.transaction((tx) async {
    await Referee._warm(tx, ['matches/$id', 'matches/$id/hands/${p.uid}']);
    final match = await _match(tx, id);
    if (!(match['seats']! as List).contains(p.uid)) {
      final party = await tx.get('parties/${match['party']}');
      if (!((party?['members'] as List?) ?? const []).contains(p.uid)) _seat(match, p);
      return {'match': match, 'mine': null, 'now': _now};
    }
    return {'match': match, 'mine': await tx.get('matches/$id/hands/${p.uid}'), 'now': _now};
  });

  /// [p] isn't coming to the table just now (busy elsewhere in the app): a
  /// bot keeps their seat, as for a locked phone, until they're back
  /// ([rejoin]). Their stake rides with it. [idle]: the device playing it
  /// is the one stepping away (a hidden desktop tab, "Are you still
  /// here?"), so it doesn't count as playing it elsewhere; with [device]
  /// (the one stepping away), another of their devices still playing it
  /// keeps the seat (no bot: the two never fight over it).
  Future<Doc> standAside(Player p, String id, {bool idle = false, String? device}) => store.transaction((
    tx,
  ) async {
    final match = await _match(tx, id);
    final seat = _seat(match, p);
    if (match['status'] != 'live' || Referee._left(match).contains(seat) || _awayStandIn(match, seat)) {
      return match;
    }
    // Their other device (a browser, a tablet) is playing it: the seat is
    // theirs already.
    if ((!idle || device != null) &&
        _playingElsewhere(await tx.get('players/${p.uid}'), id, except: device)) {
      return match;
    }
    _graceStandIn(match, seat);
    final state = await Referee._state(tx, id);
    if (match['paused'] != null) {
      match['version'] = (match['version']! as int) + 1;
      await _save(tx, match);
    } else {
      await _commit(tx, match, onlineGames[match['game']]!, state, state, keepClock: match['turn'] != seat);
    }
    return match;
  });

  /// One of [player]'s devices (other than [except]) is in the app, at
  /// match [id].
  bool _playingElsewhere(Doc? player, String id, {String? except}) {
    final devices = player?['devices'];
    if (devices is! Map) return false;
    return devices.entries.where((e) => e.key != except).map((e) => e.value).any((d) {
      if (d is! Map || d['away'] == true) return false;
      final seen = d['seen'];
      final doing = d['doing'];
      return seen is int &&
          _now - seen < Outbox.presentFor.inMilliseconds + Outbox.slackOf(d) &&
          doing is Map &&
          doing['kind'] == 'match' &&
          doing['id'] == id;
    });
  }

  /// Notes that [uid]'s phone is here (at most once an hour, or when the
  /// party thought it gone). True if the
  /// party changed.
  bool _seen(Doc party, String uid) {
    final seen = {...((party['seen'] as Map?) ?? const {})};
    final last = seen[uid];
    // (Listed as away: here it is, whatever its last hello said.)
    final listed = ((party['away'] as List?) ?? const []).contains(uid);
    if (!listed && last is int && _now - last < seenEvery.inMilliseconds) return false;
    seen[uid] = _now;
    party['seen'] = seen;
    return true;
  }

  /// [uid]'s phone has clearly gone (see the class notes). Unknown: here.
  Future<bool> _goneFromParty(Tx tx, Doc party, String uid) async {
    final player = await tx.get('players/$uid');
    final theirs = player?['seen'];
    final ours = (party['seen'] as Map?)?[uid];
    final last = [
      if (theirs is int) theirs,
      if (ours is int) ours,
    ].fold<int?>(null, (a, b) => max(a ?? b, b));
    if (last == null) return false;
    final quiet = _now - last;
    if (theirs is int) {
      // Away is the app's own word, unless the party has seen it since.
      final away = player!['away'] == true && theirs >= (ours is int ? ours : 0);
      return quiet > (away ? awayFor : staleFor).inMilliseconds;
    }
    return quiet > goneFor.inMilliseconds;
  }

  /// Members whose phones have clearly gone.
  Future<List<String>> _awayMembers(Tx tx, Doc party) async {
    final members = (party['members']! as List).cast<String>();
    await Referee._warm(tx, [for (final m in members) 'players/$m']);
    return [
      for (final m in members)
        if (await _goneFromParty(tx, party, m)) m,
    ];
  }

  /// Updates the party's `away` list, and hands the crown on when the host
  /// is clearly gone ([by], whoever's asking, if they're here; else the
  /// first member who is). True if the party changed (the caller saves).
  Future<bool> _tidyParty(Tx tx, Doc party, {String? by}) async {
    final away = await _awayMembers(tx, party);
    var changed = false;
    if (jsonEncode(away) != jsonEncode((party['away'] as List?) ?? const [])) {
      party['away'] = away;
      changed = true;
    }
    final members = (party['members']! as List).cast<String>();
    if (away.contains(party['host'])) {
      final here = members.where((m) => !away.contains(m));
      final next = by != null && here.contains(by) ? by : here.firstOrNull;
      if (next != null) {
        Referee._crown(party, next);
        changed = true;
      }
    }
    return changed;
  }

  /// Who sits in a new game: the members whose phones are here (if that
  /// still makes a table the game can be played at; else everyone).
  /// Call after [_tidyParty].
  List<String> _seatedMembers(Doc party, OnlineGame game, int bots) {
    final members = (party['members']! as List).cast<String>();
    final away = ((party['away'] as List?) ?? const []).cast<String>();
    final here = members.where((m) => !away.contains(m)).toList();
    final n = here.length + bots;
    final ok = n >= game.minPlayers && n <= game.maxPlayers && (game.counts?.contains(n) ?? true);
    return ok && here.isNotEmpty ? here : members;
  }

  /// A game doesn't start while someone seated has an app older than the
  /// newest x.Y at the table (old and new may play it differently): it
  /// says who must update.
  void _versionCheck(Doc party, List<String> people) {
    final versions = (party['versions'] as Map?) ?? const {};
    (int, int)? xy(Object? v) {
      final parts = '${v ?? ''}'.split('.');
      if (parts.length < 2) return null;
      final a = int.tryParse(parts[0]), b = int.tryParse(parts[1]);
      return a == null || b == null ? null : (a, b);
    }

    bool older((int, int) a, (int, int) b) => a.$1 < b.$1 || a.$1 == b.$1 && a.$2 < b.$2;
    (int, int)? newest;
    for (final uid in people) {
      final v = xy(versions[uid]);
      if (v != null && (newest == null || older(newest, v))) newest = v;
    }
    if (newest == null) return;
    final names = party['names']! as Map;
    final behind = [
      for (final uid in people)
        if (xy(versions[uid]) case final v when v == null || older(v, newest)) '${names[uid] ?? 'Player'}',
    ];
    if (behind.isEmpty) return;
    final who = behind.length == 1
        ? behind.single
        : '${behind.sublist(0, behind.length - 1).join(', ')} and ${behind.last}';
    throw RefereeError(
      409,
      '$who ${behind.length == 1 ? 'needs' : 'need'} the latest Duel (${newest.$1}.${newest.$2}) to play: '
      'update from the store, then try again',
    );
  }

  /// The first app version that plays each game added since online play
  /// began (older apps don't have it: they're asked to update), or whose
  /// rules changed since (Sunk's second rules: 1.10.0; the card games that
  /// stopped giving phones the deck's seed: 1.14.0).
  static const gameSince = {
    'blackjack': (1, 8, 2),
    'farkle': (1, 9, 0),
    'sunk': (1, 10, 0),
    'tourney': (1, 10, 0),
    // Their phones no longer get the deck's seed.
    'crazy8': (1, 14, 0),
    'gofish': (1, 14, 0),
    // Two players are dealt 13 each (they used to draw them one by one).
    'spades': (1, 15, 0),
    'hearts': (1, 16, 0),
    'blitz': (1, 14, 0),
    'mahjong': (1, 16, 0),
    // Poker as five-card draw (option `game: draw`), whichever table.
    'draw': (1, 16, 0),
  };

  /// Version [v] of the app is older than [since] (or unknown).
  static bool _older(Object? v, (int, int, int) since) {
    final p = [for (final x in '${v ?? ''}'.split('.')) int.tryParse(x) ?? 0];
    if (p.length < 3) return true;
    final (a, b, c) = since;
    return p[0] != a ? p[0] < a : (p[1] != b ? p[1] < b : p[2] < c);
  }

  /// Whoever joins now would watch the game that's on, and an app from
  /// before the card games stopped giving phones the deck's seed can't
  /// follow one that doesn't: it's asked to update first.
  void _watchCheck(Doc party, Player p) {
    final playing = party['playing'];
    if (playing is! Map) return;
    final since = playing['poker'] == 'draw'
        ? gates['draw']
        : playing['veiled'] == true
        ? gates[playing['game']]
        : null;
    if (since == null || !_older(p.version, since)) return;
    throw RefereeError(
      409,
      'They\'re playing a game that needs the latest Duel (${since.$1}.${since.$2}.${since.$3}): '
      'update from the store, then join',
    );
  }

  static bool _isDraw(Object? options) => options is Map && options['game'] == 'draw';

  /// [gameId] is newer than someone's app: it won't start for them.
  void _gameVersionCheck(Doc party, List<String> people, String gameId, {Object? options}) {
    final since = _isDraw(options) ? gates['draw'] : gates[gameId];
    if (since == null) return;
    final versions = (party['versions'] as Map?) ?? const {};
    final names = party['names']! as Map;
    final behind = [
      for (final uid in people)
        if (_older(versions[uid], since)) '${names[uid] ?? 'Player'}',
    ];
    if (behind.isEmpty) return;
    final who = behind.length == 1
        ? behind.single
        : '${behind.sublist(0, behind.length - 1).join(', ')} and ${behind.last}';
    throw RefereeError(
      409,
      '$who ${behind.length == 1 ? 'needs' : 'need'} the latest Duel (${since.$1}.${since.$2}.${since.$3}) for '
      'this game: update from the store, then try again',
    );
  }

  /// What the party is playing, for members not seated in it.
  void _nowPlaying(Doc party, Doc match) => party['playing'] = {
    'match': match['id'],
    'game': match['game'],
    // (Only this kind needs a new enough app to watch: [_watchCheck].)
    if ((match['state'] as Map?)?['v'] == 2) 'veiled': true,
    if (_isDraw(match['options'])) 'poker': 'draw',
    'names': [
      for (final (i, n) in (match['names']! as List).indexed)
        if ((match['bots']! as List)[i] == null) n,
    ],
    'at': _now,
  };

  /// [seat] did something in [match] (a move, a claim, coming back).
  void _active(Doc match, int seat) {
    final n = (match['seats']! as List).length;
    final active = [...((match['active'] as List?) ?? List.filled(n, match['createdAt'] ?? _now))];
    if (seat < active.length) active[seat] = _now;
    match['active'] = active;
  }

  /// [seat]'s person was here moments ago: they moved lately, or their app
  /// says it's in front (or went to the background moments ago).
  Future<bool> _recentlyHere(Tx tx, Doc match, int seat) async {
    final active = (match['active'] as List?)?[seat] ?? match['createdAt'];
    if (active is int && _now - active < graceFor.inMilliseconds) return true;
    final player = await tx.get('players/${(match['seats']! as List)[seat]}');
    final seen = player?['seen'];
    if (seen is! int) return false;
    final quiet = _now - seen;
    return player!['away'] == true ? quiet < graceFor.inMilliseconds : quiet < staleFor.inMilliseconds;
  }

  /// A bot plays [seat] while its person's phone is away (locked, say);
  /// it's theirs again the moment they're back ([rejoin], or a move).
  void _graceStandIn(Doc match, int seat) {
    final standIns = Referee._standIns(match);
    standIns['$seat'] = {
      'name': (match['names']! as List)[seat],
      'look': const ['cap', 'shades', 'fin', 'spiky'][_rng.nextInt(4)],
      'difficulty': 'normal',
      'away': _now,
    };
    match['standIns'] = standIns;
    (match['timeouts']! as List)[seat] = 0;
  }

  /// A bot is playing [seat] only while its person is away (not left).
  bool _awayStandIn(Doc match, int seat) => ((match['standIns'] as Map?)?['$seat'] as Map?)?['away'] != null;

  /// The same JSON, whatever order the keys come in (Firestore's own).
  static bool _sameJson(Object? a, Object? b) {
    if (a is Map && b is Map) {
      return a.length == b.length && a.keys.every((k) => b.containsKey(k) && _sameJson(a[k], b[k]));
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_sameJson(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }
}
