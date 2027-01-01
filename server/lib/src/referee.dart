import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:duel_engine/bank/bank_table.dart';
import 'package:duel_engine/blackjack/bj_bot.dart';
import 'package:duel_engine/blackjack/bj_tables.dart';
import 'package:duel_engine/blackjack/blackjack.dart';
import 'package:duel_engine/blackjack/second_chance.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/chip_table/chip_table.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/names.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/tournament.dart' show Tournament;
import 'package:duel_engine/shop_prices.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel_engine/poker/reads.dart';
import 'package:duel_engine/poker/show_off.dart';
import 'package:duel_engine/deck_table/deck_table.dart';
import 'package:duel_engine/scoreboard/scoreboard.dart';

import 'auth_eraser.dart';
import 'browse.dart';
import 'games.dart';
import 'games_proof.dart';
import 'name_screen.dart';
import 'poker_game.dart';
import 'push.dart';
import 'store.dart';
import 'tokens.dart';
import 'usage.dart' show pacificDay;

part 'backup.dart';
part 'bj_tables.dart';
part 'boards.dart';
part 'chips.dart';
part 'decks.dart';
part 'text_screen.dart';
part 'tools.dart';
part 'wallet_caps.dart';
part 'party_helper.dart';
part 'party_night.dart';
part 'cash_tables.dart';
part 'blocks.dart';
part 'device_hold.dart';
part 'features.dart';
part 'me_delete.dart';
part 'mod_ping.dart';
part 'moderation.dart';
part 'oops.dart';
part 'mod_reports.dart';
part 'mod_sanctions.dart';
part 'friends.dart';
part 'gifts.dart';
part 'numbers.dart';
part 'players.dart';
part 'profiles.dart';
part 'party_presence.dart';
part 'presence.dart';

/// A request the referee turns down: [status] is the HTTP status to send.
class RefereeError implements Exception {
  const RefereeError(this.status, this.message, [this.extra]);
  final int status;
  final String message;

  /// More for the answer, beside `error` (a stale profile's current one).
  final Doc? extra;

  @override
  String toString() => 'RefereeError($status): $message';
}

/// Who's asking: a signed-in player (Firebase uid) with their display name
/// and face (as the app sends them).
class Player {
  const Player({
    required this.uid,
    required this.name,
    this.avatar = const {},
    this.version = '',
    this.screen = '',
  });
  final String uid;
  final String name;
  final Doc avatar;

  /// What they're on: `phone`, `tablet` or `desktop` (empty from older
  /// apps): shown by their name in the party's helpers.
  final String screen;

  /// The app's version ("0.9.3"; empty from apps older than this): kept
  /// per member so an older app can tell its player to update.
  final String version;
}

/// The online referee: parties (friends connected together) and matches
/// (one game). Only the referee writes these; players read them live and
/// send moves here. Pure logic over a [Store], so it's tested without any
/// servers.
///
/// Documents:
/// - `parties/{id}`: code, host, members (uids), names, avatars, matchId.
/// - `codes/{CODE}`: {party} so a code finds its party.
/// - `matches/{id}`: game, party, seats (uids), names, status (live/over),
///   version (bumps on every change), turn, state, deadline and turnAt
///   (server ms: phones count down deadline - turnAt from when they hear
///   of the turn, so their own clocks don't matter), result,
///   rematch votes and the next match's id. People who leave mid-game are
///   in `left`; a bot playing a left seat is in `standIns` (by seat); while
///   the host decides what happens to a seat, `paused` is {seats, decider,
///   at, until} and nobody moves.
class Referee {
  Referee(
    this.store, {
    Random? rng,
    DateTime Function()? clock,
    this.turnTime = const Duration(seconds: 45),
    this.gates = PartyPresence.gameSince,
  }) : _rng = rng ?? Random.secure(),
       _clock = clock ?? DateTime.now {
    Tournament.seedOf = wideSeed;
  }

  final Store store;
  final Random _rng;
  final DateTime Function() _clock;

  /// The first app version that plays each game (tests of an app whose
  /// version hasn't been bumped yet lower them to it).
  final Map<String, (int, int, int)> gates;

  /// How long a player has for a move before anyone can claim the timeout.
  final Duration turnTime;

  /// Two timeouts in a row for the same player and they forfeit.
  static const maxTimeouts = 2;

  static const maxPartySize = 6;
  static const _codeChars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // no 0/O, 1/I

  int get _now => _clock().millisecondsSinceEpoch;

  String _id() => List.generate(20, (_) => _codeChars[_rng.nextInt(_codeChars.length)]).join().toLowerCase();

  static String cleanName(String name) {
    final n = NameScreen.tidy(name);
    if (n.isEmpty) return 'Player';
    // Names the screen turns down show as a neutral one ("Player 4821").
    return NameScreen.shared.clean(n.length > 14 ? n.substring(0, 14).trim() : n);
  }

  // --- Parties -------------------------------------------------------------

  /// Starts a party with [host] in it. Returns the party (with its code).
  /// How a party picks its games: the host picks, everyone votes, or
  /// whoever goes first.
  static const modes = {'host', 'vote', 'first'};

  Future<Doc> createParty(Player host, {String mode = 'host'}) => store.transaction((tx) async {
    final player = await tx.get('players/${host.uid}');
    String code;
    do {
      code = List.generate(6, (_) => _codeChars[_rng.nextInt(_codeChars.length)]).join();
    } while (await tx.get('codes/$code') != null);
    final id = _id();
    final party = <String, Object?>{
      'id': id,
      'code': code,
      'host': host.uid,
      'members': [host.uid],
      'names': {host.uid: cleanName(host.name)},
      'avatars': {host.uid: host.avatar},
      'versions': {if (host.version.isNotEmpty) host.uid: host.version},
      'screens': {if (PartyHelpers.screens.contains(host.screen)) host.uid: host.screen},
      'bots': <Doc>[],
      'mode': modes.contains(mode) ? mode : 'host',
      'votes': <String, Object?>{},
      'matchId': null,
      'createdAt': _now,
    };
    await _leaveLast(tx, host.uid, player, id);
    _put(tx, 'parties/$id', party);
    _inParty(tx, host.uid, player, id);
    return party;
  });

  /// One party at a time: going into party [id] leaves the one [uid] was
  /// in. (Their phone may not know of it: the answer to a join or a create
  /// that did get through can be lost. Left behind in it, they'd be dealt
  /// into its games for ever, everyone waiting for their turns.)
  Future<void> _leaveLast(Tx tx, String uid, Doc? player, String id) async {
    final was = player == null ? _earlyParty(uid, null) : player['party'];
    if (was is! String || was == id) return;
    final party = await tx.get('parties/$was');
    if (party == null || !(party['members']! as List).contains(uid)) return;
    await _leaveParty(tx, uid, party);
  }

  /// Notes on `players/{uid}` the party [uid] is in, so their other
  /// devices find it (the hello's answer: [PlayerRecords.hello]).
  /// [joined]: the party's document, when they've just come in.
  void _inParty(Tx tx, String uid, Doc? player, String id, {Doc? joined}) {
    if (player == null) return Outbox.after(tx, () => _joinedEarly(uid, id));
    if (player['party'] == id) return;
    final next = {...player, 'party': id};
    if (joined != null) _follow(tx, uid, next, party: joined, joined: true);
    tx.set('players/$uid', next);
  }

  /// Joins the party with [code]. Joining twice is fine.
  Future<Doc> joinParty(Player p, String code) => store.transaction((tx) async {
    final player = await tx.get('players/${p.uid}');
    final c = await tx.get('codes/${code.trim().toUpperCase()}');
    if (c == null) throw const RefereeError(404, 'No party with that code');
    final id = c['party']! as String;
    final party = await tx.get('parties/$id');
    // The code outlived its party.
    if (party == null) throw const RefereeError(404, 'That party has ended');
    final members = (party['members']! as List).cast<String>();
    if (!members.contains(p.uid)) {
      await _blockedJoin(tx, p.uid, player, members);
      if (members.length >= maxPartySize) throw const RefereeError(409, 'That party is full');
      _watchCheck(party, p);
      await _leaveLast(tx, p.uid, player, id);
      members.add(p.uid);
    }
    (party['names']! as Map)[p.uid] = cleanName(p.name);
    (party['avatars']! as Map)[p.uid] = p.avatar;
    if (p.version.isNotEmpty) {
      party['versions'] = {...((party['versions'] as Map?) ?? const {}), p.uid: p.version};
    }
    _noteScreen(party, p);
    party['members'] = members;
    _seen(party, p.uid);
    await _tidyParty(tx, party, by: p.uid);
    _put(tx, 'parties/$id', party);
    _inParty(tx, p.uid, player, id, joined: party);
    return party;
  });

  /// Leaves a party; the last one out closes it. A new host is picked if
  /// the host leaves.
  Future<void> leaveParty(Player p, String id) => store.transaction((tx) async {
    final party = await tx.get('parties/$id');
    if (party == null) return;
    // Their other devices stop following it (players/{uid}.party).
    final player = await tx.get('players/${p.uid}');
    if (player != null && player['party'] == id) {
      final next = {...player}..remove('party');
      _follow(tx, p.uid, next, party: party);
      tx.set('players/${p.uid}', next);
    }
    await _leaveParty(tx, p.uid, party);
  });

  /// [uid] is out of [party] (and its game); what their own record says is
  /// the caller's business.
  Future<void> _leaveParty(Tx tx, String uid, Doc party) async {
    final id = party['id']! as String;
    // In the party's game: leaving the party leaves the game too.
    final matchId = party['matchId'] as String?;
    final match = matchId == null ? null : await tx.get('matches/$matchId');
    if (match != null && match['status'] == 'live') {
      final seat = (match['seats']! as List).indexOf(uid);
      final saved = seat < 0 ? null : await tx.get('secrets/$matchId');
      if (seat >= 0 && saved == null) {
        // So old its cards have been tidied away: it's over (stakes back).
        _end(match);
        await _save(tx, match, party: party);
      } else if (seat >= 0 && !_left(match).contains(seat)) {
        final game = onlineGames[match['game']]!;
        await _leave(
          tx,
          match,
          game,
          await _state(tx, matchId!),
          seat,
          reason: 'forfeit',
          party: party,
          leaving: uid,
        );
      }
    }
    final members = (party['members']! as List).cast<String>()..remove(uid);
    if (members.isEmpty) {
      final deck = await tx.get('deck/$id');
      tx.delete('parties/$id');
      tx.delete('codes/${party['code']}');
      _dropTools(tx, id, [uid], deck);
      return;
    }
    // The host going ends the helper they had open, for everyone (said
    // with their name, so before it goes).
    if (party['host'] == uid) {
      _endHelper(party, 'left');
      _crown(party, members.first);
    }
    (party['names']! as Map).remove(uid);
    (party['avatars']! as Map).remove(uid);
    (party['screens'] as Map?)?.remove(uid);
    // (If that leaves everyone voted, one of their phones says so again:
    // `PartyService._nudge`.)
    if (party['votes'] case final Map<Object?, Object?> votes when votes.containsKey(uid)) {
      party['votes'] = {...votes}..remove(uid);
    }
    if (party['finished'] case final List<Object?> done) {
      party['finished'] = done.where((m) => m != uid).toList();
    }
    party['members'] = members;
    _put(tx, 'parties/$id', party);
  }

  /// Host: ends the party for everyone (choosing Bots while hosting, say):
  /// its live game ends (stakes back for those still in), every member's
  /// phones forget it, its code stops working, its helpers go. The others
  /// get a note in the app saying so.
  Future<void> endParty(Player p, String id) => store.transaction((tx) async {
    final party = await tx.get('parties/$id');
    if (party == null) return;
    if (party['host'] != p.uid) await _tidyParty(tx, party, by: p.uid);
    if (party['host'] != p.uid) throw const RefereeError(403, 'Only the host can end the party');
    final members = (party['members']! as List).cast<String>();
    final players = {for (final m in members) m: await tx.get('players/$m')};
    final deck = await tx.get('deck/$id');
    final matchId = party['matchId'] as String?;
    final match = matchId == null ? null : await tx.get('matches/$matchId');
    if (match != null && match['status'] == 'live') {
      _end(match);
      await _save(tx, match, party: party);
    }
    for (final MapEntry(key: uid, value: player) in players.entries) {
      if (player != null && player['party'] == id) {
        final next = {...player}..remove('party');
        _follow(tx, uid, next, party: party);
        tx.set('players/$uid', next);
      }
    }
    tx.delete('parties/$id');
    tx.delete('codes/${party['code']}');
    _dropTools(tx, id, members, deck);
    final host = '${(party['names'] as Map?)?[p.uid] ?? 'The host'}';
    for (final m in members) {
      if (m == p.uid) continue;
      Outbox.queue(
        tx,
        Push(
          uid: m,
          title: 'Party over',
          body: '$host ended the party.',
          data: {'kind': 'ended', 'party': id},
          inboxOnly: true,
        ),
      );
    }
  });

  /// Host: how the party picks its games from now on ([modes]); votes so
  /// far are dropped.
  Future<Doc> setMode(Player p, String partyId, String mode) => store.transaction((tx) async {
    if (!modes.contains(mode)) throw const RefereeError(400, 'Pick host, vote or first');
    final party = await tx.get('parties/$partyId');
    if (party == null) throw const RefereeError(404, 'No such party');
    // A host whose phone has gone hands the crown on.
    if (party['host'] != p.uid) await _tidyParty(tx, party, by: p.uid);
    if (party['host'] != p.uid) throw const RefereeError(403, 'Only the host changes how games are picked');
    if (party['mode'] == mode) return party;
    party['mode'] = mode;
    party['votes'] = <String, Object?>{};
    _put(tx, 'parties/$partyId', party);
    return party;
  });

  /// Bot looks the app knows how to draw (each plays its own way).
  static const botLooks = {'cap', 'shades', 'fin', 'spiky'};

  /// [uid] is the party's host from now on. Extra Hard is the host's to
  /// bring (bought in the store; the app only offers it to someone who has
  /// it), so the last host's goes with them: those bots play Hard until
  /// this one turns them up. A game under way plays on as it started.
  static void _crown(Doc party, String uid) {
    if (party['host'] == uid) return;
    party['host'] = uid;
    party['bots'] = [
      for (final b in (party['bots'] as List?) ?? const []) (b as Map).cast<String, Object?>()..tame(uid),
    ];
  }

  /// Host: the bots that sit in with the party (each with its own name,
  /// look and difficulty). Replaces the list. An Extra Hard one keeps whose
  /// it is (`by`), for [_crown] and the next games ([DocTame.tame]).
  Future<Doc> setBots(Player p, String partyId, List<Object?> bots) => store.transaction((tx) async {
    final party = await tx.get('parties/$partyId');
    if (party == null) throw const RefereeError(404, 'No such party');
    // A host whose phone has gone hands the crown on.
    if (party['host'] != p.uid) await _tidyParty(tx, party, by: p.uid);
    if (party['host'] != p.uid) throw const RefereeError(403, 'Only the host can add bots');
    final members = (party['members']! as List).length;
    if (members + bots.length > maxPartySize) {
      throw RefereeError(409, 'A table holds $maxPartySize: room for ${maxPartySize - members} bots');
    }
    final clean = <Doc>[];
    for (final (i, b) in bots.indexed) {
      if (b is! Map) throw const RefereeError(400, 'Send {name, look, difficulty} for each bot');
      // (A level this referee doesn't know yet plays as Hard.)
      final said = b['difficulty'];
      final difficulty = Difficulty.parse(said).name;
      if (said is! String || !RegExp(r'^[a-zA-Z]{1,20}$').hasMatch(said)) {
        throw const RefereeError(400, 'Difficulty is easy, normal, hard or extraHard');
      }
      clean.add({
        'id': 'bot:$i',
        'name': cleanName('${b['name'] ?? 'Bot'}'),
        'look': botLooks.contains(b['look']) ? b['look'] : 'cap',
        'difficulty': difficulty,
        if (difficulty == Difficulty.extraHard.name) 'by': p.uid,
      });
    }
    party['bots'] = clean;
    _put(tx, 'parties/$partyId', party);
    return party;
  });

  // --- Matches -------------------------------------------------------------

  /// Biggest stake the host can set.
  static const maxStake = 1000;

  /// Starts [gameId] for everyone in the party and its bots (host only).
  /// [stake] is what every player puts in (from their wallet; see [_save]).
  Future<Doc> startMatch(Player p, String partyId, String gameId, {int stake = 0, Doc options = const {}}) =>
      store.transaction((tx) async {
        final party = await tx.get('parties/$partyId');
        if (party == null) throw const RefereeError(404, 'No such party');
        switch (party['mode'] ?? 'host') {
          case 'vote':
            throw const RefereeError(409, 'This party votes: vote for a game instead');
          case 'first':
            if (!(party['members']! as List).contains(p.uid)) {
              throw const RefereeError(403, "You're not in this party");
            }
          default:
            // A host whose phone has gone hands the crown on.
            if (party['host'] != p.uid) await _tidyParty(tx, party, by: p.uid);
            if (party['host'] != p.uid) throw const RefereeError(403, 'Only the host can start a game');
        }
        return _start(tx, party, gameId, stake: stake, options: options);
      });

  /// Votes for [gameId] (a party that votes). Once everyone has, the game
  /// with the most votes starts (a coin toss between a tie), at the
  /// smallest stake anyone voted for it with. Voting again changes your
  /// vote.
  Future<Doc> vote(Player p, String partyId, String gameId, {int stake = 0, Doc options = const {}}) =>
      store.transaction((tx) async {
        final party = await tx.get('parties/$partyId');
        if (party == null) throw const RefereeError(404, 'No such party');
        final members = (party['members']! as List).cast<String>();
        if (!members.contains(p.uid)) throw const RefereeError(403, "You're not in this party");
        if (!onlineGames.containsKey(gameId)) throw RefereeError(400, "$gameId can't be played online yet");
        final votes = {...((party['votes'] as Map?) ?? const {}).cast<String, Object?>()};
        votes[p.uid] = {
          'game': gameId,
          'stake': _stakeFor(onlineGames[gameId]!, stake),
          'options': options,
          'at': _now,
        };
        party['votes'] = votes;
        // (A phone that's been gone a while doesn't hold the others up.)
        final away = (party['away'] as List?) ?? const [];
        if (!members.every((m) => votes.containsKey(m) || away.contains(m))) {
          _put(tx, 'parties/$partyId', party);
          return party;
        }
        final tally = <String, int>{};
        for (final v in votes.values) {
          tally.update((v! as Map)['game']! as String, (n) => n + 1, ifAbsent: () => 1);
        }
        // One they can play as they are now (somebody may have come or gone
        // since it was voted for), if there is one.
        await _tidyParty(tx, party);
        // And nobody's dealt into a game (and its stake) without their own
        // vote: a game that needs someone whose phone has gone waits for them.
        final bots = ((party['bots'] as List?) ?? const []).length;
        bool agreed(String g) => _seatedMembers(party, onlineGames[g]!, bots).every(votes.containsKey);
        final can = [
          for (final g in tally.keys)
            if (_canPlay(party, g) && agreed(g)) g,
        ];
        if (can.isEmpty && !tally.keys.every(agreed)) {
          _put(tx, 'parties/$partyId', party);
          return party;
        }
        final among = can.isEmpty ? tally.keys.toList() : can;
        final most = among.map((g) => tally[g]!).reduce(max);
        final top = (among.where((g) => tally[g] == most).toList()..sort());
        final pick = top[_rng.nextInt(top.length)];
        final forIt = [
          for (final v in votes.values)
            if ((v! as Map)['game'] == pick) v,
        ]..sort((a, b) => ((a as Map)['at'] as int).compareTo((b as Map)['at'] as int));
        party['votes'] = <String, Object?>{};
        party['lastVote'] = {'game': pick, 'tally': tally, 'tossed': top.length > 1};
        // (No more than everyone has.)
        var all = forIt.map((v) => (v as Map)['stake'] as int).reduce(min);
        if (all > 0) {
          await _warm(tx, [for (final m in members) 'wallets/$m']);
          for (final m in _seatedMembers(party, onlineGames[pick]!, bots)) {
            all = min(all, max(0, (await tx.get('wallets/$m'))?['balance'] as int? ?? 0));
          }
        }
        final match = await _start(
          tx,
          party,
          pick,
          stake: all,
          options: ((forIt.first as Map)['options'] as Map?)?.cast<String, Object?>() ?? const {},
        );
        return {...party, 'match': match};
      });

  /// The [party] as it stands can sit down to [gameId] ([_start]'s rules).
  bool _canPlay(Doc party, String gameId) {
    final game = onlineGames[gameId];
    if (game == null) return false;
    final bots = ((party['bots'] as List?) ?? const []).length;
    final people = _seatedMembers(party, game, bots);
    final n = people.length + bots;
    if (n < game.minPlayers || n > game.maxPlayers || !(game.counts?.contains(n) ?? true)) return false;
    try {
      _gameVersionCheck(party, people, gameId);
      return true;
    } on RefereeError {
      return false;
    }
  }

  Future<Doc> _start(
    Tx tx,
    Doc party,
    String gameId, {
    int stake = 0,
    Doc options = const {},
    Set<String> without = const {},
  }) async {
    final partyId = party['id']! as String;
    // One game at a time: a live one has to finish or be ended first
    // (one nobody has touched for a long while is ended here).
    final currentId = party['matchId'] as String?;
    final everyone = (party['members']! as List).cast<String>();
    await _warm(tx, [
      if (currentId != null) 'matches/$currentId',
      for (final m in everyone) 'players/$m',
      if (stake > 0)
        for (final m in everyone) 'wallets/$m',
    ]);
    final current = currentId == null ? null : await tx.get('matches/$currentId');
    if (current != null && current['status'] == 'live') {
      if (!_abandoned(current)) {
        throw const RefereeError(409, 'A game is still going. Finish it, or end it from the party screen.');
      }
      _end(current);
      await _save(tx, current, party: party);
    }
    final game = onlineGames[gameId];
    if (game == null) throw RefereeError(400, "$gameId can't be played online yet");
    final bots = ((party['bots'] as List?) ?? const []).cast<Map<Object?, Object?>>();
    // Members whose phones have clearly gone sit this one out.
    await _tidyParty(tx, party);
    final members = [
      for (final m in _seatedMembers(party, game, bots.length))
        if (!without.contains(m)) m,
    ];
    final count = members.length + bots.length;
    if (count < game.minPlayers || count > game.maxPlayers) {
      throw RefereeError(409, 'This game is for ${game.minPlayers}–${game.maxPlayers} players.');
    }
    if (game.counts case final ok? when !ok.contains(count)) {
      throw RefereeError(409, 'This game is for ${(ok.toList()..sort()).join(' or ')} players.');
    }
    _versionCheck(party, members);
    _gameVersionCheck(party, members, gameId, options: options);
    final names = <Object?, Object?>{...party['names']! as Map, for (final b in bots) b['id']: b['name']};
    final botSeats = {for (final b in bots) b['id']: b.cast<String, Object?>()};
    for (final b in _fillers(game, count, names.values)) {
      botSeats[b['id']] = b;
      names[b['id']] = b['name'];
    }
    final seats = [...members, for (final id in botSeats.keys) id! as String]..shuffle(_rng);
    final match = await _newMatch(
      tx,
      game,
      partyId,
      seats,
      names,
      [for (final s in seats) botSeats[s]],
      first: _rng.nextInt(seats.length),
      stake: _stakeFor(game, stake),
      options: options,
      avatars: (party['avatars'] as Map?) ?? const {},
    );
    party['matchId'] = match['id'];
    // (The vote that chose it says so: phones tell of a tie once.)
    if (party['lastVote'] case final Map<Object?, Object?> v when v['match'] == null) {
      party['lastVote'] = {...v, 'match': match['id']};
    }
    _nowPlaying(party, match);
    // A game for the party: the helper that was open closes.
    _endHelper(party, 'game');
    _put(tx, 'parties/$partyId', party);
    _startPushes(tx, match);
    return match;
  }

  /// Bots for the seats [game] fills itself ([OnlineGame.fillTo]), [count]
  /// taken already by people called [names]: only for that match, never in
  /// the party.
  List<Doc> _fillers(OnlineGame game, int count, Iterable<Object?> names) {
    if (count >= (game.fillTo ?? 0)) return const [];
    final free = [
      for (final n in botNames)
        if (!names.contains(n)) n,
    ]..shuffle(_rng);
    return [
      for (var i = count; i < (game.fillTo ?? 0); i++)
        {
          'id': 'bot:fill:${_id()}',
          'name': free[i],
          'look': const ['cap', 'shades', 'fin', 'spiky'][_rng.nextInt(4)],
          'difficulty': 'normal',
        },
    ];
  }

  /// What [game] may be played for: up to [maxStake], or a clocked
  /// game's own buy-ins (the poker tournament's).
  static int _stakeFor(OnlineGame game, int stake) =>
      game is ClockedGame ? game.stakeFor(stake) : stake.clamp(0, maxStake);

  Future<Doc> _newMatch(
    Tx tx,
    OnlineGame game,
    String partyId,
    List<String> seats,
    Map<Object?, Object?> names,
    List<Doc?> bots, {
    required int first,
    int stake = 0,
    Doc options = const {},
    Map<Object?, Object?> avatars = const {},
  }) async {
    await _modGate();
    final humans = {
      for (final (i, b) in bots.indexed)
        if (b == null) i,
    };
    // Everyone puts the stake in now (bots' come from the bank).
    if (stake > 0) {
      for (final i in humans) {
        final w = await tx.get('wallets/${seats[i]}');
        final name = names[seats[i]] ?? 'Player';
        if (w == null) throw RefereeError(409, '$name needs the latest Duel to play for a stake');
        final balance = w['balance']! as int;
        if (balance < stake) {
          throw RefereeError(409, "$name has ${max(balance, 0)}: that's not enough for this stake");
        }
        _setWallet(tx, seats[i], {...w, 'balance': balance - stake});
      }
    }
    var state = game.withBots(
      game.start(seats.length, _rng, first: first, humans: humans, options: options),
      bots,
    );
    // A clocked game (the tournament) seats everyone by name now.
    if (game is ClockedGame) {
      state = game.seat(
        state,
        seats: seats,
        names: [for (final s in seats) '${names[s] ?? 'Player'}'],
        avatars: [for (final s in seats) (avatars[s] as Map?)?.cast<String, Object?>()],
        now: _now,
        rng: _rng,
      );
    }
    final match = <String, Object?>{
      'id': _id(),
      'game': game.id,
      'party': partyId,
      'seats': seats,
      'names': [for (final s in seats) names[s] ?? 'Player'],
      'bots': bots,
      'gone': <int>[],
      'left': <int>[],
      'standIns': <String, Object?>{},
      'paused': null,
      'first': first,
      'status': 'live',
      'stake': stake,
      'options': options,
      'version': 0,
      'turn': null,
      'state': null,
      'deadline': null,
      'turnAt': null,
      'timeouts': List.filled(seats.length, 0),
      'active': List.filled(seats.length, _now),
      'result': null,
      'paid': stake <= 0,
      'rematch': <String>[],
      'next': null,
      'createdAt': _now,
    };
    _countAfter(tx, 'started:${game.id}');
    await _commit(tx, match, game, state, state);
    return match;
  }

  /// Plays [move] in match [id]. [version] must be the version the player
  /// saw, so a stale tap (or a double tap) can't land twice. [once]: this
  /// move's own number (1.18.3). Sent again because its answer got lost,
  /// it's known by it ([_landed]) and answered as if for the first time.
  /// [late]: the phone has seen the game move on since it was made, and
  /// only asks whether it landed.
  Future<Doc> move(Player p, String id, int version, Doc move, {int? once, bool late = false}) =>
      store.transaction((tx) async {
        await _warm(tx, ['matches/$id', 'secrets/$id']);
        final match = await _match(tx, id);
        if (_landed(match, p.uid, once)) return match;
        if (late) throw const RefereeError(409, 'Out of date: the game moved on');
        if (match['status'] != 'live') throw const RefereeError(409, 'The game is over');
        if (match['paused'] != null) throw const RefereeError(409, 'Paused: waiting for the host');
        final game = onlineGames[match['game']]!;
        if (!_sawGame(match, version) && !game.unversioned(move)) {
          throw const RefereeError(409, 'Out of date: the game moved on');
        }
        final seat = _seat(match, p);
        // Left (maybe on another of their devices): the seat isn't theirs to
        // play until they rejoin (a bot may be playing it).
        if (_left(match).contains(seat)) throw const RefereeError(409, 'You left this game');
        _active(match, seat);
        // Back from a locked phone: the bot gets up.
        if (_awayStandIn(match, seat)) match['standIns'] = Referee._standIns(match)..remove('$seat');
        final before = await _state(tx, id);
        final Doc state;
        try {
          // A clocked game's moves happen at the referee's time.
          // (Never `auto`: that's the referee's mark on a move made for them.)
          final own = {...move}..remove('auto');
          state = game.play(before, seat, game is ClockedGame ? {...own, 'at': _now} : own);
        } on MoveError catch (e) {
          throw RefereeError(400, e.message);
        }
        if (!game.aside(move) || game.unversioned(move)) (match['timeouts']! as List)[seat] = 0;
        _land(match, p.uid, once);
        final same = game.sameWait(before, state);
        await _commit(tx, match, game, before, state, keepClock: same || game.aside(move), sameWait: same);
        return match;
      });

  /// Whether [version] of [match] had the game as it still is: what came
  /// since was only people leaving, locking their phones or coming back
  /// (`same`: the first version with this same game, 1.18.3).
  static bool _sawGame(Doc match, int version) {
    final now = match['version']! as int;
    return version <= now && version >= (match['same'] as int? ?? now);
  }

  /// Whether [uid]'s last move at [table] (a match, or a shared table) was
  /// the one numbered [once]: it's in, and only its answer got lost.
  static bool _landed(Doc table, String uid, int? once) =>
      once != null && _numbers((table['sent'] as Map?)?[uid]).contains(once);

  /// The last few numbered calls of one person (an older referee kept only
  /// the very last): one sent again may come after the next has landed.
  static List<int> _numbers(Object? sent) => switch (sent) {
    final int one => [one],
    final List<Object?> many => many.cast<int>(),
    _ => const [],
  };

  static List<int> _numbered(Object? sent, int once) {
    final all = [..._numbers(sent), once];
    return all.sublist(max(0, all.length - 8));
  }

  static void _land(Doc table, String uid, int? once) {
    if (once == null) return;
    final seats = (table['seats'] as List?) ?? const [];
    bool here(Object? who) => seats.any((s) => s == who || s is Map && (s['id'] == who || s['uid'] == who));
    table['sent'] = {
      for (final e in ((table['sent'] as Map?) ?? const {}).entries)
        if (here(e.key)) '${e.key}': e.value,
      uid: _numbered((table['sent'] as Map?)?[uid], once),
    };
  }

  /// Anyone in the match can claim it once the player to move has run out
  /// of time: a legal move is made for them; after [maxTimeouts] in a row
  /// they're out (two players: the other wins).
  Future<Doc> claimTimeout(Player p, String id) => store.transaction((tx) async {
    await _warm(tx, ['matches/$id', 'secrets/$id']);
    final match = await _match(tx, id);
    final claimer = _seat(match, p);
    if (match['status'] != 'live') throw const RefereeError(409, 'The game is over');
    if (await _cardsGone(tx, match)) return match;
    final clocked = onlineGames[match['game']];
    if (clocked is ClockedGame) {
      // Something's due (a hand to deal or settle, a clock run out): the
      // game is brought up to now. Already done by another phone: nothing.
      final state = await _state(tx, id);
      final due = clocked.dueAt(state);
      if (due == null || _now < due) return match;
      _active(match, claimer);
      await _commit(tx, match, clocked, state, state);
      return match;
    }
    final deadline = match['deadline'] as int?;
    if (match['paused'] != null || deadline == null) {
      throw const RefereeError(409, 'Paused: waiting for the host');
    }
    if (_now < deadline) throw const RefereeError(409, 'There is still time');
    _active(match, claimer);
    final game = onlineGames[match['game']]!;
    final seat = match['turn']! as int;
    final before = await _state(tx, id);
    if (game.botWait != null) {
      // A bot's (or a leaver's) turn, waited out: it moves now.
      final bot = (match['bots']! as List)[seat] ?? _standIns(match)['$seat'];
      if (bot != null) {
        await _commit(
          tx,
          match,
          game,
          before,
          game.play(before, seat, _botMove(game, match, before, seat, bot)),
        );
        return match;
      }
      if ((match['gone']! as List).contains(seat)) {
        await _commit(tx, match, game, before, game.play(before, seat, game.autoMove(before, seat, _rng)));
        return match;
      }
    }
    final timeouts = (match['timeouts']! as List).cast<int>();
    timeouts[seat]++;
    match['timeouts'] = timeouts;
    if (timeouts[seat] >= maxTimeouts && await _recentlyHere(tx, match, seat)) {
      // Here moments ago (a locked phone, say): a bot plays for them until
      // they're back, rather than losing them the game.
      _graceStandIn(match, seat);
      await _commit(tx, match, game, before, before);
    } else if (timeouts[seat] >= maxTimeouts) {
      final party = await tx.get('parties/${match['party']}');
      await _leave(tx, match, game, before, seat, reason: 'timeout', party: party);
    } else {
      await _commit(tx, match, game, before, game.play(before, seat, game.autoMove(before, seat, _rng)));
    }
    return match;
  });

  /// Leaves mid-game (on purpose). See [_leave] for what happens next.
  Future<Doc> forfeit(Player p, String id) => store.transaction((tx) async {
    final match = await _match(tx, id);
    final seat = _seat(match, p);
    if (match['status'] != 'live' || _left(match).contains(seat)) return match;
    final game = onlineGames[match['game']]!;
    final party = await tx.get('parties/${match['party']}');
    await _leave(tx, match, game, await _state(tx, id), seat, reason: 'forfeit', party: party);
    return match;
  });

  /// How long the host has to choose (bot or end) before a bot sits in.
  static const decideTime = Duration(seconds: 30);

  /// [seat] has left (or timed out for good):
  /// - a one-on-one with no bots: the other person wins;
  /// - one person (or nobody) left among bots: the game ends, and the
  ///   people still in get their stakes back ([_end]);
  /// - two or more people still in: the game pauses for the host to bring
  ///   in a bot for them or end the game ([decide]); the leaver can come
  ///   back ([rejoin]) until then, or later in place of the bot.
  Future<void> _leave(
    Tx tx,
    Doc match,
    OnlineGame game,
    Doc before,
    int seat, {
    required String reason,
    Doc? party,
    String? leaving,
  }) async {
    // A bot was only keeping their seat warm: it goes with them.
    if (_awayStandIn(match, seat)) match['standIns'] = _standIns(match)..remove('$seat');
    final left = ({..._left(match), seat}.toList()..sort());
    match['left'] = left;
    if (game.isOut(before, seat)) match['outFirst'] = {...?(match['outFirst'] as List?), seat}.toList();
    final seats = (match['seats']! as List).cast<String>();
    final bots = match['bots']! as List;
    final people = [
      for (var i = 0; i < seats.length; i++)
        if (bots[i] == null && !left.contains(i)) i,
    ];
    // A clocked game (the tournament) goes on without them: they sit out
    // (and may still finish in the money); with nobody left it plays
    // itself out.
    if (game is ClockedGame) {
      await _commit(tx, match, game, before, before);
      return;
    }
    final anyBots =
        bots.any((b) => b != null) || _standIns(match).values.any((b) => (b as Map?)?['away'] == null);
    final after = game.leave(before, seat);
    // Out of the game already: nobody waits for them, and it goes on.
    if (people.isNotEmpty && after != null && game.isOut(before, seat)) {
      if (match['paused'] == null) return _commit(tx, match, game, before, after, keepClock: true);
    }
    if (people.length == 1 && !anyBots && seats.length == 2) {
      _finish(match, Result(winner: people.single), reason: reason);
      await _save(tx, match, party: party);
      return;
    }
    if (people.length <= 1 || after == null) {
      _end(match);
      await _save(tx, match, party: party);
      return;
    }
    // Pause for the host. If the host is the one who left, the next person
    // still playing takes over as host.
    final paused = (match['paused'] as Map?)?.cast<String, Object?>();
    final waiting = {...((paused?['seats'] as List?) ?? const []).cast<int>(), seat}.toList()..sort();
    final playing = {for (final i in people) seats[i]};
    var decider = party?['host'] as String?;
    if (decider == null || !playing.contains(decider)) {
      final members = ((party?['members'] as List?) ?? const []).cast<String>().where((m) => m != leaving);
      decider = members.where(playing.contains).firstOrNull ?? seats[people.first];
      if (party != null && party['host'] != decider && (party['members']! as List).contains(decider)) {
        _crown(party, decider);
        _put(tx, 'parties/${party['id']}', party);
      }
    }
    match['paused'] = {
      'seats': waiting,
      'decider': decider,
      'at': _now,
      'until': _now + decideTime.inMilliseconds,
    };
    match['turn'] = null;
    match['deadline'] = null;
    match['state'] = game.public(after);
    match['version'] = (match['version']! as int) + 1;
    match['same'] = match['version'];
    final secret = <String, Object?>{'state': after};
    await _keepMarks(tx, '${match['id']}', secret);
    _put(tx, 'secrets/${match['id']}', secret);
    await _save(tx, match);
  }

  /// The host's call on the seats waiting in [Doc] `paused`: `bot` (a bot
  /// plays them from where they are) or `end` (the game stops; stakes back
  /// for the people still in). Once the time is up anyone may ask for the
  /// bot, so a game never waits on a phone in a pocket.
  Future<Doc> decide(Player p, String id, String choice) => store.transaction((tx) async {
    final match = await _match(tx, id);
    _seat(match, p);
    final paused = (match['paused'] as Map?)?.cast<String, Object?>();
    if (match['status'] != 'live' || paused == null) return match; // already decided
    if (await _cardsGone(tx, match)) return match;
    final isDecider = paused['decider'] == p.uid;
    if (choice == 'end') {
      if (!isDecider) throw const RefereeError(403, 'The host decides');
      _end(match);
      await _save(tx, match);
      return match;
    }
    if (choice != 'bot') throw const RefereeError(400, 'Choose bot or end');
    if (!isDecider && _now < (paused['until']! as int)) throw const RefereeError(409, 'Waiting for the host');
    final names = match['names']! as List;
    final standIns = _standIns(match);
    for (final seat in (paused['seats']! as List).cast<int>()) {
      standIns['$seat'] = {
        'name': names[seat],
        'look': const ['cap', 'shades', 'fin', 'spiky'][_rng.nextInt(4)],
        'difficulty': 'normal',
      };
    }
    match['standIns'] = standIns;
    match['paused'] = null;
    final game = onlineGames[match['game']]!;
    final state = await _state(tx, id);
    await _commit(tx, match, game, state, state);
    return match;
  });

  /// Back in after leaving: your seat as it stands (taken back from the
  /// bot, or straight back while the host is still deciding).
  Future<Doc> rejoin(Player p, String id) => store.transaction((tx) async {
    final match = await _match(tx, id);
    final seat = _seat(match, p);
    if (match['status'] != 'live') throw const RefereeError(409, 'That game is over');
    final left = _left(match);
    if (!left.contains(seat)) {
      // Still in. Back from a locked phone: the bot playing for you gets up.
      if (!_awayStandIn(match, seat)) return match;
      if (await _cardsGone(tx, match)) return match;
      match['standIns'] = _standIns(match)..remove('$seat');
      (match['timeouts']! as List)[seat] = 0;
      _active(match, seat);
      final game = onlineGames[match['game']]!;
      final saved = await _state(tx, id);
      // A clocked game had them sitting out: dealt in again.
      final state = game is ClockedGame ? game.rejoin(saved, seat) : saved;
      if (match['paused'] != null) {
        match['version'] = (match['version']! as int) + 1;
        await _save(tx, match);
      } else {
        await _commit(tx, match, game, state, state, keepClock: match['turn'] != seat);
      }
      return match;
    }
    if (await _cardsGone(tx, match)) return match;
    match['left'] = left..remove(seat);
    match['standIns'] = _standIns(match)..remove('$seat');
    (match['timeouts']! as List)[seat] = 0;
    _active(match, seat);
    final game = onlineGames[match['game']]!;
    final state = game.rejoin(await _state(tx, id), seat);
    final paused = (match['paused'] as Map?)?.cast<String, Object?>();
    if (paused != null) {
      final waiting = (paused['seats']! as List).cast<int>()..remove(seat);
      if (waiting.isNotEmpty) {
        // Others still to decide on: stay paused.
        match['paused'] = {...paused, 'seats': waiting};
        match['state'] = game.public(state);
        match['version'] = (match['version']! as int) + 1;
        match['same'] = match['version'];
        final secret = <String, Object?>{'state': state};
        await _keepMarks(tx, id, secret);
        _put(tx, 'secrets/$id', secret);
        await _save(tx, match);
        return match;
      }
      match['paused'] = null;
    }
    await _commit(tx, match, game, state, state);
    return match;
  });

  /// Host: ends the party's live game for everyone (stakes back for those
  /// still in). For a game that's stuck, or that the party wants to stop.
  Future<Doc> endMatch(Player p, String id) => store.transaction((tx) async {
    final match = await _match(tx, id);
    final party = await tx.get('parties/${match['party']}');
    if (party?['host'] != p.uid) throw const RefereeError(403, 'Only the host can end the game');
    if (match['status'] != 'live') return match;
    _end(match);
    await _save(tx, match);
    return match;
  });

  /// Asks for a rematch. Normally a vote: when everyone still here has
  /// asked, a new match starts (the next seat goes first, same bots) and
  /// `next` points at it. When a vote can't settle it ([_asksHost]: the
  /// game stopped early, the host isn't still in it, or too few are) the
  /// party's host is asked instead (told by a notice in the app and, when
  /// away, a push naming everyone who asked: [_rematchPush]), and the
  /// host's own Rematch starts the same game afresh for the whole party.
  /// [start]: the host starts it now, whatever the vote (their notice).
  Future<Doc> rematch(Player p, String id, {bool start = false}) => store.transaction((tx) async {
    final match = await _match(tx, id);
    final party = await tx.get('parties/${match['party']}');
    // The host may start it from outside it (their phone had gone when it
    // began, so they sat it out).
    if (party?['host'] != p.uid) _seat(match, p);
    if (match['status'] != 'over') throw const RefereeError(409, 'The game is still on');
    if (match['next'] != null) return match;
    if (party == null) throw const RefereeError(409, 'That party has ended');
    // (Their phone hadn't heard yet: the party's game isn't swapped for it.)
    if (party['matchId'] != id) throw const RefereeError(409, 'The party has moved on to another game');
    final game = onlineGames[match['game']]!;
    final asks = _asksHost(match, party, game);
    if (asks || start) {
      // A host whose phone has gone hands the crown on (maybe to you).
      final tidied = party['host'] != p.uid && await _tidyParty(tx, party, by: p.uid);
      if (party['host'] == p.uid) {
        final next = await _start(
          tx,
          party,
          '${match['game']}',
          stake: match['stake'] as int? ?? 0,
          options: (match['options'] as Map?)?.cast<String, Object?>() ?? const {},
        );
        match['next'] = next['id'];
        match['version'] = (match['version']! as int) + 1;
        await _save(tx, match);
        return match;
      }
      if (start) throw const RefereeError(403, 'Only the host can start it');
      if (tidied) _put(tx, 'parties/${party['id']}', party);
    }
    final votes = (match['rematch']! as List).cast<String>();
    final fresh = !votes.contains(p.uid);
    if (fresh) votes.add(p.uid);
    match['rematch'] = votes;
    // Whoever left the game or the party isn't in the rematch (nor the
    // bots that sat in for them), and nobody waits for them.
    final left = _outOfIt(match, party);
    final allSeats = (match['seats']! as List).cast<String>();
    final allBots = (match['bots'] as List? ?? List.filled(allSeats.length, null))
        .cast<Map<Object?, Object?>?>();
    final keep = [
      for (var i = 0; i < allSeats.length; i++)
        if (!left.contains(i)) i,
    ];
    final seats = [for (final i in keep) allSeats[i]];
    final bots = [for (final i in keep) allBots[i]];
    final people = [
      for (final (i, s) in seats.indexed)
        if (bots[i] == null) s,
    ];
    if (!people.contains(p.uid)) throw const RefereeError(409, 'You left that game');
    final away = (party['away'] as List?) ?? const [];
    final absent = people.any((u) => !votes.contains(u));
    var waits = asks || people.any((u) => !votes.contains(u) && !away.contains(u));
    if (!waits && absent) {
      // A game that needs the one whose phone has gone waits for them: no
      // stake is taken from someone who never said yes.
      if (await _tidyParty(tx, party)) _put(tx, 'parties/${party['id']}', party);
      final partyBots = ((party['bots'] as List?) ?? const []).length;
      waits = _seatedMembers(party, game, partyBots).any((u) => people.contains(u) && !votes.contains(u));
    }
    // Knocked out, back at the party and waiting: in the next one too. Not
    // for a stake: that takes their own yes.
    final sat = (match['stake'] as int? ?? 0) > 0
        ? <Object?>{}
        : ((match['outFirst'] as List?) ?? const []).toSet().intersection(_left(match).toSet());
    if (waits) {
      // Still waiting. Asking the host: the host hears who's asking (their
      // notice in the app; a push while they're away).
      if (fresh && asks) _rematchPush(tx, match, party);
    } else if (absent ||
        _joinedSince(party, game, [
          for (final (i, s) in allSeats.indexed)
            if (!sat.contains(i)) s,
        ])) {
      // (Or someone's phone has gone: a game for everyone who's here.)
      // Someone joined the party during the game (they watched it): the
      // rematch is a new game for the whole party, them included.
      final next = await _start(
        tx,
        party,
        '${match['game']}',
        stake: match['stake'] as int? ?? 0,
        // (Knocked out and gone: no stake without their own yes.)
        without: {
          if ((match['stake'] as int? ?? 0) > 0)
            for (final i in (match['outFirst'] as List?) ?? const [])
              if (_left(match).contains(i)) allSeats[i as int],
        },
        options: (match['options'] as Map?)?.cast<String, Object?>() ?? const {},
      );
      match['next'] = next['id'];
    } else {
      _versionCheck(party, people);
      _gameVersionCheck(party, people, game.id, options: match['options']);
      final names = {for (final i in keep) allSeats[i]: (match['names']! as List)[i]};
      for (final b in _fillers(game, seats.length, names.values)) {
        seats.add('${b['id']}');
        bots.add(b);
        names['${b['id']}'] = b['name'];
      }
      final first = ((match['first'] as int? ?? 0) + 1) % seats.length;
      final next = await _newMatch(
        tx,
        game,
        match['party']! as String,
        seats,
        names,
        // (The host has changed since: their Extra Hard bots went with them.)
        [
          for (final b in bots) b == null ? null : ({...b.cast<String, Object?>()}..tame('${party['host']}')),
        ],
        first: first,
        stake: match['stake'] as int? ?? 0,
        options: (match['options'] as Map?)?.cast<String, Object?>() ?? const {},
        avatars: (party['avatars'] as Map?) ?? const {},
      );
      match['next'] = next['id'];
      party['matchId'] = next['id'];
      _nowPlaying(party, next);
      // A game for the party: the helper that was open closes.
      _endHelper(party, 'game');
      _put(tx, 'parties/${match['party']}', party);
    }
    match['version'] = (match['version']! as int) + 1;
    await _save(tx, match);
    return match;
  });

  /// Whether the party has someone here who wasn't seated at [seats]'s
  /// game (they joined during it) and a game for everyone would fit.
  bool _joinedSince(Doc party, OnlineGame game, List<String> seats) {
    final bots = ((party['bots'] as List?) ?? const []).length;
    final here = _seatedMembers(party, game, bots);
    final n = here.length + bots;
    final fits = n >= game.minPlayers && n <= game.maxPlayers && (game.counts?.contains(n) ?? true);
    return fits && here.any((m) => !seats.contains(m));
  }

  // --- Wallets -------------------------------------------------------------

  /// Most a phone can bring over (or report from bot games in one go): a
  /// sanity limit, not a rule anyone meets playing.
  static const maxCarry = 10000000;

  /// Your pips, kept here (`wallets/{uid}`: balance, the last report ids
  /// applied). The first call makes it with the phone's own balance
  /// ([carry], debt and all); later ones add what bot games won or lost
  /// since ([delta], once per [id], so a resend can't count twice).
  Future<Doc> wallet(Player p, {int? carry, String? id, int delta = 0}) => store.transaction((tx) async {
    final w = await tx.get('wallets/${p.uid}');
    final Doc next;
    if (w == null) {
      if (await _tomb(tx, p.uid)) throw Deletion._gone;
      // (Within the bounds on what a phone may report: see [WalletCaps].)
      next = {
        'applied': [?id],
        'createdAt': _now,
      };
      next['balance'] = _firstCarry(next, p.uid, carry ?? startingBalance);
    } else {
      final applied = ((w['applied'] as List?) ?? const []).cast<String>();
      if (id == null || applied.contains(id)) return w;
      final capped = _capped(w, p.uid, delta);
      if (capped == null) return w;
      next = {
        ...capped,
        'applied': [...applied.skip(max(0, applied.length - 19)), id],
      };
    }
    _setWallet(tx, p.uid, next);
    return next;
  });

  /// What a phone starts with (as the app does).
  static const startingBalance = 100;

  /// `updatedAt` always goes up, whichever instance (and clock) writes: the
  /// phones keep the newest balance by it ([w]: the wallet as read, changed).
  void _setWallet(Tx tx, String uid, Doc w) =>
      tx.set('wallets/$uid', {...w, 'updatedAt': max(_now, ((w['updatedAt'] as int?) ?? 0) + 1)});

  /// Writes the match; once it's over, pays out its pot (once):
  /// - won: the pot (everyone's stake, bots' too) goes to the winner,
  ///   split between partners; a bot's (or a leaver's) share stays with
  ///   the bank;
  /// - a draw, or ended early: the people still in get their stake back;
  ///   whoever left lost theirs.
  /// The payouts go in the result (`payouts`: seat -> pips).
  Future<void> _save(Tx tx, Doc match, {Doc? party}) async {
    // Over: the party no longer shows it as playing (once).
    if (match['status'] == 'over' && match['noted'] != true) {
      match['noted'] = true;
      final p = party ?? await tx.get('parties/${match['party']}');
      final theirs = p != null && (p['playing'] as Map?)?['match'] == match['id'];
      _finished(tx, match, theirs ? p : null);
      if (theirs) {
        p['playing'] = null;
        // The night's tally rides on this same write.
        _nightTally(p, match);
        _put(tx, 'parties/${p['id']}', p);
      }
    }
    final stake = match['stake'] as int? ?? 0;
    final result = (match['result'] as Map?)?.cast<String, Object?>();
    if (match['status'] == 'over' && match['paid'] == false && stake > 0 && result != null) {
      final seats = (match['seats']! as List).cast<String>();
      final bots = match['bots']! as List;
      final left = _left(match);
      bool person(int i) => bots[i] == null && !left.contains(i);
      final payouts = <String, int>{};
      final reason = result['reason'];
      final game = onlineGames[match['game']];
      if (game is ClockedGame) {
        // By place, whoever left (the tournament's prizes; ended in the
        // money: places as the chips stand; before it: buy-ins back).
        final public = ((match['state'] as Map?) ?? const {}).cast<String, Object?>();
        for (final e in game.payouts(public, stake, seats).entries) {
          payouts['${e.key}'] = e.value;
        }
      } else if (reason == 'draw' || reason == 'ended') {
        for (var i = 0; i < seats.length; i++) {
          if (person(i)) payouts['$i'] = stake;
        }
      } else {
        final winners = ((result['winners'] as List?) ?? [?result['winner']]).cast<int>();
        final share = stake * seats.length ~/ max(1, winners.length);
        for (final i in winners) {
          if (person(i)) payouts['$i'] = share;
        }
      }
      await _warm(tx, [for (final k in payouts.keys) 'wallets/${seats[int.parse(k)]}']);
      for (final e in payouts.entries) {
        final uid = seats[int.parse(e.key)];
        final w = await tx.get('wallets/$uid');
        if (w != null) _setWallet(tx, uid, {...w, 'balance': (w['balance']! as int) + e.value});
      }
      match['result'] = {...result, 'payouts': payouts};
      match['paid'] = true;
    }
    _put(tx, 'matches/${match['id']}', match);
  }

  // --- Helpers -------------------------------------------------------------

  /// How long things last after their last change before Firestore deletes
  /// them (its TTL policy on `expireAt`; see online.yml). Finished games
  /// are only needed for the game-over screen, a rematch or coming back.
  static const gameLife = Duration(days: 1);
  static const partyLife = Duration(days: 30);

  /// Writes [doc] with its expiry: games (with their secret state and
  /// hands) a day after the last move, parties (and their codes) 30 days
  /// after the last change.
  void _put(Tx tx, String path, Doc doc) {
    final party =
        path.startsWith('parties/') ||
        path.startsWith('codes/') ||
        path.startsWith('boards/') ||
        path.startsWith('chips/') ||
        path.startsWith('tools/') ||
        path.startsWith('deck');
    final expireAt = _clock().toUtc().add(party ? partyLife : gameLife);
    // Which is the newer: an answer to a call, or what the listener brought
    // (1.18.3; a phone can't tell by when they arrive).
    if (path.startsWith('parties/')) doc['v'] = (doc['v'] as int? ?? 0) + 1;
    // Keep the code alive as long as its party: written with the party
    // the first time, then at most every [codeEvery] (`codeAt` on the
    // party says when), with that much to spare, so a party's other
    // changes cost one write, not two.
    if (path.startsWith('parties/') && doc['code'] != null) {
      final at = doc['codeAt'];
      if (at is! int || _now - at >= codeEvery.inMilliseconds || at > _now) {
        doc['codeAt'] = _now;
        tx.set('codes/${doc['code']}', {'party': doc['id'], 'expireAt': expireAt.add(codeEvery * 2)});
      }
    }
    tx.set(path, {...doc, 'expireAt': expireAt});
  }

  /// How often a party's code is given a new lease ([_put]).
  static const codeEvery = Duration(days: 1);

  /// Reads [paths] in one go: what the call is about to read anyway, one
  /// document after another, comes back in a single round trip (the store
  /// answers the later reads from what it has).
  static Future<void> _warm(Tx tx, Iterable<String> paths) => Future.wait([for (final p in paths) tx.get(p)]);

  Future<Doc> _match(Tx tx, String id) async {
    final m = await tx.get('matches/$id');
    if (m == null) throw const RefereeError(404, 'No such game');
    return m;
  }

  int _seat(Doc match, Player p) {
    final seat = (match['seats']! as List).indexOf(p.uid);
    if (seat < 0) throw const RefereeError(403, "You're not in this game");
    return seat;
  }

  /// The full state (secret: only the referee reads it).
  /// A live game so old that its cards ([_state]) have been tidied away (a
  /// day without a move; Firestore may take them before the match itself):
  /// it's over, stakes back. Saved here, when true.
  Future<bool> _cardsGone(Tx tx, Doc match) async {
    if (await tx.get('secrets/${match['id']}') != null) return false;
    _end(match);
    await _save(tx, match);
    return true;
  }

  static Future<Doc> _state(Tx tx, String id) async {
    final s = await tx.get('secrets/$id');
    if (s == null) throw const RefereeError(404, 'No such game');
    return (s['state']! as Map).cast<String, Object?>();
  }

  static List<int> _left(Doc match) => [...((match['left'] as List?) ?? const []).cast<int>()];

  static Map<String, Object?> _standIns(Doc match) => {
    ...((match['standIns'] as Map?) ?? const {}).cast<String, Object?>(),
  };

  /// The seats of a finished [match] nobody plays from any more: whoever
  /// left it, or has left the party since.
  static Set<int> _outOfIt(Doc match, Doc party) {
    final members = (party['members']! as List);
    final bots = (match['bots'] as List?) ?? const [];
    return {
      ..._left(match),
      for (final (i, s) in (match['seats']! as List).indexed)
        if ((i >= bots.length || bots[i] == null) && !members.contains(s)) i,
    };
  }

  /// A rematch of [match] (over) is the host's to start rather than a vote:
  /// it stopped early (the host ended it, someone left or ran out of
  /// time), the host isn't still playing in it, or too few are left for
  /// the same table. The app works it out the same way
  /// (`PartyService.asksHost`) to label the button.
  static bool _asksHost(Doc match, Doc party, OnlineGame game) {
    final reason = (match['result'] as Map?)?['reason'];
    if (reason != 'won' && reason != 'draw') return true;
    final seats = (match['seats']! as List).cast<String>();
    final left = _outOfIt(match, party);
    final n = seats.length - left.length;
    // (Spades is for two or four: three of them can't just go again.)
    if (n < game.minPlayers || game.counts?.contains(n) == false) return true;
    final bots = (match['bots'] as List?) ?? const [];
    final host = seats.indexOf('${party['host']}');
    return host < 0 || left.contains(host) || (host < bots.length && bots[host] != null);
  }

  /// Live, but nobody has touched it for a long while (everyone closed the
  /// app): a new game may replace it.
  bool _abandoned(Doc match) {
    final paused = match['paused'] as Map?;
    final last = paused != null ? paused['until'] as int? : match['deadline'] as int?;
    return last != null && _now > last + const Duration(minutes: 10).inMilliseconds;
  }

  /// Ends a game nobody won: people left or the host stopped it. The
  /// people still in get their stakes back; whoever left lost theirs.
  void _end(Doc match) {
    match['paused'] = null;
    _finish(match, const Result(), reason: 'ended');
    (match['result']! as Map)['left'] = _left(match);
  }

  /// Plays bots (and players who left) until a person is to move, then
  /// writes it all: the secret state, the public match, each person's own
  /// cards. [before] is the state the players last saw.
  /// [bot]'s move in [seat]; a bot standing in for a person is marked
  /// `auto` (a move made for them, as when their clock runs out).
  Doc _botMove(OnlineGame game, Doc match, Doc state, int seat, Object? bot) {
    final move = game.botMove(state, seat, (bot as Map).cast<String, Object?>(), _rng);
    return (match['bots']! as List)[seat] == null ? {...move, 'auto': true} : move;
  }

  Future<void> _commit(
    Tx tx,
    Doc match,
    OnlineGame game,
    Doc before,
    Doc state, {
    bool keepClock = false,
    bool sameWait = false,
  }) async {
    if (game is ClockedGame) return _commitClocked(tx, match, game, before, state);
    final bots = match['bots']! as List;
    final gone = (match['gone']! as List).cast<int>();
    final standIns = _standIns(match);
    final wait = game.botWait;
    final wasTurn = match['turn'];
    for (var guard = 0; wait == null && guard < 5000 && game.result(state) == null; guard++) {
      final turn = game.turn(state);
      if (turn == null) break;
      final bot = bots[turn] ?? standIns['$turn'];
      if (bot != null) {
        state = game.play(state, turn, _botMove(game, match, state, turn, bot));
      } else if (gone.contains(turn)) {
        state = game.play(state, turn, game.autoMove(state, turn, _rng));
      } else {
        break;
      }
    }
    final id = match['id']! as String;
    match['state'] = game.public(state);
    final old = match['version'] == 0 ? null : (await tx.get('secrets/$id'))?['state'] as Map?;
    final played = old == null || _mark(old.cast()) != _mark(state);
    if (!played) match['same'] ??= match['version'];
    match['version'] = (match['version']! as int) + 1;
    if (played) match['same'] = match['version'];
    final result = game.result(state);
    if (result != null) {
      _finish(match, result, reason: result.draw ? 'draw' : 'won');
    } else if (sameWait && match['deadline'] != null) {
      match['turn'] = game.turn(state);
    } else if (!keepClock || match['turn'] != game.turn(state) || game.show(before, state) > Duration.zero) {
      final t = match['turn'] = game.turn(state);
      final waits =
          wait != null && t != null && (bots[t] != null || standIns['$t'] != null || gone.contains(t));
      final own = game.turnTime(state);
      final time = own != null && own < turnTime ? own : turnTime;
      match['deadline'] = _now + ((waits ? wait : time) + game.show(before, state)).inMilliseconds;
      match['turnAt'] = _now;
    }
    _turnPush(tx, match, wasTurn);
    // Each person's own part, written only when it changed (most moves
    // change nobody's cards, or one person's): the secret keeps a mark of
    // what each was last sent. A new match writes everyone's.
    final sent = match['version'] == 1 ? const <Object?, Object?>{} : await _handMarks(tx, id);
    final marks = <String, String>{};
    final seats = (match['seats']! as List).cast<String>();
    for (final (i, uid) in seats.indexed) {
      if (bots[i] != null) continue;
      final mine = game.private(state, i);
      if (mine == null) continue;
      final mark = marks[uid] = _mark(mine);
      if (sent[uid] != mark) {
        _put(tx, 'matches/$id/hands/$uid', mine);
        (_parts[match] ??= {})[uid] = mine;
      }
    }
    _put(tx, 'secrets/$id', {'state': state, 'hands': marks});
    await _save(tx, match);
  }

  static final _parts = Expando<Map<String, Doc>>();

  /// [match] as [p]'s call is answered: with their own part (`mine`) when
  /// this call changed it (the card they drew comes with the answer, not
  /// only by the live document). Nobody else's, ever.
  static Doc answer(Player p, Doc match) {
    final mine = _parts[match]?[p.uid];
    return mine == null ? match : {...match, 'mine': mine};
  }

  /// What each person's `hands/{uid}` was last written as ([_mark]s by
  /// uid), from the game's secret.
  static Future<Map<Object?, Object?>> _handMarks(Tx tx, String id) async =>
      ((await tx.get('secrets/$id'))?['hands'] as Map?) ?? const {};

  /// A short fingerprint of [doc], the same whatever order its keys come
  /// in (Firestore's own).
  static String _mark(Doc doc) =>
      sha256.convert(utf8.encode(Players._canon(doc))).toString().substring(0, 16);

  /// Saves a game's secret [state] where nobody's own part is written
  /// (a pause): the marks of what they were sent stay.
  static Future<void> _keepMarks(Tx tx, String id, Doc secret) async {
    final marks = await _handMarks(tx, id);
    secret['hands'] = marks;
  }

  /// [_commit] for a clocked game: who's sitting out (left, or a phone
  /// gone quiet), brought up to now, and the next time anything's due as
  /// the deadline (any phone claims it). Each person's own part is written
  /// only when it changed.
  Future<void> _commitClocked(Tx tx, Doc match, ClockedGame game, Doc before, Doc state) async {
    state = game.seatsOut(
      state,
      left: {..._left(match)},
      away: {for (final k in _standIns(match).keys) int.parse(k)},
    );
    state = game.atTime(state, _now, _rng) ?? state;
    final id = match['id']! as String;
    match['state'] = game.public(state);
    match['version'] = (match['version']! as int) + 1;
    final result = game.result(state);
    if (result != null) {
      _finish(match, result, reason: 'won');
    } else {
      match['turn'] = null;
      match['deadline'] = game.dueAt(state);
      match['turnAt'] = _now;
    }
    _put(tx, 'secrets/$id', {'state': state});
    final seats = (match['seats']! as List).cast<String>();
    final bots = match['bots']! as List;
    // A new match writes everyone's; after that only what changed.
    final fresh = match['version'] == 1;
    for (final (i, uid) in seats.indexed) {
      if (bots[i] != null) continue;
      final mine = game.private(state, i);
      if (mine == null) continue;
      if (!fresh && PartyPresence._sameJson(mine, game.private(before, i))) continue;
      _put(tx, 'matches/$id/hands/$uid', mine);
    }
    await _save(tx, match);
  }

  void _finish(Doc match, Result result, {required String reason}) {
    match['status'] = 'over';
    match['turn'] = null;
    match['deadline'] = null;
    match['result'] = {...result.toJson(), 'reason': reason};
    match['version'] = (match['version']! as int) + 1;
  }
}

extension DocTame on Doc {
  /// A bot in a party [host] runs: Extra Hard only if [host] brought it.
  void tame(String host) {
    if (this['difficulty'] != Difficulty.extraHard.name || this['by'] == host) return;
    this['difficulty'] = Difficulty.hard.name;
    remove('by');
  }
}
