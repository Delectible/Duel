import 'dart:convert';
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel/core/session/bot_game_save.dart';
import 'package:duel/games/crazy_eights/ui/eights_controller.dart';
import 'package:flutter_test/flutter_test.dart';

/// A save as it comes back from the phone's storage (JSON text).
Map<String, Object?> stored(Resumable c) => (jsonDecode(jsonEncode(c.snapshot())) as Map).cast<String, Object?>();

/// Pumps [c]'s game along, making your move with [you] whenever it can,
/// until [done] (or [frames] run out).
Future<void> drive(WidgetTester tester, void Function() you, bool Function() done, {int frames = 4000}) async {
  for (var i = 0; i < frames && !done(); i++) {
    you();
    await tester.pump(const Duration(milliseconds: 20));
  }
}

int moves(Resumable c) => ((c.snapshot()?['moves'] as List?) ?? const []).length;

void main() {
  testWidgets('Crazy Eights picks up where it was', (tester) async {
    EightsController make({Map<String, Object?>? saved}) =>
        EightsController(bots: 2, difficulty: Difficulty.normal, rng: Random(4), pace: 0.05, saved: saved);
    void you(EightsController c) {
      if (c.phase == EightsPhase.pickSuit) return c.chooseSuit(c.pendingEight!.suit);
      if (!c.yourTurn) return;
      if (c.yourPlayable.isNotEmpty) return c.play(c.yourPlayable.first);
      if (c.game.canDraw) return c.draw();
      c.pass();
    }

    final a = make();
    await drive(tester, () => you(a), () => moves(a) >= 9);
    final save = stored(a);
    final b = make(saved: save);
    expect(b.personas.map((p) => p.name), a.personas.map((p) => p.name));
    expect(b.game.hands, a.game.hands);
    expect(b.game.turn, a.game.turn);
    expect(b.game.top, a.game.top);
    a.dispose();
    await drive(tester, () => you(b), () => b.phase == EightsPhase.over);
    expect(b.game.isOver, isTrue);
    expect(b.snapshot(), isNull);
    b.dispose();
  });
}
