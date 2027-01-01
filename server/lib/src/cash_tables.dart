part of 'referee.dart';

/// The shared cash tables: one per stake, the same for everyone with the
/// app. With nobody sitting, the bots "play on" in quick sums
/// ([CashTableState.simulate], caught up whenever someone looks); once a
/// person sits down, real hands are dealt and played here, bots and all.
///
/// Documents (never expire):
/// - `cash/{stake}`: the table ([CashTableState] JSON) plus `version`,
///   `hand` (the hand being played, or the last: `no`, `seats` and
///   `stacks` at the start, `button`, `moves` ([kind, amount, tempo%]),
///   the `board` so far, `shown` cards (`mucked`: people's that stay face
///   down; `showed`: turned up after the hand), and `won` once over), `turn` (a
///   seat), `deadline`, `turnAt`, `endedAt` (when the hand finished).
/// - `cashSecrets/{stake}`: the hand's shuffle (`seed`).
/// - `cash/{stake}/hands/{uid}`: a person's own two cards (`no`, `cards`).
extension CashTables on Referee {
  /// How long a person has for a move.
  static const cashTurn = Duration(seconds: 30);

  /// Sitting out longer than this and you're stood up (chips back), as
  /// for a phone gone quiet ([Presence.goneForGood]).
  static const cashAway = Duration(minutes: 5);

  /// An app that plays [stake] by older rules (it sent [rules] below the
  /// table's [CashStake.rulesSince]: the Kitchen Table's no blinds, from
  /// 1.10) would replay its hands wrongly: it's asked to update (426).
  static void _rulesCheck(CashStake stake, int rules) {
    if (rules >= stake.rulesSince) return;
    throw RefereeError(
      426,
      '${stake.called.replaceFirst('the ', 'The ')} has new rules: '
      'update Duel to play there',
      const {'update': true},
    );
  }

  /// At most one line said per person this often.
  static const cashChatGap = Duration(seconds: 2);

  /// How long a finished hand stays up before the next can be dealt. Short:
  /// each phone asks only once it has shown the hand (and keeps showing a
  /// hand the table has moved past), so this only stops a deal in a rush.
  static const cashPause = Duration(seconds: 2);

  /// Every table of [game], caught up to now, and the table you're sitting
  /// at. (An app from before five-card draw's tables doesn't say which:
  /// Hold'em's, all it knows.)
  Future<Doc> cashLobby(Player p, {PokerVariant game = PokerVariant.holdem}) => store.transaction((tx) async {
    final tables = <Doc>[];
    String? mine;
    final stakes = CashStake.of(game);
    await Referee._warm(tx, [for (final stake in stakes) 'cash/${stake.name}']);
    for (final stake in stakes) {
      final doc = await _cashLook(tx, stake);
      final t = CashTableState.fromJson(doc);
      // The bots' table moves on a few hands at a time ([lobbyStep]), not
      // on every look: a lobby left open asks every few seconds, and each
      // look used to save every table again, changed or not.
      if (t.people.isEmpty &&
          doc['hand'] == null &&
          (_now - t.at >= lobbyStep.inMilliseconds || await tx.get('cash/${stake.name}') == null)) {
        t.simulate(_now, _rng);
        doc.addAll(t.toJson());
        await _putCash(tx, stake, doc);
      }
      if (t.people.any((s) => s.id == p.uid && !s.leaving)) mine = stake.name;
      tables.add(doc);
    }
    // Sitting at a blackjack table, or at the other poker's: the app asks
    // to leave it first.
    final elsewhere = mine == null ? await _notedElsewhere(tx, p.uid) : null;
    return {'tables': tables, 'mine': mine, 'elsewhere': elsewhere};
  });

  /// How far behind an empty table's bots may be before a look in the
  /// lobby plays them on (and saves the table).
  static const lobbyStep = Duration(minutes: 2);

  /// [stake]'s table caught up to now: people gone too long are stood up
  /// (chips back), clocks that ran out are played, and the bots carry on
  /// alone once nobody's left. Saved if anything changed.
  Future<Doc> _cashLook(Tx tx, CashStake stake) async {
    final doc = await _cashTable(tx, stake);
    final t = CashTableState.fromJson(doc);
    if (t.people.isNotEmpty && await _cashCatchUp(tx, stake, doc, t, grace: const Duration(seconds: 60))) {
      _bump(doc);
      await _putCash(tx, stake, doc);
    }
    return doc;
  }

  /// The hourly sweep: every cash table with people at it caught up
  /// ([_cashLook]), so nobody gone stays seated for long even if nobody
  /// looks. Returns how many tables changed.
  Future<int> tidyCashTables() async {
    var n = 0;
    for (final stake in CashStake.values) {
      await store.transaction((tx) async {
        final before = await tx.get('cash/${stake.name}');
        if (before != null && (await _cashLook(tx, stake))['version'] != before['version']) n++;
      });
    }
    return n;
  }

  /// [p]'s call came after they'd been gone too long ([Presence.goneForGood]):
  /// they (and anyone else gone) are stood up, and the table's returned
  /// without them.
  Future<Doc> _cashTooLate(Tx tx, CashStake stake) async {
    final doc = await _cashTable(tx, stake);
    final t = CashTableState.fromJson(doc);
    if (await _cashDropGone(tx, stake, doc, t, await _hereAt(tx, _cashHere(stake)))) {
      _bump(doc);
      await _putCash(tx, stake, doc);
    }
    return doc;
  }

  /// Sits [p] at [stake] with [buyIn] from their pips: in an open seat, or
  /// a bot's. Mid-hand they're dealt in from the next one. [checksIn]: an
  /// app that checks in ([Presence]); counted as here from now.
  /// [rules]: the app's `cashRules` ([_rulesCheck]; over HTTP an app that
  /// doesn't say has 0).
  Future<Doc> cashSit(
    Player p,
    String stakeName,
    int buyIn, {
    int? seat,
    bool checksIn = false,
    int rules = cashRules,
  }) => store.transaction((tx) async {
    final stake = _stake(stakeName);
    _rulesCheck(stake, rules);
    await _oneSeat(tx, p.uid, _cashHere(stake));
    final doc = await _cashTable(tx, stake);
    final t = CashTableState.fromJson(doc);
    final already = t.people.where((s) => s.id == p.uid).firstOrNull;
    if (already != null) {
      // Cashing out after this hand (on another device, say): sitting
      // back down keeps the seat and its chips.
      if (already.leaving) {
        already.leaving = false;
        doc.addAll(t.toJson());
        _forgetIdle(doc, p.uid);
        _bump(doc);
        await _putCash(tx, stake, doc);
      }
      return doc;
    }
    await _modGate();
    final w = await tx.get('wallets/${p.uid}');
    if (w == null) {
      throw const RefereeError(409, 'Your balance is still being set up: try again in a moment');
    }
    final balance = w['balance']! as int;
    if (balance < stake.unlockAt) {
      throw RefereeError(
        409,
        '${stake.called.replaceFirst('the ', 'The ')} unlocks once your balance reaches ${stake.unlockAt}',
      );
    }
    if (buyIn < stake.minBuyIn || buyIn > stake.maxBuyIn) {
      throw RefereeError(400, 'Buy in with ${stake.minBuyIn} to ${stake.maxBuyIn}');
    }
    if (balance < buyIn) throw const RefereeError(409, "Your balance doesn't cover that");
    // The bots have been playing: catch up before anyone sits.
    if (t.people.isEmpty && doc['hand'] == null) t.simulate(_now, _rng);
    _forgetIdle(doc, p.uid);
    // The open seat they picked (if it's still open), else any open one,
    // else a bot gets up (never one they pick).
    final want = seat;
    var at = want != null && want >= 0 && want < cashSeats && t.seats[want] == null
        ? want
        : t.seats.indexOf(null);
    if (at < 0) {
      final bots = [
        for (var i = 0; i < cashSeats; i++)
          if (t.seats[i]!.bot && !_inHand(doc, i)) i,
      ];
      if (bots.isEmpty) throw const RefereeError(409, 'The table is full');
      at = bots[_rng.nextInt(bots.length)];
    }
    t.seats[at] = CashSeat(
      id: p.uid,
      name: Referee.cleanName(p.name),
      stack: buyIn,
      avatar: p.avatar,
      waiting: _handLive(doc),
    );
    _countAfter(tx, 'started:cash');
    _setWallet(tx, p.uid, {...w, 'balance': balance - buyIn});
    // Here from now (an app that checks in); an older app is never judged
    // by an earlier visit's check-ins.
    final here = await _hereAt(tx, _cashHere(stake));
    if (checksIn) {
      _checkIn(tx, _cashHere(stake), here, p.uid, always: true);
    } else if (here.remove(p.uid) != null) {
      _putHere(tx, _cashHere(stake), here);
    }
    doc.addAll(t.toJson());
    if (!_handLive(doc)) await _cashNextHand(tx, stake, doc, t, here: here);
    _bump(doc);
    await _putCash(tx, stake, doc);
    return doc;
  });

  /// [p]'s move in the hand ([version]: the table as they saw it).
  Future<Doc> cashMove(
    Player p,
    String stakeName,
    int version,
    Doc move, {
    int rules = cashRules,
    int? once,
  }) => store.transaction((tx) async {
    final stake = _stake(stakeName);
    _rulesCheck(stake, rules);
    await Referee._warm(tx, ['here/${_cashHere(stake)}', 'cash/${stake.name}', 'cashSecrets/${stake.name}']);
    if (!await _sawAt(tx, _cashHere(stake), p.uid)) return _cashTooLate(tx, stake);
    final doc = await _cashTable(tx, stake);
    if (Referee._landed(doc, p.uid, once)) return doc;
    if (doc['version'] != version) throw const RefereeError(409, 'Out of date: the table moved on');
    final t = CashTableState.fromJson(doc);
    final seat = t.seats.indexWhere((s) => s?.id == p.uid);
    if (seat < 0) throw const RefereeError(403, "You're not at this table");
    if (doc['turn'] != seat) throw const RefereeError(409, 'Not your turn');
    final secret = await tx.get('cashSecrets/${stake.name}');
    final (_, h) = _replay(stake, doc, secret!['seed']! as int);
    final m = _checkMove(h, move);
    _append(doc, m);
    Referee._land(doc, p.uid, once);
    // Five-card draw: the new cards, for them alone.
    if (m.kind == MoveKind.swap) {
      final no = _hand(doc)!['no'];
      final (g, after) = _replay(stake, doc, secret['seed']! as int);
      final mine = await tx.get('cash/${stake.name}/hands/${p.uid}');
      tx.set('cash/${stake.name}/hands/${p.uid}', {
        if (mine?['no'] == no) 'cards': mine!['cards'],
        'no': no,
        'drawn': [for (final c in after.players[g.handSeats.indexOf(seat)].hole) '$c'],
      });
    }
    t.seats[seat]!.timeouts = 0;
    doc.addAll(t.toJson());
    await _cashPlayOn(tx, stake, doc, t, secret['seed']! as int);
    _bump(doc);
    await _putCash(tx, stake, doc);
    return doc;
  });

  /// Deals the next hand once the last one has been up a few seconds (any
  /// phone at the table asks), or claims a person's turn that ran out
  /// (folded for them; two in a row and they're stood up) or whose phone
  /// has gone quiet ([Presence]). [here]: the phone checking in (every
  /// few seconds); one the referee had sat out for going quiet is back.
  /// [deal] false: only checking in, still showing the last hand (no deal).
  /// [away]: the person has stepped away ([Presence]'s `_stepAway`).
  /// [device]: which of their devices is checking in.
  Future<Doc> cashTick(
    Player p,
    String stakeName, {
    bool here = false,
    bool deal = true,
    bool away = false,
    String? device,
    int rules = cashRules,
    int? beat,
    bool cards = false,
  }) async => {
    ...await _cashTick(
      p,
      stakeName,
      here: here,
      deal: deal,
      away: away,
      device: device,
      rules: rules,
      beat: beat,
    ),
    // This referee understands a check-in's `beat` ([Presence]).
    'beats': 1,
    // The caller's own two cards, when it asks ([cards]): they normally
    // come by their own live document, which a phone whose listener has
    // gone deaf never gets. Their own only (the path is theirs); read
    // after the step, so a hand this very tick dealt is the one answered.
    // One read more, only for a phone that asks.
    if (cards) 'mine': await store.get('cash/${_stake(stakeName).name}/hands/${p.uid}'),
  };

  Future<Doc> _cashTick(
    Player p,
    String stakeName, {
    required bool here,
    required bool deal,
    required bool away,
    String? device,
    required int rules,
    int? beat,
  }) => store.transaction((tx) async {
    final stake = _stake(stakeName);
    await Referee._warm(tx, ['cash/${stake.name}', 'here/${_cashHere(stake)}']);
    final doc = await _cashTable(tx, stake);
    final t = CashTableState.fromJson(doc);
    final me = t.people.where((s) => s.id == p.uid).firstOrNull;
    if (me == null) return doc;
    // Seated from an older app (sat before the rules changed): it isn't
    // checked in, so it's sat out, then stood up with its chips, like any
    // phone gone quiet; sitting again asks it to update.
    _rulesCheck(stake, rules);
    final checkIns = await _hereAt(tx, _cashHere(stake));
    var changed = false;
    // Back after too long ([Presence.goneForGood]): not checked in; the
    // step below stands them up.
    final tooLate = _quiet(checkIns, p.uid, after: Presence.goneForGood);
    if (away) {
      _stepAway(tx, _cashHere(stake), checkIns, p.uid, device: device);
    } else if (here && !tooLate) {
      // (Their turn: this is them showing up for it.)
      final turn = doc['turn'];
      final mine = turn is int && t.seats[turn]?.id == p.uid;
      _checkIn(
        tx,
        _cashHere(stake),
        checkIns,
        p.uid,
        device: device,
        beat: beat,
        waitedSince: mine ? doc['turnAt'] as int? : null,
      );
      if (me.away) {
        me
          ..away = false
          ..outSince = null
          ..timeouts = 0;
        doc.addAll(t.toJson());
        changed = true;
      }
    }
    if (await _cashStep(tx, stake, doc, t, here: checkIns, deal: deal)) changed = true;
    if (!changed) return doc;
    _bump(doc);
    await _putCash(tx, stake, doc);
    return doc;
  });

  /// The check-ins document for [stake]'s table.
  static String _cashHere(CashStake stake) => 'cash.${stake.name}';

  /// One step on, if one is due: people gone too long stood up
  /// ([_cashDropGone]), the next hand (the last has been up [cashPause] +
  /// [grace]), or a turn that ran out ([grace] past the deadline). Returns
  /// whether anything changed.
  Future<bool> _cashStep(
    Tx tx,
    CashStake stake,
    Doc doc,
    CashTableState t, {
    Duration grace = Duration.zero,
    Doc? here,
    bool deal = true,
  }) async {
    here ??= await _hereAt(tx, _cashHere(stake));
    final dropped = await _cashDropGone(tx, stake, doc, t, here);
    if (t.people.isEmpty) return dropped;
    return await _cashStepOn(tx, stake, doc, t, grace: grace, here: here, deal: deal) || dropped;
  }

  /// Stands up the people gone too long: phones quiet for
  /// [Presence.goneForGood], or sitting out for [cashAway]. Out of the hand
  /// now (chips back to their wallet) or, still in it, folded and cashed
  /// out once it's over; each noted on the table (`idle`). Returns whether
  /// anyone was.
  Future<bool> _cashDropGone(Tx tx, CashStake stake, Doc doc, CashTableState t, Doc here) async {
    var changed = false;
    for (var i = 0; i < cashSeats; i++) {
      final s = t.seats[i];
      if (s == null || s.bot || s.leaving) continue;
      final away = s.sittingOut && _now - s.outSince! > cashAway.inMilliseconds;
      if (!away && !_quiet(here, s.id, after: Presence.goneForGood)) continue;
      changed = true;
      if (_inHand(doc, i) && _handLive(doc)) {
        s.leaving = true;
        doc.addAll(t.toJson());
        _noteIdle(doc, s.id);
        if (doc['turn'] == i) await _cashGiveUp(tx, stake, doc, t);
      } else {
        _noteIdle(doc, s.id, chips: s.stack + s.topUp);
        await _cashOut(tx, stake, s);
        t.seats[i] = null;
        doc.addAll(t.toJson());
      }
    }
    if (!changed) return false;
    if (t.people.isEmpty) {
      _cashRest(doc, t);
    } else if (!_handLive(doc) && t.people.every((s) => s.leaving)) {
      // Nobody left to move it along: settle up now.
      await _cashNextHand(tx, stake, doc, t, here: here);
    }
    return true;
  }

  Future<bool> _cashStepOn(
    Tx tx,
    CashStake stake,
    Doc doc,
    CashTableState t, {
    required Duration grace,
    required Doc here,
    required bool deal,
  }) async {
    if (!_handLive(doc)) {
      if (!deal) return false;
      final ended = doc['endedAt'] as int?;
      if (ended != null && _now < ended + (cashPause + grace).inMilliseconds) return false;
      await _cashNextHand(tx, stake, doc, t, here: here);
      return true;
    }
    final deadline = doc['deadline'] as int?;
    final turn = doc['turn'] as int?;
    if (deadline == null || turn == null) return false;
    final s = t.seats[turn]!;
    // Their phone's gone quiet: no waiting out their clock.
    final gone = !s.bot && _gone(here, s.id, waitedSince: doc['turnAt'] as int?);
    if (!gone && _now < deadline + grace.inMilliseconds) return false;
    final secret = await tx.get('cashSecrets/${stake.name}');
    final (_, h) = _replay(stake, doc, secret!['seed']! as int);
    if (gone) {
      s
        ..outSince ??= _now
        ..away = true;
    } else if (++s.timeouts >= 2) {
      s.leaving = true;
    }
    final check = h.legalMoves().canCheck;
    check ? s.autoChecks++ : s.autoFolds++;
    _append(doc, check ? const Move.check() : const Move.fold());
    doc.addAll(t.toJson());
    await _cashPlayOn(tx, stake, doc, t, secret['seed']! as int);
    return true;
  }

  /// Whoever's turn it is has gone: their hand's folded (their swap is
  /// passed over first: nobody folds there), and the table plays on.
  Future<void> _cashGiveUp(Tx tx, CashStake stake, Doc doc, CashTableState t) async {
    final secret = await tx.get('cashSecrets/${stake.name}');
    final seed = secret!['seed']! as int;
    _append(doc, _letGo(_replay(stake, doc, seed).$2));
    await _cashPlayOn(tx, stake, doc, t, seed);
  }

  static Move _letGo(PokerHand h) => h.drawing ? const Move.check() : const Move.fold();

  /// Steps an abandoned table along (at most a few hands' worth).
  Future<bool> _cashCatchUp(
    Tx tx,
    CashStake stake,
    Doc doc,
    CashTableState t, {
    required Duration grace,
  }) async {
    var changed = false;
    final here = await _hereAt(tx, _cashHere(stake));
    for (var i = 0; i < 12 && t.people.isNotEmpty; i++) {
      if (!await _cashStep(tx, stake, doc, t, grace: grace, here: here)) break;
      changed = true;
    }
    return changed;
  }

  /// Stands [p] up: their chips go back to their pips now, or (in the
  /// middle of a hand they're still in) once they've folded and it's
  /// over.
  Future<Doc> cashLeave(Player p, String stakeName) => store.transaction((tx) async {
    final stake = _stake(stakeName);
    final doc = await _cashTable(tx, stake);
    final t = CashTableState.fromJson(doc);
    final seat = t.seats.indexWhere((s) => s?.id == p.uid);
    if (seat < 0) return doc;
    if (_inHand(doc, seat) && _handLive(doc)) {
      t.seats[seat]!.leaving = true;
      doc.addAll(t.toJson());
      // Their turn: fold now.
      if (doc['turn'] == seat) await _cashGiveUp(tx, stake, doc, t);
    } else {
      await _cashOut(tx, stake, t.seats[seat]!);
      t.seats[seat] = null;
      doc.addAll(t.toJson());
      if (t.people.isEmpty) _cashRest(doc, t);
    }
    // Nobody else here to move it along (but for others getting up): settle
    // up now.
    if (!_handLive(doc) && t.people.isNotEmpty && t.people.every((s) => s.leaving)) {
      await _cashNextHand(tx, stake, doc, t);
    }
    _bump(doc);
    await _putCash(tx, stake, doc);
    return doc;
  });

  /// [p] sits out ([out]: keeps the seat and chips, dealt out of hands; on
  /// their turn now they fold) or is back (dealt in from the next hand).
  Future<Doc> cashSitOut(Player p, String stakeName, bool out) => store.transaction((tx) async {
    final stake = _stake(stakeName);
    if (!await _sawAt(tx, _cashHere(stake), p.uid)) return _cashTooLate(tx, stake);
    final doc = await _cashTable(tx, stake);
    final t = CashTableState.fromJson(doc);
    final seat = t.seats.indexWhere((s) => s?.id == p.uid);
    if (seat < 0) throw const RefereeError(403, "You're not at this table");
    final s = t.seats[seat]!;
    if (out == s.sittingOut) return doc;
    s.outSince = out ? _now : null;
    s.away = false;
    s.timeouts = 0;
    doc.addAll(t.toJson());
    if (out && doc['turn'] == seat && _handLive(doc)) await _cashGiveUp(tx, stake, doc, t);
    // Back at a table that had stopped dealing: deal.
    if (!out && !_handLive(doc)) await _cashStep(tx, stake, doc, t);
    _bump(doc);
    await _putCash(tx, stake, doc);
    return doc;
  });

  /// [p] says one of [cashChatLines] to the table. Doesn't change the
  /// table's version, so nobody's move is turned away for it.
  Future<Doc> cashSay(Player p, String stakeName, int line) => store.transaction((tx) async {
    final stake = _stake(stakeName);
    if (!await _sawAt(tx, _cashHere(stake), p.uid)) return _cashTooLate(tx, stake);
    if (line < 0 || line >= cashChatLines.length) throw const RefereeError(400, 'No such line');
    final doc = await _cashTable(tx, stake);
    final t = CashTableState.fromJson(doc);
    final seat = t.seats.indexWhere((s) => s?.id == p.uid);
    if (seat < 0) throw const RefereeError(403, "You're not at this table");
    final said = (doc['said'] as Map?)?.cast<String, Object?>();
    if (said != null &&
        said['seat'] == seat &&
        _now - (said['at'] as int? ?? 0) < cashChatGap.inMilliseconds) {
      return doc;
    }
    doc['said'] = {'seat': seat, 'line': line, 'at': _now, 'n': ((said?['n'] as int?) ?? 0) + 1};
    await _putCash(tx, stake, doc);
    return doc;
  });

  /// [p] turns their cards up after hand [no]: they lost a showdown
  /// (`mucked` till now), or everyone folded to them. Every phone at the
  /// table shows them. Like [cashSay], the table's version stays.
  Future<Doc> cashShow(Player p, String stakeName, int no) => store.transaction((tx) async {
    final stake = _stake(stakeName);
    if (!await _sawAt(tx, _cashHere(stake), p.uid)) return _cashTooLate(tx, stake);
    final doc = await _cashTable(tx, stake);
    final t = CashTableState.fromJson(doc);
    final seat = t.seats.indexWhere((s) => s?.id == p.uid);
    if (seat < 0) throw const RefereeError(403, "You're not at this table");
    final hand = {...?_hand(doc)?.cast<String, Object?>()};
    // The table's moved on: too late to show anyone.
    if (hand['no'] != no || hand['won'] == null) return doc;
    final showed = [...((hand['showed'] as List?) ?? const [])];
    if (showed.contains(seat)) return doc;
    final mucked = [...((hand['mucked'] as List?) ?? const [])];
    final shown = {...((hand['shown'] as Map?) ?? const {})};
    final won = (hand['won'] as Map?) ?? const {};
    if (mucked.remove(seat)) {
      // Lost the showdown: the cards are already there, now face up.
    } else if (shown.isEmpty && won.length == 1 && won.containsKey('$seat')) {
      // Everyone folded to them.
      final mine = await tx.get('cash/${stake.name}/hands/${p.uid}');
      if (mine == null || mine['no'] != no) throw const RefereeError(400, 'Nothing to show');
      shown['$seat'] = mine['drawn'] ?? mine['cards'];
    } else {
      throw const RefereeError(400, 'Nothing to show');
    }
    hand
      ..['shown'] = shown
      ..['mucked'] = mucked
      ..['showed'] = [...showed, seat];
    doc['hand'] = hand;
    await _putCash(tx, stake, doc);
    return doc;
  });

  /// More chips from [p]'s pips (up to the table's full buy-in): now if
  /// they're not in a hand, else from the next one.
  Future<Doc> cashTopUp(Player p, String stakeName, int pips, {int? once}) => store.transaction((tx) async {
    final stake = _stake(stakeName);
    if (!await _sawAt(tx, _cashHere(stake), p.uid)) return _cashTooLate(tx, stake);
    final doc = await _cashTable(tx, stake);
    if (Referee._landed(doc, p.uid, once)) return doc;
    final t = CashTableState.fromJson(doc);
    final s = t.seats.where((s) => s?.id == p.uid).firstOrNull;
    if (s == null) throw const RefereeError(403, "You're not at this table");
    final w = (await tx.get('wallets/${p.uid}'))!;
    final balance = w['balance']! as int;
    final room = stake.maxBuyIn - s.stack - (s.topUp);
    final add = min(pips, room);
    if (add <= 0) throw RefereeError(409, 'You already have the most you can bring (${stake.maxBuyIn})');
    if (balance < add) throw const RefereeError(409, "Your balance doesn't cover that");
    _setWallet(tx, p.uid, {...w, 'balance': balance - add});
    final seat = t.seats.indexOf(s);
    if (_inHand(doc, seat) && _handLive(doc)) {
      s.topUp += add;
    } else {
      s.stack += add;
    }
    doc.addAll(t.toJson());
    Referee._land(doc, p.uid, once);
    _bump(doc);
    await _putCash(tx, stake, doc);
    return doc;
  });

  // --- Hands -----------------------------------------------------------------

  CashStake _stake(String name) =>
      CashStake.values.asNameMap()[name] ?? (throw const RefereeError(404, 'No such table'));

  Future<Doc> _cashTable(Tx tx, CashStake stake) async {
    final doc = await tx.get('cash/${stake.name}');
    if (doc != null) return doc;
    return {...CashTableState.fresh(stake, _rng, _now).toJson(), 'version': 0};
  }

  /// Saves the table; anyone who sat down or got up there is noted on
  /// their `players/{uid}` (`at`: [Presence]'s `_noteSeats`).
  Future<void> _putCash(Tx tx, CashStake stake, Doc doc) async {
    final key = _cashHere(stake);
    final before = await _seatsBefore(tx, key, () async => _cashSeated(await tx.get('cash/${stake.name}')));
    tx.set('cash/${stake.name}', doc);
    await _noteSeats(tx, key, 'cash', stake.name, stake.called, before, _cashSeated(doc));
  }

  /// The people sitting at a cash table (not those cashing out after the
  /// hand: they've left as far as their devices go).
  static Set<String> _cashSeated(Doc? doc) => doc == null
      ? const {}
      : {
          for (final s in CashTableState.fromJson(doc).people)
            if (!s.leaving) s.id,
        };

  void _bump(Doc doc) => doc['version'] = (doc['version'] as int? ?? 0) + 1;

  static Map<Object?, Object?>? _hand(Doc doc) => doc['hand'] as Map?;

  /// A hand is being played (not finished).
  static bool _handLive(Doc doc) => _hand(doc) != null && _hand(doc)!['won'] == null;

  /// [seat] was dealt into the current (or last) hand.
  static bool _inHand(Doc doc, int seat) => ((_hand(doc)?['seats'] as List?) ?? const []).contains(seat);

  /// The current hand rebuilt from its start and its moves.
  static (CashGame, PokerHand) _replay(CashStake stake, Doc doc, int seed) {
    final hand = _hand(doc)!;
    final seats = (hand['seats']! as List).cast<int>();
    final stacks = (hand['stacks']! as List).cast<int>();
    final g = CashGame(stake: stake, rng: Random(seed), button: hand['button']! as int);
    for (final (k, s) in seats.indexed) {
      g.sit(s, '', stacks[k]);
    }
    final h = g.startHand();
    for (final m in (hand['moves']! as List).cast<List<Object?>>()) {
      PokerGame.advance(h);
      h.apply(PokerGame.toMove(MoveKind.values[m[0]! as int], m[1]! as int));
    }
    PokerGame.advance(h);
    return (g, h);
  }

  static Move _checkMove(PokerHand h, Doc move) {
    final legal = h.legalMoves();
    var kind = MoveKind.values.asNameMap()[move['kind']];
    final given = move['amount'] is int ? move['amount']! as int : 0;
    // A call with nothing to call is a check.
    if (kind == MoveKind.call && legal.canCheck) kind = MoveKind.check;
    final amount = kind == MoveKind.swap ? given : min(given, legal.maxRaiseTo);
    final ok = switch (kind) {
      MoveKind.fold => !legal.swap,
      MoveKind.check => legal.canCheck,
      MoveKind.call => !legal.canCheck,
      MoveKind.raise => legal.canRaise && amount >= legal.minRaiseTo && amount <= legal.maxRaiseTo,
      MoveKind.swap => legal.swap && amount >= 0 && amount < 32,
      null => false,
    };
    if (!ok) throw const RefereeError(400, "That move isn't allowed now");
    return PokerGame.toMove(kind!, amount);
  }

  static void _append(Doc doc, Move m, {int? tempo}) {
    final hand = {...(_hand(doc)!).cast<String, Object?>()};
    hand['moves'] = [
      ...(hand['moves']! as List),
      [m.kind.index, m.kind == MoveKind.raise || m.kind == MoveKind.swap ? m.amount : 0, ?tempo],
    ];
    doc['hand'] = hand;
  }

  /// Plays bots (and people standing up) until a person is to act or the
  /// hand is over; then sets the clock, or settles the hand.
  Future<void> _cashPlayOn(Tx tx, CashStake stake, Doc doc, CashTableState t, int seed) async {
    final dealt = _movesOf(doc) == 0;
    Street? from;
    for (var guard = 0; guard < 500; guard++) {
      final (g, h) = _replay(stake, doc, seed);
      from ??= h.street;
      _publishBoard(doc, h, g, t);
      if (h.result != null) {
        _settle(doc, t, g, h);
        return;
      }
      final i = h.toAct!;
      final seat = g.handSeats[i];
      final s = t.seats[seat]!;
      if (s.bot) {
        final d = PokerBot(
          style: s.botStyle,
          difficulty: stake.difficulty,
          rng: Random(seed ^ (h.board.length * 131 + _movesOf(doc) * 7919)),
        ).think(h, reads: TableReads(cashSeats), seats: g.handSeats);
        _append(doc, d.move, tempo: (d.tempo * 100).round());
      } else if (s.leaving || s.sittingOut) {
        // Sat out for being away, or out of time twice: folded for them
        // (counted, for their phone to tell them).
        if (!h.drawing && (s.away || s.timeouts >= 2)) {
          s.autoFolds++;
          doc.addAll(t.toJson());
        }
        _append(doc, _letGo(h));
      } else {
        doc['turn'] = seat;
        doc['turnAt'] = _now;
        // The phones show the deal, the bots thinking and the new cards
        // first: their time on top, so the person's 30 seconds start when
        // their turn shows.
        final streets = h.street.index - from.index;
        final show = _pendingShow(doc) + streets * 1200 + (dealt ? 2500 : 0);
        doc['deadline'] = _now + cashTurn.inMilliseconds + min(show, 40000);
        return;
      }
    }
  }

  static int _movesOf(Doc doc) => ((_hand(doc)?['moves'] as List?) ?? const []).length;

  /// Rough time phones take to show the moves since the last person's.
  int _pendingShow(Doc doc) {
    final moves = ((_hand(doc)?['moves'] as List?) ?? const []).cast<List<Object?>>();
    var ms = 0;
    for (final m in moves.reversed) {
      if (m.length < 3) break;
      ms += onlineThinkMs((m[2]! as int) / 100) + 300;
    }
    return min(ms, 30000);
  }

  void _publishBoard(Doc doc, PokerHand h, CashGame g, CashTableState t) {
    final hand = {...(_hand(doc)!).cast<String, Object?>()};
    hand['board'] = [for (final c in h.board) '$c'];
    final r = h.result;
    if (r != null) {
      // Every hand at the showdown, for the phones to settle the pot; a
      // person's losing hand stays face down there (`mucked`) unless
      // they show it ([cashShow]). Bots always show.
      hand['shown'] = {
        for (final k in r.shown.keys) '${g.handSeats[k]}': [for (final c in h.players[k].hole) '$c'],
      };
      final mucked = [
        for (final k in h.muckable)
          if (t.seats[g.handSeats[k]] case final s? when !s.bot) g.handSeats[k],
      ];
      if (mucked.isNotEmpty) hand['mucked'] = mucked;
      // A bot everyone folded to turns its cards up now and then.
      if (h.showable case final i?) {
        final seat = g.handSeats[i];
        if (t.seats[seat] case final s? when s.bot && _rng.nextDouble() < showOffChance(s.botStyle, h, i)) {
          hand['shown'] = {
            '$seat': [for (final c in h.players[i].hole) '$c'],
          };
          hand['showed'] = [seat];
        }
      }
    }
    doc['hand'] = hand;
  }

  /// The hand's over: stacks back to the seats, what each won.
  void _settle(Doc doc, CashTableState t, CashGame g, PokerHand h) {
    final hand = {...(_hand(doc)!).cast<String, Object?>()};
    hand['won'] = {for (final e in h.result!.winnings.entries) '${g.handSeats[e.key]}': e.value};
    doc['hand'] = hand;
    for (final hp in h.players) {
      t.seats[hp.seat]?.stack = hp.stack;
    }
    doc.addAll(t.toJson());
    doc['turn'] = null;
    doc['deadline'] = null;
    doc['endedAt'] = _now;
  }

  /// Between hands: people standing up are cashed out (and broke ones),
  /// top-ups land, bots come and go, and the next hand is dealt if a
  /// person is still here.
  Future<void> _cashNextHand(Tx tx, CashStake stake, Doc doc, CashTableState t, {Doc? here}) async {
    here ??= await _hereAt(tx, _cashHere(stake));
    final bb = stake.bigBlind;
    for (var i = 0; i < cashSeats; i++) {
      final s = t.seats[i];
      if (s == null) continue;
      if (!s.bot) {
        final away = s.sittingOut && _now - s.outSince! > cashAway.inMilliseconds;
        final gone = _quiet(here, s.id, after: Presence.goneForGood);
        if (s.leaving || s.stack + s.topUp == 0 || away || gone) {
          if (away || gone || (s.leaving && _idleWithoutChips(doc, s.id))) {
            _noteIdle(doc, s.id, chips: s.stack + s.topUp);
          }
          await _cashOut(tx, stake, s);
          t.seats[i] = null;
          continue;
        }
        s.stack += s.topUp;
        s.topUp = 0;
        s.waiting = false;
        // Their phone's gone quiet: dealt out until it checks in again.
        if (!s.sittingOut && _gone(here, s.id)) {
          s
            ..outSince = _now
            ..away = true;
        }
        continue;
      }
      if (s.stack < bb * 20) {
        if (_rng.nextBool()) {
          s.stack = bb * (60 + _rng.nextInt(41));
        } else {
          t.seats[i] = null;
        }
      } else if (_rng.nextDouble() < 0.04) {
        t.seats[i] = null;
      }
    }
    if (t.people.isEmpty) {
      _cashRest(doc, t);
      return;
    }
    if (t.filled < 5 && _rng.nextDouble() < 0.3) t.seats[t.seats.indexOf(null)] = t.newBot(_rng);
    while (t.seats.nonNulls.where((s) => s.stack > 0).length < 2 && t.seats.contains(null)) {
      t.seats[t.seats.indexOf(null)] = t.newBot(_rng);
    }
    // The button moves on to the next seat with chips.
    final playing = [
      for (var i = 0; i < cashSeats; i++)
        if (t.seats[i] != null && t.seats[i]!.stack > 0 && !t.seats[i]!.sittingOut) i,
    ];
    if (playing.length < 2) {
      doc.addAll(t.toJson());
      return;
    }
    var button = t.button;
    for (var k = 1; k <= cashSeats; k++) {
      final i = (t.button + k) % cashSeats;
      if (playing.contains(i)) {
        button = i;
        break;
      }
    }
    t.button = button;
    t.hands++;
    final seed = wideSeed(_rng);
    tx.set('cashSecrets/${stake.name}', {'seed': seed});
    doc.addAll(t.toJson());
    doc['hand'] = {
      'no': t.hands,
      'seats': playing,
      'stacks': [for (final i in playing) t.seats[i]!.stack],
      'button': button,
      'moves': <Object?>[],
      'board': <Object?>[],
    };
    doc['endedAt'] = null;
    final (g, h) = _replay(stake, doc, seed);
    for (final (k, seat) in g.handSeats.indexed) {
      final s = t.seats[seat]!;
      if (!s.bot) {
        tx.set('cash/${stake.name}/hands/${s.id}', {
          'no': t.hands,
          'cards': [for (final c in h.players[k].hole) '$c'],
        });
      }
    }
    await _cashPlayOn(tx, stake, doc, t, seed);
  }

  /// No people left: the table goes back to the bots, who play on from now.
  void _cashRest(Doc doc, CashTableState t) {
    t.at = _now;
    doc.addAll(t.toJson());
    doc['hand'] = null;
    doc['turn'] = null;
    doc['deadline'] = null;
    doc['endedAt'] = null;
  }

  /// Pays [s]'s chips back to their wallet and forgets their last cards.
  Future<void> _cashOut(Tx tx, CashStake stake, CashSeat s) async {
    final w = await tx.get('wallets/${s.id}');
    tx.delete('cash/${stake.name}/hands/${s.id}');
    if (w == null) return;
    _setWallet(tx, s.id, {...w, 'balance': (w['balance']! as int) + s.stack + s.topUp});
  }
}
