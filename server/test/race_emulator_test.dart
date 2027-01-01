import 'dart:io';
import 'dart:math';

import 'package:duel_engine/poker/cash.dart';
import 'package:duel_server/duel_server.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

/// Everyone calls in the same moment, on real Firestore (the emulator):
/// joining, leaving, starting, moves sent twice, coming back, sitting down
/// and getting up. Nobody ends up in two parties or two seats, every pip is
/// accounted for, and no call fails for any reason but the referee's "no".
/// `RACES=60` for more rounds, `RACE_SEED` for other ones, `RACE_LOG=1` for times.
void main() {
  final env = Platform.environment;
  final host = env['FIRESTORE_EMULATOR_HOST'];
  final skip = host == null ? 'needs the Firestore emulator (FIRESTORE_EMULATOR_HOST)' : false;
  final rounds = int.parse(env['RACES'] ?? '4');
  final seed = int.parse(env['RACE_SEED'] ?? '1');

  /// Every call at once: the answers (null: the referee said no).
  Future<List<Object?>> together(List<Future<Object?>> calls, [String what = '']) async {
    final t = Stopwatch()..start();
    final out = await Future.wait([
      for (final c in calls)
        c.then<Object?>((v) => v, onError: (Object e) => e is RefereeError ? _no(e) : throw e),
    ]);
    // ignore: avoid_print
    if (env['RACE_LOG'] != null) print('${t.elapsedMilliseconds} ms  ${calls.length} $what');
    return out;
  }

  test(
    'parties and matches: everyone at once',
    () async {
      final store = FirestoreStore(_Owner(), projectId: 'demo-duel', emulatorHost: host);
      final rng = Random(seed);
      final ref = Referee(store, rng: Random(seed + 1));
      final tag = 'r$seed${DateTime.now().millisecondsSinceEpoch}';
      final people = [
        for (final n in ['a', 'b', 'c', 'd']) Player(uid: '$tag$n', name: n, version: '1.18.2'),
      ];
      for (final p in people) {
        await ref.wallet(p, carry: 10000);
        await ref.hello(p, {'installId': p.uid, 'name': p.name, 'version': p.version});
      }
      final had = {for (final p in people) p.uid: (await store.get('wallets/${p.uid}'))!['balance']! as int};
      final matches = <String>{}, parties = <String>{}, codes = <String>[];
      Future<Doc> noted(Future<Doc> f) async {
        final d = await f;
        parties.add('${d['id']}');
        codes.add('${d['code']}');
        return d;
      }

      for (var round = 0; round < rounds; round++) {
        // Who's where now?
        await together([
          for (final p in people)
            switch (rng.nextInt(4)) {
              0 || 1 when codes.isNotEmpty => noted(
                ref.joinParty(p, codes[max(0, codes.length - 1 - rng.nextInt(2))]),
              ),
              2 when parties.isNotEmpty => ref.leaveParty(p, parties.last),
              _ => noted(ref.createParty(p)),
            },
        ]);
        final where = <String, String>{};
        for (final id in parties) {
          final party = await store.get('parties/$id');
          if (party == null) continue;
          for (final uid in (party['members']! as List).cast<String>()) {
            expect(where[uid], isNull, reason: '$uid in two parties, round $round');
            where[uid] = id;
          }
        }
        for (final p in people) {
          expect((await store.get('players/${p.uid}'))!['party'], where[p.uid], reason: 'round $round');
        }
        // A full party, and three starts at once.
        final home = await ref.createParty(people.first);
        parties.add('${home['id']}');
        codes.add('${home['code']}');
        await together([for (final p in people.skip(1)) ref.joinParty(p, '${home['code']}')]);
        final full = (await store.get('parties/${home['id']}'))!;
        expect(full['members'], unorderedEquals([for (final p in people) p.uid]));
        final game = const ['farkle', 'bs', 'liars', 'hearts'][rng.nextInt(4)];
        await together([
          for (var i = 0; i < 3; i++) ref.startMatch(people.first, '${home['id']}', game, stake: 50),
        ]);
        final id = (await store.get('parties/${home['id']}'))!['matchId'] as String?;
        expect(id, isNotNull, reason: 'nobody started $game: $said');
        if (id == null) return;
        matches.add(id);
        for (var turn = 0; turn < 8; turn++) {
          final m = (await store.get('matches/$id'))!;
          if (m['status'] != 'live') break;
          final state = ((await store.get('secrets/$id'))!['state']! as Map).cast<String, Object?>();
          final v = m['version']! as int;
          final calls = <Future<Object?>>[];
          for (final (i, uid) in (m['seats']! as List).cast<String>().indexed) {
            final p = people.firstWhere((p) => p.uid == uid);
            Doc? move;
            try {
              move = onlineGames[game]!.autoMove(state, i, rng)..remove('auto');
            } on Object {
              move = null;
            }
            final once = rng.nextInt(1 << 30);
            switch (rng.nextInt(9)) {
              case 0:
                calls.add(ref.standAside(p, id));
              case 1:
                calls.add(ref.rejoin(p, id));
              case 2 when rng.nextInt(3) == 0:
                calls.add(ref.forfeit(p, id));
              case 3:
                calls.add(ref.claimTimeout(p, id));
              default:
                if (move == null) continue;
                calls.add(ref.move(p, id, v, move, once: once));
                if (rng.nextBool()) calls.add(ref.move(p, id, v, move, once: once));
            }
          }
          await together(calls);
        }
        await together([
          for (var i = 0; i < 4; i++) ref.endMatch(people.first, id),
          ref.rematch(people[1], id),
        ]);
        final next = (await store.get('parties/${home['id']}'))!['matchId'];
        if (next != null) matches.add('$next');
        for (final m in matches) {
          if ((await store.get('matches/$m'))!['status'] == 'live') {
            final at = (await store.get('matches/$m'))!['party'];
            final h = (await store.get('parties/$at'))?['host'];
            await together([
              for (final p in people)
                if (p.uid == h) ref.endMatch(p, m),
            ]);
          }
        }
      }
      // Every pip.
      final owed = {...had};
      for (final id in matches) {
        final m = (await store.get('matches/$id'))!;
        final pay = ((m['result'] as Map?)?['payouts'] as Map?) ?? const {};
        for (final (i, uid) in (m['seats']! as List).cast<String>().indexed) {
          owed[uid] = owed[uid]! - (m['stake']! as int) + ((pay['$i'] as int?) ?? 0);
        }
      }
      for (final p in people) {
        expect((await store.get('wallets/${p.uid}'))!['balance'], owed[p.uid], reason: p.name);
      }
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'a cash table: everyone at once',
    () async {
      final store = FirestoreStore(_Owner(), projectId: 'demo-duel', emulatorHost: host);
      final rng = Random(seed);
      var now = DateTime.now().toUtc();
      final ref = Referee(store, rng: Random(seed + 1), clock: () => now);
      final tag = 'c$seed${now.millisecondsSinceEpoch}';
      final people = [
        for (final n in ['a', 'b', 'c', 'd']) Player(uid: '$tag$n', name: n, version: '1.18.2'),
      ];
      for (final p in people) {
        await ref.wallet(p, carry: 10000);
        await ref.hello(p, {'installId': p.uid, 'name': p.name, 'version': p.version});
      }
      const at = 'backRoom';
      final buyIn = CashStake.backRoom.minBuyIn;
      for (var i = 0; i < rounds * 3; i++) {
        now = now.add(Duration(seconds: 1 + rng.nextInt(8)));
        final t = await store.get('cash/$at');
        final seats = ((t?['seats'] as List?) ?? const []).cast<Map<Object?, Object?>?>();
        await together([
          for (final p in people)
            if (!seats.any((s) => s?['id'] == p.uid))
              for (var k = 0; k < 2; k++) ref.cashSit(p, at, buyIn, seat: rng.nextInt(3), checksIn: true)
            else ...[
              ref.cashTick(p, at, here: true),
              if (rng.nextInt(6) == 0)
                for (var k = 0; k < 2; k++) ref.cashLeave(p, at),
              if (t!['turn'] is int && seats[t['turn']! as int]?['id'] == p.uid)
                for (var k = 0; k < 2; k++)
                  ref.cashMove(p, at, t['version']! as int, {
                    'kind': const ['call', 'check', 'fold'][rng.nextInt(3)],
                  }, once: i),
            ],
        ]);
        final after = ((await store.get('cash/$at'))!['seats']! as List).cast<Map<Object?, Object?>?>();
        for (final p in people) {
          final mine = after.where((s) => s?['id'] == p.uid).length;
          expect(mine, lessThanOrEqualTo(1));
          final noted = (await store.get('players/${p.uid}'))?['at'];
          final leaving = after.any((s) => s?['id'] == p.uid && s?['leaving'] == true);
          if (!leaving) {
            expect(noted == null, mine == 0, reason: '${p.name}: $mine seats, noted at $noted, round $i');
          }
        }
      }
      await together([for (final p in people) ref.cashLeave(p, at)]);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

/// The referee's words, counted.
final said = <String, int>{};
Object? _no(RefereeError e) {
  said['${e.status} ${e.message}'] = (said['${e.status} ${e.message}'] ?? 0) + 1;
  return null;
}

/// The emulator takes "owner" as an admin.
class _Owner extends http.BaseClient {
  final _inner = http.Client();
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers['authorization'] = 'Bearer owner';
    return _inner.send(request);
  }
}
