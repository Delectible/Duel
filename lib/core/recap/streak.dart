import 'package:duel_engine/cards.dart';
import 'package:flutter/material.dart';

import '../account/account.dart';
import '../cards/card_view.dart';
import '../theme/toon.dart';
import 'recap.dart';

/// A line at the top of the recap that isn't about this game: a run of
/// wins ([level] 1 to 3, the flourish growing with it), or ([level] 0) a
/// quiet word.
class RunNote {
  const RunNote(this.text, {this.level = 0, this.wins = 0});

  final String text;
  final int level;

  /// How long the run is (0: not a run of wins).
  final int wins;
}

const _words = ['', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten'];
String _count(int n) => n < _words.length ? _words[n] : '$n';

/// How big a flourish [wins] in a row earns: none under three, then 1, 2
/// from five and 3 from ten.
int runLevel(int wins) => wins >= 10
    ? 3
    : wins >= 5
    ? 2
    : wins >= 3
    ? 1
    : 0;

/// What to say about how it's been going, if anything. [streak]: wins in a
/// row at [title]; [run]: over every game, wins in a row (below zero:
/// losses). A long losing run gets one dry, kind line at four and at
/// seven, and is otherwise left alone.
RunNote? runNote(String title, {required int streak, required int run}) {
  // Your run at this game says more than the same run over everything.
  if (runLevel(streak) > 0 && streak >= run) {
    return RunNote(
      switch (streak) {
        5 => 'Five in a row at $title. People will talk.',
        10 => 'Ten in a row at $title. Nobody will believe you.',
        _ => '${_count(streak)} in a row at $title.',
      },
      level: runLevel(streak),
      wins: streak,
    );
  }
  if (runLevel(run) > 0) {
    return RunNote('${_count(run)} wins running, whatever the game.', level: runLevel(run), wins: run);
  }
  return switch (run) {
    -4 => const RunNote('The table owes you one.'),
    -7 => const RunNote('Luck is late. It usually turns up.'),
    _ => null,
  };
}

/// Between midnight and five: the time, once a night. Only in the real app
/// ([on], set by main.dart), so tests read the same at any hour.
abstract final class LateNight {
  static var on = false;
  static String? _said;

  static RunNote? note(DateTime now) {
    final night = '${now.year}-${now.month}-${now.day}';
    if (!on || now.hour >= 5 || _said == night) return null;
    _said = night;
    final time = '${now.hour == 0 ? 12 : now.hour}:${now.minute.toString().padLeft(2, '0')} am';
    return RunNote("It's $time. One more, then.");
  }

  @visibleForTesting
  static void forget() => _said = null;
}

/// [GameRecap.note] at the top of the recap: a run of wins on a ribbon with
/// a suit popping in for each win (gold from five, a medal from ten), or a
/// quiet line. Nothing when there's nothing to say; it moves once, then
/// it's still.
class RunLine extends StatelessWidget {
  const RunLine(this.recap, {super.key});

  final GameRecap recap;

  /// The most suits on the ribbon: from there the number does the talking.
  static const most = 5;

  @override
  Widget build(BuildContext context) {
    // Written down a frame after the card shows: the account says when.
    AccountScope.maybeOf(context);
    final n = recap.note;
    if (n == null) return const SizedBox.shrink();
    if (n.level == 0) {
      return Padding(
        key: const Key('run note'),
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          n.text,
          textAlign: TextAlign.center,
          style: Toon.text(13, weight: FontWeight.w600, color: Toon.muted),
        ),
      );
    }
    final gold = n.level >= 2;
    final bg = gold ? Toon.yellow : Toon.card;
    final pips = n.wins < most ? n.wins : most;
    return Container(
      key: Key('run level ${n.level}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: Toon.box(bg, radius: 12, shadow: gold ? 3 : 2),
      child: RepaintBoundary(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          // After the card has landed.
          duration: Motion.of(Duration(milliseconds: 700 + 90 * pips)),
          builder: (context, t, words) {
            // Each suit springs up after the one before it.
            Widget pop(int i, Widget child) {
              final total = 700 + 90 * pips;
              final at = (300 + 90 * i) / total;
              final k = ((t - at) / (1 - at) * 1.6).clamp(0.0, 1.0);
              return Transform.scale(scale: Curves.easeOutBack.transform(k), child: child);
            }

            return Row(
              children: [
                for (var i = 0; i < pips; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 2),
                    child: pop(
                      i,
                      SuitIcon(
                        const [Suit.spades, Suit.hearts, Suit.clubs, Suit.diamonds][i % 4],
                        size: 13,
                        color: gold ? Toon.inkLight : null,
                      ),
                    ),
                  ),
                if (n.level >= 3)
                  pop(pips, const Icon(Icons.workspace_premium_rounded, size: 18, color: Toon.inkLight)),
                const SizedBox(width: 6),
                Expanded(child: words!),
              ],
            );
          },
          child: Text(
            n.text,
            style: Toon.text(13.5, weight: FontWeight.w800, color: gold ? Toon.inkLight : null),
          ),
        ),
      ),
    );
  }
}
