part of 'referee.dart';

/// The Tabletop helper a party has open (one at a time): the party's
/// `helper` {kind, panel, id, by, at}. Only the host opens one, moves it
/// to another panel (Bank!'s setup or its game, say) or closes it; every
/// member's app follows it (opens it, follows the panel, closes it with a
/// note). It closes by itself when the host leaves the party or a game
/// starts for the party; `helperEnded` {kind, by, why, at} says how it
/// went. A member can't open one, but can ask the host to
/// (`helperAsk` {by, kind, at}).
extension PartyHelpers on Referee {
  /// What a member's app runs on (shown by their name in the helpers).
  static const screens = {'phone', 'tablet', 'desktop'};

  /// A helper's id: short, lower case (the app knows which it has).
  static final _kind = RegExp(r'^[a-z][a-z0-9]{0,15}$');

  /// Notes what [p]'s app runs on, if it said and it changed. True if the
  /// party changed.
  bool _noteScreen(Doc party, Player p) {
    if (!screens.contains(p.screen)) return false;
    final all = {...((party['screens'] as Map?) ?? const {})};
    if (all[p.uid] == p.screen) return false;
    all[p.uid] = p.screen;
    party['screens'] = all;
    return true;
  }

  /// Closes the party's helper (the caller saves the party). [why]:
  /// `closed` (the host closed it), `left` (the host left the party),
  /// `game` (a game started for the party).
  void _endHelper(Doc party, String why) {
    final h = party['helper'];
    if (h is! Map) return;
    party['helper'] = null;
    party['helperEnded'] = {
      'kind': h['kind'],
      'id': h['id'],
      'by': (party['names'] as Map?)?[h['by']] ?? 'The host',
      'why': why,
      'at': _now,
    };
  }

  /// The host opens [body]'s `kind` (on `panel`), moves it to another
  /// panel, or (`kind` null) closes it (session `id`; without one, whatever
  /// is open, and a member's ask is cleared); a member sends `{ask: kind}`
  /// to ask the host for one. Returns the party.
  Future<Doc> partyHelper(Player p, String id, Doc body) => store.transaction((tx) async {
    final party = await tx.get('parties/$id');
    if (party == null) throw const RefereeError(404, 'That party has ended');
    final members = (party['members']! as List).cast<String>();
    if (!members.contains(p.uid)) throw const RefereeError(403, "You're not in this party");
    if (body.containsKey('ask')) {
      final kind = body['ask'];
      if (kind is! String || !_kind.hasMatch(kind)) throw const RefereeError(400, 'Which helper?');
      if (party['host'] == p.uid) throw const RefereeError(409, "You're the host: open it yourself");
      party['helperAsk'] = {'by': p.uid, 'kind': kind, 'at': _now};
      _put(tx, 'parties/$id', party);
      return party;
    }
    // A host whose phone has gone hands the crown on.
    if (party['host'] != p.uid) await _tidyParty(tx, party, by: p.uid);
    if (party['host'] != p.uid) throw const RefereeError(403, 'Only the host opens helpers for the party');
    final kind = body['kind'];
    final now = party['helper'] is Map ? party['helper']! as Map : null;
    if (kind == null) {
      // Closing one that's already gone (or another session's): nothing to
      // do. Without a session it's "not now" to a member's ask too.
      final session = body['id'];
      var changed = false;
      if (session == null && party['helperAsk'] != null) {
        party['helperAsk'] = null;
        changed = true;
      }
      if (now != null && (session is! String || session == now['id'])) {
        _endHelper(party, 'closed');
        changed = true;
      }
      if (changed) _put(tx, 'parties/$id', party);
      return party;
    }
    if (kind is! String || !_kind.hasMatch(kind)) throw const RefereeError(400, 'Which helper?');
    final panel = body['panel'];
    if (panel != null && (panel is! String || panel.length > 24)) {
      throw const RefereeError(400, 'Which panel?');
    }
    // One thing at a time: a game the party is playing comes first.
    final matchId = party['matchId'] as String?;
    final match = matchId == null ? null : await tx.get('matches/$matchId');
    if (match != null && match['status'] == 'live' && !_abandoned(match)) {
      throw const RefereeError(409, 'Your party is playing a game: finish it (or end it) first');
    }
    if (now != null && now['kind'] == kind) {
      if (now['panel'] == panel && now['by'] == p.uid) return party;
      party['helper'] = {...now, 'panel': panel, 'by': p.uid};
    } else {
      party['helper'] = {'kind': kind, 'panel': panel, 'id': _id(), 'by': p.uid, 'at': _now};
      party['helperAsk'] = null;
    }
    _put(tx, 'parties/$id', party);
    return party;
  });
}
