import 'dart:math';

import 'package:duel/core/session/away.dart';
import 'package:duel/games/bank/ui/bank_controller.dart';
import 'package:duel/games/farkle/ui/farkle_controller.dart';
import 'package:duel/games/goofspiel/ui/gops_controller.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Leaving a game mid-way leaves nothing running: every timer a game's
/// controller set is cancelled when it's disposed (a test fails on any
/// timer still pending at its end).
void main() {
  tearDown(() => Away.set(false));

  testWidgets('Farkle: left while a bot picks its dice, no pick lands later', (tester) async {
    for (var seed = 0; seed < 6; seed++) {
      final c = FarkleController(bots: 2, difficulty: Difficulty.normal, rng: Random(seed));
      var waited = 0;
      while (!(c.phase == FarklePhase.choosing && c.game.turn != 0) && waited < 120000) {
        if (c.game.turn == 0 && c.phase == FarklePhase.ready) break; // your roll: nothing pending
        await tester.pump(const Duration(milliseconds: 100));
        waited += 100;
      }
      c.dispose();
    }
  });

  testWidgets('Farkle, Bank! and Goofspiel disposed at any moment leave no timers', (tester) async {
    for (final ms in [200, 900, 2300, 4700]) {
      final controllers = <ChangeNotifier>[
        FarkleController(bots: 2, difficulty: Difficulty.normal, rng: Random(ms)),
        BankController(bots: 3, difficulty: Difficulty.normal, rounds: 10, rng: Random(ms)),
        GopsController(bots: 2, difficulty: Difficulty.normal, rng: Random(ms)),
      ];
      await tester.pump(Duration(milliseconds: ms));
      for (final c in controllers) {
        c.dispose();
      }
    }
  });

  testWidgets('a game left while the app is away lets go of it', (tester) async {
    final before = Away.waiting;
    final c = BankController(bots: 3, difficulty: Difficulty.normal, rounds: 10, rng: Random(1));
    Away.set(true);
    await tester.pump(const Duration(seconds: 5));
    c.dispose();
    expect(Away.waiting, before, reason: 'nothing waits for the app to come back to a closed game');
  });
}
