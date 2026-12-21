import 'package:flutter/material.dart';

import '../../core/help/home_guide.dart';
import '../../core/sound/sound.dart';
import '../../core/theme/split_page.dart';
import '../../core/theme/toon.dart';
import '../../games/catalog.dart';
import 'helpers.dart';
import 'tools/shared_tool.dart';
import '../../core/web/desktop.dart';

enum TabletopTab {
  hybrid('Tools', Icons.handyman_rounded),
  atHome('Play at home', Icons.menu_book_rounded);

  const TabletopTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Games at a real table: the dice games and tools where the phone helps
/// (the Score counter, Liar's Dice, Farkle, Bank!'s table helper), and
/// every game's Play at home guide in one list.
class TabletopScreen extends StatefulWidget {
  const TabletopScreen({super.key, this.tab = TabletopTab.hybrid});

  final TabletopTab tab;

  @override
  State<TabletopScreen> createState() => _TabletopScreenState();
}

class _TabletopScreenState extends State<TabletopScreen> {
  late var _tab = widget.tab;

  @override
  Widget build(BuildContext context) {
    // Big windows: centred, not a mile wide.
    final side = gutter(MediaQuery.sizeOf(context).width, 960);
    final scorer = helperById('scorer')!;
    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, 12, side, 8),
              sliver: SliverList.list(
                children: [
                  const PageHeader(
                    'Tabletop',
                    subtitle: 'For playing at a real table.',
                    trailing: PartyButton(),
                  ),
                  const SizedBox(height: 12),
                  ToonSegmented<TabletopTab>(
                    values: TabletopTab.values,
                    value: _tab,
                    size: 16,
                    keyOf: (t) => Key('tabletop ${t.name}'),
                    icon: (t) => t.icon,
                    label: (t) => t.label,
                    onChanged: (t) => setState(() => _tab = t),
                  ),
                  const SizedBox(height: 14),
                ],
              ),
            ),
            if (_tab == TabletopTab.hybrid) ...[
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 0, side, 12),
                sliver: SliverList.list(
                  children: [
                    // The party's helper, when it's open and not on screen.
                    const HelperBanner(),
                    _Feature(
                      key: Key(scorer.tileKey),
                      color: scorer.color,
                      icon: scorer.icon,
                      title: scorer.title,
                      body: 'Any game, with presets for the classics.',
                      onTap: () => openHelper(context, scorer.id),
                    ),
                  ],
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 0, side, 24),
                sliver: SliverGrid.count(
                  crossAxisCount: MediaQuery.sizeOf(context).width > 700 ? 4 : 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.05,
                  children: [
                    for (final h in helpers)
                      if (h != scorer)
                        _Tool(
                          key: Key(h.tileKey),
                          color: h.color,
                          icon: h.icon,
                          title: h.title,
                          line: h.line,
                          onTap: () => openHelper(context, h.id),
                        ),
                  ],
                ),
              ),
            ] else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 0, side, 24),
                sliver: SliverList.list(
                  children: [
                    Text(
                      'Every game with your own cards or dice, step by step.',
                      style: Toon.note.copyWith(fontSize: 14),
                    ),
                    const SizedBox(height: 10),
                    for (final g in [...games]..sort((a, b) => a.name.compareTo(b.name)))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: GestureDetector(
                          key: Key('guide ${g.id}'),
                          onTap: () {
                            Sound.play(Sfx.tap, gain: 0.6);
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    HomeGuideScreen(name: g.name, color: g.color, guide: g.atHome),
                              ),
                            );
                          },
                          child: ToonBox(
                            color: Toon.card,
                            padding: const EdgeInsets.all(10),
                            child: Row(
                              children: [
                                Container(
                                  width: 64,
                                  height: 50,
                                  padding: const EdgeInsets.all(3),
                                  decoration: Toon.box(g.color, radius: 10, shadow: 0),
                                  child: FittedBox(child: g.art(context)),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(g.name, style: Toon.text(17, weight: FontWeight.w700)),
                                      Text(
                                        g.atHome.needs.first.$2,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: Toon.text(13, color: Toon.muted),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.chevron_right_rounded),
                              ],
                            ),
                          ),
                        ).clickable,
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A tool's picture: its icon on a white sticker, tipped a little, as the
/// games' tiles have their cards.
class _Sticker extends StatelessWidget {
  const _Sticker(this.icon, {this.size = 56});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: -0.09,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Toon.cardFace,
        borderRadius: BorderRadius.circular(size * 0.26),
        border: Border.all(color: Toon.inkLight, width: Toon.outline),
        boxShadow: const [BoxShadow(color: Toon.inkLight, offset: Offset(0, 3))],
      ),
      child: Icon(icon, size: size * 0.62, color: Toon.inkLight),
    ),
  );
}

/// The Score counter's wide tile.
class _Feature extends StatelessWidget {
  const _Feature({
    super.key,
    required this.color,
    required this.icon,
    required this.title,
    required this.body,
    required this.onTap,
  });

  final Color color;
  final IconData icon;
  final String title, body;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$title, $body',
    child: GestureDetector(
      onTap: () {
        Sound.play(Sfx.tap, gain: 0.6);
        onTap();
      },
      child: Squish(
        child: ToonBox(
          color: color,
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Container(
                width: 84,
                height: 72,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Toon.paper.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: _Sticker(icon, size: 50),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Toon.text(19, weight: FontWeight.w700, color: Toon.on(color)),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      body,
                      style: Toon.text(13, weight: FontWeight.w500, color: Toon.on(color)),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: Toon.on(color)),
            ],
          ),
        ),
      ),
    ).tileLift,
  );
}

/// A tool's tile, like a game's on home: its colour, a picture, a name
/// and one short line.
class _Tool extends StatelessWidget {
  const _Tool({
    super.key,
    required this.color,
    required this.icon,
    required this.title,
    required this.line,
    required this.onTap,
  });

  final Color color;
  final IconData icon;
  final String title, line;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$title, $line',
    child: GestureDetector(
      onTap: () {
        Sound.play(Sfx.tap, gain: 0.6);
        onTap();
      },
      child: Squish(
        child: ToonBox(
          color: color,
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Toon.paper.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  // The picture grows with the tile (a desktop's are big).
                  child: FractionallySizedBox(heightFactor: 0.66, child: FittedBox(child: _Sticker(icon))),
                ),
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  title,
                  maxLines: 1,
                  style: Toon.text(17, weight: FontWeight.w700, color: Toon.on(color)),
                ),
              ),
              Text(
                line,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Toon.text(13, weight: FontWeight.w500, color: Toon.on(color)),
              ),
            ],
          ),
        ),
      ),
    ).tileLift,
  );
}
