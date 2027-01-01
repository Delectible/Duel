import 'dart:async';

import 'package:duel_engine/blackjack/bj_tables.dart';

import '../session/away.dart';
import 'features.dart';
import 'party.dart';

/// The shared blackjack tables, through the referee: the lobby (every
/// table), sitting down, bets, insurance, moves and standing up. The table
/// you're at is followed live ([watch]); every card is in it but the
/// dealer's hole card (until it turns).
class BjService {
  BjService(this.party);

  final PartyService party;

  OnlineBackend get backend => party.backend;
  String? get uid => party.uid;

  /// Every table and the one you're at; throws (offline, server down) or
  /// times out after [limit].
  /// [elsewhere]: the other kind of table you're sitting at ({kind, id,
  /// name}): one seat at a time, so it's left first.
  /// [home]: your party's home table (null: none set up yet, or no party);
  /// [homes]: whether the referee has home tables at all (an older one
  /// doesn't). The home table you sit at is in [tables] too.
  /// [shared] false: the shared tables are closed for now (a moderators'
  /// switch): only home tables come back.
  Future<({List<Doc> tables, String? mine, Doc? elsewhere, Doc? home, bool homes, bool shared})> lobby({
    Duration limit = const Duration(seconds: 5),
  }) async {
    await party.signedIn().timeout(limit);
    final r = await backend.call('/v1/bj', {'party': ?party.partyId}).timeout(limit);
    Features.of(party)?.heard(r);
    return (
      shared: r['shared'] != false,
      tables: [for (final t in (r['tables'] as List?) ?? const []) (t as Map).cast<String, Object?>()],
      mine: r['mine'] as String?,
      elsewhere: (r['elsewhere'] as Map?)?.cast<String, Object?>(),
      home: (r['home'] as Map?)?.cast<String, Object?>(),
      homes: r.containsKey('home'),
    );
  }

  /// Sits you at [table]. [home]: an empty home table is set up this way.
  Future<Doc> sit(String table, {int? seat, HomeSetup? home}) => party.sitDown('/v1/bj/$table/sit', {
    'seat': ?seat,
    'name': party.account.name == 'You' ? 'Player' : party.account.name,
    'avatar': party.account.shownFace,
    'checksIn': true,
    'home': ?home?.toJson(),
  });

  /// Tops your play chips back up to the starting stack (home tables).
  Future<Doc> refill(String table) => backend.call('/v1/bj/$table/refill');

  /// Your bet for the coming round (0 = sit this one out).
  Future<Doc> bet(String table, int amount) => backend.call('/v1/bj/$table/bet', {'amount': amount});

  Future<Doc> insure(String table, bool yes) => backend.call('/v1/bj/$table/insure', {'yes': yes});

  Future<Doc> move(String table, int version, String move) =>
      backend.call('/v1/bj/$table/move', {'version': version, 'move': move, 'once': PartyService.newMove()});

  /// Moves the table on if something's due, and says this phone's still
  /// here (the referee stands up people whose phones go quiet). Stepped
  /// away ([Absent]): says so instead (sat out at once).
  /// [beat]: this phone checks in only that often (seconds: [TableBeat]).
  Future<Doc> tick(String table, {int? beat}) => backend.call('/v1/bj/$table/tick', {
    if (Absent.now) 'away': true else 'here': true,
    'beat': ?beat,
    'device': ?party.device,
  });

  /// Stands up ([PartyService.getUp]).
  Future<Doc> leave(String table) => party.getUp('/v1/bj/$table/leave');

  Stream<Doc?> watch(String table) => backend.watch('bj/$table');
}
