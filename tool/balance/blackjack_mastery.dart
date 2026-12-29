// ignore_for_file: avoid_print
// How often a sitting does each of blackjack's mastery tasks any good, and
// how many sittings each takes, for three players at a Hard table (a casual
// one, the book, the book and the count), 25 rounds a sitting.
//
//   flutter test tool/balance/blackjack_mastery.dart
import 'dart:math';

import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel/games/blackjack/bj_notes.dart';
import 'package:duel_engine/blackjack/bj_bot.dart';
import 'package:duel_engine/blackjack/bj_tables.dart';
import 'package:duel_engine/blackjack/blackjack.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sittings each task takes', () {
    const sittings = 1500, rounds = 25;
    final t = bjTables[2];
    final players = <String, BjBot?>{
      'casual': BjBot(style: BjStyle.gut, difficulty: Difficulty.normal, rng: Random(1)),
      'book': null,
      'counts': BjBot(style: BjStyle.bookie, difficulty: Difficulty.extraHard, rng: Random(1)),
    };
    final games = <String, List<GameRecap>>{};
    players.forEach((name, bot) {
      final rng = Random(5), shoe = Shoe(rng, decks: t.onlineRules.decks), out = games[name] = <GameRecap>[];
      for (var g = 0; g < sittings; g++) {
        final s = BjSession();
        final length = name == 'casual' ? 15 : (g % 5 == 0 ? 80 : rounds);
        for (var i = 0; i < length; i++) {
          if (shoe.due) shoe.shuffle();
          final bet =
              bot?.bet(min: t.min, max: t.max, chips: 1 << 30, trueCount: shoe.trueCount) ?? t.min * 2;
          s.yourBet(bet, shoe.trueCount);
          final r = BjRound(shoe: shoe, bets: [bet], rules: t.onlineRules);
          if (r.insuring) {
            final yes = bot?.insure(shoe.trueCount) ?? false;
            s.insured(yes, trueCount: shoe.trueCount);
            r.insure({if (yes) 0});
          }
          while (r.playing) {
            // (The book's moves: the tasks go by it, not by the count.)
            final m = name == 'casual'
                ? bot!.decide(r.current, r.upCard, r.moves())
                : bjBook(r.current, r.upCard, r.moves());
            s.decided(r.current, r.upCard, r.moves(), m, count: shoe.trueCount, rules: t.onlineRules);
            r.act(m);
          }
          s.settled(r, 0, [null]);
        }
        out.add(s.recap(me: const Persona.you(), money: (n) => '$n', difficulty: t.difficulty)!);
      }
    });
    for (final (l, layer) in const BjNotes().mastery.indexed) {
      for (final task in layer) {
        final line = StringBuffer('${l + 1} ${task.text.padRight(62)}');
        games.forEach((name, all) {
          var clears = 0, had = 0, helped = 0;
          for (final g in all) {
            if (task.count(g, PlayRecord()) > 0) helped++;
            had = task.after(had, g, PlayRecord());
            if (had >= task.need) {
              clears++;
              had = 0;
            }
          }
          final each = clears == 0 ? 'never' : (sittings / clears).toStringAsFixed(1);
          line.write('$name ${(helped * 100 / sittings).round()}% $each  ');
        });
        print(line);
      }
    }
  });
}
