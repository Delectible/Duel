import 'dart:math';

import 'package:duel_engine/bank/bank_table.dart';
import 'package:duel_engine/scoreboard/scoreboard.dart';
import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// The party's open helper (one at a time, the host's), Bank!'s helper
/// played by the referee's rules, and entries that belong to people:
/// everyone gets one, typed ones can be claimed, never twice.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca', screen: 'desktop');
  const sam = Player(uid: 'sam', name: 'Sam', screen: 'phone');
  const kim = Player(uid: 'kim', name: 'Kim', screen: 'tablet');

  late Referee ref;
  late String id;

  Future<void> party() async {
    ref = Referee(MemoryStore(), rng: Random(1));
    final p = await ref.createParty(luca);
    id = p['id']! as String;
    await ref.joinParty(sam, p['code']! as String);
  }

  Future<Map<Object?, Object?>?> helper() async => (await ref.store.get('parties/$id'))!['helper'] as Map?;

  test('the host opens, moves and closes the party\'s helper; members ask', () async {
    await party();
    final p = (await ref.store.get('parties/$id'))!;
    expect(p['screens'], {'luca': 'desktop', 'sam': 'phone'});

    // Only the host opens one.
    await expectLater(ref.partyHelper(sam, id, {'kind': 'bank'}), throwsA(isA<RefereeError>()));
    await expectLater(ref.partyHelper(kim, id, {'kind': 'bank'}), throwsA(isA<RefereeError>()));
    // Sam asks for it.
    await ref.partyHelper(sam, id, {'ask': 'chips'});
    expect(((await ref.store.get('parties/$id'))!['helperAsk']! as Map)['kind'], 'chips');

    await ref.partyHelper(luca, id, {'kind': 'bank', 'panel': 'setup'});
    final h = (await helper())!;
    expect(h['kind'], 'bank');
    expect(h['panel'], 'setup');
    expect(h['by'], 'luca');
    expect((await ref.store.get('parties/$id'))!['helperAsk'], isNull);

    // Another panel: the same session.
    await ref.partyHelper(luca, id, {'kind': 'bank', 'panel': 'game'});
    expect((await helper())!['id'], h['id']);
    expect((await helper())!['panel'], 'game');
    // Another helper: a new one.
    await ref.partyHelper(luca, id, {'kind': 'chips'});
    final chips = (await helper())!;
    expect(chips['id'], isNot(h['id']));

    // Closing an old session does nothing; closing this one ends it.
    await ref.partyHelper(luca, id, {'kind': null, 'id': h['id']});
    expect((await helper())!['kind'], 'chips');
    await ref.partyHelper(luca, id, {'kind': null, 'id': chips['id']});
    expect(await helper(), isNull);
    final ended = (await ref.store.get('parties/$id'))!['helperEnded']! as Map;
    expect(ended['kind'], 'chips');
    expect(ended['by'], 'Luca');
    expect(ended['why'], 'closed');

    // "Not now" to an ask.
    await ref.partyHelper(sam, id, {'ask': 'dice'});
    await ref.partyHelper(luca, id, {'kind': null});
    expect((await ref.store.get('parties/$id'))!['helperAsk'], isNull);

    // Not a helper.
    await expectLater(ref.partyHelper(luca, id, {'kind': 'Big Cannon'}), throwsA(isA<RefereeError>()));
  });

  test('a game for the party closes the helper; none opens during a game', () async {
    await party();
    await ref.partyHelper(luca, id, {'kind': 'scorer'});
    await ref.startMatch(luca, id, 'connect4');
    expect(await helper(), isNull);
    expect(((await ref.store.get('parties/$id'))!['helperEnded']! as Map)['why'], 'game');
    await expectLater(ref.partyHelper(luca, id, {'kind': 'scorer'}), throwsA(isA<RefereeError>()));
  });

  test('a rematch everyone voted for closes the helper opened after the game', () async {
    await party();
    var m = await ref.startMatch(luca, id, 'connect4');
    final mid = m['id']! as String;
    Player turn(Map<String, Object?> m) => (m['seats']! as List)[m['turn']! as int] == luca.uid ? luca : sam;
    for (final col in [0, 1, 0, 1, 0, 1, 0]) {
      m = await ref.move(turn(m), mid, m['version']! as int, {'column': col});
    }
    expect((m['result']! as Map)['reason'], 'won');
    // Between games the host opens the scoreboard; then both vote.
    await ref.partyHelper(luca, id, {'kind': 'scorer'});
    await ref.rematch(sam, mid);
    expect(await helper(), isNotNull);
    m = await ref.rematch(luca, mid);
    expect(m['next'], isNotNull);
    expect(await helper(), isNull);
    expect(((await ref.store.get('parties/$id'))!['helperEnded']! as Map)['why'], 'game');
  });

  test('the host leaving the party closes the helper', () async {
    await party();
    await ref.partyHelper(luca, id, {'kind': 'dice'});
    await ref.leaveParty(luca, id);
    final p = (await ref.store.get('parties/$id'))!;
    expect(p['helper'], isNull);
    expect((p['helperEnded']! as Map)['why'], 'left');
    // Said with their name.
    expect((p['helperEnded']! as Map)['by'], 'Luca');
    expect(p['host'], 'sam');
    expect((p['screens']! as Map).containsKey('luca'), isFalse);
  });

  group('Bank!\'s helper', () {
    Future<Map<String, Object?>> bank(Player who, Map<String, Object?> op) async {
      final d = await ref.toolTable(who, id, {'tool': 'bank', 'op': op});
      return ((d['bank']! as Map)['table']! as Map).cast<String, Object?>();
    }

    test('the host rolls; members bank their own, in time; entries are people', () async {
      await party();
      // Kim isn't in the party: her uid can't be given an entry.
      var t = await bank(luca, {
        'op': 'new',
        'names': ['Luca', 'Sam', 'Kim', 'Ana'],
        'uids': ['luca', 'sam', 'kim', null],
        'rounds': 10,
        'session': 's1',
      });
      expect(t['uids'], ['luca', 'sam', null, null]);
      // Only the host rolls.
      await expectLater(bank(sam, {'op': 'roll', 'a': 3, 'b': 4}), throwsA(isA<RefereeError>()));
      for (final (a, b) in [(2, 3), (4, 4), (6, 5)]) {
        t = await bank(luca, {'op': 'roll', 'a': a, 'b': b});
      }
      // Sam banks for himself (as of roll 3), not for Ana or Luca.
      await expectLater(bank(sam, {'op': 'bank', 'p': 3}), throwsA(isA<RefereeError>()));
      await expectLater(bank(sam, {'op': 'bank', 'p': 0}), throwsA(isA<RefereeError>()));
      t = await bank(sam, {'op': 'bank', 'p': 1, 'round': 1, 'at': 3, 'id': 'sam-1'});
      // Sent again (a lost answer): counts once.
      t = await bank(sam, {'op': 'bank', 'p': 1, 'round': 1, 'at': 3, 'id': 'sam-1'});
      var g = BankTable.fromJson(t).play();
      expect(g.scores[1], 5 + 8 + 11);
      expect(g.banked[1], isTrue);
      // Luca rolls again; a bank called before it is too late.
      t = await bank(luca, {'op': 'roll', 'a': 1, 'b': 2});
      await expectLater(
        bank(luca, {'op': 'bank', 'p': 0, 'round': 1, 'at': 3}),
        throwsA(isA<RefereeError>().having((e) => e.message, 'message', contains('Too late'))),
      );
      // Kim joins and claims Ana's entry; nobody claims twice.
      await ref.joinParty(kim, (await ref.store.get('parties/$id'))!['code']! as String);
      t = await bank(kim, {'op': 'adopt', 'p': 3});
      expect((t['uids']! as List)[3], 'kim');
      await expectLater(bank(kim, {'op': 'adopt', 'p': 2}), throwsA(isA<RefereeError>()));
      await expectLater(bank(sam, {'op': 'adopt', 'p': 2}), throwsA(isA<RefereeError>()));
      t = await bank(kim, {'op': 'bank', 'p': 3, 'round': 1, 'at': 4});
      g = BankTable.fromJson(t).play();
      expect(g.scores[3], 5 + 8 + 11 + 3);
      // Too late to leave once it's rolling; the host can undo.
      await expectLater(bank(kim, {'op': 'leave', 'p': 3}), throwsA(isA<RefereeError>()));
      t = await bank(luca, {'op': 'undo'});
      expect(BankTable.fromJson(t).play().banked[3], isFalse);
    });

    test('before the first roll a member can sit it out', () async {
      await party();
      await bank(luca, {
        'op': 'new',
        'names': ['Luca', 'Sam'],
        'uids': ['luca', 'sam'],
      });
      await expectLater(bank(sam, {'op': 'leave', 'p': 0}), throwsA(isA<RefereeError>()));
      final t = await bank(sam, {'op': 'leave', 'p': 1});
      expect(t['names'], ['Luca']);
      expect(t['uids'], ['luca']);
    });
  });

  test('the party\'s scoreboard: own scores, everyone seated, claims, dice and timer', () async {
    await party();
    // A new board keeps everyone's own score; typed Sam becomes Sam's.
    var d = await ref.board(luca, id, {
      'op': 'new',
      'players': [
        {'name': 'Sam'},
        {'name': 'Ana'},
        {'name': 'Kim', 'uid': 'kim'},
      ],
    });
    d = await ref.board(luca, id, {'op': 'seat'});
    var b = ScoreBoard.fromJson(d['board']! as Map);
    expect(b.selfScores, isTrue);
    expect([for (final p in b.players) p.name], ['Sam', 'Ana', 'Kim', 'Luca']);
    expect([for (final p in b.players) p.uid], ['sam', null, null, 'luca']);
    expect(d['now'], isA<int>());
    // Sam scores his own, not Ana's.
    await ref.board(sam, id, {'op': 'score', 'id': b.players[0].id, 'delta': 5});
    await expectLater(
      ref.board(sam, id, {'op': 'score', 'id': b.players[1].id, 'delta': 5}),
      throwsA(isA<RefereeError>()),
    );
    // Kim joins and claims Ana; then scores her.
    await ref.joinParty(kim, (await ref.store.get('parties/$id'))!['code']! as String);
    d = await ref.board(kim, id, {'op': 'adopt', 'id': b.players[1].id});
    await expectLater(
      ref.board(kim, id, {'op': 'adopt', 'id': b.players[2].id}),
      throwsA(isA<RefereeError>()),
    );
    await expectLater(
      ref.board(kim, id, {'op': 'add', 'name': 'Kim', 'self': true}),
      throwsA(isA<RefereeError>()),
    );
    d = await ref.board(kim, id, {'op': 'score', 'id': b.players[1].id, 'delta': 7});
    b = ScoreBoard.fromJson(d['board']! as Map);
    expect(b.score(b.players[1].id), 7);
    // Anyone rolls; everyone sees it.
    d = await ref.board(sam, id, {
      'op': 'roll',
      'dice': [3, 5],
      'sides': 6,
    });
    b = ScoreBoard.fromJson(d['board']! as Map);
    expect(b.roll!['dice'], [3, 5]);
    expect(b.roll!['by'], 'sam');
    // The timer runs on the referee's clock.
    d = await ref.board(sam, id, {'op': 'timer', 'from': 60, 'run': true});
    b = ScoreBoard.fromJson(d['board']! as Map);
    expect(b.timer!['running'], isTrue);
    expect(b.timer!['from'], 60);
    // Only the host keeps score now.
    await ref.board(luca, id, {'op': 'settings', 'selfScores': false});
    await expectLater(
      ref.board(sam, id, {'op': 'score', 'id': b.players[0].id, 'delta': 1}),
      throwsA(isA<RefereeError>()),
    );
  });

  test('chips: a typed seat is theirs when they join; a fresh one can claim another', () async {
    await party();
    await ref.chipTable(luca, id, {
      'op': 'setup',
      'start': 100,
      'extra': ['Kim', 'Bo'],
    });
    final code = (await ref.store.get('parties/$id'))!['code']! as String;
    await ref.joinParty(kim, code);
    var t = await ref.chipTable(kim, id, {});
    var seats = ((t['table']! as Map)['seats']! as List).cast<Map<Object?, Object?>>();
    expect(seats.length, 4);
    expect(seats.where((s) => s['uid'] == 'kim').single['name'], 'Kim');
    // Sam claims Bo's seat: his own (untouched) goes.
    final bo = seats.firstWhere((s) => s['name'] == 'Bo')['id'];
    t = await ref.chipTable(sam, id, {'op': 'adopt', 'p': bo});
    seats = ((t['table']! as Map)['seats']! as List).cast<Map<Object?, Object?>>();
    expect(seats.length, 3);
    expect(seats.firstWhere((s) => s['id'] == bo)['uid'], 'sam');
    // Sam's name follows his own again on the next read.
    t = await ref.chipTable(sam, id, {});
    seats = ((t['table']! as Map)['seats']! as List).cast<Map<Object?, Object?>>();
    expect(seats.firstWhere((s) => s['id'] == bo)['name'], 'Sam');
  });
}
