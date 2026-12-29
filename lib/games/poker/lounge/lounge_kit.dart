import 'package:flutter/material.dart';

import '../../../core/theme/split_page.dart';
import '../../../core/theme/toon.dart';
import '../../../features/party/without_party.dart';
import 'lounge_modes.dart';

/// A room's colours: the Poker Lounge's evening blues, the Blackjack floor's
/// casino greens. The rooms share their layout and pieces ([LoungePage],
/// headings, panels, the header with your balance, numbers, achievements,
/// tips); each keeps its own colours and decor.
class LoungeSkin {
  const LoungeSkin({
    required this.bg,
    required this.glow,
    required this.night,
    required this.panel,
    required this.gold,
    required this.lamp,
    required this.cream,
    required this.dim,
    required this.ruby,
  });

  /// The room, the lamp's glow over it, and the dark under it.
  final Color bg, glow, night;
  final Color panel, gold, lamp, cream, dim, ruby;

  static const LoungeSkin poker = _PokerSkin();
}

/// The Poker Lounge's: blue for Hold'em, red for five-card draw, as it is
/// when asked ([Lounge]).
class _PokerSkin implements LoungeSkin {
  const _PokerSkin();

  @override
  Color get bg => Lounge.navy;
  @override
  Color get glow => Lounge.glow;
  @override
  Color get night => Lounge.night;
  @override
  Color get panel => Lounge.panel;
  @override
  Color get gold => Lounge.gold;
  @override
  Color get lamp => Lounge.lamp;
  @override
  Color get cream => Lounge.cream;
  @override
  Color get dim => Lounge.dim;
  @override
  Color get ruby => Lounge.loss;
}

/// A room's page: the lamp over it, and two columns on a wide screen (the
/// ways to play on the left, your record and what you've earned on the
/// right), one list on a narrow one. [behind]: decor under the lists.
class LoungePage extends StatelessWidget {
  const LoungePage({
    super.key,
    required this.skin,
    required this.left,
    required this.right,
    this.listKey,
    this.behind,
  });

  final LoungeSkin skin;
  final List<Widget> left, right;
  final Key? listKey;
  final Widget? behind;

  @override
  Widget build(BuildContext context) => WithoutParty(child: _page(context));

  Widget _page(BuildContext context) => Scaffold(
    backgroundColor: skin.bg,
    body: DefaultTextStyle.merge(
      style: TextStyle(color: skin.cream),
      child: Container(
        // The lamp over the table.
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -1.1),
            radius: 1.3,
            colors: [skin.glow, skin.bg, skin.night],
            stops: const [0, 0.55, 1],
          ),
        ),
        child: Stack(
          children: [
            if (behind != null) Positioned.fill(child: IgnorePointer(child: behind)),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, box) {
                  if (box.maxWidth > box.maxHeight * 1.15 && box.maxWidth >= 600) {
                    // Big windows: centred, not a mile wide.
                    final side = gutter(box.maxWidth, SplitPage.maxTwo);
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: ListView(
                            key: listKey,
                            padding: EdgeInsets.fromLTRB(side, 12, 8, 24),
                            children: left,
                          ),
                        ),
                        Expanded(
                          child: ListView(padding: EdgeInsets.fromLTRB(8, 12, side, 24), children: right),
                        ),
                      ],
                    );
                  }
                  final side = gutter(box.maxWidth, SplitPage.maxOne);
                  return ListView(
                    key: listKey,
                    padding: EdgeInsets.fromLTRB(side, 12, side, 24),
                    children: [...left, const SizedBox(height: 18), ...right],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class LoungeHeading extends StatelessWidget {
  const LoungeHeading(this.text, {super.key, this.skin = LoungeSkin.poker});

  final String text;
  final LoungeSkin skin;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Text(
          text,
          style: Toon.text(20, weight: FontWeight.w700, color: skin.gold),
        ),
        const SizedBox(width: 10),
        Expanded(child: Container(height: 2, color: skin.gold.withValues(alpha: 0.35))),
      ],
    ),
  );
}

/// A card in the room: dark panel, gold rim.
class LoungePanel extends StatelessWidget {
  const LoungePanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.skin = LoungeSkin.poker,
  });

  final Widget child;
  final EdgeInsets padding;
  final LoungeSkin skin;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding,
    decoration: BoxDecoration(
      color: skin.panel,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: skin.gold.withValues(alpha: 0.55), width: 2),
      boxShadow: [BoxShadow(color: skin.night, offset: const Offset(0, 4))],
    ),
    child: child,
  );
}

/// Back, the room's name, and your balance.
class LoungeHeader extends StatelessWidget {
  const LoungeHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.balance,
    this.trailing,
    this.skin = LoungeSkin.poker,
    this.backKey = const Key('lounge back'),
    this.balanceKey = const Key('lounge balance'),
    this.subtitleKey,
    this.subtitleColor,
    this.backTip = 'Back to the games',
  });

  final String title, subtitle, balance;

  /// Beside the title (a small switch).
  final Widget? trailing;
  final Key? subtitleKey;
  final Color? subtitleColor;
  final LoungeSkin skin;
  final Key backKey, balanceKey;
  final String backTip;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final purse = Container(
        key: balanceKey,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: skin.night,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: skin.gold, width: 2),
        ),
        child: Text(
          balance,
          style: Toon.text(15, weight: FontWeight.w700, color: skin.lamp),
        ),
      );
      // A switch by the name on a narrow screen: the balance goes on the
      // line below, so the name keeps its size.
      final below = trailing != null && box.maxWidth < 400;
      return Row(
        children: [
          ToonButton(
            key: backKey,
            color: skin.panel,
            padding: const EdgeInsets.all(8),
            tooltip: backTip,
            onPressed: () => Navigator.of(context).pop(),
            child: Icon(Icons.arrow_back_rounded, size: 24, color: skin.cream),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Its little switch right beside the name.
                Row(
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          title,
                          maxLines: 1,
                          style: Toon.text(28, weight: FontWeight.w700, color: skin.gold),
                        ),
                      ),
                    ),
                    if (trailing != null) ...[const SizedBox(width: 10), trailing!],
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        subtitle,
                        key: subtitleKey,
                        style: Toon.text(
                          14,
                          weight: subtitleColor == null ? FontWeight.w500 : FontWeight.w700,
                          color: subtitleColor ?? skin.dim,
                        ),
                      ),
                    ),
                    if (below) ...[const SizedBox(width: 8), purse],
                  ],
                ),
              ],
            ),
          ),
          if (!below) ...[const SizedBox(width: 8), purse],
        ],
      );
    },
  );
}

/// One of your numbers ("12 games"), big over its label.
class LoungeNumber extends StatelessWidget {
  const LoungeNumber(this.value, this.label, {super.key, this.color, this.skin = LoungeSkin.poker});

  final String value, label;
  final Color? color;
  final LoungeSkin skin;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        FittedBox(
          child: Text(
            value,
            style: Toon.text(20, weight: FontWeight.w800, color: color ?? skin.cream),
          ),
        ),
        Text(
          label,
          textAlign: TextAlign.center,
          style: Toon.text(11, weight: FontWeight.w600, color: skin.dim),
        ),
      ],
    ),
  );
}

/// An achievement: gold once earned, locked till then.
class LoungeAchievement extends StatelessWidget {
  const LoungeAchievement({
    super.key,
    required this.title,
    required this.text,
    required this.earned,
    this.skin = LoungeSkin.poker,
  });

  final String title, text;
  final bool earned;
  final LoungeSkin skin;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 6),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: earned ? skin.gold : skin.panel,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: earned ? skin.lamp : skin.gold.withValues(alpha: 0.3), width: 2),
    ),
    child: Row(
      children: [
        Icon(
          earned ? Icons.emoji_events_rounded : Icons.lock_rounded,
          size: 22,
          color: earned ? skin.night : skin.dim,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Toon.text(15, weight: FontWeight.w700, color: earned ? skin.night : skin.cream),
              ),
              Text(
                text,
                style: Toon.text(12, weight: FontWeight.w500, color: earned ? skin.night : skin.dim),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// The tip of the day (a new one each day from [tips]).
class LoungeTip extends StatelessWidget {
  const LoungeTip({super.key, required this.tips, this.skin = LoungeSkin.poker, this.tipKey});

  final List<String> tips;
  final LoungeSkin skin;
  final Key? tipKey;

  @override
  Widget build(BuildContext context) {
    final day = DateTime.now().difference(DateTime(2026)).inDays;
    return LoungePanel(
      skin: skin,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lightbulb_rounded, color: skin.lamp, size: 26),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tip of the day',
                  style: Toon.text(15, weight: FontWeight.w700, color: skin.lamp),
                ),
                const SizedBox(height: 2),
                Text(
                  tips[day % tips.length],
                  key: tipKey,
                  style: Toon.text(14, weight: FontWeight.w500, color: skin.cream),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A button in the corner of things to read: an icon over its label.
class LoungeCornerButton extends StatelessWidget {
  const LoungeCornerButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.skin = LoungeSkin.poker,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final LoungeSkin skin;

  @override
  Widget build(BuildContext context) => ToonButton(
    color: skin.panel,
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
    onPressed: onTap,
    child: Column(
      children: [
        Icon(icon, size: 24, color: skin.gold),
        const SizedBox(height: 4),
        FittedBox(
          child: Text(label, maxLines: 1, style: Toon.text(14, color: skin.cream)),
        ),
      ],
    ),
  );
}
