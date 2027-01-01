import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:duel_engine/blackjack/bj_tables.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// A few people who do anything the app can, in any order: party games,
/// the casino, the party's own Blackjack table, its helpers, second
/// devices, blocking, deleting their player, going quiet for hours or days.
/// After every step, on a copy of everything (so it changes nothing):
/// - somebody can get out of wherever they are, and play elsewhere;
/// - a party's host can end what's on and start another game;
/// - a game whose time has run out moves on for whoever is at it;
/// - and the referee never falls over.
///
/// `FREE_STORM=500 dart test test/free_storm_test.dart`, `FREE_SEED=n` for
/// one of them, told step by step.
void main() {
  final env = Platform.environment;
  final one = int.tryParse(env['FREE_SEED'] ?? '');
  final many = int.parse(env['FREE_STORM'] ?? '12');
  final from = int.parse(env['FREE_FROM'] ?? '1');
  test('nobody is ever trapped: ${one == null ? '$many lots of people' : 'seed $one'}', () async {
    final bad = <String>[], seen = <String, int>{};
    for (var seed = one ?? from; seed < (one ?? from) + (one == null ? many : 1); seed++) {
      final c = _Crowd(seed, seen, log: one != null);
      await c.play();
      if (c.wrong.isNotEmpty) bad.add('seed $seed: ${c.wrong.join('\n    ')}');
    }
    if (many > 12 || one != null) {
      for (final e in seen.entries.toList()..sort((a, b) => b.value - a.value)) {
        // ignore: avoid_print
        print('${e.value}  ${e.key}');
      }
    }
    expect(bad, isEmpty, reason: '${bad.length} went wrong:\n${bad.join('\n')}');
  }, timeout: Timeout.none);
}

/// Everything there is, easily copied.
class _Store implements Store {
  _Store([Map<String, String> of = const {}]) : raw = {...of};
  final Map<String, String> raw;
  Future<void> _queue = Future.value();

  Doc? doc(String path) => raw[path] == null ? null : (jsonDecode(raw[path]!) as Map).cast<String, Object?>();
  Iterable<(String, Doc)> under(String start) sync* {
    for (final path in [...raw.keys]) {
      if (path.startsWith(start)) yield (path, doc(path)!);
    }
  }

  @override
  Future<Doc?> get(String path) async => doc(path);

  @override
  Future<T> transaction<T>(Future<T> Function(Tx tx) body) {
    final run = _queue.then((_) async {
      final tx = _Tx(this);
      final result = await body(tx);
      for (final e in tx.writes.entries) {
        e.value == null ? raw.remove(e.key) : raw[e.key] = e.value!;
      }
      return result;
    });
    _queue = run.then((_) {}, onError: (_) {});
    return run;
  }
}

class _Tx implements Tx {
  _Tx(this.store);
  final _Store store;
  final writes = <String, String?>{};
  @override
  Future<Doc?> get(String path) async => !writes.containsKey(path)
      ? store.doc(path)
      : writes[path] == null
      ? null
      : (jsonDecode(writes[path]!) as Map).cast<String, Object?>();
  @override
  void set(String path, Doc doc) => writes[path] = jsonEncode(doc, toEncodable: encodeTime);
  @override
  void delete(String path) => writes[path] = null;
}

class _Crowd {
  _Crowd(this.seed, this.seen, {required this.log}) : rng = Random(seed * 131 + 5) {
    ref = Referee(store, rng: Random(seed), clock: () => now);
  }

  final int seed;
  final Map<String, int> seen;
  final bool log;
  final Random rng;
  final store = _Store();
  late final Referee ref;
  var now = DateTime.utc(2027, 1, 1, 12);
  final wrong = <String>[];

  /// Who's who: a deleted player comes back as somebody new.
  final people = <Player>[];
  var _born = 0;

  Player _newPlayer() {
    final uid = '${const ['ana', 'ben', 'cleo', 'dan', 'eva'][_born % 5]}${_born ~/ 5}';
    _born++;
    return Player(uid: uid, name: uid, version: '1.18.3');
  }

  Doc? doc(String path) => store.doc(path);
  T any<T>(List<T> of) => of[rng.nextInt(of.length)];

  String? partyOf(String uid) => store
      .under('parties/')
      .where((e) => (e.$2['members']! as List).contains(uid))
      .map((e) => e.$1.substring(8))
      .firstOrNull;

  String? seatOf(String uid, [_Store? of]) {
    for (final kind in const ['cash/', 'bj/']) {
      for (final (path, d) in (of ?? store).under(kind)) {
        final seats = (d['seats'] as List?) ?? const [];
        if (seats.any((s) => s is Map && s['id'] == uid && s['leaving'] != true)) return path;
      }
    }
    return null;
  }

  void say(String s) {
    // ignore: avoid_print
    if (log) print('${now.toIso8601String().substring(8, 19)}  $s');
  }

  void fault(String s) {
    say('!! $s');
    if (wrong.length < 4 && !wrong.contains(s)) wrong.add(s);
  }

  Future<void> join(Player p) async {
    people.add(p);
    await ref.hello(p, {'installId': p.uid, 'name': p.name, 'version': p.version});
    await ref.wallet(p, carry: 20000);
  }

  Future<void> play() async {
    for (var i = 0; i < 3 + rng.nextInt(3); i++) {
      await join(_newPlayer());
    }
    for (var i = 0; i < 260 && wrong.isEmpty; i++) {
      now = now.add(switch (rng.nextInt(40)) {
        0 => Duration(minutes: 1 + rng.nextInt(40)),
        1 => Duration(hours: 1 + rng.nextInt(30)),
        _ => Duration(milliseconds: 300 + rng.nextInt(9000)),
      });
      // What Firestore's own tidying takes, sooner or later.
      if (rng.nextInt(10) == 0) {
        for (final (path, d) in store.under('')) {
          final at = d['expireAt'];
          if (at is String && (DateTime.tryParse(at)?.isBefore(now) ?? false)) store.raw.remove(path);
        }
      }
      await act(any(people));
      await probe();
    }
  }

  Future<Object?> call(Player p, String what, Future<Object?> Function() f) async {
    try {
      final r = await f();
      seen[what] = (seen[what] ?? 0) + 1;
      say('${p.uid} $what');
      return r;
    } on RefereeError catch (e) {
      final why = '   no: $what: ${e.message}';
      seen[why] = (seen[why] ?? 0) + 1;
      say('${p.uid} $what -> ${e.message}');
    } on Object catch (e, s) {
      fault('the referee fell over: $what: $e\n${'$s'.split('\n').take(6).join('\n')}');
    }
    return null;
  }

  static const games = [
    'holdem',
    'connect4',
    'farkle',
    'gops',
    'hearts',
    'spades',
    'crazy8',
    'bs',
    'tourney',
    'blackjack',
  ];

  Future<void> act(Player p) async {
    final party = partyOf(p.uid), seat = seatOf(p.uid);
    final match = party == null ? null : doc('matches/${doc('parties/$party')!['matchId']}');
    switch (rng.nextInt(34)) {
      case 0 || 1:
        await call(
          p,
          'hello',
          () => ref.hello(p, {
            'installId': p.uid, 'name': p.name, 'version': p.version, 'away': rng.nextInt(3) == 0, //
          }),
        );
      case 2:
        await call(p, 'create', () => ref.createParty(p, mode: any(['host', 'vote', 'first'])));
      case 3 || 4 || 5:
        final codes = [for (final (_, d) in store.under('parties/')) '${d['code']}'];
        if (codes.isNotEmpty) await call(p, 'join', () => ref.joinParty(p, any(codes)));
      case 6 when party != null:
        await call(p, 'leave', () => ref.leaveParty(p, party));
      case 7 when party != null && rng.nextInt(3) == 0:
        await call(p, 'end party', () => ref.endParty(p, party));
      case 8 when party != null:
        await call(p, 'mode', () => ref.setMode(p, party, any(['host', 'vote', 'first'])));
      case 9 || 10 || 11 when party != null:
        final game = any(games), stake = any([0, 0, 50]);
        doc('parties/$party')!['mode'] == 'vote'
            ? await call(p, 'vote', () => ref.vote(p, party, game, stake: stake))
            : await call(p, 'start', () => ref.startMatch(p, party, game, stake: stake));
      case 12 when party != null:
        await call(p, 'check', () => ref.checkParty(p, party));
      case 13 when match != null:
        final id = match['id']! as String;
        await call(p, 'forfeit', () => ref.forfeit(p, id));
      case 14 when match != null:
        await call(p, 'rejoin', () => ref.rejoin(p, match['id']! as String));
      case 15 when match != null:
        await call(p, 'aside', () => ref.standAside(p, match['id']! as String));
      case 16 when match != null:
        await call(p, 'decide', () => ref.decide(p, match['id']! as String, any(['bot', 'end'])));
      case 17 when match != null:
        await call(p, 'rematch', () => ref.rematch(p, match['id']! as String, start: rng.nextBool()));
      case 18 || 19:
        final stake = any(CashStake.values);
        await call(p, 'sit cash', () => ref.cashSit(p, stake.name, stake.minBuyIn, checksIn: rng.nextBool()));
      case 20 || 21:
        final home = party != null && rng.nextBool();
        final table = home ? homeTableId(party) : any(bjTables).id;
        await call(
          p,
          home ? 'sit home' : 'sit bj',
          () => ref.bjSit(p, table, checksIn: rng.nextBool(), home: const {}),
        );
      case 22 when seat != null:
        await call(p, 'get up', () => _up(ref, p, seat));
      case 23 || 24 when seat != null:
        final id = seat.split('/').last;
        await call(
          p,
          'tick',
          () => seat.startsWith('cash') ? ref.cashTick(p, id, here: true) : ref.bjTick(p, id, here: true),
        );
      case 25 when seat != null && seat.startsWith('bj'):
        final id = seat.split('/').last;
        await call(p, 'bet', () => ref.bjBet(p, id, any([0, 10, 25, 50])));
      case 26 when party != null:
        await call(
          p,
          'chips',
          () => ref.chipTable(p, party, {'op': 'setup', 'start': 200, 'id': '${rng.nextInt(1 << 30)}'}),
        );
      case 27 when party != null:
        await call(
          p,
          'helper',
          () => ref.partyHelper(p, party, {
            'kind': any(['chips', 'score', null]),
          }),
        );
      case 28 when rng.nextInt(3) == 0:
        await call(p, 'block', () => ref.block(p, any(people).uid, on: rng.nextInt(3) > 0));
      case 29 when rng.nextInt(4) == 0:
        await call(p, 'delete', () => ref.deleteMe(p));
        if (seatOf(p.uid) != null || partyOf(p.uid) != null) {
          fault('${p.uid} deleted their player, and is still at ${seatOf(p.uid) ?? 'a party'}');
        }
        people.remove(p);
        await join(_newPlayer());
      default:
        // The party's game goes on.
        if (match == null || match['status'] != 'live') return;
        final due = ((match['paused'] as Map?)?['until'] ?? match['deadline']) as int?;
        if (due != null && due < now.millisecondsSinceEpoch) {
          await call(p, 'time', () => ref.claimTimeout(p, match['id']! as String));
          return;
        }
        final turn = match['turn'] as int?;
        final who = people.where((q) => turn != null && q.uid == (match['seats']! as List)[turn]).firstOrNull;
        final secret = doc('secrets/${match['id']}');
        if (who == null || secret == null) return;
        final game = onlineGames[match['game']]!;
        final Doc move;
        try {
          move = game.botMove((secret['state']! as Map).cast<String, Object?>(), turn!, const {
            'difficulty': 'easy',
            'look': 'cap',
          }, rng)..remove('auto');
        } on Object {
          return;
        }
        await call(who, 'move', () => ref.move(who, match['id']! as String, match['version']! as int, move));
    }
  }

  static Future<Object?> _up(Referee r, Player p, String seat) {
    final id = seat.split('/').last;
    return seat.startsWith('cash') ? r.cashLeave(p, id) : r.bjLeave(p, id);
  }

  /// The questions, each on a copy.
  Future<void> probe() async {
    final p = any(people);
    Future<void> asking(
      String what,
      Future<void> Function(Referee r, _Store s) f, {
      Duration later = Duration.zero,
    }) async {
      final s = _Store(store.raw);
      final r = Referee(s, rng: Random(7), clock: () => now.add(later));
      try {
        await f(r, s);
      } on Object catch (e, st) {
        fault('$what: $e${e is RefereeError ? '' : '\n${'$st'.split('\n').take(6).join('\n')}'}');
      }
    }

    final party = partyOf(p.uid), seat = seatOf(p.uid);
    switch (rng.nextInt(5)) {
      case 4 when party != null && doc('parties/$party')!['mode'] == 'vote':
        await asking('everyone in $party votes, and nothing starts', (r, s) async {
          final d = doc('parties/$party')!;
          final on = doc('matches/${d['matchId']}');
          final all = [
            for (final q in people)
              if ((d['members']! as List).contains(q.uid)) q,
          ];
          if (on?['status'] == 'live' || all.length < 2 || all.length > 6) return;
          for (final q in all) {
            await r.checkParty(q, party);
          }
          Doc? last;
          for (final q in all) {
            last = await r.vote(q, party, 'farkle', stake: 50);
            if (last['match'] != null) return;
          }
          throw StateError('votes ${last!['votes']}');
        });
      case 0:
        await asking('${p.uid} (party $party, seat $seat) can\'t get away and play elsewhere', (r, s) async {
          if (rng.nextBool() && party != null) await r.leaveParty(p, party);
          if (seat != null) await _up(r, p, seat);
          final mine = await r.createParty(p);
          final id = mine['id']! as String;
          await r.setBots(p, id, [
            {'name': 'Bo', 'look': 'cap', 'difficulty': 'easy'},
          ]);
          final m = await r.startMatch(p, id, 'connect4');
          await r.endMatch(p, m['id']! as String);
          await r.wallet(p, id: 'more', delta: 500);
          await r.cashSit(p, 'kitchen', 500).onError<RefereeError>((e, _) {
            if (!e.message.contains('full') && !e.message.contains('Every seat')) throw e;
            return <String, Object?>{};
          });
        });
      case 1 when party != null:
        await asking('the host of $party can\'t go on', (r, s) async {
          final d = await r.checkParty(p, party);
          if (d['host'] != p.uid) return;
          final on = d['matchId'] == null ? null : s.doc('matches/${d['matchId']}');
          if (on?['status'] == 'live') await r.endMatch(p, on!['id']! as String);
          await r.setMode(p, party, 'host');
          final n = (d['members']! as List).length;
          await r.setBots(p, party, [
            if (n == 1) {'name': 'Bo', 'look': 'cap', 'difficulty': 'easy'},
          ]);
          final here = n - ((s.doc('parties/$party')!['away'] as List?) ?? const []).length;
          await r.startMatch(p, party, n == 2 || n == 1 || here == 2 ? 'farkle' : 'holdem');
        });
      case 2 when party != null:
        final m = doc('matches/${doc('parties/$party')!['matchId']}');
        if (m == null || m['status'] != 'live') return;
        final i = (m['seats']! as List).indexOf(p.uid);
        final due = ((m['paused'] as Map?)?['until'] ?? m['deadline']) as int?;
        if (due == null) return fault('${m['game']} waits with no clock: $m');
        final wait = Duration(milliseconds: max(0, due - now.millisecondsSinceEpoch) + 3000);
        if (i < 0 || (m['left']! as List).contains(i)) return;
        await asking('${m['game']} ${m['id']} doesn\'t move on when its time is up', (r, s) async {
          final id = m['id']! as String, v = m['version'];
          m['paused'] != null ? await r.decide(p, id, 'bot') : await r.claimTimeout(p, id);
          if (s.doc('matches/$id')!['version'] == v) throw StateError('still at v$v');
        }, later: wait);
      case 3 when seat != null:
        await asking('${p.uid} can\'t get up from $seat', (r, s) async {
          await _up(r, p, seat);
          if (seatOf(p.uid, s) != null) throw StateError('still there');
        });
    }
  }
}
