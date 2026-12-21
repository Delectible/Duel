import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// Who's really in a party, versions, the game the party is playing, a
/// locked phone's grace, fetching a match, one seat at a time.
void main() {
  late MemoryStore store;
  late Referee ref;
  late DateTime now;
  const luca = Player(uid: 'luca', name: 'Luca', version: '1.6.0'),
      sam = Player(uid: 'sam', name: 'Sam', version: '1.6.0'),
      kit = Player(uid: 'kit', name: 'Kit', version: '1.6.0');

  setUp(() {
    store = MemoryStore();
    now = DateTime.utc(2026, 12, 15, 12);
    ref = Referee(store, rng: Random(3), clock: () => now);
  });

  int ms(DateTime t) => t.millisecondsSinceEpoch;

  /// [uid]'s app said hello [ago] (the other side of the app keeps this).
  Future<void> seen(String uid, Duration ago, {bool away = false}) => store.transaction((tx) async {
    tx.set('players/$uid', {'seen': ms(now.subtract(ago)), 'away': away});
  });

  Future<String> party(List<Player> people) async {
    final p = await ref.createParty(people.first);
    for (final x in people.skip(1)) {
      await ref.joinParty(x, p['code']! as String);
    }
    return p['id']! as String;
  }

  test('a code that outlived its party: a clear 404', () async {
    final p = await ref.createParty(luca);
    await ref.leaveParty(luca, p['id']! as String);
    // The code doc expires later than the party in Firestore's own time.
    await store.transaction((tx) async => tx.set('codes/${p['code']}', {'party': p['id']}));
    await expectLater(
      ref.joinParty(sam, p['code']! as String),
      throwsA(
        isA<RefereeError>()
            .having((e) => e.status, 'status', 404)
            .having((e) => e.message, 'm', 'That party has ended'),
      ),
    );
  });

  test('hello: version, name and face only written when they change; 404 once the party ends', () async {
    final id = await party([luca, sam]);
    final before = (await store.get('parties/$id'))!['expireAt'];
    now = now.add(const Duration(minutes: 5));
    await ref.checkParty(sam, id);
    expect((await store.get('parties/$id'))!['expireAt'], before, reason: 'nothing changed: no write');
    final p = await ref.checkParty(const Player(uid: 'sam', name: 'Sammy', version: '1.7.0'), id);
    expect((p['versions']! as Map)['sam'], '1.7.0');
    expect((p['names']! as Map)['sam'], 'Sammy');
    await expectLater(
      ref.checkParty(kit, id),
      throwsA(isA<RefereeError>().having((e) => e.status, 's', 403)),
    );
    await ref.leaveParty(luca, id);
    await ref.leaveParty(sam, id);
    await expectLater(
      ref.checkParty(sam, id),
      throwsA(isA<RefereeError>().having((e) => e.status, 's', 404)),
    );
  });

  test('a game won\'t start while someone seated is behind: it says who must update', () async {
    final id = await party([luca, sam]);
    await ref.checkParty(const Player(uid: 'sam', name: 'Sam', version: '1.7.2'), id);
    await expectLater(
      ref.startMatch(luca, id, 'connect4'),
      throwsA(
        isA<RefereeError>().having(
          (e) => e.message,
          'message',
          startsWith('Luca needs the latest Duel (1.7)'),
        ),
      ),
    );
    await ref.checkParty(const Player(uid: 'luca', name: 'Luca', version: '1.7.0'), id);
    final m = await ref.startMatch(luca, id, 'connect4');
    expect(m['status'], 'live');
  });

  test('members clearly gone sit games out and are listed away; a gone host hands the crown on', () async {
    final id = await party([luca, sam, kit]);
    now = now.add(const Duration(hours: 2));
    await seen('luca', const Duration(minutes: 1));
    await seen('sam', const Duration(minutes: 1));
    // Kit's phone went to the background an hour ago.
    await seen('kit', const Duration(hours: 1), away: true);
    var m = await ref.startMatch(luca, id, 'crazy8');
    expect(m['seats'], unorderedEquals(['luca', 'sam']), reason: 'Kit sits this one out');
    var p = (await store.get('parties/$id'))!;
    expect(p['away'], ['kit']);
    expect(p['playing'], containsPair('game', 'crazy8'));
    expect((p['playing']! as Map)['names'], unorderedEquals(['Luca', 'Sam']));
    m = await ref.endMatch(luca, m['id']! as String);
    expect((await store.get('parties/$id'))!['playing'], isNull, reason: 'over: nothing playing');

    // Now the host's phone dies: Sam's next start makes Sam the host.
    await seen('luca', const Duration(hours: 1), away: true);
    await seen('kit', const Duration(seconds: 5));
    m = await ref.startMatch(sam, id, 'connect4');
    p = (await store.get('parties/$id'))!;
    expect(p['host'], 'sam');
    expect(m['seats'], unorderedEquals(['sam', 'kit']));
  });

  test(
    'nothing known about a phone: it counts as here (and a table it would break keeps everyone)',
    () async {
      final id = await party([luca, sam]);
      var m = await ref.startMatch(luca, id, 'connect4');
      expect(m['seats'], unorderedEquals(['luca', 'sam']));
      await ref.endMatch(luca, m['id']! as String);
      now = now.add(const Duration(hours: 3));
      await seen('sam', const Duration(hours: 2), away: true);
      m = await ref.startMatch(luca, id, 'connect4');
      expect(m['seats'], unorderedEquals(['luca', 'sam']), reason: 'Four in a Row needs two');
    },
  );

  test('a locked phone misses two turns: a bot plays for it until it is back', () async {
    final id = await party([luca, sam]);
    var m = await ref.startMatch(luca, id, 'connect4');
    final mid = m['id']! as String;
    final seats = (m['seats']! as List).cast<String>();
    final slow = m['turn']! as int;
    final fast = seats[1 - slow] == 'luca' ? luca : sam;
    final slowP = seats[slow] == 'luca' ? luca : sam;
    for (var i = 0; i < 2; i++) {
      now = now.add(const Duration(seconds: 46));
      m = await ref.claimTimeout(fast, mid);
      if (m['turn'] == 1 - slow) m = await ref.move(fast, mid, m['version']! as int, {'column': 3 + i});
    }
    expect(m['status'], 'live', reason: 'no forfeit: they were here moments ago');
    expect((m['standIns']! as Map)['$slow'], containsPair('away', isA<int>()));
    expect(m['left'], isEmpty);
    // The bot moves at once for them.
    m = await ref.move(fast, mid, m['version']! as int, {'column': 6});
    expect(m['turn'], 1 - slow, reason: 'the bot answered straight away');
    // The phone is back: its seat again, nothing lost.
    m = await ref.rejoin(slowP, mid);
    expect(m['standIns'], isEmpty);
    final got = await ref.getMatch(slowP, mid);
    expect((got['match']! as Map)['version'], m['version']);
    await expectLater(ref.getMatch(kit, mid), throwsA(isA<RefereeError>()));
  });

  test('joined the party after its game started: may watch it (fetch it), never play it', () async {
    final id = await party([luca, sam]);
    var m = await ref.startMatch(luca, id, 'connect4');
    final mid = m['id']! as String;
    final p = await ref.createParty(const Player(uid: 'zed', name: 'Zed', version: '1.6.0'));
    await ref.joinParty(kit, (await store.get('parties/$id'))!['code']! as String);
    // Kit, in the party but not seated: the match as the players see it,
    // none of anyone's own part.
    final got = await ref.getMatch(kit, mid);
    expect((got['match']! as Map)['id'], mid);
    expect(got['mine'], isNull);
    expect((got['match']! as Map)['seats'], isNot(contains('kit')));
    // Nothing a seated player does.
    final refused = throwsA(isA<RefereeError>().having((e) => e.status, 'status', 403));
    await expectLater(ref.move(kit, mid, m['version']! as int, {'column': 3}), refused);
    await expectLater(ref.claimTimeout(kit, mid), refused);
    await expectLater(ref.forfeit(kit, mid), refused);
    await expectLater(ref.standAside(kit, mid), refused);
    // Not in the party (another party's member): no.
    await expectLater(
      ref.getMatch(const Player(uid: 'zed', name: 'Zed'), mid),
      refused,
      reason: 'zed is in ${p['id']}',
    );
    // Gone from the party: no longer.
    await ref.leaveParty(kit, id);
    await expectLater(ref.getMatch(kit, mid), refused);
    m = (await store.get('matches/$mid'))!;
    expect(m['status'], 'live', reason: 'watching changes nothing');
  });

  test('Not now (busy at a table): a bot keeps the seat and plays at once, until rejoin', () async {
    final id = await party([luca, sam]);
    var m = await ref.startMatch(luca, id, 'connect4');
    final mid = m['id']! as String;
    final seats = (m['seats']! as List).cast<String>();
    final first = m['turn']! as int;
    final busy = seats[first] == 'luca' ? luca : sam;
    m = await ref.standAside(busy, mid);
    expect((m['standIns']! as Map)['$first'], containsPair('away', isA<int>()));
    expect(m['turn'], 1 - first, reason: 'the bot played their turn');
    expect(m['left'], isEmpty, reason: 'still in: the stake rides with the bot');
    final again = await ref.standAside(busy, mid);
    expect(again['version'], m['version'], reason: 'twice is once');
    m = await ref.rejoin(busy, mid);
    expect(m['standIns'], isEmpty);
    expect(m['status'], 'live');
  });

  test('stepping away (a hidden desktop tab, "Are you still here?"): a bot keeps the seat, '
      'though this very device was playing it', () async {
    final id = await party([luca, sam]);
    var m = await ref.startMatch(luca, id, 'connect4');
    final mid = m['id']! as String;
    final seats = (m['seats']! as List).cast<String>();
    final first = m['turn']! as int;
    final idle = seats[first] == 'luca' ? luca : sam;
    // Its hello still says it's at the match (it went idle there).
    await store.transaction((tx) async {
      tx.set('players/${idle.uid}', {
        'devices': {
          'd1': {
            'seen': ms(now),
            'doing': {'kind': 'match', 'id': mid},
          },
        },
      });
    });
    m = await ref.standAside(idle, mid);
    expect(m['standIns'], isEmpty, reason: 'Not now from another device: this one is playing it');
    m = await ref.standAside(idle, mid, idle: true);
    expect((m['standIns']! as Map)['$first'], containsPair('away', isA<int>()));
    expect(m['turn'], 1 - first, reason: 'the bot played their turn');
    m = await ref.rejoin(idle, mid);
    expect(m['standIns'], isEmpty, reason: "I'm here: the seat back");
  });

  test('one seat at a time: a cash seat stops a blackjack seat (and the other way round)', () async {
    await ref.wallet(luca, carry: 100000);
    await ref.cashSit(luca, 'kitchen', 500);
    await expectLater(
      ref.bjSit(luca, 'main'),
      throwsA(isA<RefereeError>().having((e) => e.message, 'message', contains('Kitchen Table'))),
    );
    expect((await ref.bjLobby(luca))['elsewhere'], containsPair('kind', 'cash'));
    await ref.cashLeave(luca, 'kitchen');
    await ref.bjSit(luca, 'main');
    await expectLater(ref.cashSit(luca, 'kitchen', 500), throwsA(isA<RefereeError>()));
  });
}
