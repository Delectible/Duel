import 'dart:convert';

import 'package:duel/core/online/online_link.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel/games/blitz/ui/blitz_controller.dart';
import 'package:duel/games/crazy_eights/ui/eights_controller.dart';
import 'package:duel/games/go_fish/ui/fish_controller.dart';
import 'package:duel/games/hearts/ui/hearts_controller.dart';
import 'package:duel/games/spades/ui/spades_controller.dart';
import 'package:duel_engine/blitz/blitz.dart' hide Drew;
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/go_fish/go_fish.dart';
import 'package:duel_server/duel_server.dart' as server;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'stall_harness.dart';

/// The card games whose deck stays with the referee (docs/dev/online.md,
/// "Hidden cards"), played on the phones' own controllers over the slow
/// line of the stall harness: each knows its own cards and the table's,
/// never another's; both play the game to its end by their own taps; a tap
/// that needs a hidden card shows at once and the card comes with the
/// answer.
void main() {
  tearDown(() => Away.set(false));

  final games = <String, _Table Function(OnlineLink)>{
    'crazy8': _Eights.new,
    'gofish': _Fish.new,
    'spades': _Spades.new,
    'hearts': _Hearts.new,
    'blitz': _Blitz.new,
  };

  /// Each phone with the game's real controller, dealt.
  Future<Map<String, _Table>> open(
    Sim sim,
    String game, {
    int bots = 0,
    Map<String, Object?> options = const {},
    Future<void> Function()? before,
  }) async {
    sim.srv
      ..lagAll = const Duration(milliseconds: 400)
      ..listenLagAll = const Duration(milliseconds: 300);
    await sim.party(['luca', 'sam'], bots: bots);
    await sim.start(game, options: options);
    await before?.call();
    final tables = <String, _Table>{};
    for (final p in sim.phones.values) {
      // (Spades: partners are picked first.)
      while (!p.link!.seated || !p.link!.dealt) {
        await sim.wait(50);
      }
      p.plays = false;
      tables[p.uid] = games[game]!(p.link!);
    }
    return tables;
  }

  for (final (game, bots) in [
    ('crazy8', 1),
    ('gofish', 1),
    ('spades', 0),
    ('spades', 2),
    ('hearts', 1),
    ('hearts', 2),
    ('blitz', 1),
  ]) {
    testWidgets(
      '$game with $bots bots: two phones play to the end by their own taps, and never hold another\'s card',
      (tester) async {
        final sim = Sim(tester, seed: 5);
        final tables = await open(
          sim,
          game,
          bots: game == 'hearts'
              ? bots
              : game == 'spades'
              ? 2
              : 1,
          options: {'target': game == 'hearts' ? 50 : 150, 'wars': 1},
        );
        var resets = 0;
        for (final p in sim.phones.values) {
          p.link!.onReset = () => resets++;
        }
        for (var t = 0; t < 4000000 && !tables.values.every((t) => t.over); t += 100) {
          await sim.wait(100, step: 100);
          for (final t in tables.values) {
            // (One call at a time: at this pace a table runs ahead of the line.)
            if (t.yours && !t.link.party.busy) t.act();
            final seen = t.seen;
            for (final c in t.others) {
              expect(c.isHidden || seen.contains(c), isTrue, reason: '$c in another\'s hand on this phone');
            }
            expect(t.hand.every((c) => !c.isHidden), isTrue, reason: 'your own hand is all here');
          }
        }
        expect(tables.values.every((t) => t.over), isTrue);
        expect(sim.serverMatch!['status'], 'over');
        expect(resets, 0, reason: 'no phone ever had to start its table again');
        expect(jsonEncode(sim.serverMatch).contains('seed'), isFalse);
        for (final t in tables.values) {
          t.c.dispose();
        }
        await sim.dispose();
      },
    );
  }

  testWidgets('hearts: everyone passes at once, unseen; the strip says by name who is still picking', (
    tester,
  ) async {
    final sim = Sim(tester, seed: 5);
    final tables = await open(sim, 'hearts', bots: 2);
    final luca = (tables['luca']! as _Hearts).c, sam = (tables['sam']! as _Hearts).c;
    for (var t = 0; t < 20000 && !(luca.yourPick && sam.yourPick); t += 50) {
      await sim.wait(50);
    }
    // Whoever the clock isn't on goes first: nobody waits for a turn.
    final turn = sim.serverMatch!['turn']! as int;
    final late = (sim.serverMatch!['seats']! as List)[turn] == 'luca' ? luca : sam;
    final early = late == luca ? sam : luca;
    final waitedFor = late == luca ? 'luca' : 'sam', waiting = late == luca ? 'sam' : 'luca';
    final gave = early.game.hands[0].take(3).toList();
    gave.forEach(early.toggle);
    early.pass();
    expect(early.yourPick, isFalse, reason: 'shown at once');
    expect(early.commentary(), 'Yours are picked. Waiting for $waitedFor to pick three cards…');
    await sim.wait(2000);
    expect(early.stage, HeartsStage.passing);
    expect(early.waitingNames, [waitedFor]);
    expect(late.waitingNames, isEmpty);
    expect(early.commentary(), contains('Waiting for $waitedFor'));
    expect([for (var p = 0; p < 4; p++) early.ready.contains(p)].where((r) => r), hasLength(3));
    final there = late.personas.indexWhere((p) => p.name == waiting);
    expect(late.ready, contains(there), reason: 'and they can see that you are ready');
    expect(late.yourPick, isTrue);
    for (final c in gave) {
      expect(jsonEncode(sim.serverMatch).contains('"$c"'), isFalse, reason: 'not what, though');
    }
    // A table made again meanwhile still knows yours are in.
    early.dispose();
    final phone = sim.phones[waiting]!..reset();
    await sim.wait(1000);
    final again = HeartsController(bots: 3, difficulty: Difficulty.normal, link: phone.link, pace: 0.05);
    for (var t = 0; t < 3000 && again.stage != HeartsStage.passing; t += 50) {
      await sim.wait(50);
    }
    expect(again.yourPick, isFalse);
    expect(again.sent, unorderedEquals(gave));

    late.game.hands[0].take(3).toList().forEach(late.toggle);
    late.pass();
    for (var t = 0; t < 8000 && (again.game.received[0].isEmpty || late.game.received[0].isEmpty); t += 50) {
      await sim.wait(50);
    }
    for (final c in [again, late]) {
      expect(c.game.hands[0], hasLength(13));
      expect(c.game.received[0], hasLength(3));
      expect(c.game.received[0].any((c) => c.isHidden), isFalse);
      expect(
        c.game.received.skip(1).expand((r) => r).where((x) => !x.isHidden && !c.game.passed[0].contains(x)),
        isEmpty,
      );
    }
    again.dispose();
    late.dispose();
    await sim.dispose();
  });

  testWidgets('hearts: the scores online count down to the next hand and say who is awaited', (tester) async {
    final sim = Sim(tester, seed: 5);
    final tables = await open(sim, 'hearts', bots: 2);
    final luca = (tables['luca']! as _Hearts).c, sam = (tables['sam']! as _Hearts).c;
    for (var t = 0; t < 600000 && luca.stage != HeartsStage.handOver; t += 100) {
      await sim.wait(100, step: 100);
      for (final t in tables.values) {
        if (t.yours && !t.link.party.busy && (t as _Hearts).c.stage != HeartsStage.handOver) t.act();
      }
    }
    expect(luca.nextIn, greaterThan(10));
    expect(luca.scoresNote, 'Everyone passes three next. Waiting for you and sam.');
    // Sam goes on and passes; Luca reads.
    for (var t = 0; t < 3000 && sam.stage != HeartsStage.handOver; t += 50) {
      await sim.wait(50);
    }
    sam.nextHand();
    for (var t = 0; t < 3000 && !sam.yourPick; t += 50) {
      await sim.wait(50);
    }
    tables['sam']!.act();
    await sim.wait(1500);
    expect(luca.stage, HeartsStage.handOver);
    expect(luca.scoresNote, 'The table is waiting for you to pass.');
    expect(sam.commentary(), 'Yours are picked. Waiting for luca to pick three cards…');
    await sim.wait(15000);
    expect(luca.yourPick, isTrue, reason: 'by itself');
    expect(luca.nextIn, isNull);
    for (final t in tables.values) {
      t.c.dispose();
    }
    await sim.dispose();
  });

  testWidgets('spades: a two-handed game from 1.14 (hands drawn, not dealt) draws them by itself', (
    tester,
  ) async {
    final sim = Sim(tester, seed: 5);
    final tables = await open(sim, 'spades', options: const {'target': 150}, before: () => _asDrawn(sim));
    expect(tables.values.every((t) => (t as _Spades).c.game.picked), isTrue);
    for (var t = 0; t < 4000000 && !tables.values.every((t) => t.over); t += 100) {
      await sim.wait(100, step: 100);
      for (final t in tables.values) {
        if (t.yours && !t.link.party.busy) t.act();
      }
    }
    expect(tables.values.every((t) => t.over), isTrue);
    expect(sim.serverMatch!['status'], 'over');
    for (final t in tables.values) {
      t.c.dispose();
    }
    await sim.dispose();
  });

  for (final game in games.keys) {
    testWidgets(
      skip: game == 'spades' || game == 'hearts' /* nothing to draw */,
      '$game: a card to draw: the tap shows at once, the card comes with the answer',
      (tester) async {
        final sim = Sim(tester, seed: 5);
        final tables = await open(sim, game);
        // Play until someone's turn needs a card.
        late _Table me;
        late String uid;
        var found = false;
        for (var t = 0; t < 600000 && !found; t += 50) {
          await sim.wait(50);
          for (final e in tables.entries) {
            if (!e.value.yours || e.value.link.party.busy) continue;
            if (e.value.needsCard) {
              (uid, me) = (e.key, e.value);
              found = true;
              break;
            }
            e.value.act();
          }
        }
        expect(found, isTrue);
        final before = me.sees(), at = sim.ms, n = me.hand.length;
        me.act();
        expect(me.sees(), isNot(before), reason: 'the tap shows in the same frame');
        expect(me.yours, isFalse, reason: 'no second tap while the first is on its way');
        expect(me.hand.length, n, reason: 'nothing made up');
        while (!me.moved && sim.ms - at < 5000) {
          await sim.wait(50);
        }
        expect(sim.ms - at, lessThanOrEqualTo(1000), reason: 'a call there and back');
        expect(me.hand.every((c) => !c.isHidden), isTrue);

        // The next is refused: the table is made again from the referee's.
        var reset = false;
        found = false;
        for (var t = 0; t < 600000 && !found; t += 50) {
          await sim.wait(50);
          for (final e in tables.entries) {
            if (!e.value.yours || e.value.link.party.busy) continue;
            if (e.value.needsCard) {
              (uid, me) = (e.key, e.value);
              found = true;
              break;
            }
            e.value.act();
          }
        }
        sim.phones[uid]!.link!.onReset = () => reset = true;
        sim.srv.refuse[uid] = 'move';
        me.act();
        await sim.wait(2500);
        expect(reset, isTrue);
        for (final t in tables.values) {
          t.c.dispose();
        }
        await sim.dispose();
      },
    );

    testWidgets(
      skip: game == 'hearts' /* new since */,
      '$game: a game from before 1.14 (its seed in the match) is played on to the end',
      (tester) async {
        final sim = Sim(tester, seed: 5);
        final tables = await open(sim, game, options: const {'target': 150}, before: () => _asBefore(sim));
        for (var t = 0; t < 4000000 && !tables.values.every((t) => t.over); t += 100) {
          await sim.wait(100, step: 100);
          for (final t in tables.values) {
            expect(t.link.veil, isNull);
            if (t.yours && !t.link.party.busy) t.act();
          }
        }
        expect(tables.values.every((t) => t.over), isTrue);
        expect(sim.serverMatch!['status'], 'over');
        for (final t in tables.values) {
          t.c.dispose();
        }
        await sim.dispose();
      },
    );

    testWidgets('$game: a phone whose live documents have died still gets its cards', (tester) async {
      final sim = Sim(tester, seed: 9);
      final tables = await open(sim, game, bots: game == 'hearts' ? 2 : 0);
      sim.srv.stalled.add('luca');
      var resets = 0;
      for (final p in sim.phones.values) {
        p.link!.onReset = () => resets++;
      }
      final luca = tables['luca']!;
      var moves = 0;
      for (var t = 0; t < 240000 && moves < 6 && !luca.over; t += 50) {
        await sim.wait(50);
        for (final t in tables.values) {
          if (!t.yours || t.link.party.busy) continue;
          if (t == luca) moves++;
          t.act();
        }
      }
      expect(moves >= 6 || luca.over, isTrue);
      expect(resets, 0);
      for (final t in tables.values) {
        t.c.dispose();
      }
      await sim.dispose();
    });
  }
}

/// The match just started, as a referee from before 1.14 would have made
/// it: the seed for everyone, no notes, nobody's own part.
Future<void> _asBefore(Sim sim) async {
  final match = sim.serverMatch!, id = match['id'];
  final secret = sim.srv.store.docs['secrets/$id']!;
  final state = {...(secret['state']! as Map).cast<String, Object?>()}
    ..remove('v')
    ..remove('dealt')
    ..remove('open')
    ..['seed'] = 1234567;
  final rules = server.onlineGames[match['game']]!;
  await sim.srv.store.transaction((tx) async {
    tx.set('secrets/$id', {'state': state, 'hands': <String, Object?>{}});
    tx.set('matches/$id', {...match, 'version': 2, 'state': rules.public(state), 'turn': rules.turn(state)});
    for (final p in sim.phones.keys) {
      tx.delete('matches/$id/hands/$p');
    }
  });
  await sim.srv.publish();
  await sim.wait(1000);
  for (final p in sim.phones.values) {
    expect((p.party.match!['state']! as Map)['seed'], 1234567);
    p.reset();
  }
}

/// The Spades match just started, as a referee from 1.14 would have made
/// it: nobody dealt, each shown the card they may keep.
Future<void> _asDrawn(Sim sim) async {
  final match = sim.serverMatch!, id = match['id'];
  final secret = sim.srv.store.docs['secrets/$id']!;
  final rules = server.onlineGames['spades']! as server.SpadesGame;
  final state = rules.opened({...(secret['state']! as Map).cast<String, Object?>()}..remove('dealt'));
  await sim.srv.store.transaction((tx) async {
    tx.set('secrets/$id', {'state': state, 'hands': <String, Object?>{}});
    tx.set('matches/$id', {...match, 'version': 2, 'state': rules.public(state), 'turn': rules.turn(state)});
    for (final (i, uid) in (match['seats']! as List).cast<String>().indexed) {
      tx.set('matches/$id/hands/$uid', rules.private(state, i)!);
    }
  });
  await sim.srv.publish();
  await sim.wait(1000);
  for (final p in sim.phones.values) {
    p.reset();
  }
}

/// A game's controller, as this test plays it.
abstract class _Table {
  _Table(this.link);
  final OnlineLink link;
  ChangeNotifier get c;

  bool get yours;
  bool get over;

  /// What you'd do now needs a card only the referee knows.
  bool get needsCard;

  /// A tap: the first thing that can be done.
  void act();

  /// What the screen says and shows.
  String sees();

  List<PlayingCard> get hand;

  /// The others' hands and the deck, as this phone has them.
  Iterable<PlayingCard> get others;

  /// Cards that have been face up at the table.
  Set<PlayingCard> get seen;

  /// The move asked for has been played here.
  bool get moved;
}

class _Eights extends _Table {
  _Eights(super.link)
    : c = EightsController(bots: link.n - 1, difficulty: Difficulty.normal, link: link, pace: 0.05);
  @override
  final EightsController c;

  @override
  bool get yours => c.yourTurn;
  @override
  bool get over => c.phase == EightsPhase.over;
  @override
  bool get needsCard => c.yourPlayable.isEmpty && c.game.canDraw;
  @override
  void act() {
    final fit = c.yourPlayable.firstOrNull;
    if (fit != null) {
      c.play(fit);
      if (c.phase == EightsPhase.pickSuit) c.chooseSuit(Suit.hearts);
    } else if (c.game.canDraw) {
      c.draw();
    } else {
      c.pass();
    }
  }

  @override
  String sees() => '${c.commentary()} ${c.draws.length}';
  @override
  List<PlayingCard> get hand => c.game.hands[0];
  @override
  Iterable<PlayingCard> get others => c.game.hands.skip(1).expand((h) => h);
  @override
  Set<PlayingCard> get seen => const {};
  @override
  bool get moved => !c.drawing;
}

class _Fish extends _Table {
  _Fish(super.link)
    : c = FishController(bots: link.n - 1, difficulty: Difficulty.normal, link: link, pace: 0.05);
  @override
  final FishController c;

  var _k = 0;

  @override
  bool get yours => c.yourTurn;
  @override
  bool get over => c.phase == FishPhase.over;
  @override
  bool get needsCard => true;
  @override
  void act() {
    if (c.youMustFish) return c.fish();
    final ranks = c.game.askable(0).toList();
    c.pick(ranks[_k++ % ranks.length]);
    final to = c.game.targets(0);
    if (c.selected != null) c.askPlayer(to[_k % to.length]);
  }

  @override
  String sees() => c.commentary();
  @override
  List<PlayingCard> get hand => c.game.hands[0];
  @override
  Iterable<PlayingCard> get others => c.game.hands.skip(1).expand((h) => h);
  @override
  Set<PlayingCard> get seen => {
    for (final e in c.game.events)
      if (e is Asked) ...e.cards else if (e is Fished && e.lucky) e.card,
  };
  @override
  bool get moved => !c.fishing && c.asking == null;
}

class _Spades extends _Table {
  _Spades(super.link)
    : c = SpadesController(bots: link.n - 1, difficulty: Difficulty.normal, link: link, pace: 0.05);
  @override
  final SpadesController c;

  @override
  bool get yours => c.yourBidTurn || c.yourPlay || c.stage == SpadesStage.handOver;
  @override
  bool get over => c.stage == SpadesStage.over;
  @override
  bool get needsCard => false;
  @override
  void act() {
    if (c.stage == SpadesStage.handOver) return c.nextHand();
    if (c.yourBidTurn) return c.bid();
    c.play(c.yourPlayable.first);
  }

  @override
  String sees() => c.commentary();
  @override
  List<PlayingCard> get hand => c.game.hands[0];
  @override
  Iterable<PlayingCard> get others => [...c.game.hands.skip(1).expand((h) => h), ...c.game.stock];
  @override
  Set<PlayingCard> get seen => const {};
  @override
  bool get moved => true;
}

class _Hearts extends _Table {
  _Hearts(super.link)
    : c = HeartsController(bots: link.n - 1, difficulty: Difficulty.normal, link: link, pace: 0.05);
  @override
  final HeartsController c;

  @override
  bool get yours => c.yourPick || c.yourPlay || c.stage == HeartsStage.handOver;
  @override
  bool get over => c.stage == HeartsStage.over;
  @override
  bool get needsCard => false;
  @override
  void act() {
    if (c.stage == HeartsStage.handOver) return c.nextHand();
    if (!c.yourPick) return c.play(c.yourPlayable.first);
    c.game.hands[0].take(3).toList().forEach(c.toggle);
    c.pass();
  }

  @override
  String sees() => c.commentary();
  @override
  List<PlayingCard> get hand => c.game.hands[0];
  @override
  Iterable<PlayingCard> get others => [
    ...c.game.hands.skip(1).expand((h) => h),
    ...c.game.received.skip(1).expand((h) => h),
  ];

  /// The three you passed on: you know who has them.
  @override
  Set<PlayingCard> get seen => {...c.game.passed[0]};
  @override
  bool get moved => true;
}

class _Blitz extends _Table {
  _Blitz(super.link)
    : c = BlitzController(bots: link.n - 1, difficulty: Difficulty.normal, link: link, pace: 0.05) {
    c.addListener(_look);
    _look();
  }
  @override
  final BlitzController c;

  @override
  final Set<PlayingCard> seen = {};
  void _look() => seen.addAll([
    for (final castle in c.game.castles)
      for (final cc in castle)
        if (cc.faceUp) cc.card,
    ...c.game.discard,
  ]);

  @override
  bool get yours => c.yourTurn;
  @override
  bool get over => c.phase == BlitzPhase.over || c.game.isOut(0);
  @override
  bool get needsCard => c.game.reveals(_next);

  BlitzMove get _next {
    final moves = c.game.moves(0);
    // (Hits first, so it ends.)
    return moves.whereType<Strike>().firstOrNull ?? moves.first;
  }

  @override
  void act() {
    switch (_next) {
      case Strike(:final card, :final target, :final index) ||
          Scout(:final card, :final target, :final index):
        c.select(card);
        c.tapCastle(target, index);
      case Fortify(:final card, :final index):
        c.select(card);
        c.tapCastle(0, index);
      case Discard(:final card):
        c.select(card);
        c.throwAway();
      case Pair():
        c.pair();
      case BlitzAttack(:final target):
        c.blitz();
        c.blitzAt(target);
      case PassTurn():
        c.pass();
    }
  }

  @override
  String sees() => c.commentary();
  @override
  List<PlayingCard> get hand => c.game.hands[0];
  @override
  Iterable<PlayingCard> get others => [
    ...c.game.hands.skip(1).expand((h) => h),
    for (final castle in c.game.castles)
      for (final cc in castle)
        if (!cc.faceUp) cc.card,
  ];
  @override
  bool get moved => c.sent == null;
}
