part of 'referee.dart';

/// Who's still there at the shared tables. A phone sitting at a cash or
/// blackjack table checks in every few seconds ([Presence.beatEvery]);
/// the referee keeps the last time per person in `here/{table}` (its own
/// document, so a check-in doesn't touch the table everyone watches). A
/// person whose phone has gone quiet ([Presence.goneAfter]: the app was
/// closed, killed, or lost its connection) doesn't hold the table up:
/// their turns are played for them at once and they're sat out, then
/// stood up after [Presence.goneForGood] (chips back), whenever the table
/// is next touched: anyone's check-in or move, the lobby, the hourly sweep
/// (nothing runs while nobody calls). Their own first call after that
/// finds them gone (never sat back down), and the table keeps a note
/// (`idle`: uid -> {at, chips}) so their app can say why. Apps too old to
/// check in are never in the list, and keep the old rules (their clocks
/// run out).
extension Presence on Referee {
  /// How often a phone at a table checks in.
  static const beatEvery = Duration(seconds: 5);

  /// Quiet this long and a person is taken to have gone: long enough for
  /// two check-ins in a row to be lost on the way, given that only some
  /// are saved ([saveEvery]).
  static const goneAfter = Duration(seconds: 20);

  /// A check-in is saved only once the last one saved is this old: a
  /// phone checks in every few seconds, and saving each one was most of
  /// what a shared table wrote. The time kept for a person who's here is
  /// then never more than [saveEvery] + [beatEvery] behind.
  static const saveEvery = Duration(seconds: 9);

  /// --- Apps that say how often they check in (`beat`, since 2.0) ---
  ///
  /// Checking in every few seconds was most of a table's calls and writes,
  /// to answer a question that only matters at one moment: is the person
  /// the table is waiting on still there? So a newer app checks in every
  /// [slowBeat], says so (`beat`, seconds, with each check-in), and shows
  /// up five seconds into any wait on it (its turn, a bet to place) that
  /// the person hasn't answered yet. The referee keeps `uid+` in `here/`
  /// (how long that person may stay quiet, ms) and judges them by [_gone]:
  /// quiet for longer than that, or waited on for [showUp] without a word
  /// since the wait began. That finds a phone that has gone about as soon
  /// as before (15 s into its turn; it was up to 20 s after its last
  /// check-in), for a fraction of the calls. A check-in without a `beat`
  /// puts that person back on the rules above: an older app (1.12), or a
  /// newer one whose listener has gone deaf and must poll. Both sit at
  /// one table.
  static const slowBeat = Duration(seconds: 20);

  /// A check-in from an app that says its `beat` is saved once the last
  /// one saved is this old (or older than the wait it answers).
  static const saveSlow = Duration(seconds: 45);

  /// Waited on this long with no check-in since the wait began: gone.
  static const showUp = Duration(seconds: 15);

  /// How long a person whose app checks in every [beat] seconds may stay
  /// quiet: the oldest a saved check-in gets, and two more lost on the way.
  static int allowance(int beat) => saveSlow.inMilliseconds + 3 * beat.clamp(5, 60) * 1000;

  /// The `beat` an app sent, if it's one (seconds).
  static int? beatOf(Object? b) => b is int && b > 0 ? b.clamp(5, 60) : null;

  /// How long [uid] may stay quiet at this table: [goneAfter], or what
  /// their app's `beat` allows.
  int _allowed(Doc here, String uid) {
    final a = here['$uid+'];
    return a is int && a > goneAfter.inMilliseconds ? a : goneAfter.inMilliseconds;
  }

  /// [uid]'s phone has gone: quiet for longer than it may be ([_allowed]),
  /// or, for an app that says its `beat`, [waitedSince] (the table began
  /// waiting on them then) is [showUp] ago and they haven't checked in
  /// since. Never for someone who has never checked in.
  bool _gone(Doc here, String uid, {int? waitedSince}) {
    final t = here[uid];
    if (t is! int) return false;
    if (_now - t > _allowed(here, uid)) return true;
    return here['$uid+'] is int &&
        waitedSince != null &&
        t < waitedSince &&
        _now - waitedSince > showUp.inMilliseconds;
  }

  /// Gone this long and they're stood up (chips back).
  static const goneForGood = Duration(minutes: 5);

  /// Notes of who was stood up for being away kept this long (at most
  /// [idleKept] of them per table).
  static const idleFor = Duration(days: 30);
  static const idleKept = 20;

  /// Check-ins for [table] (uid -> ms).
  Future<Doc> _hereAt(Tx tx, String table) async => {...?await tx.get('here/$table')}..remove('expireAt');

  /// Saves [table]'s check-ins. They go by themselves ([idleFor] after the
  /// last one: Firestore's auto-delete on `expireAt`), so a party's home
  /// table that's long gone doesn't leave its list behind for good.
  void _putHere(Tx tx, String table, Doc here) =>
      tx.set('here/$table', {...here, 'expireAt': _clock().toUtc().add(idleFor)});

  /// [uid]'s phone checked in at [table]. [device]: which of their
  /// devices (one player can sit at the table from a phone and a browser
  /// at once): kept as `uid:device` too, so one device stepping away
  /// doesn't sit them out while another is still here ([_stepAway]).
  /// Devices' entries are forgotten after a day; a person's own after
  /// [idleFor] (one still seated must stay judged by it).
  /// Saved only when the last one saved is [saveEvery] old ([always]:
  /// whatever its age, as on sitting down; it keeps no `beat`: the first
  /// check-in says). [keepBeat]: as they last said. [beat]: the app says how
  /// often it checks in (seconds): saved once the last is [saveSlow] old,
  /// or older than [waitedSince] (the table began waiting on them then:
  /// this is them showing up).
  void _checkIn(
    Tx tx,
    String table,
    Doc here,
    String uid, {
    String? device,
    bool always = false,
    int? beat,
    int? waitedSince,
    bool keepBeat = false,
  }) {
    // One player, two devices here, one of them an app that says no
    // `beat`: the other's still counts while it's here (else the two
    // would swap the rules, and write, at every check-in).
    final others = here.entries.any((e) {
      final k = e.key;
      if (!k.startsWith('$uid:') || !k.endsWith('+') || k == '$uid:$device+') return false;
      final at = here[k.substring(0, k.length - 1)];
      return at is int && e.value is int && _now - at <= (e.value! as int);
    });
    final allow = keepBeat || (beat == null && others)
        ? here['$uid+']
        : (beat == null ? null : allowance(beat));
    final every = allow == null ? saveEvery : saveSlow;
    bool fresh(Object? t) => t is int && t <= _now && _now - t < every.inMilliseconds;
    final last = here[uid];
    // (Only those judged by showing up: an app without a `beat` isn't.)
    final showsUp = allow != null && waitedSince != null && last is int && last < waitedSince;
    final sameBeat =
        here['$uid+'] == allow &&
        (keepBeat || device == null || (here['$uid:$device+'] != null) == (beat != null));
    if (!always && !showsUp && sameBeat && fresh(last) && (device == null || fresh(here['$uid:$device']))) {
      return;
    }
    here.removeWhere(
      (k, t) =>
          !k.endsWith('+') &&
          (t is! int || _now - t > (k.contains(':') ? const Duration(days: 1) : idleFor).inMilliseconds),
    );
    here.removeWhere((k, _) => k.endsWith('+') && !here.containsKey(k.substring(0, k.length - 1)));
    if (allow != null) {
      here['$uid+'] = allow;
    } else {
      here.remove('$uid+');
    }
    here[uid] = _now;
    if (device != null) {
      here['$uid:$device'] = _now;
      if (beat != null) {
        here['$uid:$device+'] = allowance(beat);
      } else if (!keepBeat) {
        here.remove('$uid:$device+');
      }
    }
    _putHere(tx, table, here);
  }

  /// [uid]'s phone says they've stepped away (a hidden desktop tab, "Are
  /// you still here?"): taken as gone quiet from now, so their turns are
  /// played for them and they're sat out at once, then stood up after
  /// [goneForGood] as for any quiet phone. Their next check-in is back.
  /// Another of their devices ([device] is the one stepping away) that
  /// checked in lately is still here: then nothing changes but this
  /// device's own entry (the two never fight over the seat).
  void _stepAway(Tx tx, String table, Doc here, String uid, {String? device}) {
    if (!here.containsKey(uid) || _gone(here, uid)) return;
    if (device != null) {
      here
        ..remove('$uid:$device')
        ..remove('$uid:$device+');
      final others = here.entries.any(
        (e) =>
            e.key.startsWith('$uid:') &&
            !e.key.endsWith('+') &&
            e.value is int &&
            _now - (e.value! as int) <= _allowed(here, uid),
      );
      if (others) {
        _putHere(tx, table, here);
        return;
      }
    }
    here[uid] = _now - _allowed(here, uid) - 1;
    _putHere(tx, table, here);
  }

  /// [uid] did something at [table] (a move, a bet): as good as a check-in,
  /// for an app that checks in (one that doesn't stays off the list).
  /// False if they'd been gone too long ([goneForGood]): not checked in;
  /// the caller stands them up instead (they're back too late).
  Future<bool> _sawAt(Tx tx, String table, String uid) async {
    final here = await _hereAt(tx, table);
    if (_quiet(here, uid, after: goneForGood)) return false;
    if (here.containsKey(uid)) _checkIn(tx, table, here, uid, keepBeat: true);
    return true;
  }

  /// Notes on the table [doc] that [uid] was stood up for being away
  /// ([chips]: what went back to their wallet, once known), so their app
  /// can say so. Cleared when they sit down again ([_forgetIdle]).
  void _noteIdle(Doc doc, String uid, {int? chips}) {
    final notes = {...?(doc['idle'] as Map?)?.cast<String, Object?>()}
      ..removeWhere((_, n) => n is! Map || _now - ((n['at'] as int?) ?? 0) > idleFor.inMilliseconds);
    final old = notes.remove(uid) as Map?;
    notes[uid] = {'at': old?['at'] ?? _now, 'chips': ?(chips ?? old?['chips'])};
    while (notes.length > idleKept) {
      notes.remove(notes.keys.first);
    }
    doc['idle'] = notes;
  }

  /// [uid] sat down: no longer stood up for being away.
  void _forgetIdle(Doc doc, String uid) {
    final notes = (doc['idle'] as Map?)?.cast<String, Object?>();
    if (notes == null || !notes.containsKey(uid)) return;
    doc['idle'] = {...notes}..remove(uid);
  }

  /// [uid] has a note that they were stood up for being away, without
  /// [chips] yet.
  bool _idleWithoutChips(Doc doc, String uid) {
    final n = (doc['idle'] as Map?)?[uid];
    return n is Map && n['chips'] == null;
  }

  /// [uid]'s phone has checked in before and has since gone quiet for
  /// [after].
  bool _quiet(Doc here, String uid, {Duration after = goneAfter}) {
    final t = here[uid];
    return t is int && _now - t > after.inMilliseconds;
  }

  /// Where [uid] is sitting at a shared table, other than [except] (a
  /// check-in key: `cash.<stake>` / `bj.<table>`): {kind, id, name}, or
  /// null. One seat at a time: a phone asks to leave it first.
  Future<Doc?> _seatedElsewhere(Tx tx, String uid, {String? except}) async {
    // Every table they could be at, in one go.
    await Referee._warm(tx, [
      for (final stake in CashStake.values)
        if (except != 'cash.${stake.name}') 'cash/${stake.name}',
      for (final table in bjTables)
        if (except != 'bj.${table.id}') 'bj/${table.id}',
      'players/$uid',
    ]);
    for (final stake in CashStake.values) {
      if (except == 'cash.${stake.name}') continue;
      final o = await tx.get('cash/${stake.name}');
      // A seat being cashed out after the hand doesn't count: they're free
      // to sit elsewhere now.
      if (o != null && CashTableState.fromJson(o).people.any((s) => s.id == uid && !s.leaving)) {
        return {'kind': 'cash', 'id': stake.name, 'name': stake.called};
      }
    }
    for (final table in bjTables) {
      if (except == 'bj.${table.id}') continue;
      final o = await tx.get('bj/${table.id}');
      final seats = (o?['seats'] as List?) ?? const [];
      if (seats.any((s) => s is Map && s['id'] == uid)) {
        return {'kind': 'bj', 'id': table.id, 'name': 'the Blackjack ${table.name.toLowerCase()}'};
      }
    }
    // A party's home table: found through where they're noted as sitting.
    final at = (await tx.get('players/$uid'))?['at'];
    final home = at is Map && at['kind'] == 'bj' ? at['id'] : null;
    if (home is String && homeTableParty(home) != null && except != 'bj.$home') {
      final seats = ((await tx.get('bj/$home'))?['seats'] as List?) ?? const [];
      if (seats.any((s) => s is Map && s['id'] == uid)) {
        return {'kind': 'bj', 'id': home, 'name': 'the home Blackjack table'};
      }
    }
    return null;
  }

  /// [_seatedElsewhere] for a lobby (asked every few seconds): read off
  /// where they're noted as sitting ([_noteSeats]), and that one table,
  /// rather than every table there is. Sitting down checks them all.
  Future<Doc?> _notedElsewhere(Tx tx, String uid) async {
    final player = await tx.get('players/$uid');
    // (Never said hello: never noted either.)
    if (player == null) return _seatedElsewhere(tx, uid);
    final at = player['at'];
    if (at is! Map || (at['kind'] != 'cash' && at['kind'] != 'bj') || at['id'] is! String) return null;
    final seats = ((await tx.get('${at['kind']}/${at['id']}'))?['seats'] as List?) ?? const [];
    return seats.any((s) => s is Map && s['id'] == uid && s['leaving'] != true)
        ? at.cast<String, Object?>()
        : null;
  }

  /// One seat at a time: refuses to sit [uid] while they're at another
  /// table (the app asks to leave that one first).
  Future<void> _oneSeat(Tx tx, String uid, String here) async {
    final at = await _seatedElsewhere(tx, uid, except: here);
    if (at != null) throw RefereeError(409, "You're still at ${at['name']}: leave it first");
  }

  /// Who sat at table [key] when this transaction first saved it (each
  /// save after that compares with the last).
  Future<Set<String>> _seatsBefore(Tx tx, String key, Future<Set<String>> Function() read) async {
    final seen = _txSeats[tx] ??= {};
    return seen[key] ??= await read();
  }

  static final _txSeats = Expando<Map<String, Set<String>>>();

  /// Notes where people sit on their `players/{uid}` (`at`: {kind, id,
  /// name}), so their other devices follow them to the table and away
  /// from it: only for those who sat down ([after] but not [before]) or
  /// got up; never on a check-in or a move.
  Future<void> _noteSeats(
    Tx tx,
    String key,
    String kind,
    String id,
    String name,
    Set<String> before,
    Set<String> after,
  ) async {
    _txSeats[tx]![key] = after;
    for (final uid in after.difference(before)) {
      await _seatAt(tx, uid, {'kind': kind, 'id': id, 'name': name});
    }
    for (final uid in before.difference(after)) {
      await _seatAt(tx, uid, null, was: (kind, id));
    }
  }

  /// Sets [uid]'s `at` (null: clears it, only if it's still [was]: they may
  /// have sat down elsewhere since).
  Future<void> _seatAt(Tx tx, String uid, Doc? at, {(String, String)? was}) async {
    final path = 'players/$uid';
    final player = await tx.get(path);
    // Never said hello (an old app, a test): no devices to follow.
    if (player == null) return;
    final old = player['at'];
    if (at == null) {
      if (old is! Map || (was != null && (old['kind'] != was.$1 || old['id'] != was.$2))) return;
      tx.set(path, {...player}..remove('at'));
      return;
    }
    if (old is Map && old['kind'] == at['kind'] && old['id'] == at['id']) return;
    tx.set(path, {...player, 'at': at});
  }
}
