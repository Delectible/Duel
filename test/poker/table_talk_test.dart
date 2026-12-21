import 'dart:math';

import 'package:duel/games/poker/ui/table_talk.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test("a bot's line on its move never just names the move (the seat's badge does)", () {
    final rng = Random(1);
    final names = RegExp(r'\b(all[ -]?in|fold|raise)\b', caseSensitive: false);
    for (final style in BotStyle.values) {
      for (final talk in [Talk.allIn, Talk.bigRaise, Talk.fold]) {
        for (var i = 0; i < 40; i++) {
          final line = talkLine(style, talk, rng);
          expect(names.hasMatch(line), isFalse, reason: '$style $talk: "$line"');
        }
      }
    }
  });

  test('every bot has a word for every moment, the tournament\'s too', () {
    final rng = Random(2);
    for (final style in BotStyle.values) {
      for (final talk in Talk.values) {
        expect(talkLine(style, talk, rng), isNotEmpty, reason: '$style $talk');
      }
    }
  });
}
