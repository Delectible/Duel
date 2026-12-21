import 'dart:math';

import 'package:flutter/material.dart';

import '../account/account.dart';
import '../account/stake.dart';
import '../avatars/faces.dart';
import '../cards/card_view.dart';
import '../recap/recap.dart';
import '../recap/recap_view.dart';
import 'package:duel_engine/cards.dart';
import '../help/game_guide.dart';
import '../../features/friends/other_devices.dart';
import '../../features/settings/sound_controls.dart';
import '../online/watching.dart';
import '../theme/toon.dart';
import '../web/desktop.dart';

/// Pieces every game table uses: the top bar, the commentary strip, the
/// game-over card and a few animations.

/// Centres [child] on [at] inside a Stack.
class At extends StatelessWidget {
  const At(this.at, {super.key, required this.child});

  final Offset at;
  final Widget child;

  @override
  Widget build(BuildContext context) => Positioned(
    left: at.dx,
    top: at.dy,
    child: FractionalTranslation(translation: const Offset(-0.5, -0.5), child: child),
  );
}

/// Slides in from [from] (offset) and fades up, after [delay] ms.
class DealIn extends StatelessWidget {
  const DealIn({super.key, required this.child, this.delay = 0, this.from = const Offset(0, 120)});

  final Widget child;
  final int delay;
  final Offset from;

  @override
  Widget build(BuildContext context) {
    final total = 350 + delay;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: Curves.easeOutCubic),
      builder: (context, t, child) => Transform.translate(
        offset: from * (1 - t),
        child: Opacity(opacity: t, child: child),
      ),
      child: child,
    );
  }
}

/// Pops in with a bounce.
class Pop extends StatelessWidget {
  const Pop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 420),
    curve: Curves.elasticOut,
    builder: (context, t, child) => Transform.scale(scale: t, child: child),
    child: child,
  );
}

/// Cards flying from [from] to [to] (fanned a little), fading as they land.
class FlyingCards extends StatelessWidget {
  const FlyingCards({
    super.key,
    required this.from,
    required this.to,
    required this.cards,
    required this.width,
    this.faceUp = false,
  });

  final Offset from;
  final Offset to;
  final List<PlayingCard> cards;
  final double width;
  final bool faceUp;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 650),
    curve: Curves.easeInOutCubic,
    builder: (context, t, child) {
      final lift = sin(t * pi) * 40;
      return At(
        Offset.lerp(from, to, t)! - Offset(0, lift),
        child: Opacity(opacity: t < 0.85 ? 1 : (1 - t) / 0.15, child: child),
      );
    },
    child: IgnorePointer(
      child: SizedBox(
        width: width * (1 + 0.35 * (cards.length - 1)),
        height: width * 1.4,
        child: Stack(
          children: [
            for (final (i, c) in cards.indexed)
              Positioned(
                left: i * width * 0.35,
                child: Transform.rotate(
                  angle: (i - (cards.length - 1) / 2) * 0.12,
                  child: CardView(card: c, width: width, faceUp: faceUp),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// The felt every card table sits on.
class FeltPanel extends StatelessWidget {
  const FeltPanel({super.key});

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Container(
      margin: const EdgeInsets.fromLTRB(10, 6, 10, 0),
      decoration: BoxDecoration(
        color: Toon.felt,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Toon.wood, width: 10),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Toon.ink, width: 2.5),
      ),
    ),
  );
}

/// How a game screen sits: upright, the top bar, commentary, table and
/// controls stack top to bottom; on its side (landscape) the table fills
/// the left and the rest stacks in a panel on the right.
class GameLayout extends StatelessWidget {
  const GameLayout({
    super.key,
    required this.top,
    required this.commentary,
    required this.table,
    required this.controls,
    this.panelExtra,
  });

  final Widget top;
  final Widget commentary;
  final Widget table;
  final Widget controls;

  /// Landscape only: shown in the side panel between commentary and
  /// controls (e.g. who's playing).
  final Widget? panelExtra;

  /// Wide enough for the side panel?
  static bool isWide(Size size) => size.width > size.height * 1.15;

  /// The side panel's width in a layout [width] wide.
  static double panelWidth(double width) => (width * 0.36).clamp(250.0, 340.0);

  /// Whether the game around [context] is laid out on its side.
  static bool wide(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Landscape>()?.wide ?? false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => _Landscape(wide: isWide(box.biggest), child: _layout(box)),
  );

  Widget _layout(BoxConstraints box) {
    {
      // Each part paints on its own layer: a ticking clock in the
      // controls or a line of commentary doesn't redraw the whole table.
      final table = RepaintBoundary(child: this.table);
      final top = RepaintBoundary(child: this.top);
      final commentary = RepaintBoundary(child: this.commentary);
      final controls = RepaintBoundary(child: this.controls);
      if (!isWide(box.biggest)) {
        return Column(
          children: [
            top,
            commentary,
            Expanded(child: table),
            controls,
          ],
        );
      }
      final panel = panelWidth(box.maxWidth);
      return Row(
        children: [
          Expanded(
            child: Padding(padding: const EdgeInsets.only(bottom: 6), child: table),
          ),
          SizedBox(
            width: panel,
            child: SidePanel(
              child: Column(
                children: [
                  top,
                  commentary,
                  Expanded(
                    child: Align(alignment: Alignment.center, child: panelExtra ?? const SizedBox.shrink()),
                  ),
                  controls,
                ],
              ),
            ),
          ),
        ],
      );
    }
  }
}

class _Landscape extends InheritedWidget {
  const _Landscape({required this.wide, required super.child});

  final bool wide;

  @override
  bool updateShouldNotify(_Landscape old) => old.wide != wide;
}

/// Marks the landscape side panel, where the commentary gets an extra line.
class SidePanel extends InheritedWidget {
  const SidePanel({super.key, required super.child});

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SidePanel>() != null;

  @override
  bool updateShouldNotify(SidePanel old) => false;
}

/// Back, title + subtitle, stake, and the ? guide.
class GameTopBar extends StatelessWidget {
  const GameTopBar({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onLeave,
    this.ticket,
    required this.guide,
    required this.stage,
    this.badge,
  });

  final String title;
  final String subtitle;
  final VoidCallback onLeave;

  /// The stake shown on the right (none: no stake, e.g. Blackjack).
  final StakeTicket? ticket;

  /// Shown instead of the stake.
  final Widget? badge;
  final List<GuideStage> guide;
  final String? Function() stage;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
    child: Row(
      children: [
        ToonButton(
          color: Toon.card,
          padding: const EdgeInsets.all(8),
          tooltip: 'Leave game',
          onPressed: onLeave,
          child: const Icon(Icons.arrow_back_rounded),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Toon.text(18, weight: FontWeight.w700)),
              if (WatchingScope.of(context))
                WatchingLine(subtitle)
              else
                Text(
                  subtitle,
                  style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
                ),
            ],
          ),
        ),
        if (WatchingScope.of(context))
          const SizedBox.shrink()
        else if (badge != null)
          badge!
        else if (ticket != null)
          StakeBadge(ticket!),
        const SizedBox(width: 8),
        // Your other devices in the app (a phone, a browser), small.
        const OtherDevicesChip(),
        const SoundButton(),
        const SizedBox(width: 6),
        GuideButton(title: title, stages: guide, current: stage),
      ],
    ),
  );
}

/// What just happened and what you can do, in up to two lines. Yellow when
/// it's your move.
class CommentaryStrip extends StatelessWidget {
  const CommentaryStrip({super.key, required this.text, required this.yourMove, this.leading});

  final String text;
  final bool yourMove;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final bg = yourMove ? Toon.yellow : Toon.card;
    final lines = SidePanel.of(context) ? 3 : 2;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: ToonBox(
        color: bg,
        shadow: 3,
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 8)],
            Expanded(
              child: SizedBox(
                height: lines * 17.0 + 6,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  // The old line fades out before the new one fades in, so
                  // two lines never show on top of each other.
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: CurvedAnimation(parent: a, curve: const Interval(0.5, 1)),
                    child: child,
                  ),
                  layoutBuilder: (current, previous) {
                    // A line that comes back while an old copy still fades
                    // out would clash: show each line once.
                    final seen = <Key?>{current?.key};
                    return Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        for (final w in previous)
                          if (seen.add(w.key)) w,
                        ?current,
                      ],
                    );
                  },
                  child: Text(
                    // Written for fingers: "click" on a desktop.
                    Desktop.words(text),
                    key: ValueKey(text),
                    maxLines: lines,
                    overflow: TextOverflow.ellipsis,
                    style: Toon.text(14, color: Toon.on(bg)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// How long a [SpeechBubble] saying [text] stays up (milliseconds, at
/// normal pace): at least [least], longer for a long line, so there's
/// time to read it (about 14 letters a second, and a moment to look).
int readMs(String text, {int least = 3200}) => max(least, 1500 + text.length * 70);

/// A speech bubble with a little tail, popping in.
class SpeechBubble extends StatelessWidget {
  const SpeechBubble(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  /// How big a bubble saying [text] is ([maxWidth] wide at most, padding,
  /// the outline and its shadow).
  /// [context]: the text style and scale it will be drawn with.
  static Size sizeOf(String text, BuildContext context, {double maxWidth = 170}) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(Toon.text(13))),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling,
    )..layout(maxWidth: maxWidth - 20 - Toon.outline * 2);
    final size = Size(painter.width + 20 + Toon.outline * 2, painter.height + 10 + Toon.outline * 2 + 2);
    painter.dispose();
    return size;
  }

  @override
  Widget build(BuildContext context) {
    final bg = color ?? Toon.cardFace;
    return Pop(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 170),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: Toon.box(bg, radius: 12, shadow: 2),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: Toon.text(13, color: Toon.on(bg)),
          ),
        ),
      ),
    );
  }
}

/// [bubble] at [spot] (from [bubbleSpot]), wrapped to its width.
class BubbleAt extends StatelessWidget {
  const BubbleAt(this.spot, {super.key, required this.bubble});

  final Rect spot;
  final Widget bubble;

  @override
  Widget build(BuildContext context) => Positioned(
    left: spot.left,
    top: spot.top,
    // A pixel to spare: the same lines as measured.
    width: spot.width + 1,
    child: bubble,
  );
}

/// A side of a seat that a speech bubble can go on ([bubbleSpot]).
enum BubbleSide { above, below, left, right }

/// Where a [SpeechBubble] saying [text] goes, as a rect in an [area] (the
/// table's box): the first of [sides] round the speaker's [seat] (its face,
/// name and whatever hangs off them) that's inside the area and clear of
/// [hard] (faces, cards, other bubbles, notices) and [soft] (best avoided:
/// chips), then the same places nudged a little. Beside the seat, level
/// with [level] (its face; else the seat's middle). It may come back
/// narrower than the bubble would be (wrapped onto more lines): place it
/// with [BubbleAt]. Null when nowhere is
/// clear of [hard] (a crowded table on a small phone): better unsaid than
/// over someone's face or cards; with [always], the place least in the way.
Rect? bubbleSpot({
  required String text,
  required BuildContext context,
  required Rect seat,
  required Size area,
  required List<BubbleSide> sides,
  List<Rect> hard = const [],
  List<Rect> soft = const [],
  double? level,
  double gap = 2,
  bool always = false,
}) {
  final inside = (Offset.zero & area).deflate(2);
  double over(Rect r, List<Rect> busy) {
    var sum = 0.0;
    for (final b in busy) {
      final x = r.intersect(b);
      if (x.width > 0 && x.height > 0) sum += x.width * x.height;
    }
    return sum;
  }

  Rect? best;
  var least = double.infinity;
  // As it comes, then wrapped narrower if that doesn't fit.
  final natural = SpeechBubble.sizeOf(text, context);
  for (final size in [natural, if (natural.width > 124) SpeechBubble.sizeOf(text, context, maxWidth: 120)]) {
    final (w, h) = (size.width, size.height);
    double across(double left) => left.clamp(4.0, max(4.0, area.width - 4 - w));
    final mid = (level ?? seat.center.dy) - h / 2;
    final first = [
      for (final side in sides)
        (
          side,
          switch (side) {
            BubbleSide.above => Rect.fromLTWH(across(seat.center.dx - w / 2), seat.top - gap - h, w, h),
            BubbleSide.below => Rect.fromLTWH(across(seat.center.dx - w / 2), seat.bottom + gap, w, h),
            BubbleSide.left => Rect.fromLTWH(seat.left - gap - w, mid, w, h),
            BubbleSide.right => Rect.fromLTWH(seat.right + gap, mid, w, h),
          },
        ),
    ];
    // Then nudged (above and below: sideways; beside: up or down),
    // nearest first.
    final tries = [
      for (final (_, r) in first) r,
      for (final step in [
        16.0,
        32.0,
        48.0,
        64.0,
        if (always) ...[80.0, 96.0, 112.0],
      ])
        for (final (side, r) in first)
          for (final sign in [1.0, -1.0])
            side == BubbleSide.above || side == BubbleSide.below
                ? Rect.fromLTWH(across(r.left + sign * step * 1.5), r.top, w, h)
                : r.shift(Offset(0, sign * step)),
    ];
    for (final r in tries) {
      if (!inside.contains(r.topLeft) || !inside.contains(r.bottomRight)) continue;
      final hit = over(r, hard);
      if (hit > 0 && !always) continue;
      final cost = hit * 4 + over(r, soft);
      if (cost == 0) return r;
      if (cost < least) (best, least) = (r, cost);
    }
    if (best == null && always && size == natural && tries.isNotEmpty) {
      // Off the area everywhere: the first place, pulled in.
      final r = tries.first;
      best = Rect.fromLTWH(across(r.left), r.top.clamp(4.0, max(4.0, area.height - 4 - h)), w, h);
      least = double.infinity;
    }
  }
  return best;
}

/// Win / lose card over the table: the winner's face, the money, and Play
/// again / Games. Suits burst out when you win.
class GameOverCard extends StatelessWidget {
  const GameOverCard({
    super.key,
    required this.face,
    required this.title,
    required this.subtitle,
    required this.ticket,
    required this.won,
    required this.onAgain,
    required this.onLeave,
    this.againLabel = 'Play again',
    this.leaveLabel = 'Games',
    this.extra,
    this.recap,
    this.showAgain = true,
  });

  /// False: no again button, only the way out (online guests where the
  /// host starts a rematch).
  final bool showAgain;

  /// Under the subtitle (BS: the awards).
  final Widget? extra;

  /// Everyone's place and play, Improve your game and the leaderboard
  /// (written down to the account once shown).
  final GameRecap? recap;

  final Persona face;
  final String title;
  final String subtitle;
  final StakeTicket ticket;
  final bool won;

  /// Null greys the button out (online: waiting for the others).
  final VoidCallback? onAgain;
  final VoidCallback onLeave;
  final String againLabel;
  final String leaveLabel;

  /// Watching (not seated): nothing; the frame's card says who won.
  @override
  Widget build(BuildContext context) => WatchingScope.of(context) ? const SizedBox.shrink() : _card(context);

  Widget _card(BuildContext context) => ColoredBox(
    color: Toon.ink.withValues(alpha: 0.55),
    child: Stack(
      children: [
        if (won) const Positioned.fill(child: IgnorePointer(child: SuitConfetti())),
        Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.7, end: 1),
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeOutBack,
            builder: (context, s, child) => Transform.scale(scale: s, child: child),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: EndCardBody.maxWidth(context, recap: recap != null)),
                child: ToonBox(
                  color: Toon.paper,
                  padding: const EdgeInsets.all(20),
                  child: EndCardBody(
                    recap: recap,
                    split: extra != null ? 6 : 5,
                    main: [
                      Face(face, size: 72),
                      const SizedBox(height: 10),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: Toon.text(28, weight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        textAlign: TextAlign.center,
                        style: Toon.text(16, weight: FontWeight.w500),
                      ),
                      if (extra != null) Padding(padding: const EdgeInsets.only(top: 10), child: extra),
                      const SizedBox(height: 10),
                      StakeResult(ticket),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: ToonButton(
                              color: Toon.card,
                              key: const Key('over leave'),
                              onPressed: onLeave,
                              child: FittedBox(child: Text(leaveLabel, maxLines: 1)),
                            ),
                          ),
                          if (showAgain) ...[
                            const SizedBox(width: 10),
                            Expanded(
                              child: ToonButton(
                                key: const Key('again'),
                                color: Toon.green,
                                onPressed: onAgain,
                                child: FittedBox(child: Text(againLabel, maxLines: 1)),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Suits bursting out from the middle.
class SuitConfetti extends StatelessWidget {
  const SuitConfetti({super.key});

  @override
  Widget build(BuildContext context) {
    final rng = Random(8);
    final bits = [
      for (var i = 0; i < 24; i++)
        (angle: rng.nextDouble() * 2 * pi, dist: 140 + rng.nextDouble() * 220, suit: Suit.values[i % 4]),
    ];
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 1600),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) => Stack(
        alignment: Alignment.center,
        children: [
          for (final b in bits)
            Transform.translate(
              offset: Offset(cos(b.angle), sin(b.angle)) * b.dist * t + Offset(0, 120 * t * t),
              child: Opacity(
                opacity: (1 - t).clamp(0, 1),
                child: Transform.rotate(angle: t * 4, child: SuitIcon(b.suit, size: 26)),
              ),
            ),
        ],
      ),
    );
  }
}

/// A seat's face in its ring, as at every table (yellow / orange when it's
/// their turn).
class FaceRing extends StatelessWidget {
  const FaceRing(this.persona, {super.key, this.size = 44, this.color});

  final Persona persona;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 200),
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: color ?? Toon.card,
      shape: BoxShape.circle,
      border: Border.all(color: Toon.ink, width: Toon.outline),
      boxShadow: [BoxShadow(color: Toon.ink, offset: const Offset(0, 3))],
    ),
    child: Face(persona, size: size),
  );
}

/// Every card game's reveal: turns a card over as it lands (horizontal squash and stretch).
class FlipIn extends StatelessWidget {
  const FlipIn({super.key, required this.child, this.delay = 0});

  final Widget child;
  final int delay;

  @override
  Widget build(BuildContext context) {
    final total = 320 + delay;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: Curves.easeOutBack),
      builder: (context, t, child) => Transform(
        alignment: Alignment.center,
        transform: Matrix4.diagonal3Values(t.clamp(0.0, 1.2), 1, 1),
        child: Opacity(opacity: t.clamp(0.0, 1.0), child: child),
      ),
      child: child,
    );
  }
}

/// Every card game's deal: one card waits its turn, spins across face down from the
/// dealer and lands; [flip] turns it over once it's down (yours).
class DealCard extends StatelessWidget {
  const DealCard({
    super.key,
    required this.child,
    required this.from,
    required this.delay,
    required this.width,
    this.flip = false,
  });

  final Widget child;
  final Offset from;
  final int delay;
  final double width;
  final bool flip;

  static const _flight = 330, _turn = 240;

  @override
  Widget build(BuildContext context) {
    final total = delay + _flight + (flip ? _turn : 0);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      builder: (context, t, child) {
        final ms = t * total;
        if (ms < delay) return Opacity(opacity: 0, child: child);
        final fly = Curves.easeOutCubic.transform(((ms - delay) / _flight).clamp(0.0, 1.0));
        if (fly < 1 || flip && ms < delay + _flight + _turn / 2) {
          // In the air (or the first half of turning over): its back.
          final squash = flip && fly >= 1 ? 1 - ((ms - delay - _flight) / (_turn / 2)).clamp(0.0, 1.0) : 1.0;
          return Transform.translate(
            offset: from * (1 - fly),
            child: Transform.rotate(
              angle: (1 - fly) * 2.4,
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.diagonal3Values(max(squash, 0.001), 1, 1),
                child: CardView(card: null, width: width, faceUp: false),
              ),
            ),
          );
        }
        if (!flip || ms >= total) return child!;
        // The second half of turning over: the face opens out.
        final open = ((ms - delay - _flight - _turn / 2) / (_turn / 2)).clamp(0.0, 1.0);
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.diagonal3Values(max(open, 0.001), 1, 1),
          child: child,
        );
      },
      child: child,
    );
  }
}

/// A card already down turning face up (a hole card, a bid): its back
/// squashes away and the face opens out, at the same speed as a dealt
/// card turning over.
class TurnOver extends StatelessWidget {
  const TurnOver({super.key, required this.card, required this.width, this.delay = 0, this.glow = false});

  final PlayingCard card;
  final double width;
  final int delay;
  final bool glow;

  static const _turn = 240;

  @override
  Widget build(BuildContext context) {
    final total = delay + _turn;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      builder: (context, t, _) {
        final ms = t * total;
        final u = ((ms - delay) / _turn).clamp(0.0, 1.0);
        final up = u >= 0.5;
        final squash = up ? (u - 0.5) * 2 : 1 - u * 2;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.diagonal3Values(max(squash, 0.001), 1, 1),
          child: CardView(card: card, width: width, faceUp: up, glow: up && glow),
        );
      },
    );
  }
}

/// A seat's name card under its face: the name, then a line in bold
/// (books, points, chips).
class NamePlate extends StatelessWidget {
  const NamePlate(this.name, {super.key, this.line, this.color, this.lineColor, this.maxWidth = 96});

  /// How wide it may grow before a long name is cut short.
  final double maxWidth;

  final String name;
  final String? line;
  final Color? color;
  final Color? lineColor;

  @override
  Widget build(BuildContext context) {
    final bg = color ?? Toon.card;
    return Container(
      constraints: BoxConstraints(maxWidth: maxWidth),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: Toon.box(bg, radius: 10, shadow: 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Toon.text(12, color: Toon.on(bg)),
          ),
          if (line != null)
            Text(
              line!,
              maxLines: 1,
              style: Toon.text(12, weight: FontWeight.w700, color: lineColor ?? Toon.on(bg)),
            ),
        ],
      ),
    );
  }
}

/// Your pips (what's in the bank, off the table), kept in view where you
/// bet (Blackjack, cash tables). Red when you're in debt.
class BalancePill extends StatelessWidget {
  const BalancePill({super.key, required this.account, this.label = 'Bank'});

  final Account account;
  final String label;

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: account, builder: (context, _) => _pill());

  Widget _pill() {
    final a = account;
    final debt = a.inDebt;
    return Container(
      key: const Key('balance'),
      constraints: const BoxConstraints(minWidth: 56),
      padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 6),
      decoration: Toon.box(debt ? Toon.red : Toon.cardFace, radius: 10, shadow: 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            child: Text(
              debt ? '−${a.money(-a.balance)}' : a.money(a.balance),
              maxLines: 1,
              style: Toon.text(15, weight: FontWeight.w700, color: debt ? Colors.white : Toon.inkLight),
            ),
          ),
          Text(label, style: Toon.text(10, color: debt ? Colors.white : Toon.inkLight)),
        ],
      ),
    );
  }
}
