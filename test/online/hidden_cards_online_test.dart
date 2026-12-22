import 'dart:convert';

import 'package:duel/core/online/online_link.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel/games/crazy_eights/ui/eights_controller.dart';
import 'package:duel/games/go_fish/ui/fish_controller.dart';
import 'package:duel/games/spades/ui/spades_controller.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/go_fish/go_fish.dart';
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
  };

  /// Each phone with the game's real controller, dealt.
  Future<Map<String, _Table>> open(
    Sim sim,
    String game, {
    int bots = 0,
    Map<String, Object?> options = const {},
  }) async {
    sim.srv
      ..lagAll = const Duration(milliseconds: 400)
      ..listenLagAll = const Duration(milliseconds: 300);
    await sim.party(['luca', 'sam'], bots: bots);
    await sim.start(game, options: options);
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

  for (final game in games.keys) {
    testWidgets('$game: two phones play to the end by their own taps, and never hold another\'s card', (
      tester,
    ) async {
      final sim = Sim(tester, seed: 5);
      final tables = await open(
        sim,
        game,
        bots: game == 'spades' ? 2 : 1,
        options: const {'target': 150, 'wars': 1},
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
          for (final c in t.others) {
            expect(c.isHidden || t.seen.contains(c), isTrue, reason: '$c in another\'s hand on this phone');
          }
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
    });

    testWidgets('$game: a card to draw: the tap shows at once, the card comes with the answer', (
      tester,
    ) async {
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
    });

    testWidgets('$game: a phone whose live documents have died still gets its cards', (tester) async {
      final sim = Sim(tester, seed: 9);
      final tables = await open(sim, game);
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

  var _k = 0;

  @override
  bool get yours => c.yourDraw || c.yourBidTurn || c.yourPlay || c.stage == SpadesStage.handOver;
  @override
  bool get over => c.stage == SpadesStage.over;
  @override
  bool get needsCard => c.yourDraw && _k.isOdd;
  @override
  void act() {
    if (c.stage == SpadesStage.handOver) return c.nextHand();
    if (c.yourDraw) return c.draw(keep: (_k++).isEven);
    if (c.yourBidTurn) return c.bid();
    c.play(c.yourPlayable.first);
  }

  @override
  String sees() => c.commentary();
  @override
  List<PlayingCard> get hand => c.game.hands[0];
  @override
  Iterable<PlayingCard> get others => [
    ...c.game.hands.skip(1).expand((h) => h),
    // (The top one is yours to see on your draw.)
    ...c.game.stock.skip(c.game.turn == 0 ? 1 : 0),
  ];
  @override
  Set<PlayingCard> get seen => const {};
  @override
  bool get moved => !c.passing;
}
