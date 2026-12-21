import 'package:flutter/material.dart';

import '../../features/tabletop/helpers.dart';
import '../online/screen_kind.dart';
import '../sound/sound.dart';
import '../theme/toon.dart';
import 'home_guide.dart';

/// "Handy helpers" in a Play at home guide: the Table Helper tools that
/// game uses (cards and chips for poker, Bank!'s helper, a scoreboard),
/// one tap each, opened as the Tabletop opens them ([openHelper]: in a
/// party, the host opens it for everyone).
class HandyHelpers extends StatelessWidget {
  const HandyHelpers({super.key, required this.helpers});

  final List<HomeHelper> helpers;

  /// Each tool's entry in the Tabletop's registry.
  static HelperInfo of(HomeHelper h) => helperById(switch (h) {
    HomeHelper.cards => 'dealer',
    HomeHelper.chips => 'chips',
    HomeHelper.dice => 'dice',
    HomeHelper.scores => 'scorer',
    HomeHelper.first => 'first',
    HomeHelper.teams => 'teams',
    HomeHelper.coin => 'coin',
    HomeHelper.bank => 'bank',
  })!;

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('handy helpers'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Handy helpers', style: Toon.text(17, weight: FontWeight.w700)),
      Text(
        'Let your ${ScreenKind.here.noun} help at the table.',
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
                final info = of(h);
                final color = info.color;
                return ToonButton(
                  key: Key('helper ${h.name}'),
                  color: color,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  onPressed: () {
                    Sound.play(Sfx.tap, gain: 0.6);
                    openHelper(context, info.id);
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(info.icon, size: 20, color: Toon.on(color)),
                      const SizedBox(width: 6),
                      Text(info.title, style: Toon.text(15, color: Toon.on(color))),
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
