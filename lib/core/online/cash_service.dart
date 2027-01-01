import 'dart:async';

import 'package:duel_engine/poker/cash.dart';
import 'package:duel_engine/poker/poker_hand.dart' show PokerVariant;

import '../session/away.dart';
import 'features.dart';
import 'party.dart';

/// The shared cash tables, through the referee: the lobby (every table,
/// caught up), sitting down, moves, top-ups and standing up. The table
/// you're at is followed live ([watch]); your own cards come privately.
class CashService {
  CashService(this.party);

  final PartyService party;

  OnlineBackend get backend => party.backend;
  String? get uid => party.uid;

  /// Every table of [game] and the one you're at; throws (offline, server down) or
  /// times out after [limit], and the lobby falls back to this phone's
  /// tables.
  /// [elsewhere]: the other kind of table you're sitting at ({kind, id,
  /// name}): one seat at a time, so it's left first.
  /// [shared] false: the shared tables are closed for now (a moderators'
  /// switch): [tables] holds at most the one you're still sitting at.
  Future<({List<Doc> tables, String? mine, Doc? elsewhere, bool shared})> lobby({
    PokerVariant game = PokerVariant.holdem,
    Duration limit = const Duration(seconds: 5),
  }) async {
    await party.signedIn().timeout(limit);
    final r = await backend.call('/v1/cash', {'game': game.name}).timeout(limit);
    Features.of(party)?.heard(r);
    return (
      shared: r['shared'] != false,
      tables: [for (final t in (r['tables'] as List?) ?? const []) (t as Map).cast<String, Object?>()],
      mine: r['mine'] as String?,
      elsewhere: (r['elsewhere'] as Map?)?.cast<String, Object?>(),
    );
  }

  /// Sits down with [buyIn], in [seat] if it's still open. Every call that
  /// plays sends the rules this app knows ([cashRules]): a table whose
  /// rules are newer answers 426 (update Duel).
  Future<Doc> sit(CashStake stake, int buyIn, {int? seat}) => party.sitDown('/v1/cash/${stake.name}/sit', {
    'buyIn': buyIn,
    'seat': ?seat,
    'name': party.account.name == 'You' ? 'Player' : party.account.name,
    'avatar': party.account.shownFace,
    'checksIn': true,
    'rules': cashRules,
  });

  Future<Doc> move(CashStake stake, int version, Doc move, {int? once}) => backend.call(
    '/v1/cash/${stake.name}/move',
    {'version': version, 'move': move, 'rules': cashRules, 'once': once ?? PartyService.newMove()},
  );

  /// Moves the table on if something's due, and says this phone's still
  /// here (the referee sits out, then stands up, people whose phones go
  /// quiet). [deal] false: only checking in (still showing the last hand).
  /// Stepped away ([Absent]): says so instead (sat out at once).
  /// [beat]: this phone checks in only that often (seconds: [TableBeat]).
  /// [cards]: the answer carries your own cards too (`mine`), for when
  /// their live document isn't arriving.
  Future<Doc> tick(CashStake stake, {bool deal = true, int? beat, bool cards = false}) =>
      backend.call('/v1/cash/${stake.name}/tick', {
        if (Absent.now) 'away': true else 'here': true,
        'beat': ?beat,
        if (!deal) 'deal': false,
        if (cards) 'cards': true,
        'device': ?party.device,
        'rules': cashRules,
      });

  /// Stands up ([PartyService.getUp]).
  Future<Doc> leave(CashStake stake) => party.getUp('/v1/cash/${stake.name}/leave');

  /// (Said again with the same number if its answer is lost: it counts once.)
  Future<Doc> topUp(CashStake stake, int pips) =>
      party.callOnce('/v1/cash/${stake.name}/topup', {'pips': pips});

  /// Sit out (keep the seat and chips, dealt out) or come back.
  Future<Doc> sitOut(CashStake stake, bool out) =>
      backend.call('/v1/cash/${stake.name}/sitout', {'out': out});

  /// Says [cashChatLines][line] to the table.
  Future<Doc> say(CashStake stake, int line) => backend.call('/v1/cash/${stake.name}/say', {'line': line});

  /// Turns your cards up after hand [no] for the table to see.
  Future<Doc> show(CashStake stake, int no) => backend.call('/v1/cash/${stake.name}/show', {'no': no});

  Stream<Doc?> watch(CashStake stake) => backend.watch('cash/${stake.name}');

  Stream<Doc?> mine(CashStake stake) => backend.watch('cash/${stake.name}/hands/$uid');
}
