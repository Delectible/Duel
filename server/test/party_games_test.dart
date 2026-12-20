import 'dart:math';

import 'package:duel_engine/bs/bs.dart';
import 'package:duel_engine/bs/bs_bot.dart';
import 'package:duel_engine/bs/bs_phone.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/sunk/sunk.dart';
import 'package:duel_engine/sunk/sunk_bot.dart';
import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// Goofspiel and Bank! online: bids in any order, hidden until all are in;
/// banking between rolls, bots' rolls waited out, late banks refused.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca', version: '1.10.0'),
      sam = Player(uid: 'sam', name: 'Sam', version: '1.10.0');
  const bot = {'name': 'Pip', 'look': 'cap', 'difficulty': 'hard'};

  var now = DateTime(2026);
  Future<(Referee, String)> party({List<Map<String, Object?>> bots = const []}) async {
    now = DateTime(2026);
    final ref = Referee(MemoryStore(), rng: Random(3), clock: () => now);
    final p = await ref.createParty(luca);
    for (final p in [luca, sam]) {
      await ref.wallet(p, carry: 10000);
    }
    await ref.joinParty(sam, p['code']! as String);
    if (bots.isNotEmpty) await ref.setBots(luca, p['id']! as String, bots);
    return (ref, p['id']! as String);
  }

  Player who(Map<String, Object?> m, int seat) => (m['seats']! as List)[seat] == 'luca' ? luca : sam;

  test('goofspiel: bids hidden until all are in, any order, a stale version is fine', () async {
    final (ref, id) = await party(bots: [bot]);
    var m = await ref.startMatch(luca, id, 'gops');
    final mid = m['id']! as String;
    final seats = (m['seats']! as List).cast<String>();
    final lucaSeat = seats.indexOf('luca'), samSeat = seats.indexOf('sam');
    // The bot has bid already; nobody can see what.
    var state = m['state']! as Map;
    expect((state['ready']! as List).length, 1);
    expect(state['bids'], isEmpty);
    expect(state.containsKey('seed'), isFalse);
    final v = m['version']! as int;
    // Sam bids out of turn on an old version; then Luca on the same one.
    final hand = (await ref.store.get('matches/$mid/hands/sam'));
    expect(hand?['bid'], isNull);
    m = await ref.move(sam, mid, v, {'bid': 13});
    expect((await ref.store.get('matches/$mid/hands/sam'))!['bid'], 13);
    await expectLater(ref.move(sam, mid, v, {'bid': 12}), throwsA(isA<RefereeError>()));
    m = await ref.move(luca, mid, v, {'bid': 1});
    state = m['state']! as Map;
    expect((state['bids']! as List).length, 3);
    expect((state['prizes']! as List).length, 2);
    // Played out.
    final rng = Random(4);
    for (var i = 0; i < 100 && m['status'] == 'live'; i++) {
      final secret = (await ref.store.get('secrets/$mid'))!['state']! as Map<String, Object?>;
      for (final s in [lucaSeat, samSeat]) {
        if (m['status'] != 'live') break;
        final ready = ((m['state']! as Map)['ready']! as List);
        if (ready.contains(s)) continue;
        m = await ref.move(who(m, s), mid, 0, onlineGames['gops']!.autoMove(secret, s, rng));
      }
    }
    expect(m['status'], 'over');
  });

  test('bank: people bank between rolls; bots roll once their wait is up', () async {
    final (ref, id) = await party(bots: [bot]);
    var m = await ref.startMatch(luca, id, 'bank', options: const {'rounds': 3});
    final mid = m['id']! as String;
    expect((m['state']! as Map).containsKey('seed'), isFalse);
    var banks = 0, late = 0;
    final tried = <int>{};
    for (var i = 0; i < 2000 && m['status'] == 'live'; i++) {
      final turn = m['turn']! as int;
      final state = m['state']! as Map;
      final moves = state['moves']! as List;
      if ((m['bots']! as List)[turn] != null) {
        // Not yet: the others have their moment.
        await expectLater(ref.claimTimeout(luca, mid), throwsA(isA<RefereeError>()));
        now = DateTime.fromMillisecondsSinceEpoch(m['deadline']! as int).add(const Duration(milliseconds: 1));
        m = await ref.claimTimeout(luca, mid);
        continue;
      }
      // Someone not rolling banks now and then (on an old version: fine).
      final people = [
        for (final (s, b) in (m['bots']! as List).indexed)
          if (b == null && s != turn) s,
      ];
      final other = people.first;
      final rolls = moves.where((x) => (x as Map)['k'] == 'roll').length;
      if (rolls % 4 == 3 && tried.add(rolls)) {
        try {
          final g = BankOnline.replay(
            (await ref.store.get('secrets/$mid'))!['state']! as Map<String, Object?>,
          );
          m = await ref.move(who(m, other), mid, 0, {'k': 'bank', 'at': g.rolls, 'round': g.round});
          banks++;
        } on RefereeError {
          late++;
        }
        continue;
      }
      m = await ref.move(who(m, turn), mid, m['version']! as int, {'k': 'roll'});
    }
    expect(m['status'], 'over');
    expect(banks, greaterThan(0));
    expect(late + banks, greaterThan(0));
  });

  test('bank: a bank made on an earlier roll is refused', () async {
    final (ref, id) = await party();
    var m = await ref.startMatch(luca, id, 'bank', options: const {'rounds': 1});
    final mid = m['id']! as String;
    final turn = m['turn']! as int;
    m = await ref.move(who(m, turn), mid, m['version']! as int, {'k': 'roll'});
    await expectLater(
      () => ref.move(who(m, 1 - turn), mid, 0, {'k': 'bank', 'at': 0, 'round': 1}),
      throwsA(isA<RefereeError>()),
    );
    m = await ref.move(who(m, 1 - turn), mid, 0, {'k': 'bank', 'at': 1, 'round': 1});
    expect(((m['state']! as Map)['moves']! as List).last, {'p': 1 - turn, 'k': 'bank'});
  });

  test('liars: cups stay hidden until called; plays to the end with bots', () async {
    final (ref, id) = await party(bots: [bot]);
    var m = await ref.startMatch(luca, id, 'liars', options: const {'dice': 3});
    final mid = m['id']! as String;
    var state = m['state']! as Map;
    expect(state.containsKey('seed'), isFalse);
    expect(state['cups'], isEmpty);
    final mine = await ref.store.get('matches/$mid/hands/luca');
    expect((mine!['dice']! as List).length, 3);
    final rng = Random(2);
    for (var i = 0; i < 500 && m['status'] == 'live'; i++) {
      final turn = m['turn']! as int;
      final secret = (await ref.store.get('secrets/$mid'))!['state']! as Map<String, Object?>;
      m = await ref.move(
        who(m, turn),
        mid,
        m['version']! as int,
        onlineGames['liars']!.autoMove(secret, turn, rng),
      );
    }
    expect(m['status'], 'over');
    state = m['state']! as Map;
    expect((state['cups']! as List), isNotEmpty);
  });

  test('sunk: the sea stays secret; plays to the end with bots', () async {
    final (ref, id) = await party(bots: [bot]);
    var m = await ref.startMatch(luca, id, 'sunk', options: const {'rounds': 3});
    final mid = m['id']! as String;
    final state = m['state']! as Map;
    expect(state.containsKey('seed'), isFalse);
    expect(state['rules'], sunkRules);
    // The drift's face up before anyone moves (a bot may have dived already).
    expect((state['taken']! as List).length, (state['moves']! as List).isEmpty ? 1 : greaterThan(1));
    final rng = Random(3);
    for (var i = 0; i < 2000 && m['status'] == 'live'; i++) {
      final turn = m['turn']! as int;
      final secret = (await ref.store.get('secrets/$mid'))!['state']! as Map<String, Object?>;
      final move = SunkBot(
        me: turn,
        difficulty: Difficulty.normal,
        style: SunkStyle.steady,
        rng: rng,
      ).decide(SunkOnline.replay(secret)).toJson();
      m = await ref.move(who(m, turn), mid, m['version']! as int, move);
    }
    expect(m['status'], 'over');
    // A phone replaying from the turned-up cards alone reaches the same table.
    final pub = m['state']! as Map;
    final taken = [for (final c in pub['taken']! as List) c == null ? null : SunkCard.parse(c as String)];
    var i = 0;
    final phone = SunkGame(players: pub['n']! as int, sea: const [], rounds: 3, first: pub['first']! as int)
      ..source = (() => taken[i++])
      ..begin();
    for (final mv in (pub['moves']! as List).cast<Map<Object?, Object?>>()) {
      sunkPlay(phone, SunkChoice.fromJson(mv));
    }
    final server = SunkOnline.replay(
      (await ref.store.get('secrets/$mid'))!['state']! as Map<String, Object?>,
    );
    expect(phone.scores, server.scores);
    expect(phone.left, server.left);
    expect(phone.isOver, isTrue);
    expect(i, taken.length);
  });

  test('sunk: a game from the first rules ends as a draw; bad moves are refused', () {
    const game = SunkOnline();
    final old = {'seed': 5, 'n': 2, 'first': 0, 'target': 120, 'moves': <Object?>[]};
    expect(game.turn(old), isNull);
    expect(game.result(old)!.draw, isTrue);
    expect(() => game.play(old, 0, const {'kind': 'draw'}), throwsA(isA<MoveError>()));
    final fresh = game.start(2, Random(1), first: 0, humans: const {0, 1}, options: const {'rounds': 2});
    expect(() => game.play(fresh, 0, const {'kind': 'draw'}), throwsA(isA<MoveError>()));
    expect(() => game.play(fresh, 1, const {'kind': 'dive'}), throwsA(isA<MoveError>()));
    expect(() => game.play(fresh, 0, const {'kind': 'pick', 'drift': true}), throwsA(isA<MoveError>()));
    final after = game.play(fresh, 0, const {'kind': 'dive'});
    expect((after['moves']! as List), hasLength(1));
  });

  test('bs: hands stay secret; answers in any order; a phone replays the same table', () async {
    final (ref, id) = await party(bots: [bot]);
    var m = await ref.startMatch(luca, id, 'bs');
    final mid = m['id']! as String;
    var pub = m['state']! as Map;
    expect(pub.containsKey('seed'), isFalse);
    final seats = (m['seats']! as List).cast<String>();
    final lucaSeat = seats.indexOf('luca');
    final rng = Random(5);
    var calls = 0;
    for (var i = 0; i < 3000 && m['status'] == 'live'; i++) {
      final secret = (await ref.store.get('secrets/$mid'))!['state']! as Map<String, Object?>;
      final g = BsOnline.replay(secret);
      // Nobody can see cards in the log.
      for (final e in ((m['state']! as Map)['moves']! as List).cast<Map<Object?, Object?>>()) {
        expect(e.containsKey('cards'), isFalse);
      }
      if (g.phase == BsPhase.play) {
        final p = g.turn;
        final cards = BsBot(me: p, difficulty: Difficulty.normal, rng: rng).play(g);
        m = await ref.move(who(m, p), mid, m['version']! as int, {
          'kind': 'play',
          'cards': [for (final c in cards) '$c'],
        });
      } else {
        // People answer on any version, in any order.
        final p = g.waitingOn.last;
        final yes = BsBot(me: p, difficulty: Difficulty.normal, style: BsStyle.sheriff, rng: rng).call(g);
        if (yes) calls++;
        final more = g.waitingOn.length > 1;
        m = await ref.move(who(m, p), mid, 0, {'kind': yes ? 'call' : 'pass'});
        if (more) {
          // Once is enough.
          await expectLater(ref.move(who(m, p), mid, 0, {'kind': 'pass'}), throwsA(isA<RefereeError>()));
        }
      }
    }
    expect(m['status'], 'over');
    expect(calls, greaterThan(0));
    pub = m['state']! as Map;
    expect(pub['stats'], isNotNull);
    // Luca's phone, from the public log and Luca's own cards.
    final mine = (await ref.store.get('matches/$mid/hands/luca'))!;
    List<PlayingCard> cards(Object? l) => [for (final c in l! as List) PlayingCard.parse('$c')];
    final played = [for (final l in mine['played']! as List) cards(l)];
    final got = [for (final l in mine['got']! as List) cards(l)];
    final phone = BsPhone.start(
      players: pub['n']! as int,
      first: pub['first']! as int,
      me: lucaSeat,
      dealt: cards(mine['dealt']),
      ghost: pub['ghost']! as int,
      opening: [for (final o in pub['opening']! as List) ((o as List)[0] as int, o[1] as int)],
    );
    for (final e in (pub['moves']! as List).cast<Map<Object?, Object?>>()) {
      final entry = e.cast<String, Object?>();
      expect(phone.ready(entry, played: played, got: got), isTrue);
      phone.apply(entry, played: played, got: got);
    }
    final server = BsOnline.replay((await ref.store.get('secrets/$mid'))!['state']! as Map<String, Object?>);
    expect(phone.game.isOver, isTrue);
    expect(phone.game.winner, server.winner);
    expect([for (final h in phone.game.hands) h.length], [for (final h in server.hands) h.length]);
    expect(phone.game.hands[lucaSeat].toSet(), server.hands[lucaSeat].toSet());
  });
}
