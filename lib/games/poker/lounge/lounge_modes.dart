import 'package:duel_engine/poker/poker_hand.dart' show PokerVariant;
import 'package:flutter/material.dart';

import '../../../core/account/account.dart';
import '../../../core/theme/desktop.dart';
import '../../../core/theme/poker_room.dart';
import '../../../core/theme/toon.dart';
import '../../../core/web/desktop.dart';
import 'lounge_kit.dart';

/// The Poker Lounge's own look: the back room of Duel. Deep navy and felt
/// green under a warm lamp, gold trim; the same chunky buttons and font.
/// Playing five-card draw the light's red ([PokerRoom]): burgundy for the
/// navy, crimson for the felt. Those are getters, so never in a `const`.
abstract final class Lounge {
  static Color get navy => PokerRoom.mix(const Color(0xFF14213D), const Color(0xFF3A0F1C));
  static Color get night => PokerRoom.mix(const Color(0xFF0E1830), const Color(0xFF260812));
  static Color get felt => PokerRoom.mix(const Color(0xFF1F6B4E), const Color(0xFF9A2A3A));
  static Color get glow => PokerRoom.mix(const Color(0xFF2B3F6B), const Color(0xFF7E2436));
  static const gold = Color(0xFFF2C14E);
  static const lamp = Color(0xFFFFE8A3);
  static const cream = Color(0xFFF7F1E3);
  static Color get dim => PokerRoom.mix(const Color(0xFFB9C2D6), const Color(0xFFE2C1C6));
  static Color get panel => PokerRoom.mix(const Color(0xFF22325A), const Color(0xFF5C1B2B));
  static const ruby = Color(0xFFE0525E);
  static const sky = Color(0xFF5B9BF0);

  /// [ruby] as words on a panel: it has to read on red too.
  static Color get loss => PokerRoom.mix(ruby, const Color(0xFFFF9C93));

  /// Second and third place; the wood of a frame, of a table's rail.
  static const silver = Color(0xFFD7DEE8);
  static const bronze = Color(0xFFD08A4E);
  static const wood = Color(0xFF6B4A2B);
  static const rail = Color(0xFF8A5A2B);
}

/// One way to play in the lounge. Sit & Go is the Hold'em game the app
/// already has; the others are explained here so the direction is agreed
/// before they're built.
class LoungeMode {
  const LoungeMode({
    required this.id,
    required this.name,
    required this.tagline,
    required this.icon,
    required this.color,
    required this.how,
    this.line = '',
    this.steps = const [],
    this.open = false,
  });

  final String id;
  final String name;
  final String tagline;
  final IconData icon;
  final Color color;

  /// How it works, a few lines.
  final List<String> how;

  /// What to expect, on its page: a sentence and three steps.
  final String line;
  final List<(IconData, String, String)> steps;

  /// Playable now.
  final bool open;

  static const sitAndGo = LoungeMode(
    id: 'sitgo',
    name: 'Sit & Go',
    tagline: 'Everyone starts even. It doesn\'t last.',
    icon: Icons.style_rounded,
    color: Lounge.gold,
    open: true,
    line: 'One table, even chips. Play until somebody has them all.',
    steps: [
      (Icons.event_seat_rounded, 'Sit down', '1,500 chips each'),
      (Icons.trending_up_rounded, 'Hold on', 'The blinds keep going up'),
      (Icons.emoji_events_rounded, 'Win', 'Last one with chips'),
    ],
    how: [],
  );

  static const cash = LoungeMode(
    id: 'cash',
    name: 'Cash Games',
    tagline: 'Pull up a chair at a table that never closes.',
    icon: Icons.paid_rounded,
    color: Lounge.gold,
    open: true,
    line: 'Poker for as long as you like, at tables that never close.',
    steps: [
      (Icons.event_seat_rounded, 'Sit down', 'Your balance is your chips'),
      (Icons.style_rounded, 'Play', 'As many hands as you want'),
      (Icons.payments_rounded, 'Cash out', 'Keep what\'s in front of you'),
    ],
    how: [
      'One table at each stake, always running. Anyone with Duel can sit down, so friends can join you.',
      'You play with your own balance: 50 to 100 big blinds to sit down, and you can top up between hands.',
      'The Kitchen Table has no blinds. Everyone is dealt in; before the flop, put in 5 to play the hand.',
      'Cash out whenever you like. What you\'ve bet in a hand stays in the pot.',
      'A table opens once your balance covers its full buy-in. Higher stakes, tougher bots.',
      'No connection? The tables play on this phone instead (Local).',
    ],
  );

  static const tournament = LoungeMode(
    id: 'tournament',
    name: 'Tournament',
    tagline: 'Eighteen players, three tables, one champion.',
    icon: Icons.emoji_events_rounded,
    color: Lounge.sky,
    open: true,
    line: 'Eighteen players, three tables, one champion.',
    steps: [
      (Icons.confirmation_number_rounded, 'Buy in', 'Everyone gets the same chips'),
      (Icons.trending_up_rounded, 'Survive', 'Tables break up as players go'),
      (Icons.payments_rounded, 'Get paid', 'The top three share the pool'),
    ],
    how: [
      'You and 17 bots at three tables of six. The blinds go up together at every table.',
      'As players go out, tables break up. The last six meet at the final table.',
      'First gets half the pool, second 30%, third 20%.',
      'Leave and your chips are blinded away. Close the app and you pick up where you left off.',
      'Going all the way takes 20 to 30 minutes.',
    ],
  );

  static const bosses = LoungeMode(
    id: 'bosses',
    name: 'Boss Tables',
    tagline: 'Five sharks. Learn their habits.',
    icon: Icons.local_fire_department_rounded,
    color: Lounge.ruby,
    open: true,
    line: 'Five sharks, one ladder. Each has a habit you can learn to beat.',
    steps: [
      (Icons.local_fire_department_rounded, 'Challenge', 'Pay the stake to sit down'),
      (Icons.visibility_rounded, 'Outlast', 'Finish ahead of the boss'),
      (Icons.emoji_events_rounded, 'Move up', 'Get paid, meet the next one'),
    ],
    how: [
      'It\'s a Sit & Go: the boss, a few bots and you. Finish ahead of the boss to beat them.',
      'Beating one pays three times the stake, five for the last. Win the whole table for one more.',
      'They remember how you play. The higher up the ladder, the more they use it.',
      'Lose and it only costs the stake. Try again any time.',
    ],
  );

  /// The boss ladder After Hours (once it's bought): its own line and how.
  static const lateLine = 'The same five, once the doors are shut. They have been practising.';
  static const lateHow = [
    'It\'s a Sit & Go: the boss, three Hard bots and you. Finish ahead of the boss to beat them.',
    'Beating one pays three times the stake, five for the last. Win the whole table for one more.',
    'The habits you beat them by are gone. Each has a new one, smaller, that came of losing the old.',
    'Watch the same spots you used to beat them in.',
    'They remember how you play, from both ladders.',
  ];

  static const all = [sitAndGo, cash, tournament, bosses];
}

/// Amounts written {5000} in the text, in your currency.
String _inCurrency(String text, Account account) =>
    text.replaceAllMapped(RegExp(r'\{(\d+)\}'), (m) => account.money(int.parse(m[1]!)));

/// The same words for five-card draw, where they talk of the flop.
String _said(String line) => PokerRoom.playing == PokerVariant.draw
    ? line.replaceAll('before the flop', 'before the swap').replaceAll('One table', 'One five-card table')
    : line;

/// "How it works": the rest of a room's rules, a few plain lines ([how]:
/// other lines than the mode's own).
void openHow(BuildContext context, LoungeMode mode, {List<String>? how}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => LoungeHowScreen(mode: mode, how: how ?? mode.how),
  ),
);

class LoungeHowScreen extends StatelessWidget {
  const LoungeHowScreen({super.key, required this.mode, required this.how});

  final LoungeMode mode;
  final List<String> how;

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.maybeRead(context) ?? Account();
    return Scaffold(
      backgroundColor: Lounge.navy,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final side = gutter(box.maxWidth, 620);
            return ListView(
              key: Key('how ${mode.id}'),
              padding: EdgeInsets.fromLTRB(side, 12, side, 24),
              children: [
                LoungeHeader(
                  title: mode.name,
                  subtitle: 'How it works',
                  balance: account.money(account.balance),
                  backKey: const Key('how back'),
                  balanceKey: const Key('how balance'),
                  backTip: 'Back',
                ),
                const SizedBox(height: 14),
                for (final (i, line) in how.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: LoungePanel(
                      child: Row(
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(color: Lounge.gold, shape: BoxShape.circle),
                            child: Text(
                              '${i + 1}',
                              style: Toon.text(16, weight: FontWeight.w700, color: Lounge.night),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              _inCurrency(Desktop.words(_said(line)), account),
                              style: Toon.text(15, weight: FontWeight.w500, color: Lounge.cream),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
