import 'dart:convert';
import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/poker/lounge/lounge_play.dart';
import 'package:duel/games/poker/ui/lounge_games.dart';
import 'package:duel/games/poker/ui/poker_controller.dart';
import 'package:duel/games/poker/ui/poker_screen.dart';
import 'package:duel/games/poker/ui/rivals.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel_engine/poker/show_off.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

/// A poker game left mid-way and picked up again: what the table had seen
/// is still known, the boss has something new to say, and each lounge page
/// offers its own game only. And bots who show what they had.
void main() {
  PokerController boss({Map<String, Object?>? saved, int seed = 5}) => PokerController(
    bots: 3,
    difficulty: Difficulty.easy,
    pace: 0.02,
    rng: Random(seed),
    rival: Boss.ladder.first.rival,
    boss: Boss.ladder.first,
    rivalRecord: (theirs: 1, yours: 0),
    saved: saved,
  );

  /// Plays (calling along) until [done].
  Future<void> play(WidgetTester tester, PokerController c, bool Function() done) async {
    for (var i = 0; i < 20000 && !done() && c.phase != TablePhase.finished; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      if (c.phase == TablePhase.shuffle) {
        c.shuffleDeck();
        c.deal();
      } else if (c.yourTurn) {
        c.act(c.hand!.legalMoves().canCheck ? const Move.check() : const Move.fold());
      } else if (c.waitingForYou) {
        c.nextHand();
      }
    }
  }

  testWidgets('reads, the last hands and your decisions come back with the game', (tester) async {
    final c = boss();
    Map<String, Object?>? table, notes;
    c.afterHand = () {
      // As the account keeps them: through JSON.
      table = (jsonDecode(jsonEncode(c.snapshot())) as Map).cast<String, Object?>();
      notes = (jsonDecode(jsonEncode(c.notes())) as Map).cast<String, Object?>();
    };
    c.start();
    expect(table!['hands'], 0, reason: 'saved from the start');
    await play(tester, c, () => (table!['hands']! as int) >= 5);
    expect(notes!['reads'], hasLength(4));
    c.dispose();
    await tester.pump(const Duration(seconds: 1));

    final again = boss(saved: table)..takeNotes(notes);
    expect(again.reads.players[0].hands, table!['hands'], reason: 'no hand counted twice');
    expect(again.reads.players[Boss.seat].hands, greaterThan(0));
    expect(again.reads.history, hasLength(table!['hands']! as int));
    expect(jsonEncode(again.notes()), jsonEncode(notes), reason: 'nothing lost, nothing added');
    again.dispose();

    // Notes that make no sense don't stop the game.
    final odd = boss(saved: table)
      ..takeNotes({
        'names': ['x'],
        'reads': 3,
      });
    expect(odd.reads.players[0].hands, 0);
    odd.dispose();
  });

  testWidgets('back at the table: the boss talks about the game, never the same line twice running', (
    tester,
  ) async {
    final first = boss();
    final table = first.snapshot();
    first.dispose();
    final r = Boss.ladder.first.rival;
    Map<String, Object?>? notes;
    String? last;
    for (var k = 0; k < 12; k++) {
      final c = boss(saved: table)..takeNotes(notes);
      c.afterHand = () => notes = c.notes();
      c.start();
      final line = c.talk[Boss.seat]!.text;
      // (Lou starts with more chips than you.)
      expect([...r.back, ...r.backAhead], contains(line));
      expect(line, isNot(last));
      last = line;
      c.dispose();
      await tester.pump(const Duration(seconds: 8));
    }
  });

  test('every boss and rival has enough to say when you come back', () {
    for (final r in [...Rival.all, for (final b in Boss.ladder) b.rival]) {
      expect(r.back.length, greaterThanOrEqualTo(3), reason: r.name);
      expect(r.backAhead.length, greaterThanOrEqualTo(2), reason: r.name);
      expect(r.backBehind.length, greaterThanOrEqualTo(2), reason: r.name);
      expect(r.again, isNotEmpty, reason: r.name);
    }
  });

  testWidgets('a boss game waiting: only the Boss Tables offer it, and tournaments stay open', (
    tester,
  ) async {
    usePhone(tester, phones['pixel9pro']!);
    final store = MemoryStore();
    final account = Account(store: store)..setBalance(5000);
    final c = boss();
    account.saveLoungeGame('bosses', LoungeGame.boss(Boss.ladder.first).save(c.snapshot(), 200));
    c.dispose();
    Widget app(Account a, Widget home) => AccountScope(
      key: UniqueKey(),
      account: a,
      child: MaterialApp(theme: Toon.theme(), home: home),
    );
    await tester.pumpWidget(app(account, const TournamentScreen()));
    await tester.pump();
    expect(find.byKey(const Key('lounge continue')), findsNothing);
    expect(find.text('Finish your game first'), findsNothing);
    expect(tester.widget(find.byKey(const Key('play regular'))), isNot(isA<Text>()));
    await tester.pumpWidget(app(account, const BossTablesScreen()));
    await tester.pump();
    expect(find.byKey(const Key('lounge continue')), findsOneWidget);

    // One of each, kept apart, through a save; an older single save too.
    account.saveLoungeGame('tournament', {
      'kind': 'tournament',
      'tier': 'regular',
      'stake': 500,
      'game': <String, Object?>{},
    });
    final read = Account(store: MemoryStore()..data = store.data);
    expect(read.loungeGame('bosses')!['boss'], 'Lucky Lou');
    expect(read.loungeGame('bosses')!.containsKey('tourney'), isFalse);
    expect(read.loungeGame('tournament')!['stake'], 500);
    read.saveLoungeGame('bosses', null);
    expect(read.loungeGame('tournament')!['tier'], 'regular');
  });

  test('the cocky ones show off most, the quiet ones hardly ever', () {
    expect(cockiness(BotStyle.maniac), greaterThan(cockiness(BotStyle.shark)));
    expect(cockiness(BotStyle.bully), greaterThan(cockiness(BotStyle.grinder)));
    expect(cockiness(BotStyle.grinder), greaterThan(cockiness(BotStyle.nit)));
    expect(cockiness(BotStyle.fish), lessThan(0.1));
  });

  testWidgets('a bot everyone folded to turns its cards up now and then, and the table remembers', (
    tester,
  ) async {
    var folded = 0, shown = 0;
    for (var seed = 1; seed < 12 && shown < 2; seed++) {
      final c = PokerController(bots: 5, difficulty: Difficulty.normal, pace: 0.02, rng: Random(seed))
        ..start();
      var no = -1;
      var up = false;
      await play(tester, c, () {
        final h = c.hand;
        if (h?.result?.showdown == false && c.phase == TablePhase.payout && h!.showable != null) {
          final seat = c.game.handSeats[h.showable!];
          if (no != c.handNumber) {
            no = c.handNumber;
            up = false;
            if (seat != 0) folded++;
          }
          if (seat != 0 && !up && c.revealed.contains(seat)) {
            up = true;
            shown++;
            expect(c.reads.history.last.shown, contains(seat), reason: 'in the hand history');
          }
        }
        return shown >= 2;
      });
      c.dispose();
      await tester.pump(const Duration(seconds: 1));
    }
    expect(shown, greaterThanOrEqualTo(1));
    expect(shown, lessThan(folded), reason: 'now and then, not always');
  });
}
