import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/session/think_ahead.dart';
import 'package:duel/core/store/gameplay.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/home/connection_bar.dart';
import 'package:duel/features/store/difficulty_pick.dart';
import 'package:duel/features/store/store_screen.dart';
import 'package:duel/games/blitz/ui/blitz_screen.dart';
import 'package:duel/games/bot_game_route.dart';
import 'package:duel/games/bs/ui/bs_screen.dart';
import 'package:duel/games/crazy_eights/ui/eights_screen.dart';
import 'package:duel/games/hearts/ui/hearts_controller.dart';
import 'package:duel/games/hearts/ui/hearts_screen.dart';
import 'package:duel/games/liars/ui/liars_screen.dart';
import 'package:duel/games/spades/ui/spades_screen.dart';
import 'package:duel/games/sunk/ui/sunk_screen.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/thought.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/balance/duels.dart';
import 'screens.dart';

/// Thinks for [steps] steps; the more it thought, the higher its answer.
class _Count extends Thought<int> {
  _Count(this.steps);
  final int steps;
  int n = 0;

  @override
  int get best => n;

  @override
  bool step() {
    if (n >= steps) return false;
    n++;
    return true;
  }
}

Widget _app(Widget home, Account a, [PlaySetup? setup]) => AccountScope(
  account: a,
  child: PlaySetupScope(
    setup: setup ?? PlaySetup(),
    child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
  ),
);

/// Extra Hard: stronger than Hard, never late to its turn, and bought once.
void main() {
  test('a level this version has never heard of plays as Hard', () {
    expect(Difficulty.parse('extraHard'), Difficulty.extraHard);
    expect(Difficulty.parse('nightmare'), Difficulty.hard);
    expect(Difficulty.parse(null), Difficulty.normal);
    final bot = PartyBot.fromJson(const {'name': 'Pip', 'look': 'cap', 'difficulty': 'extraHard'});
    expect(bot.difficulty, Difficulty.extraHard);
    expect(PartyBot.fromJson(bot.toJson()).difficulty, Difficulty.extraHard);
  });

  test('it pays more than Hard', () {
    final pays = [for (final d in Difficulty.values) Account.winnings(100, 1, d)];
    expect(pays, [...pays]..sort());
    expect(pays.toSet(), hasLength(4));
  });

  // Small seeded samples, so a level that breaks shows up here; the real
  // numbers come from tool/balance/extra.dart. (Where luck decides most of
  // it, a handful of games only shows that it plays.)
  const samples = <String, (int players, int games, double atLeast)>{
    'row': (2, 4, 0.75),
    'goofspiel': (2, 12, 0.75),
    'hearts': (4, 12, 0.3),
    'spades': (4, 12, 0.55),
    'blitz': (2, 12, 0.55),
    'bank': (2, 40, 0.55),
    'liars': (2, 40, 0.5),
    'fish': (2, 30, 0.45),
    'sunk': (2, 40, 0.5),
    'bs': (2, 30, 0.4),
    'eights': (2, 12, 0),
    'farkle': (2, 10, 0),
    'blackjack': (2, 20, 0),
    'mahjong': (4, 6, 0),
    'holdem': (2, 4, 0),
    'draw': (2, 4, 0),
  };
  test('every game is in the list', () => expect(samples.keys.toSet(), duels.keys.toSet()));
  for (final MapEntry(key: game, value: (players, games, atLeast)) in samples.entries) {
    test('$game: Extra Hard against Hard', () {
      var won = 0.0;
      for (var i = 0; i < games; i++) {
        won += duels[game]!.$1(
          [Difficulty.extraHard, for (var p = 1; p < players; p++) Difficulty.hard],
          i % players,
          Random(4000 + i),
        );
      }
      expect(won / games, greaterThanOrEqualTo(atLeast), reason: '$won of $games');
    });
  }

  group('thinking in slices', () {
    testWidgets('plays what it came to when its time is up, once', (tester) async {
      final played = <int>[];
      ThinkAhead(_Count(1000), const Duration(milliseconds: 500), played.add);
      await tester.pump(const Duration(milliseconds: 400));
      expect(played, isEmpty);
      await tester.pump(const Duration(milliseconds: 200));
      expect(played, [1000]);
      await tester.pump(const Duration(seconds: 5));
      expect(played, hasLength(1));
    });

    testWidgets('never thinks for ever, and stops when told', (tester) async {
      final played = <int>[];
      ThinkAhead(_Count(1 << 40), const Duration(milliseconds: 20), played.add);
      final stopped = ThinkAhead(_Count(1 << 40), const Duration(milliseconds: 20), (_) => fail('stopped'));
      stopped.cancel();
      expect(stopped.isActive, isFalse);
      await tester.pump(const Duration(milliseconds: 30));
      expect(played, isEmpty);
      await tester.pump(ThinkAhead.overtime);
      expect(played.single, greaterThan(0));
    });
  });

  // ignore: prefer_const_declarations
  final d = Difficulty.extraHard;
  for (final MapEntry(key: name, value: screen) in {
    'blitz': BlitzScreen(bots: 3, difficulty: d),
    'bs': BsScreen(bots: 2, difficulty: d),
    'eights': EightsScreen(bots: 2, difficulty: d),
    'liars': LiarsScreen(bots: 2, difficulty: d),
    'spades': SpadesScreen(bots: 3, difficulty: d),
    'sunk': SunkScreen(bots: 2, difficulty: d),
  }.entries) {
    testWidgets('$name: a table of Extra Hard bots gets round to you', (tester) async {
      usePhone(tester, phones['small']!);
      await tester.pumpWidget(_app(screen, Account()));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    });
  }

  testWidgets('Hearts: the bots think about their pass once yours is in', (tester) async {
    final c = HeartsController(bots: 3, difficulty: d, rng: Random(5));
    for (var i = 0; i < 60 && !c.yourPick; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(c.yourPick, isTrue);
    for (final card in c.game.hands[0].take(3).toList()) {
      c.toggle(card);
    }
    c.pass();
    expect(c.yourPick, isFalse);
    for (var i = 0; i < 20 && c.stage == HeartsStage.passing; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(c.stage, HeartsStage.swapping);
    c.dispose();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the picker: locked until it is bought, then purple', (tester) async {
    usePhone(tester, phones['small']!);
    final a = Account(), setup = PlaySetup();
    a.setBalance(27000);
    await tester.pumpWidget(_app(const Scaffold(body: ConnectionBar()), a, setup));
    await tester.tap(find.byTooltip('Bot difficulty'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.lock_rounded), findsOneWidget);
    await shot(tester, 'level_menu');
    await tester.tap(find.byKey(const Key('level extraHard')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // The store, on its Gameplay shelf; nothing's chosen yet.
    expect(tester.widget<StoreScreen>(find.byType(StoreScreen)).tab, StoreTab.gameplay);
    expect(setup.difficulty, Difficulty.normal);
    expect(a.buyExtraHard(), isTrue);
    expect(a.balance, 2000);
    Navigator.of(tester.element(find.byType(StoreScreen))).pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(setup.difficulty, Difficulty.extraHard);
    expect(tester.widget<DifficultyButton>(find.byType(DifficultyButton)).value, Difficulty.extraHard);
    await shot(tester, 'level_on');
    await tester.tap(find.byTooltip('Bot difficulty'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.lock_rounded), findsNothing);
    await tester.tap(find.byKey(const Key('level easy')));
    await tester.pumpAndSettle();
    expect(setup.difficulty, Difficulty.easy);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a new level fades in: never a snap, no word ever grows, still under reduced motion', (
    tester,
  ) async {
    usePhone(tester, phones['small']!);
    final setup = PlaySetup();
    await tester.pumpWidget(_app(const Scaffold(body: ConnectionBar()), Account(), setup));
    final button = find.byType(DifficultyButton);
    final height = tester.getSize(button).height;
    // What's drawn, not what's asked for.
    Color colour() =>
        (tester
                    .widget<AnimatedContainer>(
                      find.descendant(of: button, matching: find.byType(AnimatedContainer)).first,
                    )
                    .decoration!
                as BoxDecoration)
            .color!;
    final was = colour();
    final old = setup.difficulty.label;
    // How tall a word is drawn, whatever stretches it.
    double drawn(String word) =>
        tester.getRect(find.descendant(of: button, matching: find.text(word))).height;
    final tall = drawn(old);
    setup.difficulty = Difficulty.extraHard;
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      if (find.descendant(of: button, matching: find.text(old)).evaluate().isNotEmpty) {
        expect(drawn(old), closeTo(tall, tall * 0.04), reason: 'it only fades');
      }
      await shot(tester, 'level_fade_$i');
    }
    expect(colour(), isNot(was));
    expect(colour(), isNot(difficultyColor(Difficulty.extraHard)), reason: 'on its way');
    expect(tester.getSize(button).height, height);
    await shot(tester, 'level_rolling');
    await tester.pumpAndSettle();
    expect(colour(), difficultyColor(Difficulty.extraHard));
    expect(tester.getSize(button).height, height);
    Motion.debugReduce = true;
    addTearDown(() => Motion.debugReduce = null);
    setup.difficulty = Difficulty.easy;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(colour(), difficultyColor(Difficulty.easy));
  });

  testWidgets('every button fades to a new word; a number in it just counts', (tester) async {
    usePhone(tester, phones['small']!);
    var word = 'Start';
    late StateSetter set;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, s) {
              set = s;
              return ToonButton(
                onPressed: () {},
                child: FittedBox(child: Text(word)),
              );
            },
          ),
        ),
      ),
    );
    set(() => word = 'Deal · 40');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('Start'), findsOneWidget, reason: 'on its way out');
    await tester.pumpAndSettle();
    expect(find.text('Start'), findsNothing);
    set(() => word = 'Deal · 1,250');
    await tester.pump();
    expect(find.text('Deal · 40'), findsNothing);
    expect(find.text('Deal · 1,250'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('another player without it: the bar is not left on Extra Hard', (tester) async {
    usePhone(tester, phones['small']!);
    final a = Account()..setBalance(30000), setup = PlaySetup();
    await tester.pumpWidget(DuelApp(account: a, setup: setup));
    expect(a.buyExtraHard(), isTrue);
    setup.difficulty = Difficulty.extraHard;
    a.name = 'Luca';
    expect(setup.difficulty, Difficulty.extraHard);
    a.giveBack(extraHard);
    expect(setup.difficulty, Difficulty.hard);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a game saved on Extra Hard comes back on it', (tester) async {
    final a = Account();
    final c = HeartsController(bots: 3, difficulty: d, rng: Random(5));
    final saved = c.snapshot();
    c.dispose();
    a.saveBotGame({
      'game': 'hearts',
      'bots': 3,
      'stake': 0,
      'opponents': 3,
      'difficulty': d.name,
      'data': saved,
    });
    final screen = savedBotGame(a);
    expect(screen, isNotNull);
    await tester.pumpWidget(_app(screen!, a));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<HeartsScreen>(find.byType(HeartsScreen)).difficulty, d);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
