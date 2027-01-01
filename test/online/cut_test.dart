import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'storm.dart';

/// Every online game, with one phone's line cut at one step after another:
/// the move that's then on its way never arrives, or its answer doesn't, for
/// five seconds or for two minutes. The game must go on, both for the
/// others meanwhile and for the one who's back, and end.
///
/// `CUT_STEP=1 flutter test test/online/cut_test.dart` cuts at every step
/// (several minutes), `CUT_GAME=holdem` for one game.
void main() {
  final every = int.parse(Platform.environment['CUT_STEP'] ?? '60');
  final only = Platform.environment['CUT_GAME'];
  for (final game in Storm.games) {
    if (only != null && game != only) continue;
    test('$game: the line cut at every ${every == 1 ? '' : '$every. '}step', () {
      final bad = <String>[];
      var steps = 1;
      for (var at = 1; at <= steps && at <= 120; at += every) {
        for (final (how, secs) in [('out', 5), ('back', 5), ('out', 120), ('back', 120)]) {
          fakeAsync((time) {
            final s = Storm(at * 7 + secs, time, people: game == 'hearts' ? 3 : 2);
            s.beginPlain();
            final v = s.cutDuring(game, at: at, answer: how == 'back', seconds: secs);
            if (v > steps) steps = v;
            for (final w in s.wrong) {
              bad.add('step $at, $how, $secs s: $w');
            }
            s.close();
          });
        }
      }
      expect(bad, isEmpty, reason: bad.take(12).join('\n'));
    }, timeout: Timeout.none);
  }
}
