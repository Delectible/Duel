part of 'referee.dart';

/// Who's still there at the shared tables. A phone sitting at a cash or
/// blackjack table checks in every few seconds ([Presence.beatEvery]);
/// the referee keeps the last time per person in `here/{table}` (its own
/// document, so a check-in doesn't touch the table everyone watches). A
/// person whose phone has gone quiet ([Presence.goneAfter]: the app was
/// closed, killed, or lost its connection) doesn't hold the table up:
/// their turns are played for them at once and they're sat out, then
/// stood up. Apps too old to check in are never in the list, and keep the
/// old rules (their clocks run out).
extension Presence on Referee {
  /// How often a phone at a table checks in.
  static const beatEvery = Duration(seconds: 5);

  /// Quiet this long and a person is taken to have gone.
  static const goneAfter = Duration(seconds: 15);

  /// Gone this long and they're stood up (chips back).
  static const goneForGood = Duration(minutes: 2);

  /// Check-ins for [table] (uid -> ms).
  Future<Doc> _hereAt(Tx tx, String table) async => {...?await tx.get('here/$table')};

  /// [uid]'s phone checked in at [table]. [device]: which of their
  /// devices (one player can sit at the table from a phone and a browser
  /// at once): kept as `uid:device` too, so one device stepping away
  /// doesn't sit them out while another is still here ([_stepAway]).
  void _checkIn(Tx tx, String table, Doc here, String uid, {String? device}) {
    here.removeWhere((_, t) => t is! int || _now - t > const Duration(days: 1).inMilliseconds);
    here[uid] = _now;
    if (device != null) here['$uid:$device'] = _now;
    tx.set('here/$table', here);
  }

  /// [uid]'s phone says they've stepped away (a hidden desktop tab, "Are
  /// you still here?"): taken as gone quiet from now, so their turns are
  /// played for them and they're sat out at once, then stood up after
  /// [goneForGood] as for any quiet phone. Their next check-in is back.
  /// Another of their devices ([device] is the one stepping away) that
  /// checked in lately is still here: then nothing changes but this
  /// device's own entry (the two never fight over the seat).
  void _stepAway(Tx tx, String table, Doc here, String uid, {String? device}) {
    if (!here.containsKey(uid) || _quiet(here, uid)) return;
    if (device != null) {
      here.remove('$uid:$device');
      final others = here.entries.any(
        (e) =>
            e.key.startsWith('$uid:') &&
            e.value is int &&
            _now - (e.value! as int) <= goneAfter.inMilliseconds,
      );
      if (others) {
        tx.set('here/$table', here);
        return;
      }
    }
    here[uid] = _now - goneAfter.inMilliseconds - 1;
    tx.set('here/$table', here);
  }

  /// [uid] did something at [table] (a move, a bet): as good as a check-in,
  /// for an app that checks in (one that doesn't stays off the list).
  Future<void> _sawAt(Tx tx, String table, String uid) async {
    final here = await _hereAt(tx, table);
    if (here.containsKey(uid)) _checkIn(tx, table, here, uid);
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
    for (final stake in CashStake.values) {
      if (except == 'cash.${stake.name}') continue;
      final o = await tx.get('cash/${stake.name}');
      // A seat being cashed out after the hand doesn't count: they're free
      // to sit elsewhere now.
      if (o != null && CashTableState.fromJson(o).people.any((s) => s.id == uid && !s.leaving)) {
        final name = stake.label.startsWith('The ') ? stake.label : 'the ${stake.label}';
        return {'kind': 'cash', 'id': stake.name, 'name': name};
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
    return null;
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
