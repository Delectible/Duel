part of 'referee.dart';

/// What a moderator can do to what's being played (the dashboard's
/// actions; `ModDesk` checks who's asking and logs each one). Every action
/// goes through the referee's own steps, so pips move exactly as they do
/// in play: an ended game gives the people still in their stakes back, a
/// player stood up from a table gets their chips back.
///
/// Documents:
/// - `config/notice`: {message, paused, at, by, until?}: a maintenance
///   message the phones show; with `paused`, no new games start and nobody
///   new sits at the shared tables (games already going carry on). With
///   `until` (ms) it clears itself: gone on the first call after that
///   ([Sanctions.screened] looks on every call), and newer apps stop
///   showing it on the dot.
/// - `config/moderation`: see [Sanctions]. `reports/{id}`: see [Reports].
extension Moderation on Referee {
  static const noticePath = 'config/notice';

  /// How long a phone-facing check trusts the notice it read last.
  static const noticeFresh = Duration(seconds: 30);

  /// The maintenance notice, or null (read at most every [noticeFresh]).
  Future<Doc?> notice({bool fresh = false}) async {
    final cached = _notices[this];
    if (!fresh && cached != null && _now - cached.at < noticeFresh.inMilliseconds) return cached.doc;
    var doc = await store.get(noticePath);
    final until = doc?['until'];
    if (until is int && until <= _now) {
      // Its time is up: gone for the phones too.
      await store.transaction((tx) async => tx.delete(noticePath));
      doc = null;
    }
    _notices[this] = (doc: doc, at: _now);
    return doc;
  }

  /// Refuses to start anything new while new games are paused.
  Future<void> _modGate() async {
    final n = await notice();
    if (n == null || n['paused'] != true) return;
    final message = '${n['message'] ?? ''}'.trim();
    throw RefereeError(503, message.isEmpty ? 'New games are paused for a moment. Try again soon.' : message);
  }

  /// Sets (or with an empty [message] and no [paused], clears) the notice.
  /// With [minutes] it clears itself after that long.
  Future<Doc?> setNotice({
    required String message,
    required bool paused,
    required String by,
    int? minutes,
  }) async {
    final text = message.trim();
    final doc = text.isEmpty && !paused
        ? null
        : <String, Object?>{
            'message': text.length > 280 ? text.substring(0, 280) : text,
            'paused': paused,
            'at': _now,
            'by': by,
            if (minutes != null && minutes > 0) 'until': _now + minutes * 60000,
          };
    await store.transaction((tx) async {
      if (doc == null) {
        tx.delete(noticePath);
      } else {
        tx.set(noticePath, doc);
      }
    });
    _notices[this] = (doc: doc, at: _now);
    return doc;
  }

  /// Ends the party's live game (stakes back for those still in) and
  /// closes the party (its code stops working).
  Future<Doc> modEndParty(String id) => store.transaction((tx) async {
    final party = await tx.get('parties/$id');
    if (party == null) throw const RefereeError(404, 'No such party');
    final deck = await tx.get('deck/$id');
    final matchId = party['matchId'] as String?;
    final match = matchId == null ? null : await tx.get('matches/$matchId');
    var ended = false;
    if (match != null && match['status'] == 'live') {
      _end(match);
      await _save(tx, match);
      ended = true;
    }
    tx.delete('parties/$id');
    tx.delete('codes/${party['code']}');
    _dropTools(tx, id, party['members'], deck);
    return {
      'party': id,
      'code': party['code'],
      'members': party['members'],
      'endedMatch': ended ? matchId : null,
    };
  });

  /// A party's scoreboard, chip bank, shared helpers and shared deck (and
  /// everyone's hand of it).
  void _dropTools(Tx tx, String id, Object? members, Doc? deck) {
    tx.delete('boards/$id');
    tx.delete('chips/$id');
    tx.delete('tools/$id');
    tx.delete('deck/$id');
    tx.delete('deckSecrets/$id');
    final hands = {
      ...((members as List?) ?? const []).whereType<String>(),
      ...((deck?['members'] as List?) ?? const []).whereType<String>(),
    };
    for (final m in hands) {
      tx.delete('deck/$id/hands/$m');
    }
  }

  /// A scoreboard or deck left behind by a party that's gone ([doc] is
  /// what was found: a deck lists its members).
  Future<void> forgetPartyTools(String id, Doc doc) =>
      store.transaction((tx) async => _dropTools(tx, id, doc['members'], await tx.get('deck/$id')));

  /// Forgets the cash-table cards of whoever in [ids] isn't seated at
  /// [stake] any more; how many.
  Future<int> forgetCashHands(CashStake stake, List<String> ids) => store.transaction((tx) async {
    final doc = await tx.get('cash/${stake.name}');
    final seated = doc == null
        ? const <String>{}
        : {for (final s in CashTableState.fromJson(doc).seats.nonNulls) s.id};
    var n = 0;
    for (final id in ids) {
      if (seated.contains(id)) continue;
      tx.delete('cash/${stake.name}/hands/$id');
      n++;
    }
    return n;
  });

  /// Ends a live game as its host can ([endMatch]): stakes back for those
  /// still in.
  Future<Doc> modEndMatch(String id) => store.transaction((tx) async {
    final match = await _match(tx, id);
    if (match['status'] != 'live') return {'match': id, 'ended': false};
    _end(match);
    await _save(tx, match);
    return {'match': id, 'ended': true, 'game': match['game']};
  });

  /// Takes [uid] out of party [partyId] as if they'd left ([leaveParty]:
  /// they give up a game they're playing; a new host if it was them).
  Future<Doc> modKick(String partyId, String uid) async {
    final party = await store.get('parties/$partyId');
    if (party == null) throw const RefereeError(404, 'No such party');
    if (!((party['members'] as List?) ?? const []).contains(uid)) {
      throw const RefereeError(404, "They're not in that party");
    }
    await leaveParty(Player(uid: uid, name: ''), partyId);
    return {'party': partyId, 'uid': uid};
  }

  /// `cash:<stake>` or `bj:<table>`.
  static (String kind, String id) _table(String table) {
    final i = table.indexOf(':');
    final kind = i < 0 ? '' : table.substring(0, i);
    if (kind != 'cash' && kind != 'bj') {
      throw const RefereeError(400, 'Tables are cash:<stake> or bj:<table>');
    }
    return (kind, table.substring(i + 1));
  }

  /// Stands [uid] up from a shared table as if they'd left: chips back to
  /// their pips now, or (mid-hand) once the hand is over.
  Future<Doc> modStandUp(String table, String uid) async {
    final (kind, id) = _table(table);
    final who = Player(uid: uid, name: '');
    final doc = await store.get(kind == 'cash' ? 'cash/$id' : 'bj/$id');
    final seats = (doc?['seats'] as List?) ?? const [];
    if (!seats.any((s) => s is Map && s['id'] == uid)) {
      throw const RefereeError(404, "They're not at that table");
    }
    if (kind == 'cash') {
      await cashLeave(who, id);
    } else {
      await bjLeave(who, id);
    }
    return {'table': table, 'uid': uid};
  }

  /// Clears a stuck shared table: everyone is stood up. Cash: the hand in
  /// play is called off (each person gets back what they sat down to it
  /// with, plus top-ups) and the bots play on alone. Blackjack: as when a
  /// table goes stale (the dealer stands for them; they're paid when the
  /// round settles).
  Future<Doc> modResetTable(String table) {
    final (kind, id) = _table(table);
    return store.transaction((tx) async {
      final people = <String>[];
      if (kind == 'cash') {
        final stake = _stake(id);
        final doc = await _cashTable(tx, stake);
        final t = CashTableState.fromJson(doc);
        for (var i = 0; i < cashSeats; i++) {
          final s = t.seats[i];
          if (s == null || s.bot) continue;
          // Mid-hand a seat's stack is still what it was dealt in with.
          await _cashOut(tx, stake, s);
          people.add(s.id);
          t.seats[i] = null;
        }
        _cashRest(doc, t);
        _bump(doc);
        await _putCash(tx, stake, doc);
        tx.delete('here/${CashTables._cashHere(stake)}');
      } else {
        final t = await _bjTableIn(tx, id);
        final doc = await _bjTable(tx, t);
        final secret = await _bjSecret(tx, t);
        for (var s = 0; s < bjSeatCount; s++) {
          final uid = BjTables._bjSeats(doc)[s]?['id'] as String?;
          if (uid == null) continue;
          await _bjStandUp(tx, t, doc, secret, s);
          people.add(uid);
        }
        if (doc['phase'] == 'betting') {
          doc['phase'] = 'idle';
          doc['deadline'] = null;
        }
        _bump(doc);
        await _bjPut(tx, t, doc, secret);
        tx.delete('here/bj.${t.id}');
      }
      return {'table': table, 'stoodUp': people};
    });
  }

  /// Adds [delta] pips (negative takes them) to [uid]'s wallet, for
  /// support. The phone follows its wallet, so it shows at once.
  Future<Doc> modWallet(String uid, int delta) => store.transaction((tx) async {
    final w = await tx.get('wallets/$uid');
    if (w == null) throw const RefereeError(404, 'That player has no wallet yet');
    final before = w['balance']! as int;
    final balance = before + delta.clamp(-Referee.maxCarry, Referee.maxCarry);
    _setWallet(tx, uid, {...w, 'balance': balance});
    return {'uid': uid, 'before': before, 'balance': balance};
  });
}

final _notices = Expando<({Doc? doc, int at})>('notice');
