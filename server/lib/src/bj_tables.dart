part of 'referee.dart';

/// The shared blackjack tables: one per [BjTable], the same for everyone
/// with the app, each with its own house rules. Bots sit there all the
/// time; once a person sits down, rounds are dealt and played here, bots
/// and all. Bets come straight off the wallet (no buy-in): the bet when the
/// cards are dealt, the rest (doubles, splits, insurance, the win) when the
/// round is settled.
///
/// Documents (never expire):
/// - `bj/{table}`: `seats` (five: null, or {name, bot, look, style, chips}
///   for a bot, {id, name, avatar} for a person, with `skips`, `timeouts`,
///   `leaving`, `as` (hands the dealer stood for them)), `phase` (idle / betting / insurance / playing / done),
///   `no` (the round), `bets` (by seat), `wants` (people's bets while
///   betting), `answers` (people's insurance), `insured` (once settled:
///   seats that took it), `moves` ([seat, move]), `cards` (dealt so far,
///   in order; the dealer's hole card null until it turns: `hole` is its
///   index), `turn`, `deadline`, `turnAt`, `endedAt`, `payouts` (seat ->
///   net, once done), `left` / `decks` (the shoe), `shuffles`, `version`.
/// - `bjSecrets/{table}`: the shoe's `seed` and `pos` (cards dealt from it
///   before this round).
///
/// A party's home table (`bj/home-{party}`, [isHomeTable]) works the same
/// with play chips: no bots, only the party's members sit; whoever sits at
/// it while it's empty sets it up (`home`: [HomeSetup], its stack, limits
/// and house rules); everyone's chips are in `stacks` (uid -> chips, kept
/// while they're up, so coming back finds them), never their wallet; and
/// anyone refills to the starting stack between hands. Home tables expire
/// a day after the last change, like games.
extension BjTables on Referee {
  static const bjTurn = Duration(seconds: 25);
  static const bjBetting = Duration(seconds: 15);
  static const bjInsurance = Duration(seconds: 12);

  /// A table nobody's phone has moved on for this long: everyone at it has
  /// gone (closed the app), and they're stood up.
  static const bjStale = Presence.goneForGood;

  /// How long a finished round stays up before betting opens again.
  static const bjPause = Duration(seconds: 4);

  /// Rounds sat out (no bet) before you're stood up.
  static const bjMaxSkips = 3;

  static const _looks = ['cap', 'shades', 'fin', 'spiky'];

  /// Every table, caught up to now, and the one you're sitting at. [party]:
  /// your party, whose home table comes too (`home`: its doc, null if it
  /// hasn't been set up; the key is there for apps to tell this referee
  /// has home tables), and the home table you're seated at, if another.
  /// [casino] false: the shared tables are closed ([Features]), so only
  /// home tables are looked at.
  Future<Doc> bjLobby(Player p, {String? party, bool casino = true}) => store.transaction((tx) async {
    final tables = <Doc>[];
    String? mine;
    final rooms = casino ? bjTables : const <BjTable>[];
    await Referee._warm(tx, [
      for (final table in rooms) 'bj/${table.id}',
      'players/${p.uid}',
      if (party != null) 'parties/$party',
    ]);
    for (final table in rooms) {
      // A table with nobody at it needs its shoe only to be saved.
      final (doc, _) = await _bjLook(tx, table, shoe: false);
      if (_bjPeople(doc).isEmpty && _bjShuffleBots(table, doc)) {
        _bump(doc);
        await _bjPut(tx, table, doc, await _bjSecret(tx, table));
      }
      if (_bjPeople(doc).any((s) => s['id'] == p.uid)) mine = table.id;
      tables.add(doc);
    }
    final ours = party != null && await _inParty(tx, party, p.uid) ? homeTableId(party) : null;
    final at = (await tx.get('players/${p.uid}'))?['at'];
    final homes = {?ours, if (at is Map && at['kind'] == 'bj' && at['id'] is String) at['id']! as String}
      ..removeWhere((id) => homeTableParty(id) == null);
    Doc? home;
    for (final id in homes) {
      final saved = await tx.get('bj/$id');
      final table = saved == null ? null : BjTable.ofDoc(saved);
      if (table == null) continue;
      final (doc, _) = await _bjLook(tx, table);
      if (_bjPeople(doc).any((s) => s['id'] == p.uid)) mine = table.id;
      if (id == ours) home = doc;
      tables.add(doc);
    }
    return _bjLobbyAnswer(tx, p, tables, mine, home);
  });

  Future<Doc> _bjLobbyAnswer(Tx tx, Player p, List<Doc> tables, String? mine, Doc? home) async {
    // Sitting at a cash table: the app asks to leave it first.
    final elsewhere = mine == null ? await _notedElsewhere(tx, p.uid) : null;
    return {'tables': tables, 'mine': mine, 'elsewhere': elsewhere, 'home': home};
  }

  /// [uid] is one of [party]'s members.
  Future<bool> _inParty(Tx tx, String party, String uid) async {
    final members = (await tx.get('parties/$party'))?['members'];
    return members is List && members.contains(uid);
  }

  /// [table] caught up to now: people gone too long are stood up, clocks
  /// that ran out are played, and the table goes quiet once nobody's left.
  /// Saved if anything changed.
  /// [shoe] false: a table with nobody at it comes without its secret
  /// (the lobby, which looks at every table every few seconds: one read
  /// less each); the caller reads it if it saves the table.
  Future<(Doc, Doc)> _bjLook(Tx tx, BjTable table, {bool shoe = true}) async {
    final doc = await _bjTable(tx, table);
    if (!shoe && _bjPeople(doc).isEmpty) return (doc, const <String, Object?>{});
    final secret = await _bjSecret(tx, table);
    if (_bjPeople(doc).isEmpty) return (doc, secret);
    final stale = await _bjClearStale(tx, table, doc, secret);
    final quiet = !stale && await _bjDropQuiet(tx, table, doc, secret, await _hereAt(tx, 'bj.${table.id}'));
    if (stale || quiet || await _bjCatchUp(tx, table, doc, secret, grace: const Duration(seconds: 60))) {
      _bump(doc);
      await _bjPut(tx, table, doc, secret);
    }
    return (doc, secret);
  }

  /// The hourly sweep: every blackjack table with people at it caught up
  /// ([_bjLook]). Returns how many tables changed.
  Future<int> tidyBjTables() async {
    var n = 0;
    for (final table in bjTables) {
      await store.transaction((tx) async {
        final before = await tx.get('bj/${table.id}');
        if (before != null && (await _bjLook(tx, table)).$1['version'] != before['version']) n++;
      });
    }
    return n;
  }

  /// [p]'s call came after they'd been gone too long ([Presence.goneForGood]):
  /// they (and anyone else gone) are stood up, and the table's returned
  /// without them.
  Future<Doc> _bjTooLate(Tx tx, BjTable table) async {
    final doc = await _bjTable(tx, table);
    final secret = await _bjSecret(tx, table);
    if (await _bjDropQuiet(tx, table, doc, secret, await _hereAt(tx, 'bj.${table.id}'))) {
      _bump(doc);
      await _bjPut(tx, table, doc, secret);
    }
    return doc;
  }

  /// Sits [p] at [tableId], in [seat] if it's open (else any open seat, or
  /// a bot's when the table's full).
  /// [checksIn]: an app that checks in ([Presence]); counted as here from now.
  /// [home]: at a party's home table that's empty, how to set it up
  /// ([HomeSetup]; the usual if not given); at one with people, it's
  /// joined as it is.
  Future<Doc> bjSit(Player p, String tableId, {int? seat, bool checksIn = false, Object? home}) =>
      store.transaction((tx) async {
        final party = homeTableParty(tableId);
        final BjTable table;
        final Doc doc, secret;
        if (party != null) {
          if (!await _inParty(tx, party, p.uid)) {
            throw const RefereeError(403, "That's another party's home table");
          }
          (table, doc, secret) = await _bjHomeFor(tx, tableId, HomeSetup.fromJson(home));
        } else {
          table = _bjTableOf(tableId);
          doc = await _bjTable(tx, table);
          secret = await _bjSecret(tx, table);
        }
        // One seat at a time: the app asks to leave another table first.
        await _oneSeat(tx, p.uid, 'bj.${table.id}');
        return _bjSitDown(tx, p, table, doc, secret, seat: seat, checksIn: checksIn);
      });

  /// A party's home table to sit at: caught up (the gone stood up); set up
  /// afresh as [setup] while nobody's at it.
  Future<(BjTable, Doc, Doc)> _bjHomeFor(Tx tx, String id, HomeSetup? setup) async {
    final saved = await tx.get('bj/$id');
    var table = saved == null ? null : BjTable.ofDoc(saved);
    if (table == null) {
      table = (setup ?? HomeSetup.usual).table(id: id);
      return (table, await _bjTable(tx, table), await _bjSecret(tx, table));
    }
    final (doc, secret) = await _bjLook(tx, table);
    final fresh = setup?.table(id: id);
    if (fresh == null || fresh == table || _bjPeople(doc).isNotEmpty) return (table, doc, secret);
    // A new setup: new limits, rules and stacks, and a new shoe for them.
    doc
      ..['home'] = setup!.toJson()
      ..['rules'] = setup.rules.toJson()
      ..['decks'] = setup.rules.decks
      ..['stacks'] = <String, Object?>{}
      ..['refills'] = <String, Object?>{}
      ..['shuffles'] = (doc['shuffles'] as int? ?? 0) + 1;
    secret
      ..['seed'] = wideSeed(_rng)
      ..['pos'] = 0;
    doc['left'] = _bjShoe(fresh, secret).left;
    return (fresh, doc, secret);
  }

  Future<Doc> _bjSitDown(
    Tx tx,
    Player p,
    BjTable table,
    Doc doc,
    Doc secret, {
    int? seat,
    bool checksIn = false,
  }) async {
    final seats = _bjSeats(doc);
    if (seats.any((s) => s?['id'] == p.uid)) return doc;
    await _modGate();
    if (table.playChips) {
      // Play chips: a stack to start with (or the one left from before).
      final stacks = _bjMap(doc['stacks']);
      if (stacks[p.uid] is! int) doc['stacks'] = {...stacks, p.uid: table.stack};
    } else {
      final w = await tx.get('wallets/${p.uid}');
      if (w == null) {
        throw const RefereeError(409, 'Your balance is still being set up: try again in a moment');
      }
      final balance = w['balance']! as int;
      if (balance < table.unlock) {
        throw RefereeError(409, '${table.name} opens once your balance reaches ${table.unlock}');
      }
      if (balance < table.min) throw RefereeError(409, 'You need ${table.min} to play at the ${table.name}');
    }
    var at = seat != null && seat >= 0 && seat < bjSeatCount && seats[seat] == null
        ? seat
        : seats.indexOf(null);
    if (at < 0) {
      final bots = [
        for (var i = 0; i < bjSeatCount; i++)
          if (seats[i]!['bot'] == true && !_bjInRound(doc, i)) i,
      ];
      if (bots.isEmpty) throw const RefereeError(409, 'The table is full');
      at = bots[_rng.nextInt(bots.length)];
    }
    // Here from now (an app that checks in); an older app is never judged
    // by an earlier visit's check-ins.
    final here = await _hereAt(tx, 'bj.${table.id}');
    if (checksIn) {
      _checkIn(tx, 'bj.${table.id}', here, p.uid, always: true);
    } else if (here.remove(p.uid) != null) {
      _putHere(tx, 'bj.${table.id}', here);
    }
    _forgetIdle(doc, p.uid);
    seats[at] = {
      'id': p.uid,
      'name': Referee.cleanName(p.name),
      'avatar': p.avatar,
      'skips': 0,
      'timeouts': 0,
    };
    doc['seats'] = [
      for (final x in seats) x == null ? null : {...x},
    ];
    _countAfter(tx, 'started:bj');
    if (doc['phase'] == 'idle' || doc['phase'] == null) _bjOpenBetting(table, doc);
    _bump(doc);
    await _bjPut(tx, table, doc, secret);
    return doc;
  }

  /// [p] tops their play chips back up to the starting stack at a home
  /// table (not while they have a hand in play).
  Future<Doc> bjRefill(Player p, String tableId) => store.transaction((tx) async {
    final table = await _bjTableIn(tx, tableId);
    if (!table.playChips) throw const RefereeError(400, 'Only home tables have play chips');
    if (!await _sawAt(tx, 'bj.${table.id}', p.uid)) return _bjTooLate(tx, table);
    final doc = await _bjTable(tx, table);
    final secret = await _bjSecret(tx, table);
    final seat = _bjSeatOf(doc, p.uid);
    if (_bjInRound(doc, seat) && doc['phase'] != 'done') {
      throw const RefereeError(409, 'Refill once this hand is over');
    }
    final stacks = _bjMap(doc['stacks']);
    final have = stacks[p.uid] as int? ?? 0;
    if (have >= table.stack!) return doc;
    final refills = _bjMap(doc['refills']);
    doc
      ..['stacks'] = {...stacks, p.uid: table.stack}
      ..['refills'] = {...refills, p.uid: (refills[p.uid] as int? ?? 0) + 1};
    _bjBack(doc, seat);
    _bump(doc);
    await _bjPut(tx, table, doc, secret);
    return doc;
  });

  /// [p]'s bet for the coming round (0 = sitting this one out). Once every
  /// person has answered, the cards go out.
  Future<Doc> bjBet(Player p, String tableId, int amount) => store.transaction((tx) async {
    final table = await _bjTableIn(tx, tableId);
    if (!await _sawAt(tx, 'bj.${table.id}', p.uid)) return _bjTooLate(tx, table);
    final doc = await _bjTable(tx, table);
    final secret = await _bjSecret(tx, table);
    final seat = _bjSeatOf(doc, p.uid);
    _bjBack(doc, seat);
    if (doc['phase'] != 'betting') {
      throw const RefereeError(409, 'Betting is closed: wait for the next round');
    }
    if (amount != 0) {
      if (amount < table.min || amount > table.max) {
        throw RefereeError(400, 'Bet ${table.min} to ${table.max}');
      }
      if (await _bjFunds(tx, table, doc, p.uid) < amount) {
        throw RefereeError(
          409,
          table.playChips ? "You haven't the chips for that" : "Your balance doesn't cover that",
        );
      }
    }
    final wants = _bjMap(doc['wants']);
    wants['$seat'] = amount;
    doc['wants'] = wants;
    if (_bjAllBet(doc)) await _bjDeal(tx, table, doc, secret);
    _bump(doc);
    await _bjPut(tx, table, doc, secret);
    return doc;
  });

  /// [p]'s answer to insurance.
  Future<Doc> bjInsure(Player p, String tableId, bool yes) => store.transaction((tx) async {
    final table = await _bjTableIn(tx, tableId);
    if (!await _sawAt(tx, 'bj.${table.id}', p.uid)) return _bjTooLate(tx, table);
    final doc = await _bjTable(tx, table);
    final secret = await _bjSecret(tx, table);
    final seat = _bjSeatOf(doc, p.uid);
    _bjBack(doc, seat);
    if (doc['phase'] != 'insurance') throw const RefereeError(409, 'No insurance on offer');
    final answers = _bjMap(doc['answers']);
    answers['$seat'] = yes;
    doc['answers'] = answers;
    if (_bjAllInsured(doc)) await _bjResolveInsurance(tx, table, doc, secret);
    _bump(doc);
    await _bjPut(tx, table, doc, secret);
    return doc;
  });

  /// [p]'s move ([version]: the table as they saw it).
  Future<Doc> bjMove(Player p, String tableId, int version, String move, {int? once}) =>
      store.transaction((tx) async {
        final table = await _bjTableIn(tx, tableId);
        if (!await _sawAt(tx, 'bj.${table.id}', p.uid)) return _bjTooLate(tx, table);
        final doc = await _bjTable(tx, table);
        final secret = await _bjSecret(tx, table);
        if (Referee._landed(doc, p.uid, once)) return doc;
        if (doc['version'] != version) throw const RefereeError(409, 'Out of date: the table moved on');
        final seat = _bjSeatOf(doc, p.uid);
        _bjBack(doc, seat);
        if (doc['phase'] != 'playing' || doc['turn'] != seat) throw const RefereeError(409, 'Not your turn');
        final m = BjMove.values.where((v) => v.name == move).firstOrNull;
        if (m == null) throw const RefereeError(400, 'Not a move');
        final r = _bjReplay(table, doc, secret);
        final balance = await _bjFunds(tx, table, doc, p.uid);
        // What they can still cover: the wallet (or play chips), less what
        // doubles and splits already put on the table this round.
        final free = balance - (r.round.staked(seat) - _bjBet(doc, seat)!);
        if (!r.round.moves(balance: free).contains(m)) throw const RefereeError(409, "You can't do that now");
        _bjMoves(doc).add([seat, m.name]);
        Referee._land(doc, p.uid, once);
        (_bjSeats(doc)[seat]!)['timeouts'] = 0;
        await _bjPlayOn(tx, table, doc, secret);
        _bump(doc);
        await _bjPut(tx, table, doc, secret);
        return doc;
      });

  /// Moves the table on when something's due: betting closes, insurance
  /// runs out, a turn runs out (stood for them; twice and they're stood
  /// up), or the next round opens. Any phone at the table asks. [here]:
  /// the phone checking in (every few seconds); people whose phones have
  /// gone quiet are stood up at once ([Presence]), so nobody waits on them.
  /// [away]: the person has stepped away ([Presence]'s `_stepAway`).
  /// [device]: which of their devices is checking in.
  Future<Doc> bjTick(
    Player p,
    String tableId, {
    bool here = false,
    bool away = false,
    String? device,
    int? beat,
  }) async => {
    ...await _bjTick(p, tableId, here: here, away: away, device: device, beat: beat),
    // This referee understands a check-in's `beat` ([Presence]).
    'beats': 1,
  };

  Future<Doc> _bjTick(
    Player p,
    String tableId, {
    required bool here,
    required bool away,
    String? device,
    int? beat,
  }) => store.transaction((tx) async {
    await Referee._warm(tx, ['bj/$tableId', 'here/bj.$tableId']);
    final table = await _bjTableIn(tx, tableId);
    final doc = await _bjTable(tx, table);
    if (!_bjPeople(doc).any((s) => s['id'] == p.uid)) return doc;
    final checkIns = await _hereAt(tx, 'bj.${table.id}');
    var changed = false;
    // Back after too long ([Presence.goneForGood]): not checked in;
    // stood up below.
    final tooLate = _quiet(checkIns, p.uid, after: Presence.goneForGood);
    if (away) {
      _stepAway(tx, 'bj.${table.id}', checkIns, p.uid, device: device);
    } else if (here && !tooLate) {
      _checkIn(
        tx,
        'bj.${table.id}',
        checkIns,
        p.uid,
        device: device,
        beat: beat,
        waitedSince: _bjWaitsOn(doc, _bjSeatOf(doc, p.uid)),
      );
      // Back from a quiet spell: dealt in again from the next round.
      changed = _bjBack(doc, _bjSeatOf(doc, p.uid));
    }
    // Most check-ins find nothing to do: the shoe (the table's secret)
    // is read only when something is.
    if (!changed && !_bjAnyQuiet(doc, checkIns) && !_bjDue(doc)) return doc;
    final secret = await _bjSecret(tx, table);
    if (await _bjDropQuiet(tx, table, doc, secret, checkIns)) changed = true;
    if (await _bjStep(tx, table, doc, secret)) changed = true;
    if (!changed) return doc;
    _bump(doc);
    await _bjPut(tx, table, doc, secret);
    return doc;
  });

  /// People whose phones have gone quiet are sat out (`away`: no bet,
  /// the dealer stands for them, insurance declined) so nobody waits on
  /// them; back on their next check-in; stood up once they've been quiet
  /// for [Presence.goneForGood]. Then, if everyone still here has bet, the
  /// cards go out.
  /// Whether [_bjDropQuiet] has anyone to sit out or stand up.
  bool _bjAnyQuiet(Doc doc, Doc here) => _bjSeats(doc).indexed.any((e) {
    final (s, seat) = e;
    final id = seat?['id'] as String?;
    if (id == null || !_gone(here, id, waitedSince: _bjWaitsOn(doc, s))) return false;
    return _quiet(here, id, after: Presence.goneForGood) || seat!['away'] != true;
  });

  /// Since when the table has been waiting on seat [s] (its turn, its bet,
  /// its answer to insurance), or null when it isn't.
  int? _bjWaitsOn(Doc doc, int s) {
    final seat = s < 0 ? null : _bjSeats(doc)[s];
    if (seat == null || seat['id'] == null || seat['away'] == true) return null;
    final waits = switch (doc['phase']) {
      'playing' => doc['turn'] == s,
      'betting' => !_bjMap(doc['wants']).containsKey('$s'),
      'insurance' => _bjInRound(doc, s) && !_bjMap(doc['answers']).containsKey('$s'),
      _ => false,
    };
    return waits ? doc['turnAt'] as int? : null;
  }

  Future<bool> _bjDropQuiet(Tx tx, BjTable table, Doc doc, Doc secret, Doc here) async {
    var changed = false;
    for (var s = 0; s < bjSeatCount; s++) {
      final seat = _bjSeats(doc)[s];
      final id = seat?['id'] as String?;
      if (id == null || !_gone(here, id, waitedSince: _bjWaitsOn(doc, s))) continue;
      if (_quiet(here, id, after: Presence.goneForGood)) {
        _noteIdle(doc, id);
        await _bjStandUp(tx, table, doc, secret, s);
        changed = true;
      } else if (seat!['away'] != true) {
        seat['away'] = true;
        doc['seats'] = [for (final (i, x) in _bjSeats(doc).indexed) i == s ? seat : x];
        changed = true;
        if (doc['phase'] == 'playing' && doc['turn'] == s) {
          _bjStoodFor(doc, s);
          _bjMoves(doc).add([s, BjMove.stand.name]);
          await _bjPlayOn(tx, table, doc, secret);
        }
      }
    }
    if (!changed) return false;
    if (_bjPeople(doc).isEmpty) {
      if (doc['phase'] == 'betting') doc['phase'] = 'idle';
    } else if (doc['phase'] == 'betting' && _bjAllBet(doc)) {
      await _bjDeal(tx, table, doc, secret);
    } else if (doc['phase'] == 'insurance' && _bjAllInsured(doc)) {
      await _bjResolveInsurance(tx, table, doc, secret);
    }
    return true;
  }

  /// [seat] is back (it checked in, or bet / moved): no longer away. True
  /// if it had been.
  bool _bjBack(Doc doc, int seat) {
    final s = _bjSeats(doc)[seat];
    if (s == null || s['away'] != true) return false;
    s.remove('away');
    s['skips'] = 0;
    doc['seats'] = [for (final (i, x) in _bjSeats(doc).indexed) i == seat ? s : x];
    return true;
  }

  /// Everyone here (not away) has bet or passed.
  bool _bjAllBet(Doc doc) {
    final wants = _bjMap(doc['wants']);
    final seats = _bjSeats(doc);
    return [
      for (var s = 0; s < bjSeatCount; s++)
        if (seats[s]?['id'] != null && seats[s]!['away'] != true) s,
    ].every((s) => wants.containsKey('$s'));
  }

  /// Everyone here (not away) with a bet has answered insurance.
  bool _bjAllInsured(Doc doc) {
    final answers = _bjMap(doc['answers']);
    final seats = _bjSeats(doc);
    return [
      for (var s = 0; s < bjSeatCount; s++)
        if (seats[s]?['id'] != null && seats[s]!['away'] != true && _bjInRound(doc, s)) s,
    ].every((s) => answers.containsKey('$s'));
  }

  /// Stands [p] up: now, or (mid-round, with cards) once the round's over.
  Future<Doc> bjLeave(Player p, String tableId) => store.transaction((tx) async {
    final table = await _bjTableIn(tx, tableId);
    final doc = await _bjTable(tx, table);
    final secret = await _bjSecret(tx, table);
    final seat = _bjSeats(doc).indexWhere((s) => s?['id'] == p.uid);
    if (seat < 0) return doc;
    await _bjStandUp(tx, table, doc, secret, seat);
    if (doc['phase'] == 'betting') {
      if (_bjPeople(doc).isEmpty) {
        doc['phase'] = 'idle';
      } else if (_bjAllBet(doc)) {
        // The others were only waiting for this bet.
        await _bjDeal(tx, table, doc, secret);
      }
    }
    _bump(doc);
    await _bjPut(tx, table, doc, secret);
    return doc;
  });

  /// Stands up whoever's in [seat]: the seat's free at once (they can sit
  /// elsewhere straight away). Mid-round, the dealer stands for them and
  /// they're paid when it settles (`gone` remembers who to pay).
  Future<void> _bjStandUp(Tx tx, BjTable table, Doc doc, Doc secret, int seat) async {
    final seats = _bjSeats(doc);
    final uid = seats[seat]?['id'] as String?;
    if (uid == null) return;
    final midRound = _bjInRound(doc, seat) && doc['phase'] != 'done';
    if (midRound) doc['gone'] = {..._bjMap(doc['gone']), '$seat': uid};
    seats[seat] = null;
    doc['seats'] = [
      for (final x in seats) x == null ? null : {...x},
    ];
    final wants = _bjMap(doc['wants'])..remove('$seat');
    doc['wants'] = wants;
    if (midRound) {
      if (doc['phase'] == 'insurance') {
        final answers = _bjMap(doc['answers']);
        answers['$seat'] = false;
        doc['answers'] = answers;
        if (_bjAllInsured(doc)) await _bjResolveInsurance(tx, table, doc, secret);
      } else if (doc['turn'] == seat) {
        await _bjPlayOn(tx, table, doc, secret);
      }
    }
  }

  /// Nothing's happened at the table for a while (nobody's phone is moving
  /// it on): whoever's still seated has gone. Stands them all up.
  Future<bool> _bjClearStale(Tx tx, BjTable table, Doc doc, Doc secret) async {
    final last = doc['turnAt'] as int? ?? doc['endedAt'] as int? ?? 0;
    if (_now - last < bjStale.inMilliseconds) return false;
    var changed = false;
    for (var s = 0; s < bjSeatCount; s++) {
      final id = _bjSeats(doc)[s]?['id'];
      if (id is String) {
        _noteIdle(doc, id);
        await _bjStandUp(tx, table, doc, secret, s);
        changed = true;
      }
    }
    if (_bjPeople(doc).isEmpty && doc['phase'] == 'betting') doc['phase'] = 'idle';
    return changed;
  }

  // --- Steps ------------------------------------------------------------------

  /// Whether [_bjStep] has a step to take now.
  bool _bjDue(Doc doc, {Duration grace = Duration.zero}) {
    final deadline = doc['deadline'] as int?;
    final due = deadline != null && _now >= deadline + grace.inMilliseconds;
    return switch (doc['phase']) {
      'betting' || 'insurance' || 'playing' => due,
      'done' => _now >= (doc['endedAt'] as int? ?? 0) + (bjPause + grace).inMilliseconds,
      _ => _bjPeople(doc).isNotEmpty,
    };
  }

  Future<bool> _bjStep(Tx tx, BjTable table, Doc doc, Doc secret, {Duration grace = Duration.zero}) async {
    if (!_bjDue(doc, grace: grace)) return false;
    final deadline = doc['deadline'] as int?;
    final due = deadline != null && _now >= deadline + grace.inMilliseconds;
    switch (doc['phase']) {
      case 'betting':
        if (!due) return false;
        await _bjDeal(tx, table, doc, secret);
        return true;
      case 'insurance':
        if (!due) return false;
        await _bjResolveInsurance(tx, table, doc, secret);
        return true;
      case 'playing':
        if (!due) return false;
        final turn = doc['turn']! as int;
        final s = _bjSeats(doc)[turn];
        if (s != null) {
          s['timeouts'] = (s['timeouts'] as int? ?? 0) + 1;
          if ((s['timeouts']! as int) >= 2) s['leaving'] = true;
        }
        _bjStoodFor(doc, turn);
        _bjMoves(doc).add([turn, BjMove.stand.name]);
        await _bjPlayOn(tx, table, doc, secret);
        return true;
      case 'done':
        final ended = doc['endedAt'] as int? ?? 0;
        if (_now < ended + (bjPause + grace).inMilliseconds) return false;
        _bjOpenBetting(table, doc);
        return true;
      default:
        if (_bjPeople(doc).isEmpty) return false;
        _bjOpenBetting(table, doc);
        return true;
    }
  }

  /// Steps an abandoned table along (a few steps per look).
  Future<bool> _bjCatchUp(Tx tx, BjTable table, Doc doc, Doc secret, {required Duration grace}) async {
    var changed = false;
    for (var i = 0; i < 20 && _bjPeople(doc).isNotEmpty; i++) {
      if (!await _bjStep(tx, table, doc, secret, grace: grace)) break;
      changed = true;
    }
    return changed;
  }

  void _bjOpenBetting(BjTable table, Doc doc) {
    if (_bjPeople(doc).isEmpty) {
      doc['phase'] = 'idle';
      doc['deadline'] = null;
      return;
    }
    doc
      ..['phase'] = 'betting'
      ..['no'] = (doc['no'] as int? ?? 0) + 1
      ..['bets'] = List<int?>.filled(bjSeatCount, null)
      ..['wants'] = <String, Object?>{}
      ..['answers'] = <String, Object?>{}
      ..['insured'] = null
      ..['moves'] = <Object?>[]
      ..['cards'] = <Object?>[]
      ..['hole'] = null
      ..['turn'] = null
      ..['payouts'] = null
      ..['gone'] = null
      ..['deadline'] = _now + bjBetting.inMilliseconds
      ..['turnAt'] = _now;
  }

  /// Bets down (people's from the wallet, bots' from their chips) and the
  /// cards out. Nobody betting: people who sat it out too often are stood
  /// up, and betting opens again.
  Future<void> _bjDeal(Tx tx, BjTable table, Doc doc, Doc secret) async {
    final seats = _bjSeats(doc);
    final wants = _bjMap(doc['wants']);
    final shoe = _bjShoe(table, secret);
    final bets = List<int?>.filled(bjSeatCount, null);
    for (var s = 0; s < bjSeatCount; s++) {
      final seat = seats[s];
      if (seat == null) continue;
      if (seat['bot'] == true) {
        final bot = _bjBot(table, seat);
        final b = bot.bet(
          min: table.min,
          max: table.max,
          chips: seat['chips']! as int,
          trueCount: shoe.trueCount,
        );
        if (b >= table.min) bets[s] = b;
        continue;
      }
      final want = wants['$s'] as int? ?? 0;
      final uid = seat['id']! as String;
      final balance = await _bjFunds(tx, table, doc, uid);
      if (want >= table.min && want <= table.max && want <= balance && seat['leaving'] != true) {
        bets[s] = want;
        await _bjPay(tx, table, doc, uid, -want);
        seat['skips'] = 0;
      } else if (seat['away'] == true && seat['leaving'] != true) {
        // Sat out while their phone is quiet: no bet, no skip counted.
      } else {
        seat['skips'] = (seat['skips'] as int? ?? 0) + 1;
        if ((seat['skips']! as int) >= bjMaxSkips || seat['leaving'] == true) seats[s] = null;
      }
    }
    doc['seats'] = [
      for (final x in seats) x == null ? null : {...x},
    ];
    final anyPerson = [
      for (var s = 0; s < bjSeatCount; s++)
        if (bets[s] != null && seats[s]?['id'] != null) s,
    ];
    if (anyPerson.isEmpty) {
      _bjOpenBetting(table, doc);
      return;
    }
    // Alone at the table (but for bots) after a cold run: now and then a
    // losing deal is quietly passed over (its cards burnt).
    final people = seats.where((x) => x != null && x['bot'] != true).length;
    if (anyPerson.length == 1 && people == 1) {
      final s = anyPerson.single;
      final burn = secondChanceBurn(
        trial: _bjShoe(table, secret),
        bets: bets,
        rules: table.onlineRules,
        seat: s,
        streak: _bjMap(secret['lost'])[seats[s]!['id']] as int? ?? 0,
        rng: _rng,
      );
      if (burn > 0) secret['pos'] = (secret['pos']! as int) + burn;
    }
    doc['bets'] = bets;
    doc['phase'] = 'playing';
    await _bjPlayOn(tx, table, doc, secret);
  }

  /// Insurance answered (or run out): bots decide, and play goes on.
  Future<void> _bjResolveInsurance(Tx tx, BjTable table, Doc doc, Doc secret) async {
    final seats = _bjSeats(doc);
    final answers = _bjMap(doc['answers']);
    final shoe = _bjShoe(table, secret);
    final insured = <int>[];
    for (var s = 0; s < bjSeatCount; s++) {
      final bet = _bjBet(doc, s);
      final seat = seats[s];
      if (bet == null || seat == null || bet ~/ 2 == 0) continue;
      if (seat['bot'] == true) {
        if ((seat['chips']! as int) >= bet ~/ 2 && _bjBot(table, seat).insure(shoe.trueCount)) insured.add(s);
      } else if (answers['$s'] == true && _bjInRound(doc, s)) {
        if (await _bjFunds(tx, table, doc, seat['id']! as String) >= bet ~/ 2) insured.add(s);
      }
    }
    doc['insured'] = insured;
    doc['phase'] = 'playing';
    await _bjPlayOn(tx, table, doc, secret);
  }

  /// Plays the bots' turns, then stops at a person's turn (or insurance),
  /// or settles the round.
  Future<void> _bjPlayOn(Tx tx, BjTable table, Doc doc, Doc secret) async {
    for (var guard = 0; guard < 200; guard++) {
      final r = _bjReplay(table, doc, secret);
      final round = r.round;
      if (round.insuring) {
        doc
          ..['phase'] = 'insurance'
          ..['turn'] = null
          ..['deadline'] = _now + bjInsurance.inMilliseconds
          ..['turnAt'] = _now;
        _bjPublish(table, doc, secret, r);
        return;
      }
      if (round.settled) {
        await _bjSettle(tx, table, doc, secret, r);
        return;
      }
      final (s, _) = round.turn!;
      final seat = _bjSeats(doc)[s];
      // Someone who got up mid-round (or whose phone is quiet): the dealer
      // stands for them.
      if (seat == null || seat['away'] == true || !_bjInRound(doc, s)) {
        _bjStoodFor(doc, s);
        _bjMoves(doc).add([s, BjMove.stand.name]);
        continue;
      }
      if (seat['bot'] == true) {
        final bot = _bjBot(table, seat);
        final m = bot.decide(round.current, round.upCard, round.moves(balance: seat['chips']! as int));
        _bjMoves(doc).add([s, m.name]);
        continue;
      }
      doc
        ..['turn'] = s
        ..['deadline'] = _now + bjTurn.inMilliseconds
        ..['turnAt'] = _now;
      _bjPublish(table, doc, secret, r);
      return;
    }
  }

  /// Pays the round: people's wallets get their bet back plus the round's
  /// net (doubles, splits and insurance settle here), bots' chips move;
  /// the shoe moves on (a fresh one past the cut card); leavers go; a bot
  /// may get up or sit down.
  Future<void> _bjSettle(Tx tx, BjTable table, Doc doc, Doc secret, _BjState r) async {
    final seats = _bjSeats(doc);
    final payouts = <String, Object?>{};
    for (final s in r.round.inPlay) {
      final net = r.round.net(s);
      payouts['$s'] = net;
      final seat = seats[s];
      final goneUid = _bjMap(doc['gone'])['$s'] as String?;
      if (seat == null || goneUid != null) {
        // They got up mid-round: still paid.
        if (goneUid != null) await _bjPay(tx, table, doc, goneUid, _bjBet(doc, s)! + net);
        continue;
      }
      if (seat['bot'] == true) {
        seat['chips'] = (seat['chips']! as int) + net;
      } else {
        final uid = seat['id']! as String;
        await _bjPay(tx, table, doc, uid, _bjBet(doc, s)! + net);
        // Losses in a row, for the second chance.
        final lost = {..._bjMap(secret['lost'])};
        if (net < 0) {
          lost[uid] = (lost[uid] as int? ?? 0) + 1;
        } else if (net > 0) {
          lost.remove(uid);
        }
        secret['lost'] = lost;
      }
    }
    doc
      ..['phase'] = 'done'
      ..['turn'] = null
      ..['deadline'] = null
      ..['payouts'] = payouts
      ..['endedAt'] = _now;
    _bjPublish(table, doc, secret, r, reveal: true);
    // The shoe moves on; past the cut card a fresh one.
    secret['pos'] = (secret['pos']! as int) + r.drawn;
    if (_bjShoe(table, secret).due) {
      secret
        ..['seed'] = wideSeed(_rng)
        ..['pos'] = 0;
      doc['shuffles'] = (doc['shuffles'] as int? ?? 0) + 1;
    }
    final fresh = _bjShoe(table, secret);
    doc
      ..['left'] = fresh.left
      ..['decks'] = table.onlineRules.decks;
    // Leavers go; broke bots go, now and then one cashes out; someone new
    // may sit down.
    for (var s = 0; s < bjSeatCount; s++) {
      final seat = seats[s];
      if (seat == null) continue;
      if (seat['leaving'] == true) seats[s] = null;
      if (seat['bot'] == true && ((seat['chips']! as int) < table.min || _rng.nextDouble() < 0.05)) {
        seats[s] = null;
      }
    }
    final open = [
      for (var s = 0; s < bjSeatCount; s++)
        if (seats[s] == null) s,
    ];
    // Bots come and go at the casino; a home table is the party's own.
    if (open.isNotEmpty && !table.playChips && _rng.nextDouble() < 0.15) {
      seats[open[_rng.nextInt(open.length)]] = _bjNewBot(table, seats);
    }
    doc['seats'] = [
      for (final x in seats) x == null ? null : {...x},
    ];
  }

  /// The round so far for phones: the cards dealt (the hole card hidden
  /// until [reveal]), and the shoe's count.
  void _bjPublish(BjTable table, Doc doc, Doc secret, _BjState r, {bool reveal = false}) {
    final hole = 2 * r.round.inPlay.length + 1;
    doc['hole'] = hole;
    doc['cards'] = [
      for (var i = 0; i < r.cards.length; i++)
        i == hole && !reveal && !r.round.holeShown ? null : r.cards[i].toString(),
    ];
    doc['left'] = r.shoe.left;
    doc['decks'] = table.onlineRules.decks;
  }

  // --- Replay --------------------------------------------------------------------

  Shoe _bjShoe(BjTable table, Doc secret) {
    final shoe = Shoe(Random(secret['seed']! as int), decks: table.onlineRules.decks);
    for (var i = 0; i < (secret['pos']! as int); i++) {
      shoe.draw();
    }
    return shoe;
  }

  /// The round rebuilt from the bets, insurance and moves.
  _BjState _bjReplay(BjTable table, Doc doc, Doc secret) {
    final shoe = _bjShoe(table, secret);
    final before = shoe.left;
    final round = BjRound(
      shoe: shoe,
      bets: [for (var s = 0; s < bjSeatCount; s++) _bjBet(doc, s)],
      rules: table.onlineRules,
    );
    final insured = doc['insured'] as List?;
    if (round.insuring && insured != null) round.insure({for (final s in insured) s as int});
    for (final m in _bjMoves(doc)) {
      final mv = BjMove.values.byName((m as List)[1]! as String);
      if (round.playing) round.act(mv);
    }
    final drawn = before - shoe.left;
    final copy = _bjShoe(table, secret);
    return _BjState(shoe, round, drawn, [for (var i = 0; i < drawn; i++) copy.draw()]);
  }

  // --- Docs and seats --------------------------------------------------------------

  BjTable _bjTableOf(String id) => BjTable.byId(id) ?? (throw const RefereeError(404, 'No such table'));

  /// The table [id]: a casino table, or a home table as it's been set up.
  Future<BjTable> _bjTableIn(Tx tx, String id) async {
    if (homeTableParty(id) == null) return _bjTableOf(id);
    final doc = await tx.get('bj/$id');
    return (doc == null ? null : BjTable.ofDoc(doc)) ?? (throw const RefereeError(404, 'No such table'));
  }

  /// What [uid] has to bet with at [table]: their pips (wallet), or at a
  /// home table their play chips.
  Future<int> _bjFunds(Tx tx, BjTable table, Doc doc, String uid) async => table.playChips
      ? _bjMap(doc['stacks'])[uid] as int? ?? 0
      : (await tx.get('wallets/$uid'))?['balance'] as int? ?? 0;

  /// [delta] into (or out of) [uid]'s pips, or their play chips at a home
  /// table.
  Future<void> _bjPay(Tx tx, BjTable table, Doc doc, String uid, int delta) async {
    if (table.playChips) {
      final stacks = _bjMap(doc['stacks']);
      doc['stacks'] = {...stacks, uid: (stacks[uid] as int? ?? 0) + delta};
      return;
    }
    final w = await tx.get('wallets/$uid');
    if (w != null) _setWallet(tx, uid, {...w, 'balance': (w['balance']! as int) + delta});
  }

  /// What people see the table called ("the Blackjack main floor").
  static String _bjName(BjTable table) =>
      table.playChips ? 'the home Blackjack table' : 'the Blackjack ${table.name.toLowerCase()}';

  Future<Doc> _bjTable(Tx tx, BjTable table) async {
    final doc = await tx.get('bj/${table.id}');
    if (doc != null) return doc;
    if (table.playChips) {
      // A home table: nobody there yet, no bots ever.
      return {
        'table': table.id,
        'home': HomeSetup(
          stack: table.stack!,
          min: table.min,
          max: table.max,
          rules: table.onlineRules,
        ).toJson(),
        'seats': List<Doc?>.filled(bjSeatCount, null),
        'stacks': <String, Object?>{},
        'phase': 'idle',
        'no': 0,
        'version': 0,
        'shuffles': 0,
        'decks': table.onlineRules.decks,
        'rules': table.onlineRules.toJson(),
      };
    }
    final seats = List<Doc?>.filled(bjSeatCount, null);
    final n = 1 + _rng.nextInt(4);
    final at = [for (var s = 0; s < bjSeatCount; s++) s]..shuffle(_rng);
    for (final s in at.take(n)) {
      seats[s] = _bjNewBot(table, seats);
    }
    return {
      'table': table.id,
      'seats': seats,
      'phase': 'idle',
      'no': 0,
      'version': 0,
      'shuffles': 0,
      'decks': table.onlineRules.decks,
      'rules': table.onlineRules.toJson(),
      'shuffledAt': _now,
    };
  }

  Future<Doc> _bjSecret(Tx tx, BjTable table) async =>
      await tx.get('bjSecrets/${table.id}') ?? {'seed': wideSeed(_rng), 'pos': 0};

  /// Saves the table; anyone who sat down or got up there is noted on
  /// their `players/{uid}` (`at`: [Presence]'s `_noteSeats`).
  Future<void> _bjPut(Tx tx, BjTable table, Doc doc, Doc secret) async {
    final key = 'bj.${table.id}';
    final before = await _seatsBefore(tx, key, () async => _bjSeated(await tx.get('bj/${table.id}')));
    if (table.playChips) {
      // A home table goes a day after its last change.
      _put(tx, 'bj/${table.id}', doc);
      _put(tx, 'bjSecrets/${table.id}', secret);
    } else {
      tx.set('bj/${table.id}', doc);
      tx.set('bjSecrets/${table.id}', secret);
    }
    await _noteSeats(tx, key, 'bj', table.id, _bjName(table), before, _bjSeated(doc));
  }

  static Set<String> _bjSeated(Doc? doc) => {
    for (final s in (doc?['seats'] as List?) ?? const [])
      if (s is Map && s['bot'] != true && s['id'] is String && s['leaving'] != true) s['id']! as String,
  };

  /// With nobody there, a fresh crowd every 20 minutes.
  bool _bjShuffleBots(BjTable table, Doc doc) {
    final at = doc['shuffledAt'] as int? ?? 0;
    if (_now - at < 20 * 60 * 1000) return false;
    final seats = List<Doc?>.filled(bjSeatCount, null);
    final n = 1 + _rng.nextInt(4);
    final order = [for (var s = 0; s < bjSeatCount; s++) s]..shuffle(_rng);
    for (final s in order.take(n)) {
      seats[s] = _bjNewBot(table, seats);
    }
    doc
      ..['seats'] = seats
      ..['shuffledAt'] = _now
      ..['phase'] = 'idle';
    return true;
  }

  Doc _bjNewBot(BjTable table, List<Doc?> seats) {
    final taken = {for (final s in seats) s?['name']};
    final names = [...botNames.where((n) => !taken.contains(n))]..shuffle(_rng);
    return {
      'name': names.first,
      'bot': true,
      'look': _looks[_rng.nextInt(_looks.length)],
      'style': _rng.nextInt(BjStyle.values.length),
      'chips': table.min * (20 + _rng.nextInt(40)),
    };
  }

  BjBot _bjBot(BjTable table, Doc seat) =>
      BjBot(style: BjStyle.values[seat['style'] as int? ?? 0], difficulty: table.difficulty, rng: _rng);

  static List<Doc?> _bjSeats(Doc doc) => [
    for (final s in (doc['seats']! as List)) (s as Map?)?.cast<String, Object?>(),
  ];

  /// The dealer stood for the person in [s] (away, or out of time):
  /// counted (`as`), for their phone to tell them when they're back.
  static void _bjStoodFor(Doc doc, int s) {
    final seat = _bjSeats(doc)[s];
    if (seat == null || seat['id'] == null || !_bjInRound(doc, s)) return;
    final stood = {...seat, 'as': (seat['as'] as int? ?? 0) + 1};
    doc['seats'] = [for (final (i, x) in _bjSeats(doc).indexed) i == s ? stood : x];
  }

  static Iterable<Doc> _bjPeople(Doc doc) => _bjSeats(doc).nonNulls.where((s) => s['id'] != null);

  static List<Object?> _bjMoves(Doc doc) => (doc['moves'] ??= <Object?>[]) as List<Object?>;

  static Map<String, Object?> _bjMap(Object? m) => m is Map ? m.cast<String, Object?>() : <String, Object?>{};

  static int? _bjBet(Doc doc, int seat) {
    final bets = doc['bets'] as List?;
    return bets == null || seat >= bets.length ? null : bets[seat] as int?;
  }

  /// Whoever's in [seat] now has a hand in this round. (Not someone who
  /// took the seat of one who got up in the middle of it: that hand stays
  /// the leaver's, `gone`.)
  static bool _bjInRound(Doc doc, int seat) =>
      _bjBet(doc, seat) != null &&
      doc['phase'] != 'betting' &&
      doc['phase'] != 'idle' &&
      !_bjMap(doc['gone']).containsKey('$seat');

  int _bjSeatOf(Doc doc, String uid) {
    final s = _bjSeats(doc).indexWhere((x) => x?['id'] == uid);
    if (s < 0) throw const RefereeError(403, "You're not at this table");
    return s;
  }
}

class _BjState {
  _BjState(this.shoe, this.round, this.drawn, this.cards);
  final Shoe shoe;
  final BjRound round;

  /// Cards drawn this round, in order.
  final int drawn;
  final List<PlayingCard> cards;
}
