part of 'referee.dart';

/// Two small things around a party's evening:
///
/// - [peekParty]: what an invite link leads to, before joining (the
///   first-run screen says whose party it is and what's on).
/// - The night's tally (`tally` on the party: {games, wins: {uid | bots:
///   n}, at, last: {game, won}}): who has won what since the party got
///   going, across games. It rides on the write that already clears
///   `playing` when a game ends ([Referee._save]), so it costs nothing
///   more. A party picked up again after [nightGap] starts a new night.
extension PartyNight on Referee {
  /// A tally older than this is last night's.
  static const nightGap = Duration(hours: 8);

  /// The key bots' wins are kept under.
  static const botsKey = 'bots';

  /// The party behind [code], for someone about to join: {host (name),
  /// face (the host's), size, full, game (its id, while one is on)}.
  /// Nothing else leaves the party doc. 404 as [Referee.joinParty] says it.
  Future<Doc> peekParty(Player p, String code) async {
    final clean = code.trim().toUpperCase();
    final c = clean.isEmpty ? null : await store.get('codes/$clean');
    final party = c == null ? null : await store.get('parties/${c['party']}');
    // (Counted: [Numbers].)
    _linkOpened(p.uid, dead: party == null);
    if (c == null) throw const RefereeError(404, 'No party with that code');
    if (party == null) throw const RefereeError(404, 'That party has ended');
    final host = party['host'];
    final members = (party['members'] as List?) ?? const [];
    return {
      'host': '${(party['names'] as Map?)?[host] ?? 'Player'}',
      'face': (party['avatars'] as Map?)?[host] ?? const <String, Object?>{},
      'size': members.length,
      'full': members.length >= Referee.maxPartySize && !members.contains(p.uid),
      if ((party['playing'] as Map?)?['game'] case final String game) 'game': game,
    };
  }

  /// [match] (the party's, just over) goes on [party]'s tally: a win for
  /// each winner (bots share one line), a game played either way. A game
  /// that was ended or abandoned doesn't count. The caller saves the party.
  void _nightTally(Doc party, Doc match) {
    final result = (match['result'] as Map?) ?? const {};
    final reason = result['reason'];
    final winners = ((result['winners'] as List?) ?? [?result['winner']]).whereType<int>().toList();
    if (reason == 'ended' || (winners.isEmpty && reason != 'draw')) return;
    final old = (party['tally'] as Map?) ?? const {};
    final at = old['at'];
    final fresh = at is! int || _now - at > nightGap.inMilliseconds;
    final wins = <String, Object?>{
      if (!fresh) ...((old['wins'] as Map?) ?? const {}).cast<String, Object?>(),
    };
    final seats = (match['seats'] as List?) ?? const [];
    final bots = (match['bots'] as List?) ?? const [];
    final left = (match['left'] as List?) ?? const [];
    final won = <String>{
      for (final i in winners)
        if (i >= 0 && i < seats.length)
          (i < bots.length && bots[i] != null) || left.contains(i) ? botsKey : '${seats[i]}',
    };
    for (final k in won) {
      wins[k] = (wins[k] is int ? wins[k]! as int : 0) + 1;
    }
    party['tally'] = {
      'games': (fresh || old['games'] is! int ? 0 : old['games'] as int) + 1,
      'wins': wins,
      'at': _now,
      'last': {'game': match['game'], 'won': won.toList()},
    };
  }
}
