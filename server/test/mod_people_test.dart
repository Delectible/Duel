import 'dart:convert';
import 'dart:math';

import 'package:duel_engine/names.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:duel_server/duel_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Dealing with people: names screened, suspensions, name resets, reports,
/// a player's history, search, and the notice that clears itself. All
/// through the HTTP routes, as phones and the moderator's desk call them.
void main() {
  const password = 'correct horse battery staple';
  late MemoryStore store;
  late Referee ref;
  late ModDesk desk;
  late Handler handler;
  late ServerStats stats;
  late DateTime now;

  setUp(() async {
    now = DateTime.utc(2026, 12, 15, 20);
    store = MemoryStore();
    stats = ServerStats(clock: () => now);
    ref = Referee(CountingStore(store, stats), rng: Random(5), clock: () => now)..sharedTablesUnset = true;
    desk = ModDesk(
      referee: ref,
      browser: MemoryBrowser(store, stats: stats),
      stats: stats,
      passwordHash: PasswordHash.of(password, iterations: 50).toString(),
      clock: () => now,
      autoSweep: false,
    );
    handler = api(ref, const TrustingVerifier(), mod: desk);
    NameScreen.shared = NameScreen();
  });

  Future<(int, Map<String, Object?>)> call(String path, {required String as, Object? body}) async {
    final res = await handler(
      Request(
        'POST',
        Uri.parse('http://referee/v1/$path'),
        headers: {'authorization': 'Bearer $as'},
        body: body == null ? '' : jsonEncode(body),
      ),
    );
    return (res.statusCode, (jsonDecode(await res.readAsString()) as Map).cast<String, Object?>());
  }

  Future<Map<String, Object?>> ok(String path, {required String as, Object? body}) async {
    final (status, answer) = await call(path, as: as, body: body);
    expect(status, 200, reason: '$path: $answer');
    return answer;
  }

  Future<Map<String, Object?>> act(Map<String, Object?> body) {
    // Each a moment after the last, as the log orders them.
    now = now.add(const Duration(seconds: 1));
    return ok('mod/action', as: 'mod', body: body);
  }

  Future<void> hello(String uid, String name) =>
      ok('hello', as: uid, body: {'name': name, 'installId': 'phone-$uid', 'platform': 'android'});

  /// Luca hosts a party, Sam is in it.
  Future<Map<String, Object?>> party() async {
    final p = await ok('parties', as: 'luca', body: {'name': 'Luca'});
    await ok('parties/join', as: 'sam', body: {'name': 'Sam', 'code': p['code']});
    return p;
  }

  int reads() => stats.days.values.fold(0, (s, d) => s + d.reads);

  setUp(() async {
    await ok('mod/register', as: 'mod', body: {'password': password, 'name': 'Rae'});
    await hello('luca', 'Luca');
    await hello('sam', 'Sam');
  });

  group('names', () {
    final screen = NameScreen();

    test('slurs and crude words are caught: spaced out, in digits, stretched, inside a longer word', () {
      for (final bad in [
        'fuck',
        'f u c k',
        'F.U.C.K',
        'FuuuCK99',
        'sh1thead',
        '5h1t',
        'sHiT',
        'c0ck',
        'BigCock',
        'xX_cunt_Xx',
        'n1gger',
        'ana1',
        's l u t',
        'heil 1488',
      ]) {
        expect(screen.ok(bad), isFalse, reason: bad);
      }
    });

    test('innocent names that hold one are fine, and words are never joined across a space', () {
      for (final fine in [
        'Scunthorpe',
        'Sushi Time',
        'Harshit',
        'Ishita',
        'Hancock',
        'Essex',
        'Niger',
        'Therapist',
        'Somporn',
        'raccoon',
        'Grape',
        'Dick',
        'Kate55',
        'A55',
        'Jürgen',
        'Player',
        'Player 4821',
        'Luca',
      ]) {
        expect(screen.ok(fine), isTrue, reason: '$fine: ${screen.caught(fine)}');
      }
    });

    test('every bot name passes', () {
      for (final n in botNames) {
        expect(screen.ok(n), isTrue, reason: n);
      }
    });

    test('a caught name shows as the same neutral Player every time; hidden characters go', () {
      final a = Referee.cleanName('sh1thead');
      expect(a, matches(RegExp(r'^Player \d{4}$')));
      expect(Referee.cleanName('sh1thead'), a);
      expect(Referee.cleanName('  Luca\u200B\u202E '), 'Luca');
      expect(Referee.cleanName(''), 'Player');
    });

    test('a bad name never reaches a party, a table or the player list', () async {
      await hello('troll', 'FuckFace');
      final p = await ok('parties', as: 'troll', body: {'name': 'FuckFace'});
      final shown = (p['names']! as Map)['troll'] as String;
      expect(shown, startsWith('Player '));
      expect((await store.get('players/troll'))!['name'], shown);
    });

    test("the moderators' own words: long ones anywhere, short ones as a word; allowed ones pass", () async {
      await act({
        'kind': 'words',
        'block': ['Zorgon', 'meh'],
        'allow': ['cocktail'],
      });
      expect(Referee.cleanName('xXzorg0nXx'), startsWith('Player '));
      expect(Referee.cleanName('meh'), startsWith('Player '));
      expect(Referee.cleanName('Mehmet'), 'Mehmet');
      final admin = await ok('mod/admin', as: 'mod', body: {'lean': true});
      expect(admin['words'], ['meh', 'zorgon']);
      expect(admin['allow'], ['cocktail']);
      expect(admin.containsKey('log'), isFalse, reason: 'lean: the log has its own tab');
      final check = await ok('mod/names', as: 'mod', body: {'test': 'Zorgon'});
      expect(check['ok'], isFalse);
      expect(check['shown'], startsWith('Player '));
      await act({
        'kind': 'words',
        'unblock': ['zorgon'],
      });
      expect(Referee.cleanName('Zorgon'), 'Zorgon');
    });
  });

  group('suspended', () {
    test(
      'no parties, tables, invites or friends until it runs out; bots, pips and hellos carry on',
      () async {
        final p = await party();
        await ok('wallet', as: 'sam', body: {'carry': 3000});
        final r = await act({'kind': 'suspend', 'uid': 'sam', 'hours': 24, 'reason': 'stalling every hand'});
        expect(r['until'], now.millisecondsSinceEpoch + 86400000);
        expect(r['left'], ['party:${p['id']}'], reason: 'out of the party at once');
        expect((await store.get('parties/${p['id']}'))!['members'], ['luca']);

        for (final (path, body) in [
          ('parties', {'name': 'Sam'}),
          ('parties/join', {'name': 'Sam', 'code': p['code']}),
          ('cash/kitchen/sit', {'buyIn': 1000, 'rules': cashRules}),
          ('bj/lounge/sit', <String, Object?>{}),
          ('invite', {'to': 'luca'}),
          ('friends/add', {'code': 'ABCDEFG'}),
        ]) {
          final (status, answer) = await call(path, as: 'sam', body: body);
          expect(status, 403, reason: path);
          expect(answer['error'], contains('for 24 more hours'), reason: path);
          expect(answer['error'], contains('still play the bots'));
          expect((answer['suspended']! as Map)['until'], r['until']);
        }
        // What isn't with other people still works.
        await hello('sam', 'Sam');
        await ok('wallet', as: 'sam', body: {'id': 'g1', 'delta': 50});
        await ok('friends', as: 'sam');
        expect(((await store.get('players/sam'))!['held']! as Map)['play'], r['until']);

        // No scheduler: a day later the next call simply goes through.
        now = now.add(const Duration(hours: 24, minutes: 1));
        await ok('parties/join', as: 'sam', body: {'name': 'Sam', 'code': p['code']});
      },
    );

    test('a move never costs a read for it: the list is read once per two minutes', () async {
      await party();
      await hello('luca', 'Luca');
      final before = reads();
      await ref.screened(const Player(uid: 'luca', name: 'Luca'), {}, 'v1/matches/x/move');
      expect(reads(), before, reason: 'from this instance\'s copy');
      now = now.add(const Duration(minutes: 3));
      await ref.screened(const Player(uid: 'luca', name: 'Luca'), {}, 'v1/matches/x/move');
      expect(reads(), before + 1);
    });

    test('at a shared table: stood up, chips back; lifting it lets them sit again', () async {
      await ok('wallet', as: 'sam', body: {'carry': 3000});
      await ok('cash/kitchen/sit', as: 'sam', body: {'buyIn': 1000, 'name': 'Sam', 'rules': cashRules});
      expect((await store.get('wallets/sam'))!['balance'], 2000);
      final r = await act({'kind': 'suspend', 'uid': 'sam', 'hours': 0, 'reason': 'colluding'});
      expect(r['left'], ['cash:kitchen']);
      expect((await store.get('wallets/sam'))!['balance'], 3000);
      final (status, answer) = await call(
        'cash/kitchen/sit',
        as: 'sam',
        body: {'buyIn': 1000, 'rules': cashRules},
      );
      expect(status, 403);
      expect(answer['error'], contains('for now'));
      now = now.add(const Duration(days: 400));
      expect(
        (await call('cash/kitchen/sit', as: 'sam', body: {'buyIn': 1000, 'rules': cashRules})).$1,
        403,
        reason: 'until lifted',
      );

      await act({'kind': 'unsuspend', 'uid': 'sam'});
      await ok('cash/kitchen/sit', as: 'sam', body: {'buyIn': 1000, 'name': 'Sam', 'rules': cashRules});
      expect((await store.get('players/sam'))!.containsKey('held'), isFalse);
      expect((await call('mod/action', as: 'mod', body: {'kind': 'unsuspend', 'uid': 'sam'})).$1, 404);
    });

    test('needs a reason and one of the lengths on offer; never a moderator', () async {
      expect(
        (await call('mod/action', as: 'mod', body: {'kind': 'suspend', 'uid': 'sam', 'hours': 24})).$1,
        400,
      );
      expect(
        (await call(
          'mod/action',
          as: 'mod',
          body: {'kind': 'suspend', 'uid': 'sam', 'hours': 5, 'reason': 'x'},
        )).$1,
        400,
      );
      expect(
        (await call(
          'mod/action',
          as: 'mod',
          body: {'kind': 'suspend', 'uid': 'mod', 'hours': 1, 'reason': 'x'},
        )).$1,
        409,
      );
    });

    test('another instance hears of it within two minutes', () async {
      final other = Referee(store, rng: Random(1), clock: () => now);
      final there = api(other, const TrustingVerifier());
      Future<int> join() async => (await there(
        Request(
          'POST',
          Uri.parse('http://referee/v1/parties'),
          headers: {'authorization': 'Bearer sam'},
          body: '{"name":"Sam"}',
        ),
      )).statusCode;
      expect(await join(), 200);
      await act({'kind': 'suspend', 'uid': 'sam', 'hours': 1, 'reason': 'x'});
      now = now.add(const Duration(minutes: 2, seconds: 1));
      expect(await join(), 403);
    });
  });

  group('a name reset', () {
    test("everyone sees the neutral name whatever the phone sends, until it's lifted", () async {
      await hello('sam', 'Sammy the Rude');
      final p = await party();
      final r = await act({'kind': 'resetName', 'uid': 'sam', 'days': 7, 'block': true, 'reason': 'rude'});
      final name = r['name']! as String;
      expect(name, matches(RegExp(r'^Player \d{4}$')));
      expect(r['was'], 'Sammy the Rude'.substring(0, 14));
      expect((await store.get('players/sam'))!['name'], name, reason: 'friends see it at once');
      expect(
        ((await store.get('parties/${p['id']}'))!['names']! as Map)['sam'],
        name,
        reason: 'the party too',
      );
      expect(((await store.get('players/sam'))!['held']! as Map)['name'], name);

      // The phone still sends the old one.
      await hello('sam', 'Sammy the Rude');
      expect((await store.get('players/sam'))!['name'], name);
      final checked = await ok('parties/${p['id']}/check', as: 'sam', body: {'name': 'Sammy the Rude'});
      expect((checked['names']! as Map)['sam'], name);

      // Blocked for everyone as well.
      expect(Referee.cleanName('SammyTheRude'), startsWith('Player '));

      await act({'kind': 'unlockName', 'uid': 'sam'});
      await act({
        'kind': 'words',
        'unblock': ['sammytherude'],
      });
      await hello('sam', 'Sam');
      expect((await store.get('players/sam'))!['name'], 'Sam');
    });

    test('it runs out by itself; at a shared table they are stood up to sit again under it', () async {
      await ok('wallet', as: 'sam', body: {'carry': 3000});
      await ok('cash/kitchen/sit', as: 'sam', body: {'buyIn': 1000, 'name': 'Sam', 'rules': cashRules});
      final r = await act({'kind': 'resetName', 'uid': 'sam', 'days': 1});
      expect(r['left'], ['cash:kitchen']);
      final t = await ok(
        'cash/kitchen/sit',
        as: 'sam',
        body: {'buyIn': 1000, 'name': 'Sam', 'rules': cashRules},
      );
      expect(
        (t['seats']! as List)
            .whereType<Map<Object?, Object?>>()
            .where((s) => s['id'] == 'sam')
            .single['name'],
        r['name'],
      );
      now = now.add(const Duration(days: 1, minutes: 1));
      await hello('sam', 'Sam');
      expect((await store.get('players/sam'))!['name'], 'Sam');
    });
  });

  group('reports', () {
    test(
      'from a party: kept once a day per reporter, with the name they saw; the queue groups them',
      () async {
        final p = await party();
        final where = {'kind': 'party', 'id': p['id']};
        expect(await ok('report', as: 'luca', body: {'uid': 'sam', 'reason': 'name', 'where': where}), {
          'ok': true,
        });
        final again = await ok('report', as: 'luca', body: {'uid': 'sam', 'reason': 'play', 'where': where});
        expect(again['already'], isTrue);
        final docs = store.docs.entries.where((e) => e.key.startsWith('reports/')).toList();
        expect(docs, hasLength(1));
        expect(docs.single.value, containsPair('aboutName', 'Sam'));
        expect(docs.single.value['expireAt'], now.add(const Duration(days: 30)).toIso8601String());

        final overview = await ok('mod/overview', as: 'mod');
        expect(overview['reportsOpen'], 1);
        expect(
          (overview['attention']! as List).cast<Map<Object?, Object?>>().map((a) => (a['text'], a['tab'])),
          contains(('1 open report', 'reports')),
        );
        final tab = await ok('mod/reports', as: 'mod');
        final g = (tab['groups']! as List).single as Map;
        expect(g['uid'], 'sam');
        expect(g['count'], 1);
        expect(g['reasons'], {'name': 1});
        expect(g['where'], ['Party ${p['code']}']);
        expect(((g['reporters']! as List).single as Map)['name'], 'Luca');
      },
    );

    test('only someone you are with; never yourself; a handful an hour', () async {
      final p = await party();
      await hello('zed', 'Zed');
      final where = {'kind': 'party', 'id': p['id']};
      expect(
        (await call('report', as: 'zed', body: {'uid': 'sam', 'reason': 'name', 'where': where})).$1,
        404,
      );
      expect(
        (await call('report', as: 'luca', body: {'uid': 'zed', 'reason': 'name', 'where': where})).$1,
        404,
      );
      expect(
        (await call('report', as: 'luca', body: {'uid': 'luca', 'reason': 'name', 'where': where})).$1,
        400,
      );
      expect(
        (await call('report', as: 'luca', body: {'uid': 'sam', 'reason': 'rude', 'where': where})).$1,
        400,
      );
      for (var i = 0; i < Reports.maxPerHour; i++) {
        now = now.add(const Duration(days: 1));
        // A new day each time: a new report.
        now = now.subtract(const Duration(days: 1));
        await ok('report', as: 'luca', body: {'uid': 'sam', 'reason': 'other', 'where': where});
      }
      final (status, answer) = await call(
        'report',
        as: 'luca',
        body: {'uid': 'sam', 'reason': 'other', 'where': where},
      );
      expect(status, 429);
      expect(answer['error'], contains('a while'));
    });

    test('at a shared table anyone watching can report someone seated (never a bot)', () async {
      await ok('wallet', as: 'sam', body: {'carry': 3000});
      final t = await ok(
        'cash/kitchen/sit',
        as: 'sam',
        body: {'buyIn': 1000, 'name': 'Sam', 'rules': cashRules},
      );
      final where = {'kind': 'cash', 'id': 'kitchen'};
      await ok('report', as: 'luca', body: {'uid': 'sam', 'reason': 'play', 'where': where});
      final bot = (t['seats']! as List).whereType<Map<Object?, Object?>>().firstWhere(
        (s) => s['id'] != 'sam',
      );
      expect(
        (await call('report', as: 'luca', body: {'uid': bot['id'], 'reason': 'play', 'where': where})).$1,
        404,
      );
    });

    test('dismiss (and undo), or act: the queue empties and the player keeps the history', () async {
      final p = await party();
      await ok(
        'report',
        as: 'luca',
        body: {
          'uid': 'sam',
          'reason': 'name',
          'where': {'kind': 'party', 'id': p['id']},
        },
      );
      final d = await act({'kind': 'dismissReports', 'uid': 'sam'});
      expect(d['ids'], hasLength(1));
      expect((await ok('mod/reports', as: 'mod'))['groups'], isEmpty);
      await act({'kind': 'reopenReports', 'uid': 'sam', 'ids': d['ids']});
      expect((await ok('mod/reports', as: 'mod'))['groups'], hasLength(1));

      final r = await act({'kind': 'resetName', 'uid': 'sam', 'days': 7});
      expect(r['reports'], hasLength(1), reason: 'acting on them closes them');
      expect((await ok('mod/reports', as: 'mod'))['open'], 0);
      await act({'kind': 'note', 'uid': 'sam', 'text': 'Second time this month'});

      final sheet = await ok('mod/player', as: 'mod', body: {'uid': 'sam'});
      expect(((sheet['held']! as Map)['name']! as Map)['was'], 'Sam');
      final reports = sheet['reports']! as Map;
      expect(reports['total'], 1);
      expect(reports['open'], 0);
      expect((((reports['latest']! as List).single as Map)['closed']! as Map)['how'], 'resetName');
      expect((sheet['history']! as List).cast<Map<Object?, Object?>>().map((e) => e['kind']), [
        'note',
        'resetName',
        'reopenReports',
        'dismissReports',
      ]);
      final made = await ok('mod/player', as: 'mod', body: {'uid': 'luca'});
      expect((made['reports']! as Map)['made'], 1);
    });
  });

  group('the desk', () {
    test('the log says who it was done to; one player\'s log on its own', () async {
      await ok('wallet', as: 'sam', body: {'carry': 100});
      await act({'kind': 'wallet', 'uid': 'sam', 'delta': 500, 'reason': 'lost a pot to a bug'});
      await act({'kind': 'note', 'uid': 'luca', 'text': 'Friendly'});
      final all = await ok('mod/log', as: 'mod');
      final entries = (all['log']! as List).cast<Map<Object?, Object?>>();
      expect(entries.map((e) => (e['kind'], e['about'], e['aboutName'])).take(2), [
        ('note', 'luca', 'Luca'),
        ('wallet', 'sam', 'Sam'),
      ]);
      expect(entries.first.containsKey('expireAt'), isFalse);
      final one = await ok('mod/log', as: 'mod', body: {'about': 'sam'});
      expect((one['log']! as List).cast<Map<Object?, Object?>>().map((e) => e['kind']), ['wallet']);
    });

    test('search: a party by its code, a player by name or uid', () async {
      final p = await party();
      final byCode = await ok('mod/search', as: 'mod', body: {'q': '${p['code']}'.toLowerCase()});
      expect(((byCode['parties']! as List).single as Map)['id'], p['id']);
      final byName = await ok('mod/search', as: 'mod', body: {'q': 'Sa'});
      expect((byName['players']! as List).cast<Map<Object?, Object?>>().map((x) => x['uid']), ['sam']);
      expect(byName['parties'], isEmpty);
      final byId = await ok('mod/search', as: 'mod', body: {'q': '${p['id']}'});
      expect((byId['parties']! as List), hasLength(1));
    });

    test('a notice with an end clears itself on the first call after it', () async {
      await act({'kind': 'notice', 'message': 'Back at nine', 'paused': true, 'minutes': 60});
      final n = (await store.get('config/notice'))!;
      expect(n['until'], now.millisecondsSinceEpoch + 3600000);
      await ok('wallet', as: 'luca', body: {'carry': 3000});
      final sit = {'buyIn': 1000, 'rules': cashRules};
      expect(
        (await call('cash/kitchen/sit', as: 'luca', body: sit)).$1,
        503,
        reason: 'paused',
      );
      now = now.add(const Duration(minutes: 61));
      await hello('sam', 'Sam');
      expect(await store.get('config/notice'), isNull, reason: 'any call notices');
      await ok('cash/kitchen/sit', as: 'luca', body: sit);
    });

    test('the overview counts who is suspended', () async {
      await act({'kind': 'suspend', 'uid': 'sam', 'hours': 1, 'reason': 'x'});
      final o = await ok('mod/overview', as: 'mod');
      expect(o['suspended'], 1);
      final admin = await ok('mod/admin', as: 'mod');
      expect(((admin['held']! as List).single as Map)['uid'], 'sam');
      expect(admin['log'], isNotEmpty, reason: 'older apps still get the log here');
      now = now.add(const Duration(hours: 2));
      expect((await ok('mod/overview', as: 'mod'))['suspended'], 0);
    });
  });
}
