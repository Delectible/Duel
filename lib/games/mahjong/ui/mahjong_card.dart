import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:flutter/material.dart';

import '../../../core/help/game_guide.dart';
import '../../../core/theme/sheet.dart';
import '../../../core/theme/toon.dart';
import '../../../core/web/desktop.dart';
import 'mahjong_controller.dart';
import 'mahjong_tiles.dart';

// --- A line of the card ------------------------------------------------------------

/// X (exposed: you may call discards for its groups) or C (concealed: all
/// your own tiles but the last) in a little disc.
class XorC extends StatelessWidget {
  const XorC(this.concealed, {super.key, this.size = 18});

  final bool concealed;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: concealed ? Toon.fg : null,
      shape: BoxShape.circle,
      border: Border.all(color: Toon.fg, width: 1.5),
    ),
    child: Text(
      concealed ? 'C' : 'X',
      style: Toon.text(size * 0.62, weight: FontWeight.w700, color: concealed ? Toon.paper : Toon.fg),
    ),
  );
}

/// One line as the card shows it: the tiles, what may vary, what it pays,
/// X or C; with hints, which tiles you hold and how far off you are; a pin
/// when you're going for it.
class CardLineRow extends StatelessWidget {
  const CardLineRow({
    super.key,
    required this.line,
    required this.instance,
    this.looks,
    this.away,
    this.pinned = false,
    this.onTap,
    this.section = false,
    this.width = 16,
  });

  final CardLine line;
  final CardInstance instance;
  final List<MiniLook>? looks;
  final int? away;
  final bool pinned;
  final VoidCallback? onTap;

  /// Says which section it's from (lists that mix sections).
  final bool section;
  final double width;

  @override
  Widget build(BuildContext context) {
    final a = away;
    final dead = a != null && a >= mjNever;
    final note = [if (section) line.section.title, if (line.note.isNotEmpty) line.note].join(' · ');
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Opacity(
                    opacity: dead ? 0.45 : 1,
                    child: MjLineView(groups: groupsOf(instance), looks: dead ? null : looks, width: width),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [note, if (a != null) awayWords(a)].where((s) => s.isNotEmpty).join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Toon.text(12, weight: FontWeight.w500, color: Toon.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${line.value}', style: Toon.text(16, weight: FontWeight.w700)),
                  const SizedBox(width: 4),
                  XorC(line.concealed),
                ],
              ),
              if (onTap != null)
                Icon(
                  pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                  size: 18,
                  color: pinned ? Toon.orange : Toon.muted,
                ),
            ],
          ),
        ],
      ),
    );
    final box = DecoratedBox(
      decoration: BoxDecoration(
        color: pinned ? Toon.yellow.withValues(alpha: Toon.dark ? 0.16 : 0.28) : Toon.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pinned ? Toon.orange : Toon.line, width: pinned ? 2 : 1.5),
      ),
      child: row,
    );
    if (onTap == null) return box;
    return Tappable(
      key: Key('line ${line.id}'),
      onTap: onTap,
      toggled: pinned,
      label: '${line.section.title}, ${line.value}, ${line.concealed ? 'concealed' : 'exposed'}',
      child: box,
    );
  }
}

// --- The card ---------------------------------------------------------------------

/// The card, one tap away: closest lines first, then every section.
Future<void> showMahjongCard(BuildContext context, MahjongController c) =>
    showToonSheet<void>(context, height: 0.9, builder: (context) => MahjongCard(c: c));

/// Every line of the card by section (chips along the top), each drawn in
/// little tiles. Tap a line to pin it (three at most): pinned lines follow
/// you by your rack. With hints on, the first tab lists the lines closest
/// to your hand, and every line shows the tiles you already hold.
class MahjongCard extends StatefulWidget {
  const MahjongCard({super.key, required this.c, this.embedded = false});

  final MahjongController c;

  /// Beside the table on a wide screen rather than in a sheet: no title.
  final bool embedded;

  @override
  State<MahjongCard> createState() => _MahjongCardState();
}

class _MahjongCardState extends State<MahjongCard> {
  /// The tab: null is "Closest" (or the first section with hints off).
  CardSection? _section;

  void _pin(CardLine l) {
    if (!widget.c.togglePin(l)) {
      toonSnack(context, 'Three pins at most: tap a pinned line to let it go.', icon: Icons.push_pin_rounded);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.c,
    builder: (context, _) {
      final c = widget.c;
      final on = c.hints != MjHints.off;
      // During the start your tiles aren't out yet: nothing to be close to.
      final hand = on && c.stage != MjStage.opening;
      final section = _section ?? (hand ? null : CardSection.values.first);
      final ranked = {for (final r in c.ranked) r.$1.id: r};
      final lines = section == null
          ? c.closestLines.take(10).toList()
          : [for (final l in c.game.card.section(section)) ranked[l.id]!];
      Widget chip(String label, CardSection? s, {IconData? icon}) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ToonChoice(
          key: Key('card ${s?.name ?? 'closest'}'),
          label: label,
          icon: icon,
          on: section == s,
          small: true,
          onTap: () => setState(() => _section = s),
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.embedded)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('The card', style: Toon.text(24, weight: FontWeight.w700)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        '${c.game.card.name} · tap a line to pin it',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          MouseDragScroll(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: widget.embedded ? 0 : 16),
              child: Row(
                children: [
                  if (hand) chip('Closest', null, icon: Icons.near_me_rounded),
                  for (final s in CardSection.values) chip(s.title, s),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView(
              key: PageStorageKey('card ${section?.name}'),
              padding: EdgeInsets.fromLTRB(widget.embedded ? 0 : 16, 10, widget.embedded ? 0 : 16, 16),
              children: [
                if (section == null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'The lines nearest your tiles right now, with what you hold lit. Many take the same tiles: '
                      'pin one or two and throw the rest.',
                      style: Toon.note,
                    ),
                  ),
                for (final (l, i, d) in lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: RepaintBoundary(
                      child: CardLineRow(
                        line: l,
                        instance: hand ? i : l.instances.first,
                        looks: hand && d < mjNever ? c.looksFor(i) : null,
                        away: hand ? d : null,
                        pinned: c.pinned(l),
                        section: section == null,
                        width: widget.embedded ? 13 : 16,
                        onTap: () => _pin(l),
                      ),
                    ),
                  ),
                const SizedBox(height: 4),
                const CardLegend(),
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// How to read the little tiles: the three suits' marks, the dragons, X
/// and C.
class CardLegend extends StatelessWidget {
  const CardLegend({super.key});

  @override
  Widget build(BuildContext context) {
    final ink = Toon.dark ? Toon.ink : Toon.inkLight;
    Widget mini(int kind, String label) => Padding(
      padding: const EdgeInsets.only(right: 10, bottom: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CustomPaint(size: Size(15, miniHeight(15)), painter: _MiniPainter(kind, ink)),
          const SizedBox(width: 4),
          Text(
            label,
            style: Toon.text(12, weight: FontWeight.w500, color: Toon.muted),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          children: [
            mini(13, 'Bam'),
            mini(22, 'Crak'),
            mini(4, 'Dot'),
            mini(mjGreen, 'Green'),
            mini(mjRed, 'Red'),
            mini(mjSoap, 'Soap (and 0)'),
            mini(mjFlower, 'Flower'),
          ],
        ),
        const SizedBox(height: 2),
        Row(
          children: [
            const XorC(false, size: 16),
            const SizedBox(width: 4),
            Expanded(child: Text('Exposed: you may call discards for its groups.', style: Toon.note)),
          ],
        ),
        const SizedBox(height: 3),
        Row(
          children: [
            const XorC(true, size: 16),
            const SizedBox(width: 4),
            Expanded(
              child: Text('Concealed: all your own tiles; only the last may be called.', style: Toon.note),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          'Each line is drawn one way it can be made: the words under it say which suits and numbers may change. '
          'Jokers fill in for any tile in a group of three or more, never in a pair or a single. '
          'The discarder pays double; draw it yourself and everyone does; no jokers doubles it again.',
          style: Toon.note,
        ),
      ],
    );
  }
}

class _MiniPainter extends CustomPainter {
  _MiniPainter(this.kind, this.ink);

  final int kind;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) => paintMini(canvas, Offset.zero & size, kind, ink: ink);

  @override
  bool shouldRepaint(_MiniPainter old) => old.kind != kind || old.ink != ink;
}

// --- Pins by your rack ----------------------------------------------------------------

/// The lines you pinned, small, by your rack: the closest way to fill
/// each in, what you hold lit, how far off. Tap for the card. Nothing
/// pinned: a nudge to open it. With hints on More, a line to try.
class MjPins extends StatelessWidget {
  const MjPins({super.key, required this.c, required this.onCard, this.width = 12, this.rowHeight = 21});

  final MahjongController c;
  final VoidCallback onCard;
  final double width;
  final double rowHeight;

  /// How many rows it takes now.
  static int rowsFor(MahjongController c) =>
      (c.pins.isEmpty ? 1 : c.pins.length) + (c.suggestion == null ? 0 : 1);

  @override
  Widget build(BuildContext context) {
    final pins = c.pinViews;
    final tip = c.suggestion;
    Widget row(
      Widget lead,
      CardInstance i,
      List<MiniLook>? looks,
      String tail, {
      VoidCallback? onTap,
      Key? key,
    }) => SizedBox(
      height: rowHeight,
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap ?? onCard,
        child: Row(
          children: [
            lead,
            const SizedBox(width: 4),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: MjLineView(groups: groupsOf(i), looks: looks, width: width),
              ),
            ),
            const SizedBox(width: 6),
            Text(tail, maxLines: 1, style: Toon.text(12, weight: FontWeight.w700)),
          ],
        ),
      ).clickable,
    );
    return RepaintBoundary(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (pins.isEmpty)
            SizedBox(
              height: rowHeight,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onCard,
                child: Row(
                  children: [
                    Icon(Icons.push_pin_outlined, size: 15, color: Toon.muted),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        'Pin a line to go for, from the Card.',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Toon.text(12.5, weight: FontWeight.w500, color: Toon.muted),
                      ),
                    ),
                  ],
                ),
              ).clickable,
            ),
          for (final v in pins)
            row(
              const Icon(Icons.push_pin_rounded, size: 15, color: Toon.orange),
              v.instance,
              v.dead ? null : v.looks,
              c.hints == MjHints.off && !v.dead ? '${v.line.value}' : awayWords(v.away),
              key: Key('pin ${v.line.id}'),
            ),
          if (tip != null)
            row(
              Text(
                'Try',
                style: Toon.text(12, weight: FontWeight.w700, color: Toon.teal),
              ),
              c.ranked.firstWhere((r) => r.$1 == tip).$2,
              c.looksFor(c.ranked.firstWhere((r) => r.$1 == tip).$2),
              'Pin',
              key: const Key('try'),
              onTap: () => c.togglePin(tip),
            ),
        ],
      ),
    );
  }
}

// --- Options ---------------------------------------------------------------------------

/// The two things a player sets once: how much of the start to play, and
/// how much the table tells them.
class MjOptionsPicker extends StatelessWidget {
  const MjOptionsPicker({super.key, required this.c, this.midGame = false});

  final MahjongController c;

  /// In a game: the start changes from the next hand.
  final bool midGame;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final o = c.options;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('The start', style: Toon.text(15, weight: FontWeight.w700)),
          const SizedBox(height: 4),
          ToonSegmented<MjStart>(
            values: MjStart.values,
            value: o.start,
            label: (s) => s.label,
            keyOf: (s) => Key('start ${s.name}'),
            onChanged: (s) => c.setOptions(o.copyWith(start: s)),
          ),
          const SizedBox(height: 3),
          Text(
            '${c.online ? (o.start == MjStart.skip ? 'Your passes are picked for you.' : 'Pass your own tiles.') : o.start.about}${midGame ? ' From the next hand.' : ''}',
            style: Toon.note,
          ),
          const SizedBox(height: 10),
          Text('Hints', style: Toon.text(15, weight: FontWeight.w700)),
          const SizedBox(height: 4),
          ToonSegmented<MjHints>(
            values: MjHints.values,
            value: o.hints,
            label: (h) => h.label,
            keyOf: (h) => Key('hints ${h.name}'),
            onChanged: (h) => c.setOptions(o.copyWith(hints: h)),
          ),
          const SizedBox(height: 3),
          Text(o.hints.about, style: Toon.note),
        ],
      );
    },
  );
}

Future<void> showMahjongOptions(BuildContext context, MahjongController c) => showToonSheet<void>(
  context,
  fit: true,
  builder: (context) => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
    children: [
      Text('Options', style: Toon.text(24, weight: FontWeight.w700)),
      const SizedBox(height: 10),
      MjOptionsPicker(c: c, midGame: true),
    ],
  ),
);

// --- Little pictures ------------------------------------------------------------------

Widget _tiles(String code, {double width = 26, Set<int> glow = const {}}) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    for (final (i, t) in parseTiles(code).indexed)
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 0.5),
        child: MjTileView(tile: t, width: width, glow: glow.contains(i)),
      ),
  ],
);

Widget _arrow() => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 6),
  child: Icon(Icons.arrow_forward_rounded, size: 20, color: Toon.muted),
);

Widget _caption(String s) => Padding(
  padding: const EdgeInsets.only(top: 3),
  child: Text(
    s,
    style: Toon.text(12, weight: FontWeight.w600, color: Toon.muted),
  ),
);

/// A line of the card with its value and X, as the card prints it.
Widget _linePicture(BuildContext context) {
  final l = duelCard.byId['runs.2']!;
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MjLineView(groups: groupsOf(l.instances[1]), width: 15),
          const SizedBox(width: 8),
          Text('${l.value}', style: Toon.text(15, weight: FontWeight.w700)),
          const SizedBox(width: 4),
          XorC(l.concealed, size: 16),
        ],
      ),
      _caption('Two flowers and three kongs in a row, one suit: ${l.note.toLowerCase()}.'),
    ],
  );
}

Widget _passPicture(BuildContext context) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    _tiles('1z 9d 4z'),
    _arrow(),
    Text('right', style: Toon.text(13, weight: FontWeight.w700)),
    _arrow(),
    Text('across', style: Toon.text(13, weight: FontWeight.w700)),
    _arrow(),
    Text('left', style: Toon.text(13, weight: FontWeight.w700)),
  ],
);

Widget _turnPicture(BuildContext context) => Row(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.end,
  children: [
    _tiles('3b 3b 4b 4b 4b', width: 24),
    const SizedBox(width: 6),
    Transform.translate(
      offset: const Offset(0, -8),
      child: _tiles('2z', width: 24, glow: const {0}),
    ),
    _arrow(),
    Text('out', style: Toon.text(13, weight: FontWeight.w700)),
  ],
);

Widget _callPicture(BuildContext context) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    _tiles('7c', glow: const {0}),
    const SizedBox(width: 4),
    Text('+', style: Toon.text(18, weight: FontWeight.w700)),
    const SizedBox(width: 4),
    _tiles('7c 7c'),
    _arrow(),
    Column(
      mainAxisSize: MainAxisSize.min,
      children: [_tiles('7c 7c 7c', width: 22), _caption('face up: a pung')],
    ),
  ],
);

Widget _jokerPicture(BuildContext context) => Row(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Column(
      mainAxisSize: MainAxisSize.min,
      children: [_tiles('5d 5d 0j 0j', width: 22), _caption('a kong: fine')],
    ),
    const SizedBox(width: 14),
    Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            _tiles('2f 0j', width: 22),
            const Icon(Icons.close_rounded, size: 34, color: Toon.red),
          ],
        ),
        _caption('a pair: never'),
      ],
    ),
  ],
);

Widget _payPicture(BuildContext context) {
  Widget pay(String who, String what, Color c) => Padding(
    padding: const EdgeInsets.only(right: 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          what,
          style: Toon.text(17, weight: FontWeight.w700, color: c),
        ),
        Text(
          who,
          style: Toon.text(12, weight: FontWeight.w600, color: Toon.muted),
        ),
      ],
    ),
  );
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      pay('line worth 25', '+100', Toon.green),
      pay('discarder', '−50', Toon.red),
      pay('the others', '−25', Toon.red),
      pay('the others', '−25', Toon.red),
    ],
  );
}

/// Stages of a game of Mahjong for the "How to play" sheet.
const mahjongGuide = [
  GuideStage(
    'card',
    'The card',
    'American Mahjong: make your 14 tiles match one line of the card, exactly. Each line says its groups, what '
        'may vary (which suits, which numbers) and what it pays. X lines may be built face up by calling discards; '
        'C lines must be all your own tiles. Open the Card any time, and pin the lines you\'re going for.',
    icon: Icons.view_list_rounded,
    picture: _linePicture,
  ),
  GuideStage(
    'start',
    'Walls, dice, the deal',
    'The 152 tiles are built into four walls. East rolls two dice to break the wall, then everyone takes 13 tiles '
        'and East 14. Tap to hurry it along, or Skip.',
    icon: Icons.casino_rounded,
  ),
  GuideStage(
    'charleston',
    'The Charleston',
    'Before play everyone passes three tiles they don\'t want: right, across, then left. On the last pass you may '
        'pick fewer and pass the rest on unseen (a blind pass). If nobody stops it, a second round goes left, '
        'across, right; then you may swap up to three with the player across. Jokers are never passed.',
    icon: Icons.swap_horiz_rounded,
    picture: _passPicture,
  ),
  GuideStage(
    'turn',
    'Your turn',
    'East starts by discarding. After that each turn is: draw a tile, then discard one. Tap a tile to lift it and '
        'tap it again to throw it, or drag it out onto the table. Drag tiles along your rack to arrange them.',
    icon: Icons.touch_app_rounded,
    picture: _turnPicture,
  ),
  GuideStage(
    'call',
    'Calling a discard',
    'You may call the newest discard to complete a pung (3), kong (4) or quint (5) for an X line: the group goes '
        'face up on your rack, you discard, and play goes on from you. Never for a pair or a single tile, unless it '
        'is the very tile that gives you Mahjong. Mahjong beats any other call.',
    icon: Icons.campaign_rounded,
    picture: _callPicture,
  ),
  GuideStage(
    'jokers',
    'Jokers',
    'A joker stands in for any tile in a group of three or more, never in a pair or a single. If a group on the '
        'table holds a joker and you have the real tile, on your turn you may swap them and keep the joker. A '
        'discarded joker is dead: nobody may call it.',
    icon: Icons.auto_awesome_rounded,
    picture: _jokerPicture,
  ),
  GuideStage(
    'win',
    'Mahjong and paying',
    'Complete a line and call Mahjong. Everyone pays the line\'s value, and whoever discarded the winning tile pays '
        'double. Drew it yourself: everyone pays double. No jokers in the hand: double again (not Singles & Pairs). '
        'If the wall runs out first, it\'s a wall game and nobody pays.',
    icon: Icons.emoji_events_rounded,
    picture: _payPicture,
  ),
];

// --- The first game ---------------------------------------------------------------------

/// Four short pages before your first game: the card, the Charleston,
/// draw-discard-call, and how much of the start and how many hints you
/// want. Skip or Next; the last is "Let's play" (`intro ok`; Skip closes
/// too).
class MahjongIntro extends StatefulWidget {
  const MahjongIntro({super.key, required this.c, required this.onDone});

  final MahjongController c;
  final VoidCallback onDone;

  @override
  State<MahjongIntro> createState() => _MahjongIntroState();
}

class _MahjongIntroState extends State<MahjongIntro> {
  var _page = 0;

  List<(String, List<String>, Widget)> _pages(BuildContext context) => [
    (
      'Match a line on the card',
      [
        'This is American Mahjong: four players, 152 tiles with flowers and jokers, and a card of winning lines.',
        'Collect 14 tiles that match one line exactly. The Card is always a tap away.',
      ],
      _linePicture(context),
    ),
    (
      'First, the Charleston',
      [
        'Everyone passes three tiles they don\'t want: right, across, then left. You may go round again.',
        'Keep what leans towards a line. Jokers are never passed.',
      ],
      _passPicture(context),
    ),
    (
      'Draw, discard, call',
      [
        'On your turn, draw a tile and throw one. Call someone\'s discard to finish a group of three or more: it '
            'goes face up.',
        'Jokers stand in for any tile in a group, never in a pair.',
      ],
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [_callPicture(context), const SizedBox(height: 8), _jokerPicture(context)],
      ),
    ),
    (
      'Your pace',
      ['The start takes a minute. Play it all, or less; and choose how much the table points out.'],
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: MjOptionsPicker(c: widget.c),
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final pages = _pages(context);
    final (title, lines, picture) = pages[_page];
    final last = _page == pages.length - 1;
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('${_page + 1} of ${pages.length}', style: Toon.text(12, color: Toon.muted)),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Toon.text(23, weight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              l,
              textAlign: TextAlign.center,
              style: Toon.text(15, weight: FontWeight.w500),
            ),
          ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (!last) ...[
              ToonButton(
                key: const Key('intro ok'),
                color: Toon.card,
                onPressed: widget.onDone,
                child: Text('Skip', style: Toon.text(16, weight: FontWeight.w700)),
              ),
              const SizedBox(width: 10),
              ToonButton(
                key: const Key('intro next'),
                onPressed: () => setState(() => _page++),
                child: Text('Next', style: Toon.text(17, weight: FontWeight.w700)),
              ),
            ] else
              ToonButton(
                key: const Key('intro ok'),
                color: Toon.green,
                onPressed: widget.onDone,
                child: Text('Let\'s play!', style: Toon.text(17, weight: FontWeight.w700)),
              ),
          ],
        ),
      ],
    );
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.45),
      child: LayoutBuilder(
        builder: (context, box) {
          final side = box.maxHeight < 520 && box.maxWidth > 560;
          // The options are for tapping: full size. Pictures shrink to fit.
          final shown = last ? picture : FittedBox(fit: BoxFit.scaleDown, child: picture);
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: side ? 680 : 380),
                child: ToonBox(
                  key: ValueKey('intro page $_page'),
                  color: Toon.paper,
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                  child: side
                      ? Row(
                          children: [
                            SizedBox(width: 290, child: shown),
                            const SizedBox(width: 16),
                            Expanded(child: words),
                          ],
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [shown, const SizedBox(height: 12), words],
                        ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
