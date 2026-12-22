import 'package:duel/core/account/account.dart';
import 'package:duel/core/account/profile_merge.dart';
import 'package:duel/core/account/stake.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel/core/recap/streak.dart';
import 'package:duel/core/table/table_bits.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

GameRecap game({required bool won, String id = 'spades', String title = 'Spades', bool drawn = false}) =>
    GameRecap(
      gameId: id,
      title: title,
      difficulty: Difficulty.normal,
      drawn: drawn,
      players: [
        RecapPlayer(who: const Persona.you(), place: won ? 1 : 2, you: true, line: '252 pts'),
        RecapPlayer(who: Persona.bot('Crumpet', Look.cap), place: won ? 2 : 1, line: '180 pts'),
      ],
    );

RunNote? play(Account a, bool won, {String id = 'spades', String title = 'Spades', bool drawn = false}) {
  final g = game(won: won, id: id, title: title, drawn: drawn);
  a.recordGame(g);
  return g.note;
}

void main() {
  tearDown(() {
    LateNight.on = false;
    LateNight.forget();
    Motion.debugReduce = null;
  });

  test('wins in a row: nothing until three, then more at five and at ten', () {
    final a = Account();
    final levels = [for (var i = 0; i < 11; i++) play(a, true)?.level ?? 0];
    expect(levels, [0, 0, 1, 1, 2, 2, 2, 2, 2, 3, 3]);
  });

  test('a run over several games counts too, and a loss or a draw ends it', () {
    final a = Account();
    play(a, true);
    play(a, true, id: 'bs', title: 'BS');
    final n = play(a, true, id: 'farkle', title: 'Farkle')!;
    expect(n.text, 'Three wins running, whatever the game.');
    expect(play(a, true, drawn: true), isNull);
    expect(a.notebook.run, 0);
    play(a, true);
    play(a, false);
    expect(a.notebook.run, -1);
  });

  test('losing: one kind line at four and at seven, silence otherwise, never a flourish', () {
    final a = Account();
    final notes = [for (var i = 0; i < 12; i++) play(a, false)];
    expect(
      [
        for (final (i, n) in notes.indexed)
          if (n != null) i + 1,
      ],
      [4, 7],
    );
    for (final n in notes.nonNulls) {
      expect(n.level, 0);
      expect(n.text.toLowerCase(), isNot(matches(RegExp('los|bad|worst|again'))));
    }
  });

  test('the run is saved, and two devices keep the one that has played more', () {
    final b = Notebook()
      ..write(game(won: true))
      ..write(game(won: true));
    expect((Notebook()..load(b.toJson())).run, 2);
    final one = Notebook()..write(game(won: false));
    Object? run(Notebook x, Notebook y) =>
        (ProfileMerge.merge({'book': x.toJson()}, {'book': y.toJson()})['book']! as Map)['run'];
    expect(run(b, one), 2);
    expect(run(one, b), 2);
  });

  test('late at night: the time, once a night, and never in a test by itself', () {
    final two = DateTime(2026, 12, 22, 2, 5);
    expect(LateNight.note(two), isNull, reason: 'off until the real app turns it on');
    LateNight.on = true;
    expect(LateNight.note(DateTime(2026, 12, 22, 14)), isNull);
    expect(LateNight.note(two)!.text, "It's 2:05 am. One more, then.");
    expect(LateNight.note(two.add(const Duration(hours: 1))), isNull);
    expect(LateNight.note(two.add(const Duration(days: 1))), isNotNull);
  });

  Future<void> show(WidgetTester t, Account a, GameRecap g) => t.pumpWidget(
    AccountScope(
      account: a,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: Toon.theme(),
        home: Scaffold(
          body: Stack(
            children: [
              const Positioned.fill(child: FeltPanel()),
              GameOverCard(
                face: const Persona.you(),
                title: 'You won!',
                subtitle: '252 to 180',
                ticket: StakeTicket(
                  account: a,
                  gameId: 'spades',
                  stake: 0,
                  opponents: 1,
                  difficulty: Difficulty.normal,
                ),
                won: g.youWon,
                recap: g,
                onAgain: () {},
                onLeave: () {},
              ),
            ],
          ),
        ),
      ),
    ),
  );

  for (final MapEntry(key: phone, value: size) in phones.entries) {
    for (final (wins, level) in [(2, 0), (3, 1), (5, 2), (12, 3)]) {
      testWidgets('$phone: the end card after $wins wins', (t) async {
        usePhone(t, size);
        final a = Account();
        for (var i = 1; i < wins; i++) {
          play(a, true);
        }
        await show(t, a, game(won: true));
        await t.pumpAndSettle();
        expect(find.byKey(Key('run level $level')), level == 0 ? findsNothing : findsOneWidget);
        expect(t.binding.transientCallbackCount, 0, reason: 'still once it has played');
        expect(t.takeException(), isNull);
        await shot(t, 'streak_${wins}_$phone');
      });
    }
  }

  testWidgets('a kind word after four losses; reduced motion shows the ribbon at once', (t) async {
    usePhone(t, phones['small']!);
    final a = Account();
    for (var i = 0; i < 3; i++) {
      play(a, false);
    }
    await show(t, a, game(won: false));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('run note')), findsOneWidget);
    await shot(t, 'four_losses');

    Motion.debugReduce = true;
    final b = Account();
    for (var i = 0; i < 4; i++) {
      play(b, true);
    }
    await t.pumpWidget(const SizedBox());
    await show(t, b, game(won: true));
    await t.pump();
    await t.pump();
    final ribbon = find.byKey(const Key('run level 2'));
    expect(ribbon, findsOneWidget);
    for (final e in find.descendant(of: ribbon, matching: find.byType(Transform)).evaluate()) {
      expect((e.widget as Transform).transform.getMaxScaleOnAxis(), 1, reason: 'no popping in');
    }
  });
}
