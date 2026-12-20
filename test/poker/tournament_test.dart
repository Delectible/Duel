import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel_engine/poker/reads.dart';
import 'package:duel_engine/poker/tournament.dart';
import 'package:flutter_test/flutter_test.dart';

Tournament _fresh(Random rng) => Tournament.fresh(
  you: 'You',
  yourLook: 'cap',
  bots: [
    for (var i = 1; i < tournamentPlayers; i++)
      (name: 'Bot$i', look: 'cap', style: BotStyle.values[i % BotStyle.values.length].name),
  ],
  rng: rng,
);

PokerBot Function(Entrant) _bots(Random rng) =>
    (e) => PokerBot(style: e.botStyle, difficulty: Difficulty.normal, rng: rng);

/// Checks what must always hold: every chip still there, nobody sharing a
/// seat, no table over six.
void _sound(Tournament t) {
  final inHands = 0;
  expect(t.entrants.fold(0, (s, e) => s + e.stack) + inHands, t.field * Tournament.startingStack);
  final seats = <(int, int)>{};
  for (final e in t.entrants.where((e) => e.live)) {
    expect(seats.add((e.table, e.seat)), isTrue, reason: 'two players in one seat');
  }
  for (final table in t.liveTables) {
    expect(t.playersAt(table).length, lessThanOrEqualTo(tournamentSeats));
  }
}

void main() {
  for (final field in tournamentFields) {
    test('a field of $field plays out live: tables at their own pace, tables break, a final table, '
        'everyone placed', () {
      final rng = Random(field);
      final t = Tournament.field(
        people: const [],
        bots: [
          for (var i = 0; i < field; i++)
            (name: 'Bot$i', look: 'cap', style: BotStyle.values[i % BotStyle.values.length].name),
        ],
        rng: rng,
      );
      expect(t.tables.length, tablesFor(field));
      expect(
        [for (var x = 0; x < t.tables.length; x++) t.playersAt(x).length].reduce(max),
        lessThanOrEqualTo(6),
      );
      var time = 0, fewest = t.tables.length, settledAt = <int>{};
      while (!t.over) {
        time += 1000;
        expect(time, lessThan(3 * 3600 * 1000), reason: 'the blinds should end it');
        t.advance(time, bot: _bots(rng), rng: rng);
        // Settled hands only: mid-hand the chips are in the pot.
        if (t.tables.every((x) => x.between)) _sound(t);
        fewest = min(fewest, t.liveTables.length);
        for (final (k, x) in t.tables.indexed) {
          if (x.hand?.settled ?? false) settledAt.add(k);
        }
        if (time % 60000 == 0) {
          // Saved and picked up again now and then, as the app does.
          final copy = Tournament.fromJson(t.toJson());
          expect(copy.toJson(), t.toJson());
        }
      }
      expect(fewest, 1);
      expect({for (final e in t.entrants) e.place}, {for (var p = 1; p <= field; p++) p});
      expect(t.events.any((e) => e.kind == 'final'), isTrue);
      expect(t.events.any((e) => e.kind == 'win'), isTrue);
      expect(t.champion, isNotNull);
      // About half an hour to an hour.
      expect(time, inInclusiveRange(15 * 60000, 120 * 60000));
    });
  }

  test('a hand takes its time: bots\' moves are timed for the screen, the next hand waits', () {
    final rng = Random(4);
    final t = Tournament.field(
      people: const [],
      bots: [for (var i = 0; i < 12; i++) (name: 'Bot$i', look: 'cap', style: 'shark')],
      rng: rng,
    );
    t.advance(0, bot: _bots(rng), rng: rng);
    final h = t.tables[0].hand!;
    expect(h.over, isTrue, reason: 'a table of bots is worked out at once');
    expect(h.ends! - h.at, greaterThan(4000), reason: 'but shown over several seconds');
    t.advance(h.ends! - 1, bot: _bots(rng), rng: rng);
    expect(t.tables[0].hand!.no, 1, reason: 'not over on screen yet');
    t.advance(h.ends!, bot: _bots(rng), rng: rng);
    expect(t.tables[0].hand!.no, 2);
    expect(t.tables[0].hand!.at, h.ends);
  });

  test('people: the clock waits on them, a timeout sits them out, a move brings them back', () {
    final rng = Random(5);
    final t = Tournament.field(
      people: [
        (name: 'Ann', look: 'cap', id: 'ann', avatar: null),
        (name: 'Bo', look: 'cap', id: 'bo', avatar: null),
      ],
      bots: [for (var i = 0; i < 10; i++) (name: 'Bot$i', look: 'cap', style: 'rock')],
      rng: rng,
      together: true,
    );
    final ann = t.byId('ann')!, bo = t.byId('bo')!;
    expect(ann.table, bo.table, reason: 'friends together');
    var time = 0;
    // Play until it's Ann's turn.
    while (t.tables[ann.table].turn != ann.seat || t.tables[ann.table].hand!.over) {
      time += 500;
      t.advance(time, bot: _bots(rng), rng: rng);
      final tt = t.tables[ann.table];
      if (tt.turn == bo.seat && !tt.hand!.over) {
        t.act(bo, bo.table, tt.hand!.no, MoveKind.fold, 0, time: time, bot: _bots(rng));
      }
    }
    final tt = t.tables[ann.table];
    expect(tt.deadline, greaterThan(time));
    // Waits: nothing moves at Ann's table until her time is up.
    final moves = tt.hand!.moves.length;
    t.advance(tt.deadline! - 1, bot: _bots(rng), rng: rng);
    expect(tt.hand!.moves.length, moves);
    expect(
      () => t.act(bo, ann.table, tt.hand!.no, MoveKind.fold, 0, time: time, bot: _bots(rng)),
      throwsA(isA<TourneyError>()),
    );
    t.advance(tt.deadline!, bot: _bots(rng), rng: rng);
    expect(ann.away, isTrue, reason: 'sat out');
    expect(tt.hand!.moves.length, greaterThan(moves));
    // Away: her turns are played at once.
    for (var k = 0; k < 200 && tt.turn != ann.seat; k++) {
      time += 500;
      t.advance(time, bot: _bots(rng), rng: rng);
      if (tt.turn == bo.seat && !tt.hand!.over) {
        t.act(bo, bo.table, tt.hand!.no, MoveKind.fold, 0, time: time, bot: _bots(rng));
      }
    }
    expect(tt.turn, isNot(ann.seat));
    ann.away = false;
    for (var k = 0; k < 400 && tt.turn != ann.seat; k++) {
      time += 500;
      t.advance(time, bot: _bots(rng), rng: rng);
      if (tt.turn == bo.seat && !tt.hand!.over) {
        t.act(bo, bo.table, tt.hand!.no, MoveKind.fold, 0, time: time, bot: _bots(rng));
      }
    }
    expect(tt.turn, ann.seat);
    final before = tt.hand!.moves.length;
    t.act(ann, ann.table, tt.hand!.no, MoveKind.call, 0, time: time, bot: _bots(rng));
    expect(tt.hand!.moves[before].first, isIn([MoveKind.call.index, MoveKind.check.index]));
    // What phones see: no shuffle, nobody's cards.
    final public = t.toJson(secret: false).toString();
    expect(public, isNot(contains('seed')));
    expect(public, isNot(contains('holes')));
  });

  test('offline: your table is played by the app; you never move; out, it plays on', () {
    final rng = Random(6);
    final t = _fresh(rng);
    final home = t.you.table;
    t.tables[home].external = true;
    t.protect = home;
    var time = 0;
    var arrivals = 0;
    while (t.you.live && !t.over && time < 3 * 3600 * 1000) {
      time += 1000;
      t.advance(time, bot: _bots(rng), rng: rng);
      if (time % 40000 == 0) {
        // A hand at your table: you lose a little each time; a bot or two
        // goes out now and then.
        final here = t.playersAt(home);
        final stacks = {for (final e in here) e.seat: e.stack};
        final started = {...stacks};
        final me = t.you.seat;
        final loser = here.firstWhere((e) => !e.you);
        final gainer = here.firstWhere((e) => e != loser && !e.you, orElse: () => t.you);
        stacks[gainer.seat] = stacks[gainer.seat]! + stacks[loser.seat]!;
        stacks[loser.seat] = 0;
        if (gainer != t.you) {
          final lost = min(400, stacks[me]!);
          stacks[me] = stacks[me]! - lost;
          stacks[gainer.seat] = stacks[gainer.seat]! + lost;
        }
        final moved = t.homeHandOver(home, stacks, started, me, rng);
        arrivals += moved.where((m) => m.to == home).length;
        expect(t.you.table, home, reason: 'you never move');
        _sound(t);
      }
    }
    expect(t.tables[home].external, isTrue);
    expect(arrivals + t.events.where((e) => e.kind == 'move' && e.table == home).length, greaterThan(0));
    if (!t.over) {
      expect(t.you.place, isNotNull);
      t.release(home);
      t.finishFast(bot: _bots(rng), rng: rng);
      expect(t.over, isTrue);
      expect({for (final e in t.entrants) e.place}, {for (var p = 1; p <= tournamentPlayers; p++) p});
    }
  });

  test('an old save (round by round) still opens', () {
    final old = {
      'e': [
        for (var i = 0; i < 18; i++)
          {
            'n': 'P$i',
            'l': 'cap',
            'st': i == 0 ? null : 'rock',
            's': 1500,
            't': i ~/ 6,
            'seat': i % 6,
            'ss': 1500,
            'p': null,
          },
      ],
      'b': [0, 1, 2],
      'r': 12,
    };
    final t = Tournament.fromJson(old);
    expect(t.left, 18);
    expect(t.tables.length, 3);
    expect(t.level, 2);
    final rng = Random(1);
    t.advance(t.now + 1000, bot: _bots(rng), rng: rng);
    expect(t.tables.where((x) => x.hand != null), isNotEmpty);
  });

  test('prizes: 50 / 30 / 20 of the pool; four paid of 27', () {
    expect(Tournament.prize(9000, 1), 4500);
    expect(Tournament.prize(9000, 2), 2700);
    expect(Tournament.prize(9000, 3), 1800);
    expect(Tournament.prize(9000, 4), 0);
    expect(Tournament.prizeIn(10000, 4, 27), 1500);
    expect(Tournament.prizeIn(10000, 5, 27), 0);
  });

  test('a bot remembers how you played, fading a little each game', () {
    final game = PlayerReads()
      ..hands = 40
      ..facedBets = 20
      ..foldsToBet = 16;
    var m = ReadMemory().remember(game);
    expect(m.hands, 40);
    m = m.remember(game);
    expect(m.hands, closeTo(64, 0.01));
    expect(m.reads.foldToBetRate, closeTo(0.8, 0.02));
    m = ReadMemory.fromJson(m.toJson()).remember(game);
    expect(m.hands, lessThanOrEqualTo(80), reason: 'capped');
    final now = PlayerReads()..hands = 2;
    expect(now.withMemory(m, 0.5).hands, closeTo(2 + m.hands / 2, 1));
    expect(now.hands, 2, reason: 'the game\'s own read is left alone');
  });

  group('boss quirks', () {
    // A spot: [bot] to act, facing a pot-sized bet on [board].
    PokerHand spot(List<String> board, {bool facingBet = true}) {
      final h = PokerHand(
        players: [HandPlayer(seat: 0, stack: 2000), HandPlayer(seat: 1, stack: 2000)],
        button: 0,
        smallBlind: 10,
        bigBlind: 20,
        rng: Random(1),
      );
      // Both limp in; then deal out streets by checking.
      while (h.street == Street.preflop) {
        h.apply(h.legalMoves().canCheck ? const Move.check() : const Move.call());
        if (h.toAct == null) h.nextStreet();
      }
      while (h.board.length < board.length) {
        h.apply(const Move.check());
        if (h.toAct == null) h.nextStreet();
      }
      if (facingBet) h.apply(Move.raiseTo(h.pot));
      return h;
    }

    test('Lucky Lou calls every river bet', () {
      var calls = 0, plainCalls = 0;
      for (var k = 0; k < 40; k++) {
        final h = spot(['a', 'b', 'c', 'd', 'e']);
        final lou = PokerBot(
          style: BotStyle.fish,
          difficulty: Difficulty.easy,
          rng: Random(k),
          quirk: Quirk.callsRivers,
        );
        final plain = PokerBot(style: BotStyle.fish, difficulty: Difficulty.easy, rng: Random(k));
        if (lou.decide(h).kind != MoveKind.fold) calls++;
        if (plain.decide(h).kind != MoveKind.fold) plainCalls++;
      }
      expect(calls, 40);
      expect(plainCalls, lessThan(40));
    });

    test('Captain Chaos raises almost every hand before the flop', () {
      var raises = 0;
      for (var k = 0; k < 60; k++) {
        final h = PokerHand(
          players: [for (var s = 0; s < 6; s++) HandPlayer(seat: s, stack: 2000)],
          button: 0,
          smallBlind: 10,
          bigBlind: 20,
          rng: Random(k),
        );
        final chaos = PokerBot(
          style: BotStyle.maniac,
          difficulty: Difficulty.normal,
          rng: Random(k),
          quirk: Quirk.raisesEverything,
        );
        if (chaos.decide(h).kind == MoveKind.raise) raises++;
      }
      expect(raises, greaterThan(45));
    });

    test('The Mime always takes the same time', () {
      final tempos = <double>{};
      for (var k = 0; k < 30; k++) {
        final h = PokerHand(
          players: [for (var s = 0; s < 4; s++) HandPlayer(seat: s, stack: 2000)],
          button: 0,
          smallBlind: 10,
          bigBlind: 20,
          rng: Random(k),
        );
        tempos.add(
          PokerBot(
            style: BotStyle.shark,
            difficulty: Difficulty.hard,
            rng: Random(k),
            quirk: Quirk.noTells,
          ).think(h).tempo,
        );
      }
      expect(tempos, {0.4});
    });
  });
}
