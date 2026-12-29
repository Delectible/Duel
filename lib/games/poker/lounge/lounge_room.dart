import 'dart:math';

import 'package:duel_engine/cards.dart';
import 'package:duel_engine/poker/poker_hand.dart' show PokerVariant;
import 'package:flutter/material.dart';

import '../../../core/account/account.dart';
import '../../../core/avatars/faces.dart';
import '../../../core/cards/card_view.dart';
import '../../../core/sound/sound.dart';
import '../../../core/table/felts.dart';
import '../../../core/theme/desktop.dart';
import '../../../core/theme/toon.dart';
import '../../../features/party/without_party.dart';
import '../../../core/web/desktop.dart';
import '../ui/chips.dart';
import 'lounge_kit.dart';
import 'lounge_modes.dart';

/// One of the lounge's four rooms (Sit & Go, Cash Games, Tournament, Boss
/// Tables; a party's Tournament too), all laid out alike: the name with
/// your balance, what to expect in a line and three steps, then what
/// there is to play as cards with a picture each ([LoungeOffer]).
class LoungeRoom extends StatelessWidget {
  const LoungeRoom({
    super.key,
    required this.title,
    required this.line,
    required this.steps,
    required this.offers,
    this.onHow,
    this.howKey,
    this.under = const [],
    this.above = const [],
    this.trailing,
    this.listKey,
    this.backKey = const Key('mode back'),
    this.balanceKey = const Key('mode balance'),
    this.bar,
    this.alone = false,
  });

  /// One of the lounge's own rooms: not for a party ([WithoutParty]).
  final bool alone;

  final String title;

  /// What it is, in a sentence.
  final String line;
  final List<(IconData, String, String)> steps;

  /// The cards; a room as wide as [LoungeRoom.wide] puts them two abreast.
  final List<Widget> offers;

  /// "How it works" (null: nothing more to say).
  final VoidCallback? onHow;
  final Key? howKey;

  /// Below the steps (a note), and above the cards (a game to continue).
  final List<Widget> under, above;

  /// Right beside the name.
  final Widget? trailing;
  final Key? listKey;
  final Key backKey, balanceKey;

  /// Stays at the foot of the screen (the stake and Play!).
  final Widget? bar;

  static const wide = 640.0;

  @override
  Widget build(BuildContext context) => alone ? WithoutParty(child: _room(context)) : _room(context);

  Widget _room(BuildContext context) {
    final account = AccountScope.of(context);
    return Scaffold(
      backgroundColor: Lounge.navy,
      body: DecoratedBox(
        // The lamp over the room, as in the lounge.
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -1.1),
            radius: 1.3,
            colors: [Lounge.glow, Lounge.navy, Lounge.night],
            stops: const [0, 0.55, 1],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              final top = [
                LoungeHeader(
                  title: title,
                  subtitle: account.poker == PokerVariant.draw ? 'Five-card draw' : "Texas Hold'em",
                  balance: account.money(account.balance),
                  backKey: backKey,
                  balanceKey: balanceKey,
                  backTip: 'Back',
                  trailing: trailing,
                ),
                const SizedBox(height: 12),
                _Welcome(line: line, steps: steps, onHow: onHow, howKey: howKey),
                const SizedBox(height: 14),
                for (final w in under) Padding(padding: const EdgeInsets.only(bottom: 14), child: w),
              ];
              Widget cards(double room) {
                final cols = room >= wide && offers.length > 1 ? 2 : 1;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ...above,
                    Wrap(
                      spacing: 14,
                      runSpacing: 16,
                      children: [
                        for (final o in offers) SizedBox(width: (room - (cols - 1) * 14) / cols, child: o),
                      ],
                    ),
                  ],
                );
              }

              // A phone on its side: what it is on the left, what to play on
              // the right, each scrolling by itself.
              if (box.maxWidth > box.maxHeight * 1.15 && box.maxWidth >= 560 && box.maxHeight < 560) {
                final side = gutter(box.maxWidth, 980);
                final left = (box.maxWidth - 2 * side) * 0.42;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: side + left,
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(side, 10, 8, 16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: top),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              key: listKey,
                              padding: EdgeInsets.fromLTRB(8, 12, side, 20),
                              child: cards(box.maxWidth - 2 * side - left - 16),
                            ),
                          ),
                          if (bar != null) _bar(const EdgeInsets.fromLTRB(8, 10, 16, 10), side - 16),
                        ],
                      ),
                    ),
                  ],
                );
              }
              final width = offers.length > 1 ? 980.0 : 560.0;
              final side = gutter(box.maxWidth, width);
              return Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      key: listKey,
                      padding: EdgeInsets.fromLTRB(side, 12, side, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [...top, cards(box.maxWidth - 2 * side)],
                      ),
                    ),
                  ),
                  if (bar != null) _bar(EdgeInsets.fromLTRB(side, 10, side, 10), 0),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _bar(EdgeInsets padding, double right) => Container(
    width: double.infinity,
    padding: padding + EdgeInsets.only(right: max(0, right)),
    decoration: BoxDecoration(
      color: Lounge.night,
      border: Border(top: BorderSide(color: Lounge.gold.withValues(alpha: 0.5), width: 2)),
    ),
    child: bar,
  );
}

/// What to expect: a line, three steps, and "How it works" for the rest.
class _Welcome extends StatelessWidget {
  const _Welcome({required this.line, required this.steps, this.onHow, this.howKey});

  final String line;
  final List<(IconData, String, String)> steps;
  final VoidCallback? onHow;
  final Key? howKey;

  @override
  Widget build(BuildContext context) => LoungePanel(
    padding: EdgeInsets.fromLTRB(12, 12, 12, onHow == null ? 12 : 4),
    child: Column(
      children: [
        Text(
          line,
          textAlign: TextAlign.center,
          style: Toon.text(15, weight: FontWeight.w600, color: Lounge.cream),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, (icon, title, text)) in steps.indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: Column(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: Lounge.gold,
                        shape: BoxShape.circle,
                        border: Border.all(color: Lounge.night, width: 2.5),
                      ),
                      child: Icon(icon, size: 21, color: Lounge.night),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: Toon.text(14, weight: FontWeight.w700, color: Lounge.cream),
                    ),
                    Text(
                      text,
                      textAlign: TextAlign.center,
                      style: Toon.text(12, weight: FontWeight.w500, color: Lounge.dim),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
        if (onHow != null)
          Tappable(
            key: howKey,
            radius: 10,
            onTap: onHow,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'How it works',
                    style: Toon.text(14, weight: FontWeight.w700, color: Lounge.gold),
                  ),
                  const Icon(Icons.chevron_right_rounded, size: 20, color: Lounge.gold),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

/// Something to play in the lounge: its picture, then its name, a line,
/// the numbers that matter and its button (or why not yet).
class LoungeOffer extends StatelessWidget {
  const LoungeOffer({
    super.key,
    required this.picture,
    required this.name,
    required this.line,
    required this.facts,
    this.button,
    this.onPlay,
    this.tapKey,
    this.playKey,
    this.footer,
    this.footerKey,
    this.footerLit = false,
    this.locked = false,
    this.done = false,
    this.accent = Lounge.gold,
    this.background,
  });

  final Widget picture;
  final String name, line;
  final List<(IconData, String)> facts;

  /// The button's word, or in words why it can't be played now ([onPlay]
  /// null). Without one the card only shows.
  final String? button;
  final VoidCallback? onPlay;
  final Key? tapKey, playKey;

  /// A last line: who's there, your record.
  final String? footer;
  final Key? footerKey;
  final bool footerLit;

  /// Not open to you yet.
  final bool locked;

  /// Won before: a trophy by the name.
  final bool done;

  /// The button's (and the rim's) colour, and the card's own.
  final Color accent;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final open = onPlay != null;
    final ink = accent == Lounge.gold ? Lounge.night : Lounge.cream;
    return Semantics(
      button: open,
      child: GestureDetector(
        key: tapKey,
        onTap: open
            ? () {
                Sound.play(Sfx.tap, gain: 0.6);
                onPlay!();
              }
            : null,
        child: Container(
          decoration: BoxDecoration(
            color: background ?? Lounge.panel,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: open || button == null ? accent : Lounge.dim.withValues(alpha: 0.4),
              width: 2.5,
            ),
            boxShadow: [BoxShadow(color: Lounge.night, offset: const Offset(0, 5))],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 184,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RepaintBoundary(
                      child: Opacity(opacity: locked ? 0.4 : 1, child: picture),
                    ),
                    if (locked)
                      Center(
                        child: Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            color: Lounge.night,
                            shape: BoxShape.circle,
                            border: Border.all(color: Lounge.gold, width: 2.5),
                          ),
                          child: const Icon(Icons.lock_rounded, color: Lounge.gold, size: 28),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // The trophy follows the name, wrapped or not.
                              Text.rich(
                                TextSpan(
                                  text: name,
                                  children: [
                                    if (done)
                                      WidgetSpan(
                                        alignment: PlaceholderAlignment.middle,
                                        child: Padding(
                                          padding: const EdgeInsets.only(left: 6),
                                          child: Icon(
                                            Icons.emoji_events_rounded,
                                            size: 22,
                                            color: accent == Lounge.gold ? Lounge.gold : Lounge.lamp,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                style: Toon.text(22, weight: FontWeight.w700, color: Lounge.lamp),
                              ),
                              Text(
                                line,
                                style: Toon.text(14, weight: FontWeight.w500, color: Lounge.cream),
                              ),
                            ],
                          ),
                        ),
                        if (button != null) const SizedBox(width: 8),
                        if (button != null && open)
                          Container(
                            key: playKey,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: accent,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Lounge.night, width: 2),
                              boxShadow: [BoxShadow(color: Lounge.night, offset: const Offset(0, 3))],
                            ),
                            child: Text(
                              button!,
                              style: Toon.text(15, weight: FontWeight.w700, color: ink),
                            ),
                          )
                        else if (button != null)
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 130),
                            child: Text(
                              button!,
                              key: playKey,
                              textAlign: TextAlign.right,
                              style: Toon.text(14, weight: FontWeight.w700, color: Lounge.gold),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [for (final (icon, text) in facts) LoungeFact(icon, text)],
                    ),
                    if (footer != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        footer!,
                        key: footerKey,
                        style: Toon.text(
                          13,
                          weight: FontWeight.w600,
                          color: footerLit ? Lounge.lamp : Lounge.dim,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ).tileLift,
    );
  }
}

/// A number that matters, on its own dark tag.
class LoungeFact extends StatelessWidget {
  const LoungeFact(this.icon, this.text, {super.key});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(color: Lounge.night, borderRadius: BorderRadius.circular(9)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: Lounge.gold),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            text,
            style: Toon.text(12.5, weight: FontWeight.w600, color: Lounge.cream),
          ),
        ),
      ],
    ),
  );
}

/// The table under its lamp: the cloth and rail in the stake's colours,
/// the cards and the pot in the middle, faces in their seats and the empty
/// chairs between them.
class LoungeTable extends StatelessWidget {
  const LoungeTable({
    super.key,
    required this.felt,
    required this.seats,
    required this.pot,
    this.board = 0,
    this.draw = false,
  });

  final Felt felt;

  /// Who's in each of the six seats (null: an empty chair), and the ring
  /// round a person's face.
  final List<(Persona, Color?)?> seats;

  /// Chips in the middle.
  final int pot;

  /// Which cards are up (0 to 3); five to a hand and nothing shared at a
  /// five-card [draw] table.
  final int board;
  final bool draw;

  /// The hand on the cloth: the same at a table every time.
  static const _boards = [
    ['9h', '9c', '4s'],
    ['Ks', 'Td', '7h'],
    ['Ah', 'Kh', 'Qh'],
    ['As', 'Ad', 'Js'],
  ];

  @override
  Widget build(BuildContext context) => MediaQuery.withNoTextScaling(child: _picture());

  // (A picture: its numbers don't grow with your text size.)
  Widget _picture() => LayoutBuilder(
    builder: (context, box) {
      final h = box.maxHeight, w = box.maxWidth;
      final tw = min(w * 0.8, 330.0), th = h * 0.66;
      final mid = Offset(w / 2, h * 0.52);
      final face = (h * 0.24).clamp(34.0, 46.0);
      // Clockwise from the bottom, a little towards the corners.
      Offset spot(int i) {
        final a = pi / 2 + (i + 0.5) * 2 * pi / 6;
        return mid + Offset(cos(a) * tw * 0.5, sin(a) * th * 0.5);
      }

      final card = h * 0.125;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: LampPainter(felt, Rect.fromCenter(center: mid, width: tw, height: th), Lounge.night),
            ),
          ),
          Positioned.fromRect(
            rect: Rect.fromCenter(center: mid, width: tw * 0.62, height: th * 0.62),
            child: IgnorePointer(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (draw)
                    // Five to a hand, nothing shared: a fan face down.
                    SizedBox(
                      width: card * 3.4,
                      height: card * 1.6,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          for (var i = 0; i < 5; i++)
                            Transform.translate(
                              offset: Offset((i - 2) * card * 0.52, (i - 2).abs() * card * 0.06),
                              child: Transform.rotate(
                                angle: (i - 2) * 0.13,
                                child: CardView(
                                  card: PlayingCard.parse(const ['Js', 'Jd', '8c', '5h', '2s'][i]),
                                  width: card,
                                  faceUp: i < 2,
                                ),
                              ),
                            ),
                        ],
                      ),
                    )
                  else
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < 5; i++)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 1.5),
                            child: CardView(
                              card: PlayingCard.parse(i < 3 ? _boards[board][i] : '2c'),
                              width: card,
                              faceUp: i < 3,
                            ),
                          ),
                      ],
                    ),
                  const SizedBox(height: 5),
                  Transform.scale(
                    scale: 0.82,
                    child: ChipPile(amount: pot, stacks: 3, perStack: 4, label: 'Pot '),
                  ),
                ],
              ),
            ),
          ),
          for (final (i, seat) in seats.indexed)
            Positioned(
              left: spot(i).dx - face / 2,
              top: spot(i).dy - face / 2,
              child: seat == null
                  ? Container(
                      width: face,
                      height: face,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Lounge.night.withValues(alpha: 0.55),
                        border: Border.all(color: Lounge.gold.withValues(alpha: 0.7), width: 2),
                      ),
                      child: Icon(
                        Icons.event_seat_rounded,
                        size: face * 0.5,
                        color: Lounge.gold.withValues(alpha: 0.8),
                      ),
                    )
                  : Container(
                      decoration: seat.$2 == null
                          ? null
                          : BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: seat.$2!, width: 3),
                            ),
                      child: Face(seat.$1, size: face),
                    ),
            ),
        ],
      );
    },
  );
}

/// Whoever (or whatever) you came for, large behind the table, with their
/// company to either side: a boss, all five of them, a trophy.
class LoungeHero extends StatelessWidget {
  const LoungeHero({
    super.key,
    required this.felt,
    required this.hero,
    this.company = const [],
    this.draw = false,
    this.pot = 0,
  });

  final Felt felt;

  /// Drawn in a square this picture gives it.
  final Widget Function(double size) hero;
  final List<Persona> company;
  final bool draw;
  final int pot;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final h = box.maxHeight, w = box.maxWidth;
      final tw = min(w * 0.86, 360.0), th = h * 0.56;
      final mid = Offset(w / 2, h * 0.84);
      final big = h * 0.52, small = h * 0.25;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: LampPainter(
                felt,
                Rect.fromCenter(center: mid, width: tw, height: th),
                Lounge.night,
                behind: true,
              ),
            ),
          ),
          for (final (i, p) in company.indexed)
            () {
              // Left, right, left…, further out each time.
              final out = 0.3 + 0.105 * (i ~/ 2), side = i.isEven ? -1 : 1;
              return Positioned(
                left: mid.dx + side * tw * out - small / 2,
                top: h * (0.47 + 0.07 * (i ~/ 2)) - small / 2,
                child: Face(p, size: small),
              );
            }(),
          Positioned(left: mid.dx - big / 2, top: h * 0.09, child: hero(big)),
          Positioned.fill(
            child: ClipRect(
              child: CustomPaint(
                painter: LampPainter(
                  felt,
                  Rect.fromCenter(center: mid, width: tw, height: th),
                  Lounge.night,
                  room: false,
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: h * 0.72,
            child: IgnorePointer(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < (draw ? 5 : 2); i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      child: Transform.rotate(
                        angle: (i - (draw ? 2 : 0.5)) * 0.09,
                        child: CardView(card: null, width: h * 0.1, faceUp: false),
                      ),
                    ),
                  if (pot > 0) ...[
                    const SizedBox(width: 10),
                    Transform.scale(scale: 0.82, child: ChipPile(amount: pot, stacks: 3, perStack: 4)),
                  ],
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// The lamp-lit wall and the table under it.
class LampPainter extends CustomPainter {
  LampPainter(this.felt, this.table, this.night, {this.room = true, this.behind = false});

  /// The wall and its light; the table. ([behind]: the light only sits
  /// higher, where the big face goes.)
  final bool room, behind;

  final Felt felt;
  final Rect table;
  final Color night;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    if (room) _wall(canvas, size, all);
    if (behind) return;
    _table(canvas);
  }

  void _wall(Canvas canvas, Size size, Rect all) {
    canvas.drawRect(all, Paint()..color = night);
    // The lamp: its light on the wall behind, and the shade up top.
    canvas.drawRect(
      all,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(0, behind ? -0.2 : 2 * table.center.dy / size.height - 1),
          radius: 0.95,
          colors: [
            Color.lerp(felt.lit, Lounge.lamp, 0.45)!.withValues(alpha: 0.5),
            felt.felt.withValues(alpha: 0.22),
            night.withValues(alpha: 0),
          ],
          stops: const [0, 0.55, 1],
        ).createShader(all),
    );
  }

  void _table(Canvas canvas) {
    final r = Radius.circular(table.height / 2);
    final rail = RRect.fromRectAndRadius(table, r);
    canvas.drawRRect(rail.shift(const Offset(0, 9)), Paint()..color = Colors.black.withValues(alpha: 0.45));
    canvas.drawRRect(
      rail,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(felt.rail, Colors.white, 0.18)!, felt.rail],
        ).createShader(table),
    );
    final ink = Paint()
      ..color = Toon.inkLight
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    canvas.drawRRect(rail, ink);
    final cloth = rail.deflate(11);
    canvas.drawRRect(
      cloth,
      Paint()
        ..shader = RadialGradient(
          colors: [Color.lerp(felt.lit, Lounge.lamp, 0.14)!, felt.lit, felt.felt],
          stops: const [0, 0.45, 1],
          radius: 0.9,
        ).createShader(cloth.outerRect),
    );
    canvas.drawRRect(cloth, ink..strokeWidth = 2);
    canvas.drawRRect(
      cloth.deflate(table.height * 0.11),
      Paint()
        ..color = felt.line.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    if (felt.gold) {
      canvas.drawRRect(
        rail.deflate(4),
        Paint()
          ..color = felt.line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }
  }

  @override
  bool shouldRepaint(LampPainter old) => old.felt != felt || old.table != table || old.night != night;
}
