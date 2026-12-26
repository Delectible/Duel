import 'dart:convert';
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/liars/liars.dart';
import 'package:duel/core/session/bot_game_save.dart';
import 'package:duel/games/bank/ui/bank_controller.dart';
import 'package:duel/games/blitz/ui/blitz_controller.dart';
import 'package:duel/games/bs/ui/bs_controller.dart';
import 'package:duel/games/crazy_eights/ui/eights_controller.dart';
import 'package:duel/games/farkle/ui/farkle_controller.dart';
import 'package:duel/games/four_in_a_row/ui/row_controller.dart';
import 'package:duel/games/go_fish/ui/fish_controller.dart';
import 'package:duel/games/goofspiel/ui/gops_controller.dart';
import 'package:duel/games/liars/ui/liars_controller.dart';
import 'package:duel/games/hearts/ui/hearts_controller.dart';
import 'package:duel/games/spades/ui/spades_controller.dart';
import 'package:duel/games/sunk/ui/sunk_controller.dart';
import 'package:duel/core/account/account.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/games/four_in_a_row/ui/row_screen.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/blackjack/ui/bj_screen.dart';
import 'package:duel/games/blackjack/ui/bj_tables.dart';
import 'package:duel/games/bot_game_route.dart';
import 'package:duel/games/poker/lounge/cash_lobby.dart';
import 'package:duel/games/poker/ui/cash_screen.dart';
import 'package:duel/games/poker/ui/poker_screen.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'poker/poker_screen_test.dart' as poker;
import 'screens.dart';

/// A save as it comes back from the phone's storage (JSON text).
Map<String, Object?> stored(Resumable c) =>
    (jsonDecode(jsonEncode(c.snapshot())) as Map).cast<String, Object?>();

/// Pumps the game along, making your move with [you] whenever it can,
/// until [done] (or the frames run out).
Future<void> drive(
  WidgetTester tester,
  void Function() you,
  bool Function() done, {
  int frames = 6000,
}) async {
  for (var i = 0; i < frames && !done(); i++) {
    you();
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// How far a save has got (its moves, or Goofspiel's finished rounds).
int progress(Resumable c) {
  final s = c.snapshot();
  return ((s?['moves'] ?? s?['bids'] as List?) as List? ?? const []).length;
}

/// Plays [make]'s game a little (to [moves] in its save), picks it up again
/// from the save in a fresh controller, checks [same] state, then plays
/// the picked-up game to its end.
Future<void> resumes<C extends Resumable>(
  WidgetTester tester, {
  required C Function(Map<String, Object?>? saved) make,
  required void Function(C c) you,
  required bool Function(C c) over,
  required List<Object?> Function(C c) same,
  int moves = 8,
}) async {
  final a = make(null);
  await drive(tester, () => you(a), () => progress(a) >= moves);
  expect(progress(a), greaterThanOrEqualTo(moves));
  final save = stored(a);
  final b = make(save);
  expect(same(b), same(a));
  expect(progress(b), progress(a));
  (a as ChangeNotifier).dispose();
  await drive(tester, () => you(b), () => over(b), frames: 40000);
  expect(over(b), isTrue);
  expect(b.snapshot(), isNull);
  (b as ChangeNotifier).dispose();
}

const normal = Difficulty.normal;
const pace = 0.05;

void main() {
  launchTests();
  tableTests();

  testWidgets('Crazy Eights picks up where it was', (tester) async {
    await resumes<EightsController>(
      tester,
      make: (saved) =>
          EightsController(bots: 2, difficulty: normal, rng: Random(4), pace: pace, saved: saved),
      you: (c) {
        if (c.phase == EightsPhase.pickSuit) return c.chooseSuit(c.pendingEight!.suit);
        if (!c.yourTurn) return;
        if (c.yourPlayable.isNotEmpty) return c.play(c.yourPlayable.first);
        if (c.game.canDraw) return c.draw();
        c.pass();
      },
      over: (c) => c.phase == EightsPhase.over,
      same: (c) => [c.personas.map((p) => p.name).toList(), c.game.hands, c.game.turn, c.game.top],
    );
  });

  testWidgets('Go Fish picks up where it was', (tester) async {
    await resumes<FishController>(
      tester,
      make: (saved) => FishController(bots: 2, difficulty: normal, rng: Random(5), pace: pace, saved: saved),
      you: (c) {
        if (c.youMustFish) return c.fish();
        if (!c.yourTurn) return;
        final s = c.selected;
        if (s != null) return c.askPlayer(c.game.targets(0).first);
        c.pick(c.game.askable(0).first);
      },
      over: (c) => c.phase == FishPhase.over,
      same: (c) => [c.personas.map((p) => p.name).toList(), c.game.hands, c.game.books, c.game.turn],
    );
  });

  for (final bots in [1, 3]) {
    testWidgets('Spades ($bots bots) picks up where it was', (tester) async {
      await resumes<SpadesController>(
        tester,
        make: (saved) => SpadesController(
          bots: bots,
          difficulty: normal,
          target: 150,
          rng: Random(6),
          pace: pace,
          saved: saved,
        ),
        you: (c) {
          if (c.stage == SpadesStage.handOver) return c.nextHand();
          if (c.yourBidTurn) return c.bid();
          if (c.yourPlay) c.play(c.yourPlayable.first);
        },
        over: (c) => c.stage == SpadesStage.over,
        same: (c) => [c.game.hands, c.game.scores, c.game.turn, c.game.phase],
        moves: 40,
      );
    });
  }

  for (final bots in [2, 3]) {
    testWidgets('Hearts ($bots bots) picks up where it was', (tester) async {
      await resumes<HeartsController>(
        tester,
        make: (saved) =>
            HeartsController(bots: bots, difficulty: normal, rng: Random(6), pace: pace, saved: saved),
        you: (c) {
          if (c.stage == HeartsStage.handOver) return c.nextHand();
          if (c.yourPick) {
            c.game.hands[0].take(3).toList().forEach(c.toggle);
            return c.pass();
          }
          if (c.yourPlay) c.play(c.yourPlayable.first);
        },
        over: (c) => c.stage == HeartsStage.over,
        same: (c) => [c.game.hands, c.game.scores, c.game.taken, c.game.turn, c.game.phase],
        moves: 70,
      );
    });
  }

  testWidgets('Spades saved while drawing hands (before 1.15): the rest are drawn, then you bid', (
    tester,
  ) async {
    SpadesController make([Map<String, Object?>? saved]) =>
        SpadesController(bots: 1, difficulty: normal, target: 150, rng: Random(6), pace: pace, saved: saved);
    final first = make();
    final old = stored(first)
      ..remove('dealt')
      ..['dealer'] = 0
      ..['moves'] = [
        {'p': 1, 'kind': 'draw', 'keep': true},
        {'p': 0, 'kind': 'draw', 'keep': false},
      ];
    first.dispose();
    final c = make(old);
    expect([for (final h in c.game.hands) h.length], [1, 1]);
    await drive(tester, () {}, () => c.yourBidTurn);
    expect([for (final h in c.game.hands) h.length], [13, 13]);
    // Saved again and picked up once more: still the same game.
    final again = make(stored(c));
    expect(again.game.hands, c.game.hands);
    c.dispose();
    again.dispose();
  });

  testWidgets('Blitz picks up where it was', (tester) async {
    await resumes<BlitzController>(
      tester,
      make: (saved) => BlitzController(bots: 2, difficulty: normal, rng: Random(7), pace: pace, saved: saved),
      you: (c) {
        if (c.phase == BlitzPhase.blitzTarget) {
          return c.blitzAt([for (var p = 1; p < c.players; p++) p].firstWhere(c.blitzable));
        }
        if (!c.yourTurn) return;
        if (c.mustPass) return c.pass();
        if (c.mustDiscard) {
          c.select(c.hand.first);
          return c.throwAway();
        }
        if (c.pairRank != null) return c.pair();
        for (final card in c.hand) {
          c.select(card);
          for (var p = 0; p < c.players; p++) {
            for (var i = 0; i < c.game.castles[p].length; i++) {
              if (c.moveAt(p, i) != null) return c.tapCastle(p, i);
            }
          }
          c.select(card); // put it back
        }
        if (c.blitzRed != null) c.blitz();
      },
      over: (c) => c.phase == BlitzPhase.over,
      same: (c) => [
        c.game.hands,
        [for (final k in c.game.castles) k.length],
        c.game.turn,
      ],
      moves: 6,
    );
  });

  testWidgets('Four in a Row picks up where it was', (tester) async {
    await resumes<RowController>(
      tester,
      make: (saved) => RowController(difficulty: Difficulty.easy, rng: Random(8), pace: pace, saved: saved),
      you: (c) {
        if (!c.yourTurn) return;
        c.drop([3, 2, 4, 1, 5, 0, 6].firstWhere(c.game.canDrop));
      },
      over: (c) => c.over,
      same: (c) => [c.bot.name, c.game.moves, c.game.turn],
      moves: 5,
    );
  });

  testWidgets('Goofspiel picks up where it was', (tester) async {
    await resumes<GopsController>(
      tester,
      make: (saved) => GopsController(bots: 2, difficulty: normal, rng: Random(9), pace: pace, saved: saved),
      you: (c) {
        if (!c.canBid) return;
        c.pick(c.game.hands[0].first);
        c.bid();
      },
      over: (c) => c.phase == GopsPhase.over,
      same: (c) => [c.game.hands, c.game.scores, c.game.prize, c.game.unseen],
      moves: 4,
    );
  });

  testWidgets('Bank! picks up where it was', (tester) async {
    await resumes<BankController>(
      tester,
      make: (saved) =>
          BankController(bots: 2, difficulty: normal, rounds: 3, rng: Random(10), pace: pace, saved: saved),
      you: (c) {
        if (c.canBank && c.game.bank >= 150) return c.bank();
        if (c.yourRoll) c.roll();
      },
      over: (c) => c.phase == BankPhase.over,
      same: (c) => [c.game.scores, c.game.round, c.game.bank, c.game.banked, c.game.roller],
      moves: 10,
    );
  });

  testWidgets('Farkle picks up where it was', (tester) async {
    await resumes<FarkleController>(
      tester,
      make: (saved) => FarkleController(
        bots: 1,
        difficulty: normal,
        target: 2000,
        rng: Random(11),
        pace: pace,
        saved: saved,
      ),
      you: (c) {
        if (c.canRoll) return c.roll();
        if (c.canPick && c.picked.isEmpty) return c.pickBest();
        if (c.canKeepAndBank && c.game.turnPoints + (c.pickedScore ?? 0) >= 350) return c.keepAndBank();
        if (c.canKeepAndRoll) c.keepAndRoll();
      },
      over: (c) => c.phase == FarklePhase.over,
      same: (c) => [c.game.scores, c.game.turn, c.game.turnPoints, c.game.rolled],
      moves: 10,
    );
  });

  testWidgets("Liar's Dice picks up where it was", (tester) async {
    await resumes<LiarsController>(
      tester,
      make: (saved) => LiarsController(
        bots: 2,
        rules: const LiarsRules(dice: 3),
        rng: Random(12),
        pace: pace,
        saved: saved,
      ),
      you: (c) {
        if (!c.yourTurn) return;
        if (c.canCall && c.game.totalDice < (c.game.bid?.count ?? 0) * 3) return c.callLiar();
        if (c.pickOk) return c.bid();
        if (c.canCall) c.callLiar();
      },
      over: (c) => c.phase == LiarsPhase.over,
      same: (c) => [c.game.dice, c.game.counts, c.game.turn, c.game.round],
      moves: 8,
    );
  });

  testWidgets('Sunk picks up where it was', (tester) async {
    await resumes<SunkController>(
      tester,
      make: (saved) => SunkController(bots: 2, rounds: 2, rng: Random(13), pace: pace, saved: saved),
      you: (c) {
        if (c.choosing) return c.keep(drift: true);
        if (!c.canDive) return;
        if (c.game.worth(0) >= 8) return c.surface();
        c.dive();
      },
      over: (c) => c.game.isOver,
      same: (c) => [c.game.scores, '${c.game.bags}', c.game.turn, c.game.round, c.game.drift, c.game.left],
      moves: 8,
    );
  });

  testWidgets('a Sunk save from the first rules starts a fresh game', (tester) async {
    final old = {
      'seed': 5,
      'first': 0,
      'personas': <Object?>[],
      'styles': ['steady', 'steady', 'steady'],
      'moves': [
        {'kind': 'draw'},
        {'kind': 'aim', 'target': 1},
        {'kind': 'chart', 'take': true},
      ],
    };
    final c = SunkController(bots: 2, rounds: 2, rng: Random(3), pace: pace, saved: old);
    expect(c.game.events, isEmpty);
    expect(c.game.scores, [0, 0, 0]);
    expect(c.personas, hasLength(3));
    expect(progress(c), 0);
    c.dispose();
  });

  testWidgets('BS picks up where it was', (tester) async {
    await resumes<BsController>(
      tester,
      make: (saved) => BsController(bots: 2, rng: Random(14), pace: pace, saved: saved),
      you: (c) {
        if (c.intro != null) return c.closeIntro();
        if (c.canAnswer) return c.believe();
        if (c.canPlaySelected) c.playSelected();
      },
      over: (c) => c.stage == BsStage.over,
      same: (c) => [c.game.hands, c.game.turn, c.game.phase, c.game.plays],
      moves: 8,
    );
  });
}

/// The app on [account]'s storage, as a launch builds it.
Widget launch(Account account) => DuelApp(account: account, setup: PlaySetup()..botCount = 1);

void launchTests() {
  testWidgets('a bot game is saved as it goes and reopens on launch, stake and all', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final store = MemoryStore();
    final account = Account(store: store);
    await tester.pumpWidget(launch(account));
    await tester.pumpAndSettle();
    await openFromHome(tester, 'connect4', 'Four in a Row');
    await tester.tap(find.byKey(const Key('stake 10')));
    await tester.pumpAndSettle();
    final before = account.balance;
    await tester.tap(find.byKey(const Key('play')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(account.balance, before - 10);
    expect(find.byType(RowScreen), findsOneWidget);
    // Whoever starts, a disc of yours goes in.
    for (
      var i = 0;
      i < 40 && ((account.botGame?['data'] as Map?)?['moves'] as List? ?? const []).length < 2;
      i++
    ) {
      await tester.tap(find.byKey(const Key('col 3')), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 500));
    }
    final saved = account.botGame!;
    expect(saved['game'], 'connect4');
    expect(saved['stake'], 10);
    final moves = [...(saved['data']! as Map)['moves']! as List];
    expect(moves, isNotEmpty);

    // The app closes and opens again: the same game, where it was, the
    // stake not taken twice.
    await tester.pumpWidget(const SizedBox());
    final again = Account(store: store);
    await tester.pumpWidget(launch(again));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(RowScreen), findsOneWidget);
    expect(again.balance, before - 10);
    final row = tester.state(find.byType(RowScreen));
    expect(row, isNotNull);
    expect(((again.botGame!['data']! as Map)['moves']! as List).take(moves.length), moves);

    // Leaving it settles the stake (a loss) and forgets the game.
    await tester.tap(find.byTooltip('Leave game'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('leave')));
    await tester.pumpAndSettle();
    expect(again.botGame, isNull);
    expect(again.stats('connect4').lost, 1);
    expect(again.balance, before - 10);
    expect(find.text('Pick a game'), findsOneWidget);
  });

  testWidgets('left for later: home offers that very game, and it goes on where it was', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final store = MemoryStore();
    final account = Account(store: store);
    await tester.pumpWidget(launch(account));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('jump back in')), findsNothing);
    Future<void> start() async {
      await openFromHome(tester, 'connect4', 'Four in a Row');
      await tester.tap(find.byKey(const Key('stake 10')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('play')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> drop() async {
      for (
        var i = 0;
        i < 40 && ((account.botGame?['data'] as Map?)?['moves'] as List? ?? const []).length < 2;
        i++
      ) {
        await tester.tap(find.byKey(const Key('col 3')), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    final before = account.balance;
    await start();
    await drop();
    await tester.tap(find.byTooltip('Leave game'));
    await tester.pumpAndSettle();
    await shot(tester, 'keep_for_later');
    await tester.tap(find.byKey(const Key('keep for later')));
    await tester.pumpAndSettle();
    expect(find.byType(RowScreen), findsNothing);
    expect(account.botGame, isNull);
    expect(account.stats('connect4').played, 0, reason: 'not over');
    expect(account.balance, before - 10, reason: 'the stake still rides');
    final moves = [...((account.kept['connect4']!['data']! as Map)['moves']! as List)];
    expect(moves, isNotEmpty);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('jump back in')), findsOneWidget);
    await shot(tester, 'jump_back_in');
    // Kept through a restart, and not opened by itself: you chose to leave.
    expect(Account(store: store).kept, contains('connect4'));

    // Its page offers it first; a new one asks (this one ends).
    await openFromHome(tester, 'connect4', 'Four in a Row');
    expect(find.byKey(const Key('continue kept')), findsOneWidget);
    await shot(tester, 'preview_kept');
    await tester.tap(find.byKey(const Key('play')));
    await tester.pumpAndSettle();
    expect(find.text('Start a new one?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('stay')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('continue kept')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(RowScreen), findsOneWidget);
    expect(account.balance, before - 10, reason: 'not taken twice');
    expect(account.kept, isEmpty);
    expect(((account.botGame!['data']! as Map)['moves']! as List).take(moves.length), moves);

    // Kept again, then home's own button.
    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.byTooltip('Leave game'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('keep for later')));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('continue connect4')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(RowScreen), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.byTooltip('Leave game'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('keep for later')));
    await tester.pumpAndSettle();

    // A new one after all: the open one counts as a loss, once.
    await openFromHome(tester, 'connect4', 'Four in a Row');
    await tester.tap(find.byKey(const Key('play')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('leave')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(RowScreen), findsOneWidget);
    expect(account.stats('connect4').lost, 1);
    expect(account.balance, before - 10);
    expect(account.kept, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets("in a party, the bot game waits: it isn't the party's", (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final account = Account()..partyId = 'p1';
    final c = RowController(difficulty: Difficulty.easy, rng: Random(1), pace: pace);
    account.saveBotGame({
      'game': 'connect4',
      'bots': 1,
      'difficulty': 'easy',
      'stake': 0,
      'opponents': 1,
      'data': c.snapshot(),
    });
    c.dispose();
    await tester.pumpWidget(launch(account));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(RowScreen), findsNothing);
    expect(account.botGame, isNotNull, reason: 'kept for later');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a finished game is not reopened', (tester) async {
    final account = Account();
    final c = RowController(difficulty: Difficulty.easy, rng: Random(1), pace: pace);
    account.saveBotGame({
      'game': 'connect4',
      'bots': 1,
      'difficulty': 'easy',
      'stake': 0,
      'opponents': 1,
      'data': c.snapshot(),
    });
    c.dispose();
    account.settle(
      gameId: 'connect4',
      stake: 0,
      outcome: Outcome.loss,
      opponents: 1,
      difficulty: Difficulty.easy,
    );
    expect(account.botGame, isNull);
  });
}

/// [screen] under a [BotGameSlot] for [game] (as the preview opens it).
Widget slotted(Account account, String game, Widget screen, {Map<String, Object?>? resume, int bots = 2}) =>
    AccountScope(
      account: account,
      child: MaterialApp(
        theme: Toon.theme(),
        home: BotGameScope(
          slot: BotGameSlot(
            account: account,
            game: game,
            bots: bots,
            difficulty: Difficulty.easy,
            resume: resume,
          ),
          child: screen,
        ),
      ),
    );

void tableTests() {
  testWidgets("Hold'em Sit & Go is saved after each hand and picks up with the same table", (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final account = Account();
    PokerScreen screen() => const PokerScreen(bots: 3, difficulty: Difficulty.easy, pace: 0.05, seed: 3);
    await tester.pumpWidget(slotted(account, 'holdem', screen(), bots: 3));
    await tester.pump();
    final first = account.botGame!;
    expect(first['game'], 'holdem');
    await poker.play(tester, hands: 2);
    final saved = account.botGame!;
    final data = (saved['data']! as Map).cast<String, Object?>();
    final table = (data['table']! as Map).cast<String, Object?>();
    expect(table['hands'], greaterThanOrEqualTo(1));
    final names = [...(table['names']! as List).skip(1)];

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(slotted(account, 'holdem', screen(), resume: data, bots: 3));
    await tester.pump();
    for (final n in names) {
      expect(find.text('$n'), findsWidgets);
    }
    final now = ((account.botGame!['data']! as Map)['table']! as Map).cast<String, Object?>();
    expect(now['stacks'], table['stacks']);
    expect(now['hands'], table['hands']);
  });

  testWidgets('a local Blackjack table reopens with its crowd', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final account = Account();
    final seated = LocalBjTables.at(0)[0];
    await tester.pumpWidget(
      AccountScope(
        account: account,
        child: MaterialApp(
          theme: Toon.theme(),
          home: BjScreen(table: bjTables.first, seated: seated, pace: 0.05, seed: 1),
        ),
      ),
    );
    await tester.pump();
    final saved = account.botGame!;
    expect(saved['game'], 'blackjack');
    expect(saved['table'], bjTables.first.id);
    final crowd = BjSitter.crowdFromJson(saved['seated']);
    expect(crowd.length, 5);
    expect(crowd[2], isNull);
    // Launch: the floor, then straight back to that table.
    final screen = savedBotGame(account)!;
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      AccountScope(
        account: account,
        child: MaterialApp(theme: Toon.theme(), home: screen),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(BjScreen), findsOneWidget);
    for (final s in crowd.nonNulls) {
      expect(find.text(s.persona.name), findsWidgets);
    }
    // Leaving the table forgets it.
    await tester.tap(find.byTooltip('Leave game'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(account.botGame, isNull);
  });

  testWidgets('a local cash table keeps your chips and reopens', (tester) async {
    final store = MemoryStore();
    final account = Account(store: store);
    account.cashIn(50);
    final table = LocalCashTables.at(0)[0];
    await tester.pumpWidget(
      AccountScope(
        account: account,
        child: MaterialApp(
          theme: Toon.theme(),
          home: CashScreen(table: table, buyIn: 50, pace: 0.05, seed: 1),
        ),
      ),
    );
    await tester.pump();
    expect(account.botGame?['game'], 'cash');
    final balance = account.balance;
    // The app closes: next launch the chips stay at the table...
    await tester.pumpWidget(const SizedBox());
    final again = Account(store: store);
    expect(again.cashTableChips, 50);
    expect(again.balance, balance);
    final screen = savedBotGame(again);
    expect(screen, isNotNull);
    // ...and a save that can't be used gives them back.
    again.saveBotGame({'game': 'cash', 'stake': 'nonsense'});
    expect(savedBotGame(again), isNull);
    expect(again.cashTableChips, isNull);
    expect(again.balance, balance + 50);
    expect(again.botGame, isNull);
  });
}
