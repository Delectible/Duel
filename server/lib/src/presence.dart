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

  /// [uid]'s phone checked in at [table].
  void _checkIn(Tx tx, String table, Doc here, String uid) {
    here.removeWhere((_, t) => t is! int || _now - t > const Duration(days: 1).inMilliseconds);
    here[uid] = _now;
    tx.set('here/$table', here);
  }

  /// [uid]'s phone says they've stepped away (a hidden desktop tab, "Are
  /// you still here?"): taken as gone quiet from now, so their turns are
  /// played for them and they're sat out at once, then stood up after
  /// [goneForGood] as for any quiet phone. Their next check-in is back.
  void _stepAway(Tx tx, String table, Doc here, String uid) {
    if (!here.containsKey(uid) || _quiet(here, uid)) return;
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
      if (o != null && CashTableState.fromJson(o).people.any((s) => s.id == uid)) {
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
}
