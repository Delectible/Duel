part of 'referee.dart';

/// Players flag each other: `POST /v1/report {uid, reason, where: {kind,
/// id}}` from a party, a party's game or a shared table. The referee
/// checks they really are there together (one read, which also gives the
/// name the reporter was looking at) and keeps `reports/{about}_{by}_{day}`
/// {about, aboutName, by, byName, reason, where: {kind, id, label}, at,
/// open, expireAt}: one per reporter per player per day, gone after
/// [reportLife] (Firestore's TTL). Nobody reads them but the moderators,
/// through the referee; the reported player is never told.
extension Reports on Referee {
  static const reportLife = Duration(days: 30);

  /// Why: their name, how they play (cheating, stalling), anything else.
  static const reasons = {'name', 'play', 'other'};

  /// Reports one player may send in an hour (per instance).
  static const maxPerHour = 6;

  Future<Doc> report(Player p, Doc b) async {
    final about = b['uid'], reason = b['reason'], where = b['where'];
    if (about is! String || about.isEmpty || !reasons.contains(reason) || where is! Map) {
      throw const RefereeError(400, 'Send {uid, reason, where: {kind, id}}');
    }
    final kind = where['kind'], id = where['id'];
    if (kind is! String || id is! String || id.isEmpty || id.length > 80 || id.contains('/')) {
      throw const RefereeError(400, 'Send {uid, reason, where: {kind, id}}');
    }
    if (about == p.uid) throw const RefereeError(400, "That's you");
    final sent = (_reportsSent[this] ??= {});
    final mine = (sent[p.uid] ??= [])..removeWhere((t) => _now - t > 3600000);
    if (mine.length >= maxPerHour) {
      throw const RefereeError(429, "That's a lot of reports. Give it a while.");
    }
    if (sent.length > 5000) sent.removeWhere((_, times) => times.every((t) => _now - t > 3600000));

    // Where they are together, and the name showing there.
    const gone = RefereeError(404, "They're not here any more");
    String? name, label, myName;
    switch (kind) {
      case 'party':
        final party = await store.get('parties/$id');
        final members = (party?['members'] as List?) ?? const [];
        if (!members.contains(p.uid) || !members.contains(about)) throw gone;
        name = (party!['names'] as Map?)?[about] as String?;
        myName = (party['names'] as Map?)?[p.uid] as String?;
        label = 'Party ${party['code']}';
      case 'match':
        final match = await store.get('matches/$id');
        final seats = (match?['seats'] as List?) ?? const [];
        if (!seats.contains(p.uid) || !seats.contains(about)) throw gone;
        final names = (match!['names'] as List?) ?? const [];
        final at = seats.indexOf(about);
        name = at < names.length ? '${names[at]}' : null;
        final me = seats.indexOf(p.uid);
        myName = me < names.length ? '${names[me]}' : null;
        label = '${match['game']} game';
      case 'cash' || 'bj':
        final table = await store.get('$kind/$id');
        final seats = ((table?['seats'] as List?) ?? const []).whereType<Map<Object?, Object?>>();
        final seat = seats.where((s) => s['id'] == about && s['bot'] != true && !about.startsWith('bot:'));
        // Someone watching isn't seated: then it's the name their phone sent.
        myName = seats.where((s) => s['id'] == p.uid).firstOrNull?['name'] as String?;
        if (seat.isEmpty) throw gone;
        name = seat.first['name'] as String?;
        label = kind == 'cash' ? 'Cash table $id' : 'Blackjack $id';
      default:
        throw const RefereeError(400, 'Reports come from a party, a game or a table');
    }
    mine.add(_now);
    final now = _clock().toUtc();
    final day = '${now.year}${'${now.month}'.padLeft(2, '0')}${'${now.day}'.padLeft(2, '0')}';
    final path = 'reports/${about}_${p.uid}_$day';
    final tell = await _modsToPing(p.uid);
    return store.transaction((tx) async {
      // Once a day per player is plenty: the second says thanks too.
      if (await tx.get(path) != null) return {'ok': true, 'already': true};
      tx.set(path, {
        'about': about,
        'aboutName': name ?? 'Player',
        'by': p.uid,
        'byName': myName ?? Referee.cleanName(p.name),
        'reason': reason,
        'where': {'kind': kind, 'id': id, 'label': label},
        'at': _now,
        'open': true,
        'expireAt': now.add(reportLife),
      });
      _pingMods(tx, tell, label ?? 'a table');
      return {'ok': true};
    });
  }

  /// Marks reports [ids] dealt with ([how]: dismissed, or the action
  /// taken) or, with [open], puts them back in the queue. How many.
  Future<int> closeReports(
    Iterable<String> ids, {
    required String by,
    required String how,
    bool open = false,
  }) => store.transaction((tx) async {
    var n = 0;
    for (final id in ids) {
      final r = await tx.get('reports/$id');
      if (r == null || (r['open'] == true) == open) continue;
      final next = {...r, 'open': open}..remove('closed');
      if (!open) next['closed'] = {'at': _now, 'by': by, 'how': how};
      tx.set('reports/$id', next);
      n++;
    }
    return n;
  });
}

final _reportsSent = Expando<Map<String, List<int>>>('reports');
