import 'package:flutter/material.dart';

import '../../features/tabletop/scorer/scorer_screen.dart';
import '../../features/tabletop/tools/card_dealer.dart';
import '../../features/tabletop/tools/chip_bank.dart';
import '../../features/tabletop/tools/dice_tray.dart';
import '../../features/tabletop/tools/flip_spin.dart';
import '../../features/tabletop/tools/shared_tool.dart';
import '../../features/tabletop/tools/team_picker.dart';
import '../../features/tabletop/tools/turn_picker.dart';
import '../../games/bank/ui/bank_companion.dart';
import '../sound/sound.dart';
import '../theme/toon.dart';
import 'home_guide.dart';

/// "Handy helpers" in a Play at home guide: the Table Helper tools that
/// game uses (cards and chips for poker, Bank!'s helper, a scoreboard),
/// one tap each.
class HandyHelpers extends StatelessWidget {
  const HandyHelpers({super.key, required this.helpers});

  final List<HomeHelper> helpers;

  /// Each tool: its colour, icon, name, and the page it opens (as Tabletop
  /// opens it: shared with your party where it can be).
  static (Color, IconData, String, Widget Function()) of(HomeHelper h) => switch (h) {
    HomeHelper.cards => (
      const Color(0xFF2E7D5B),
      Icons.style_rounded,
      'Card dealer',
      () => const CardDealer(),
    ),
    HomeHelper.chips => (Toon.blue, Icons.toll_rounded, 'Chip bank', () => const ChipBank()),
    HomeHelper.dice => (const Color(0xFF8A2B3A), Icons.casino_rounded, 'Dice tray', () => const DiceTray()),
    HomeHelper.scores => (Toon.blue, Icons.scoreboard_rounded, 'Score counter', () => const ScorerHome()),
    HomeHelper.first => (Toon.red, Icons.touch_app_rounded, 'Who goes first', () => const TurnPicker()),
    HomeHelper.teams => (Toon.green, Icons.groups_rounded, 'Team picker', () => const TeamPicker()),
    HomeHelper.coin => (
      const Color(0xFFD9A441),
      Icons.monetization_on_rounded,
      'Coin flip',
      () => const FlipSpin(),
    ),
    HomeHelper.bank => (
      const Color(0xFF7B5CD6),
      Icons.savings_rounded,
      'Bank! helper',
      () => const BankCompanionSetup(),
    ),
  };

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('handy helpers'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Handy helpers', style: Toon.text(17, weight: FontWeight.w700)),
      Text(
        'Let the phone help at the table.',
        style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final h in helpers)
            Builder(
              builder: (context) {
                final (color, icon, name, page) = of(h);
                return ToonButton(
                  key: Key('helper ${h.name}'),
                  color: color,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  onPressed: () {
                    Sound.play(Sfx.tap, gain: 0.6);
                    Navigator.of(
                      context,
                    ).push(MaterialPageRoute<void>(builder: (_) => PartyKeyed(child: page())));
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 20, color: Toon.on(color)),
                      const SizedBox(width: 6),
                      Text(name, style: Toon.text(15, color: Toon.on(color))),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    ],
  );
}
