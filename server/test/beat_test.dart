import 'dart:convert';
import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// Apps that say how often they check in (`beat`, since 2.0): at a
/// shared table every 20 s, not every 5 or 3, showing up when the table
/// waits on them; a hello every ten minutes, not two. The referee judges
/// each phone by what it said, so a 1.12 app (no `beat`) at the same
/// table keeps the rules it had.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca'), sam = Player(uid: 'sam', name: 'Sam');
  late MemoryStore store;
  late Referee ref;
  late DateTime now;

  setUp(() async {
    store = MemoryStore();
    now = DateTime.utc(2026, 12, 22, 12);
    ref = Referee(store, rng: Random(9), clock: () => now);
    await ref.wallet(luca, carry: 5000);
    await ref.wallet(sam, carry: 5000);
  });

  Map<Object?, Object?>? seatOf(Map<String, Object?> t, String uid) =>
      (t['seats']! as List).whereType<Map<Object?, Object?>>().where((s) => s['id'] == uid).firstOrNull;
  String? turnOf(Map<String, Object?> t) {
    final turn = t['turn'];
    if (turn is! int) return null;
    final seat = (t['seats']! as List)[turn];
    return seat is Map ? seat['id'] as String? : null;
  }

  group('cash', () {
    late Map<String, Object?> t;

    /// Sam (a 1.12 app: every 5 s, no `beat`) keeps the table going,
    /// folding when it's him, until it's Luca's turn or [time] is up.
    /// [luca]: what Luca's phone does each 5 s (given the seconds so far).
    Future<bool> play(Duration time, {Future<void> Function(int secs)? luca}) async {
      final end = now.add(time);
      for (var secs = 0; now.isBefore(end); secs += 5) {
        if (turnOf(t) == 'luca') return true;
        if (turnOf(t) == 'sam') {
          t = await ref.cashMove(sam, 'kitchen', t['version']! as int, {'kind': 'fold'});
          continue;
        }
        now = now.add(const Duration(seconds: 5));
        await luca?.call(secs + 5);
        t = await ref.cashTick(sam, 'kitchen', here: true);
      }
      return turnOf(t) == 'luca';
    }

    setUp(() async {
      await ref.cashSit(luca, 'kitchen', 1000, checksIn: true);
      t = await ref.cashSit(sam, 'kitchen', 1000, checksIn: true);
      now = now.add(const Duration(seconds: 1));
    });

    test('a tick says the referee understands `beat`; the saved table does not', () async {
      expect((await ref.cashTick(luca, 'kitchen', here: true, beat: 20))['beats'], 1);
      expect((await store.get('cash/kitchen'))!.containsKey('beats'), isFalse);
    });

    test(
      'checking in every 20 s: never sat out between turns; one that says nothing is, after 20 s',
      () async {
        await ref.cashTick(luca, 'kitchen', here: true, beat: 20, device: 'phone');
        // Luca folds his turns; between them his phone says nothing for up
        // to 20 s at a time.
        for (var i = 0; i < 6; i++) {
          final mine = await play(
            const Duration(seconds: 60),
            luca: (secs) async {
              if (secs % 20 == 0) await ref.cashTick(luca, 'kitchen', here: true, beat: 20, device: 'phone');
            },
          );
          expect(seatOf(t, 'luca')?['away'], isNot(true), reason: 'round $i');
          if (mine) t = await ref.cashMove(luca, 'kitchen', t['version']! as int, {'kind': 'fold'});
        }
        expect(seatOf(t, 'luca')?['away'], isNot(true));
        expect(seatOf(t, 'luca')?['out'], isNull);
      },
    );

    test(
      'its turn, and no word since it began: played and sat out after 15 s, not the whole clock',
      () async {
        await ref.cashTick(luca, 'kitchen', here: true, beat: 20, device: 'phone');
        now = now.add(const Duration(seconds: 1));
        t = await ref.cashTick(sam, 'kitchen', here: true);
        if (turnOf(t) == 'luca') {
          t = await ref.cashMove(luca, 'kitchen', t['version']! as int, {'kind': 'fold'});
        }
        expect(await play(const Duration(minutes: 5)), isTrue);
        final deadline = t['deadline']! as int;
        now = now.add(const Duration(seconds: 10));
        t = await ref.cashTick(sam, 'kitchen', here: true);
        expect(turnOf(t), 'luca', reason: 'ten seconds in: still waited for');
        now = now.add(const Duration(seconds: 6));
        t = await ref.cashTick(sam, 'kitchen', here: true);
        expect(now.millisecondsSinceEpoch, lessThan(deadline));
        expect(turnOf(t), isNot('luca'));
        expect(seatOf(t, 'luca')?['away'], isTrue);
        // Back: the next check-in.
        t = await ref.cashTick(luca, 'kitchen', here: true, beat: 20, device: 'phone');
        expect(seatOf(t, 'luca')?['away'], isNot(true));
      },
    );

    test('its turn, and it shows up: the whole clock is theirs', () async {
      await ref.cashTick(luca, 'kitchen', here: true, beat: 20, device: 'phone');
      expect(await play(const Duration(minutes: 5)), isTrue);
      final deadline = t['deadline']! as int;
      now = now.add(const Duration(seconds: 5));
      await ref.cashTick(luca, 'kitchen', here: true, beat: 20, device: 'phone');
      now = now.add(const Duration(seconds: 20));
      t = await ref.cashTick(sam, 'kitchen', here: true);
      expect(now.millisecondsSinceEpoch, lessThan(deadline));
      expect(turnOf(t), 'luca');
      expect(seatOf(t, 'luca')?['away'], isNot(true));
    });

    test('a 1.12 app at the same table keeps its rules: quiet for 20 s is gone', () async {
      // (Here Luca's is the old app, and Sam's the new one.)
      await ref.cashTick(luca, 'kitchen', here: true);
      for (var i = 0; i < 5; i++) {
        now = now.add(const Duration(seconds: 5));
        t = await ref.cashTick(sam, 'kitchen', here: true, beat: 20);
        if (turnOf(t) == 'sam') {
          t = await ref.cashMove(sam, 'kitchen', t['version']! as int, {'kind': 'fold'});
        }
      }
      expect(turnOf(t), isNot('luca'), reason: 'gone: no waiting');
      expect(seatOf(t, 'luca')?['away'], isTrue);
    });

    test('back to checking in without a `beat` (a deaf listener): the old rules again', () async {
      await ref.cashTick(luca, 'kitchen', here: true, beat: 20, device: 'phone');
      expect((await store.get('here/cash.kitchen'))!['luca+'], isNotNull);
      now = now.add(const Duration(seconds: 5));
      await ref.cashTick(luca, 'kitchen', here: true, device: 'phone');
      final here = (await store.get('here/cash.kitchen'))!;
      expect(here.keys.where((k) => k.endsWith('+')), isEmpty);
    });

    test('one player, an old app and a new one at the table: no rewriting at every check-in', () async {
      await ref.cashTick(luca, 'kitchen', here: true, beat: 20, device: 'laptop');
      await ref.cashTick(luca, 'kitchen', here: true, device: 'phone');
      Future<String> saved() async => jsonEncode(await store.get('here/cash.kitchen'));
      final states = {await saved()};
      for (var i = 1; i <= 8; i++) {
        now = now.add(const Duration(seconds: 5));
        await ref.cashTick(luca, 'kitchen', here: true, device: 'phone');
        if (i % 4 == 0) await ref.cashTick(luca, 'kitchen', here: true, beat: 20, device: 'laptop');
        states.add(await saved());
      }
      // 40 s, 10 check-ins: saved once more at most (showing up for a turn).
      expect(states.length, lessThanOrEqualTo(2));
      expect((await store.get('here/cash.kitchen'))!['luca+'], isNotNull);
      // The laptop closes; the phone's next check-ins are judged the old way.
      await ref.cashTick(luca, 'kitchen', away: true, device: 'laptop');
      now = now.add(const Duration(seconds: 5));
      await ref.cashTick(luca, 'kitchen', here: true, device: 'phone');
      expect((await store.get('here/cash.kitchen'))!.keys.where((k) => k.endsWith('+')), isEmpty);
    });
  });

  group('blackjack', () {
    test(
      'your hand, and no word since it began: stood and sat out after 15 s; showing up keeps the clock',
      () async {
        Future<Map<String, Object?>> toLucasHand() async {
          var t = await ref.bjTick(sam, 'corner', here: true);
          for (var i = 0; i < 200; i++) {
            if (t['phase'] == 'betting') {
              final wants = (t['wants'] as Map?) ?? const {};
              final seats = t['seats']! as List;
              for (final p in [luca, sam]) {
                final s = seats.indexWhere((x) => (x as Map?)?['id'] == p.uid);
                if (!wants.containsKey('$s')) t = await ref.bjBet(p, 'corner', 10);
              }
            }
            if (t['phase'] == 'playing' && turnOf(t) == 'luca') return t;
            if (t['phase'] == 'playing' && turnOf(t) == 'sam') {
              t = await ref.bjMove(sam, 'corner', t['version']! as int, 'stand');
              continue;
            }
            if (t['phase'] == 'insurance') {
              t = await ref.bjInsure(luca, 'corner', false);
              t = await ref.bjInsure(sam, 'corner', false);
              continue;
            }
            now = now.add(const Duration(seconds: 3));
            await ref.bjTick(luca, 'corner', here: true, beat: 20, device: 'phone');
            t = await ref.bjTick(sam, 'corner', here: true);
          }
          fail("Luca's hand never came");
        }

        await ref.bjSit(luca, 'corner', checksIn: true);
        await ref.bjSit(sam, 'corner', checksIn: true);
        await ref.bjTick(luca, 'corner', here: true, beat: 20, device: 'phone');
        now = now.add(const Duration(seconds: 1));
        var t = await toLucasHand();
        final deadline = t['deadline']! as int;
        now = now.add(const Duration(seconds: 16));
        t = await ref.bjTick(sam, 'corner', here: true);
        expect(now.millisecondsSinceEpoch, lessThan(deadline));
        expect(t['phase'] == 'playing' && turnOf(t) == 'luca', isFalse);
        expect(seatOf(t, 'luca')?['away'], isTrue);
        // Back, and this time the phone shows up 5 s into the hand.
        await ref.bjTick(luca, 'corner', here: true, beat: 20, device: 'phone');
        t = await toLucasHand();
        now = now.add(const Duration(seconds: 5));
        await ref.bjTick(luca, 'corner', here: true, beat: 20, device: 'phone');
        now = now.add(const Duration(seconds: 15));
        t = await ref.bjTick(sam, 'corner', here: true);
        expect(turnOf(t), 'luca');
        expect(seatOf(t, 'luca')?['away'], isNot(true));
      },
    );
  });

  group('hello', () {
    Future<bool> online() async {
      final friends = (await ref.friendsOf(sam))['friends']! as List;
      return (friends.single as Map)['online'] == true;
    }

    setUp(() async {
      await ref.hello(sam, {'installId': 'sams', 'name': 'Sam'});
      final code = (await ref.hello(luca, {'installId': 'phone', 'name': 'Luca'}))['friendCode']! as String;
      await ref.addFriend(sam, code: code);
      final invites = (await ref.friendsOf(luca))['invites'];
      if (invites is List && invites.isNotEmpty) {
        await ref.addFriend(luca, uid: 'sam');
      }
    });

    test('the answer says the referee understands `beat`', () async {
      expect((await ref.hello(luca, {'installId': 'phone', 'name': 'Luca'}))['beats'], 1);
    });

    test('every ten minutes, and said so: online in between, gone 12 minutes after the last', () async {
      await ref.hello(luca, {'installId': 'phone', 'name': 'Luca', 'beat': 600});
      now = now.add(const Duration(minutes: 9, seconds: 50));
      expect(await online(), isTrue);
      await ref.hello(luca, {'installId': 'phone', 'name': 'Luca', 'beat': 600});
      now = now.add(const Duration(minutes: 11));
      expect(await online(), isTrue);
      now = now.add(const Duration(minutes: 2));
      expect(await online(), isFalse);
    });

    test('away is heard at once, whatever the beat', () async {
      await ref.hello(luca, {'installId': 'phone', 'name': 'Luca', 'beat': 600});
      await ref.hello(luca, {'installId': 'phone', 'name': 'Luca', 'beat': 600, 'away': true});
      expect(await online(), isFalse);
    });

    test('a 1.12 app (every two minutes, no `beat`): gone four minutes after the last, as before', () async {
      now = now.add(const Duration(minutes: 3));
      expect(await online(), isTrue);
      now = now.add(const Duration(minutes: 2));
      expect(await online(), isFalse);
      // One that said a beat and then updates back to none: the same.
      await ref.hello(luca, {'installId': 'phone', 'name': 'Luca', 'beat': 600});
      await ref.hello(luca, {'installId': 'phone', 'name': 'Luca'});
      now = now.add(const Duration(minutes: 5));
      expect(await online(), isFalse);
    });

    test('an hour of an open app doing nothing: 6 writes, not 30', () async {
      Future<int> writes(Duration every, Map<String, Object?> body) async {
        var n = 0;
        for (var at = Duration.zero; at < const Duration(hours: 1); at += every) {
          now = now.add(every);
          final before = jsonEncode(await store.get('players/luca'));
          await ref.hello(luca, body);
          if (jsonEncode(await store.get('players/luca')) != before) n++;
        }
        return n;
      }

      expect(await writes(const Duration(minutes: 2), {'installId': 'phone', 'name': 'Luca'}), 30);
      await ref.hello(luca, {'installId': 'phone', 'name': 'Luca', 'beat': 600});
      expect(
        await writes(const Duration(minutes: 10), {'installId': 'phone', 'name': 'Luca', 'beat': 600}),
        6,
      );
    });
  });
}
