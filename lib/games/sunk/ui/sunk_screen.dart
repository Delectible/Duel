import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/sunk/sunk.dart';
import '../../../core/session/auto_skip.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/account/account.dart';
import '../../../core/account/stake.dart';
import '../../../core/help/game_guide.dart';
import '../../../core/online/online_link.dart';
import '../../../core/session/bot_game_save.dart';
import '../../../core/recap/player_card.dart';
import '../../../core/table/table_bits.dart';
import '../sunk_notes.dart';
import '../../../core/theme/desktop.dart';
import '../../../core/web/desktop.dart';
import '../../../core/theme/slow_ticker.dart';
import '../../../core/theme/toon.dart';
import 'sunk_art.dart';
import 'sunk_controller.dart';

const sunkGuide = [
  GuideStage(
    'dive',
    'Your turn',
    'Dive or surface. Dive: flip the top card of the sea and add a treasure to your bag. Surface: bank your bag '
        '(add it to your score) and sit out the rest of the round.',
    icon: Icons.scuba_diving_rounded,
  ),
  GuideStage(
    'choose',
    'Keep one of two',
    'One card always lies face up beside the sea: the drift. When you dive, keep the card you flipped or the '
        'drift card. The one you don\'t keep becomes the drift, so you choose what the next diver sees.',
    icon: Icons.compare_arrows_rounded,
  ),
  GuideStage(
    'sunk',
    'Sinking',
    'Each number fits in your bag once. If neither card can go in (both are numbers you already hold), you sink: '
        'your bag is lost for the round. If the drift card fits your bag, a dive can\'t sink you.',
    icon: Icons.warning_rounded,
  ),
  GuideStage(
    'sea',
    'Count the sea',
    'There\'s one 1, two 2s … eight 8s: big treasures score more but have more twins to sink you. The strip at the '
        'bottom shows how many of each are left in the sea; red dots are twins of numbers you hold. The sea is '
        'only reshuffled when it runs dry.',
    icon: Icons.grid_view_rounded,
  ),
  GuideStage(
    'specials',
    'Spare Air and Captain Boo',
    'Spare Air: keep it instead of a treasure; it saves you from one sinking this round. Captain Boo: whoever '
        'flips him makes everyone else still diving flip a card they must keep (or sink), then flips again.',
    icon: Icons.auto_awesome_rounded,
  ),
  GuideStage(
    'end',
    'Winning',
    'Six different treasures bring you up at once with $sunkHaulBonus more: a full haul. When everyone is up or '
        'sunk, the round ends. After the last round, the most treasure wins.',
    icon: Icons.emoji_events_rounded,
  ),
];

/// Sunk against bots, or with your party.
class SunkScreen extends StatefulWidget {
  const SunkScreen({
    super.key,
    this.bots = 2,
    this.difficulty = Difficulty.normal,
    this.rounds = sunkRounds,
    this.pace = 1,
    this.seed,
    this.stake,
  }) : link = null;

  SunkScreen.online({super.key, required OnlineLink this.link, required StakeTicket this.stake})
    : bots = link.n - 1,
      difficulty = Difficulty.normal,
      rounds = link.state['rounds'] as int? ?? sunkRounds,
      pace = 1,
      seed = null;

  final OnlineLink? link;
  final int bots;
  final Difficulty difficulty;
  final int rounds;
  final double pace;
  final int? seed;
  final StakeTicket? stake;

  @override
  State<SunkScreen> createState() => _SunkScreenState();
}

class _SunkScreenState extends State<SunkScreen> with SlowTickerProviderStateMixin {
  late final Account _account = AccountScope.maybeRead(context) ?? Account();
  late StakeTicket _ticket =
      widget.stake ??
      StakeTicket(
        account: _account,
        gameId: 'sunk',
        stake: 0,
        opponents: widget.bots,
        difficulty: widget.difficulty,
      );

  /// A bot game: saved after every move (and maybe picked up again).
  late final BotGameSlot? _slot = widget.link == null ? BotGameSlot.of(context) : null;

  late final SunkController _c = SunkController(
    bots: widget.bots,
    difficulty: widget.difficulty,
    rounds: widget.rounds,
    pace: widget.pace,
    rng: widget.seed == null ? null : Random(widget.seed),
    you: _account.persona,
    link: widget.link,
    saved: _slot?.take(),
    // Watching: the walkthrough waits for their own first game.
    wantsIntro: () => !_account.sawTip('sunk.intro') && !(widget.link?.watching ?? false),
  )..addListener(_settle);

  @override
  void initState() {
    super.initState();
    _slot?.follow(_c, () => _ticket);
  }

  /// The sea's slow loop (light, weed, bubbles, the ghost's bob).
  late final AnimationController _sea = AnimationController(vsync: this, duration: const Duration(seconds: 7))
    ..repeat();

  void _settle() {
    if (_c.game.isOver && !_ticket.settled) {
      final w = _c.game.winners;
      _ticket.settle(!w.contains(0) ? Outcome.loss : (w.length == 1 ? Outcome.win : Outcome.tie));
    }
  }

  void _introRead() {
    _account.tipShown('sunk.intro');
    _c.closeIntro();
  }

  @override
  void dispose() {
    _slot?.stop();
    _sea.dispose();
    _c.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    final link = widget.link;
    if (link != null) return link.leave(context, _ticket, over: _c.game.isOver);
    if (_c.game.isOver || await confirmLeave(context, _ticket)) {
      if (mounted) Navigator.of(context).pop();
    }
  }

  String? _stage() {
    if (_c.game.isOver) return 'end';
    return switch (_c.showing) {
      SunkBusted() || SunkSaved() => 'sunk',
      SunkSurfaced() || SunkRoundOver() => 'end',
      SunkBoo() => 'specials',
      SunkReshuffled() => 'sea',
      _ => _c.choosing ? 'choose' : 'dive',
    };
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: Scaffold(
      body: Zoom.game(
        child: SafeArea(
          child: ListenableBuilder(
            listenable: _c,
            builder: (context, _) => Stack(
              children: [
                GameLayout(
                  top: GameTopBar(
                    title: 'Sunk',
                    subtitle: widget.link != null
                        ? 'Round ${_c.view.round} of ${_c.game.rounds} · with your party'
                              '${_c.yourTurn ? ' · ${widget.link!.secondsLeft}s' : ''}'
                        : 'Round ${_c.view.round} of ${_c.game.rounds} · ${widget.difficulty.label}',
                    onLeave: _leave,
                    ticket: _ticket,
                    guide: sunkGuide,
                    stage: _stage,
                  ),
                  commentary: CommentaryStrip(
                    trailing: _c.link == null ? const AutoSkipPill() : null,
                    text: _c.commentary(),
                    yourMove: _c.yourTurn,
                    leading: ScorePill(value: _c.view.scores[0], label: 'score'),
                  ),
                  // Margins as at every table (the sea ran to the screen's
                  // edges, and so did the buttons).
                  table: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
                    child: _Table(c: _c, sea: _sea),
                  ),
                  controls: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                    // A keyboard: D (or Space) dives, S surfaces; choosing, 1
                    // keeps the drift card and 2 the new one.
                    child: GameKeys(
                      keys: {
                        LogicalKeyboardKey.keyD: _c.canDive ? _c.dive : null,
                        LogicalKeyboardKey.space: _c.canDive ? _c.dive : null,
                        LogicalKeyboardKey.keyS: _c.canDive && _c.game.worth(0) > 0 ? _c.surface : null,
                        ...GameKeys.numbered([
                          _c.choosing ? () => _c.keep(drift: true) : null,
                          _c.choosing ? () => _c.keep(drift: false) : null,
                        ]),
                      },
                      child: _Controls(c: _c),
                    ),
                  ),
                ),
                if (_c.intro && !_c.game.isOver) Positioned.fill(child: SunkIntro(onDone: _introRead)),
                if (_c.game.isOver && _c.showing == null) Positioned.fill(child: _over(context)),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _over(BuildContext context) {
    final g = _c.game;
    final w = g.winners;
    final tie = w.length > 1;
    final won = w.contains(0) && !tie;
    return GameOverCard(
      face: _c.personas[w.contains(0) ? 0 : w.first],
      title: tie
          ? (w.contains(0) ? "It's a tie!" : 'A tie')
          : (won ? 'Treasure hunter!' : '${_c.personas[w.first].name} won'),
      subtitle: won
          ? 'You brought up ${g.scores[0]} in ${g.rounds} rounds.'
          : '${g.scores[w.first]} to your ${g.scores[0]}.',
      ticket: _ticket,
      recap: _c.recap,
      won: won,
      onAgain: widget.link == null
          ? () {
              setState(() => _ticket = _ticket.again());
              _c.playAgain();
            }
          : widget.link!.rematch,
      againLabel: widget.link?.rematchLabel ?? 'Play again',
      leaveLabel: widget.link == null ? 'Back' : 'Back to party',
      onLeave: widget.link == null ? () => Navigator.of(context).pop() : _leave,
    );
  }
}

/// The sea: the other divers along the top, the dive site (the sea's pile,
/// the drift, the card just turned up, Captain Boo over the wreck), and
/// your bag with what's left in the sea along the bottom.
class _Table extends StatelessWidget {
  const _Table({required this.c, required this.sea});

  final SunkController c;
  final Animation<double> sea;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = Size(box.maxWidth, box.maxHeight);
      final others = [for (var p = 1; p < c.players; p++) p];
      final compact = size.height < 420 || others.length > 3;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: sea,
                builder: (context, _) =>
                    CustomPaint(painter: SeaPainter(sea.value), foregroundPainter: BubblesPainter(sea.value)),
              ),
            ),
          ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                children: [
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 6,
                    runSpacing: 6,
                    children: [for (final p in others) _Diver(c: c, p: p, compact: compact)],
                  ),
                  Expanded(
                    child: _Site(c: c, sea: sea),
                  ),
                  _Strip(c: c, compact: size.height < 380),
                ],
              ),
            ),
          ),
          // What just happened, big.
          if (c.showing != null)
            Positioned(
              left: 0,
              right: 0,
              top: size.height * 0.36,
              child: IgnorePointer(
                child: Center(child: _Banner(c: c)),
              ),
            ),
        ],
      );
    },
  );
}

/// Someone else: their face, what they've banked, what's in their bag;
/// up on the boat, sunk, or diving.
class _Diver extends StatelessWidget {
  const _Diver({required this.c, required this.p, required this.compact});

  final SunkController c;
  final int p;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final v = c.view;
    final g = c.game;
    final st = v.state[p];
    final turn = g.turn == p && !g.isOver && st == SunkState.diving;
    final said = c.speech[p];
    final bag = [...v.bags[p]]..sort((a, b) => a.value.compareTo(b.value));
    final token = compact ? 14.0 : 17.0;
    final plate = AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
      decoration: Toon.box(turn ? Toon.yellow : Toon.cardFace, radius: 14, shadow: 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedOpacity(
            duration: Motion.of(const Duration(milliseconds: 300)),
            opacity: st == SunkState.busted ? 0.45 : 1,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                FaceRing(c.personas[p], size: compact ? 24 : 30, color: Deep.foam),
                if (c.thinking == p)
                  Positioned(
                    right: -3,
                    top: -3,
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: Toon.orange,
                        shape: BoxShape.circle,
                        border: Border.all(color: Toon.inkLight, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: compact ? 58 : 72),
                    child: Text(
                      c.personas[p].name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Toon.text(compact ? 11 : 12, weight: FontWeight.w700, color: Toon.inkLight),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '${v.scores[p]}',
                    style: Toon.text(compact ? 12 : 14, weight: FontWeight.w700, color: Deep.goldDark),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              SizedBox(
                height: token + 3,
                child: switch (st) {
                  SunkState.surfaced => const _Tag('up', Toon.green),
                  SunkState.busted => const _Tag('sunk', Toon.red),
                  SunkState.diving => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final card in bag)
                        Padding(
                          padding: const EdgeInsets.only(right: 1),
                          child: TreasureToken(card.value, size: token, key: ValueKey('t$p ${card.value}')),
                        ),
                      if (v.air[p] > 0) Icon(Icons.air_rounded, size: token, color: Toon.orange),
                      if (bag.isEmpty && v.air[p] == 0)
                        Text('diving', style: Toon.text(11, color: Toon.muted)),
                    ],
                  ),
                },
              ),
            ],
          ),
        ],
      ),
    );
    return Column(
      key: Key('diver $p'),
      mainAxisSize: MainAxisSize.min,
      children: [
        PlayerTap(table: _info(c), who: c.personas[p], bot: c.isBot(p), child: plate),
        if (said != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: SpeechBubble(said, key: ValueKey('say $p ${c.speechId}')),
          ),
      ],
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
    child: Text(
      text,
      style: Toon.text(11, weight: FontWeight.w700, color: Toon.on(color)),
    ),
  );
}

/// The dive site: the sea's pile, the drift, the card just turned up, and
/// Captain Boo (with what he says) over the wreck.
class _Site extends StatelessWidget {
  const _Site({required this.c, required this.sea});

  final SunkController c;
  final Animation<double> sea;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth, h = box.maxHeight;
      final v = c.view;
      final g = c.game;
      final booSize = min(h * 0.6, w * 0.24).clamp(48.0, 120.0);
      // Upright with room to spare, the cards sit above Captain Boo, as
      // wide as the sea; else beside him.
      final tallW = min((w - 40) / 3.3, (h - booSize - 44) / 1.4);
      final tall = tallW >= 64;
      final cardW = (tall ? tallW : min((h - 34) / 1.4, (w - booSize - 40) / 3.4)).clamp(40.0, 112.0);
      final gap = max(8.0, cardW * 0.18);
      final rowW = cardW * 3 + 6 + gap * 2;
      final left = max(4.0, ((tall ? w : w - booSize) - rowW) / 2);
      final top = tall
          ? max(4.0, (h - booSize * 0.9 - cardW * 1.4 - 24) / 2)
          : max(4.0, (h - cardW * 1.4 - 20) / 2);
      final pileRect = Rect.fromLTWH(left, top, cardW + 6, cardW * 1.4 + 6);
      final driftRect = Rect.fromLTWH(pileRect.right + gap, top + 6, cardW, cardW * 1.4);
      final flipRect = Rect.fromLTWH(driftRect.right + gap, top + 6, cardW, cardW * 1.4);
      final booRect = Rect.fromLTWH(w - booSize - 2, max(0, h - booSize * 1.15), booSize, booSize);

      // Your choice: both cards ringed, tap one to keep it.
      final choosing = c.choosing;
      final offer = v.offer;
      final yourDive = c.canDive && v.drift != null;
      final drift = v.drift;
      Color? driftMark;
      if (choosing) {
        driftMark = Toon.green;
      } else if (yourDive && c.game.bags[0].isNotEmpty) {
        driftMark = g.keeps(0, drift) ? Toon.green : Deep.danger;
      }
      final flip = choosing ? offer : (c.flipped ?? offer);
      final flipWho = choosing ? 0 : c.flipFor;
      final caption = Toon.text(12, weight: FontWeight.w700, color: Colors.white);

      Widget label(String text, {Color? color}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
        decoration: BoxDecoration(
          color: color ?? Colors.black.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          text,
          maxLines: 1,
          style: color == null ? caption : caption.copyWith(color: Toon.on(color)),
        ),
      );

      // The cards and their labels stay clear of Boo's bubble.
      final hard = [
        pileRect,
        Rect.fromLTRB(driftRect.left - 14, driftRect.top - 4, flipRect.right + 14, driftRect.bottom + 34),
      ];
      final says = c.ghostSays;
      final spot = says == null
          ? null
          : bubbleSpot(
              text: says,
              context: context,
              seat: booRect,
              area: Size(w, h),
              sides: const [BubbleSide.above, BubbleSide.left],
              hard: hard,
            );
      return Stack(
        clipBehavior: Clip.none,
        children: [
          // The sea's pile.
          Positioned.fromRect(
            rect: pileRect,
            child: SeaPile(count: v.left.values.fold(0, (a, b) => a + b), width: cardW),
          ),
          // The drift.
          Positioned.fromRect(
            rect: driftRect,
            child: drift == null
                ? _EmptySlot(width: cardW)
                : GestureDetector(
                    key: const Key('drift card'),
                    onTap: choosing
                        ? () {
                            Haptics.tap();
                            c.keep(drift: true);
                          }
                        : null,
                    child: DealIn(
                      key: ValueKey('drift ${c.drifts}'),
                      from: Offset(cardW * 1.2, 0),
                      child: SunkCardView(card: drift, width: cardW, mark: driftMark),
                    ),
                  ),
          ),
          Positioned(
            left: driftRect.left - 10,
            width: driftRect.width + 20,
            top: driftRect.bottom + 6,
            child: Center(
              child: label(
                driftMark == Deep.danger ? 'can\'t keep' : 'drift',
                color: driftMark == Deep.danger ? Deep.danger : null,
              ),
            ),
          ),
          // The card just turned up.
          Positioned.fromRect(
            rect: flipRect,
            child: flip == null
                ? _EmptySlot(width: cardW, dashed: false)
                : GestureDetector(
                    key: const Key('new card'),
                    onTap: choosing
                        ? () {
                            Haptics.tap();
                            c.keep(drift: false);
                          }
                        : null,
                    child: _Flip(
                      key: ValueKey('flip ${c.flips}'),
                      child: SunkCardView(
                        card: flip,
                        width: cardW,
                        mark: choosing ? Toon.green : null,
                        glow: flip.isTreasure && flip.value >= 7 && !choosing,
                      ),
                    ),
                  ),
          ),
          if (flip != null && flipWho >= 0)
            Positioned(
              left: flipRect.left - 14,
              width: flipRect.width + 28,
              top: flipRect.bottom + 6,
              child: Center(
                child: label(
                  c.flipScared
                      ? '${c.name(flipWho)}: fright!'
                      : (c.isYou(flipWho) ? 'yours' : c.personas[flipWho].name),
                  color: c.flipScared ? Toon.purple : null,
                ),
              ),
            ),
          // Captain Boo, over the wreck; he looks at whoever's turn it is.
          Positioned.fromRect(
            rect: booRect,
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: sea,
                builder: (context, _) =>
                    CaptainBoo(size: booSize, t: sea.value, mood: c.mood, lookX: g.turn == 0 ? -0.6 : 0.6),
              ),
            ),
          ),
          if (spot != null)
            BubbleAt(spot, bubble: SpeechBubble(says!, key: ValueKey('boo says ${c.ghostSaid}'))),
        ],
      );
    },
  );
}

/// A card turning face up as it comes out of the sea.
class _Flip extends StatelessWidget {
  const _Flip({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 360),
    curve: Curves.easeOutCubic,
    builder: (context, t, child) => Transform.translate(
      offset: Offset(0, (1 - t) * 24),
      child: Transform(
        alignment: Alignment.center,
        transform: Matrix4.diagonal3Values(max(0.02, t), 1, 1),
        child: child,
      ),
    ),
    child: child,
  );
}

class _EmptySlot extends StatelessWidget {
  const _EmptySlot({required this.width, this.dashed = true});
  final double width;
  final bool dashed;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: width * 1.4,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(width * 0.13),
      color: Colors.black.withValues(alpha: dashed ? 0.18 : 0.1),
      border: Border.all(color: Colors.white.withValues(alpha: dashed ? 0.35 : 0.15), width: 1.5),
    ),
  );
}

/// Your bag and the sea, number by number: a slot for each treasure (filled
/// when it's in your bag) over a dot for every one still in the sea (red:
/// twins of what you hold, the cards you couldn't keep). Then Spare Air and
/// Captain Boo.
class _Strip extends StatelessWidget {
  const _Strip({required this.c, required this.compact});
  final SunkController c;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final v = c.view;
    final st = v.state[0];
    final held = {for (final x in v.bags[0]) x.value};
    final worth = v.bags[0].fold(0, (a, x) => a + x.value);
    // Watching: the host's.
    final bag = c.isYou(0) ? 'Your bag' : '${c.personas[0].name}’s bag';
    final head = Toon.text(compact ? 12 : 13, weight: FontWeight.w700, color: Colors.white);
    final soft = Toon.text(compact ? 11 : 12, color: Colors.white70);
    return Container(
      key: const Key('sea strip'),
      padding: EdgeInsets.fromLTRB(8, compact ? 4 : 6, 8, compact ? 4 : 6),
      decoration: BoxDecoration(
        color: Deep.abyss,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Toon.ink, width: Toon.outline),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final col = box.maxWidth / (sunkTop + 2);
          final token = min(col * 0.82, compact ? 24.0 : 32.0);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(switch (st) {
                    SunkState.diving => worth == 0 ? bag : '$bag: $worth',
                    SunkState.surfaced => 'Up on the boat',
                    SunkState.busted => 'Sunk this round',
                  }, style: head),
                  const Spacer(),
                  if (st == SunkState.diving)
                    Text('${held.length} of $sunkHaulSize for +$sunkHaulBonus', style: soft)
                  else
                    Text('dots: left in the sea', style: soft),
                ],
              ),
              SizedBox(height: compact ? 2 : 4),
              Row(
                children: [
                  for (var n = 1; n <= sunkTop; n++)
                    SizedBox(
                      width: col,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          held.contains(n)
                              ? Pop(
                                  key: ValueKey('mine $n'),
                                  child: TreasureToken(n, size: token),
                                )
                              : TreasureToken(n, size: token, empty: true),
                          SizedBox(height: compact ? 2 : 3),
                          _Dots(count: v.left['t$n'] ?? 0, red: held.contains(n), width: col),
                        ],
                      ),
                    ),
                  SizedBox(
                    width: col,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox.square(
                          dimension: token,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Icon(Icons.air_rounded, size: token * 0.8, color: Toon.orange),
                              if (v.air[0] > 0)
                                Positioned(right: 0, bottom: 0, child: Text('${v.air[0]}', style: head)),
                            ],
                          ),
                        ),
                        SizedBox(height: compact ? 2 : 3),
                        _Dots(count: v.left['air'] ?? 0, red: false, width: col, color: Toon.orange),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: col,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox.square(
                          dimension: token,
                          child: CustomPaint(painter: _MiniBoo()),
                        ),
                        SizedBox(height: compact ? 2 : 3),
                        _Dots(count: v.left['boo'] ?? 0, red: false, width: col, color: Toon.purple),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MiniBoo extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width * 0.05, size.height * 0.05);
    paintBoo(canvas, size * 0.9, glow: false);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MiniBoo old) => false;
}

/// [count] dots in rows of four ("8": two rows), red ones for danger.
class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.red, required this.width, this.color});
  final int count;
  final bool red;
  final double width;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final d = min(5.0, (width - 6) / 4.8);
    final c = red ? Deep.danger : (color ?? Colors.white.withValues(alpha: 0.85));
    Widget dot() => Container(
      width: d,
      height: d,
      margin: EdgeInsets.all(d * 0.12),
      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
    );
    return SizedBox(
      width: width,
      height: d * 2.5,
      child: count == 0
          ? Center(
              child: Container(width: d * 2, height: 1.5, color: Colors.white38),
            )
          : Column(
              mainAxisAlignment: MainAxisAlignment.start,
              children: [
                for (var row = 0; row * 4 < count; row++)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [for (var i = row * 4; i < min(count, row * 4 + 4); i++) dot()],
                  ),
              ],
            ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.c});
  final SunkController c;

  @override
  Widget build(BuildContext context) {
    final s = c.showing!;
    final (text, color) = switch (s) {
      SunkBusted(:final player) => (
        '${c.isYou(player) ? 'YOU SANK' : '${c.personas[player].name.toUpperCase()} SANK'}!',
        Toon.red,
      ),
      SunkSaved() => ('SAVED BY AIR!', Toon.orange),
      SunkSurfaced(:final points, :final haul) => (haul ? 'FULL HAUL! +$points' : '+$points', Toon.green),
      SunkBoo() => ('BOO!', Toon.purple),
      SunkRoundOver(:final round) => (
        c.game.isOver && round == c.game.rounds ? 'LAST ROUND OVER' : 'ROUND ${round + 1}',
        Deep.gold,
      ),
      SunkReshuffled() => ('THE SEA REFILLS', Deep.shallow),
      _ => ('', Colors.transparent),
    };
    if (text.isEmpty) return const SizedBox.shrink();
    return Pop(
      key: ValueKey('banner ${c.shows}'),
      child: Transform.rotate(
        angle: -0.04,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: Toon.box(color, radius: 14, shadow: 4),
          child: Text(
            text,
            style: Toon.text(24, weight: FontWeight.w700, color: Toon.on(color)),
          ),
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.c});
  final SunkController c;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    // Watching: whose dive it is, nothing to tap.
    if (c.watching) {
      return SizedBox(
        height: 52,
        child: Center(
          child: Text(
            g.isOver ? '' : '${c.personas[g.turn].name}’s dive',
            style: Toon.text(16, color: Toon.muted),
          ),
        ),
      );
    }
    if (c.choosing) {
      final offer = g.offer!, drift = g.drift!;
      Widget keep(SunkCard card, {required bool fromDrift}) {
        final twins = card.isTreasure ? g.left[card.id] ?? 0 : null;
        return Expanded(
          child: ToonButton(
            key: Key(fromDrift ? 'keep drift' : 'keep new'),
            color: Toon.green,
            tooltip: Desktop.keyTip(null, fromDrift ? '1' : '2'),
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
            onPressed: () => c.keep(drift: fromDrift),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SunkCardView(card: card, width: 30),
                const SizedBox(width: 8),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          card.isTreasure ? 'Keep the ${card.value}' : 'Keep the air',
                          maxLines: 1,
                          style: Toon.text(16, weight: FontWeight.w700, color: Toon.inkLight),
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          twins == null
                              ? 'saves you once'
                              : (twins == 1 ? '1 twin in the sea' : '$twins twins in the sea'),
                          maxLines: 1,
                          style: Toon.text(11, color: Toon.inkLight),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }

      return Row(
        children: [keep(drift, fromDrift: true), const SizedBox(width: 8), keep(offer, fromDrift: false)],
      );
    }
    final worth = g.worth(0);
    final risk = c.risk;
    final canDive = c.canDive;
    final safe = g.keeps(0, g.drift) || g.air[0] > 0 || worth == 0;
    return Row(
      children: [
        Expanded(
          child: WhyNot(
            reason: !canDive
                ? (g.diving(0) ? _notYet : 'You are out until the next round')
                : worth > 0
                ? null
                : 'Your bag is empty: nothing to bank yet',
            child: ToonButton(
              key: const Key('surface'),
              color: Deep.gold,
              tooltip: Desktop.keyTip(null, 'S'),
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
              onPressed: canDive && worth > 0 ? c.surface : null,
              child: _Two(worth > 0 ? 'Surface' : 'Surface', worth > 0 ? 'bank +$worth' : 'bag empty'),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 3,
          child: WhyNot(
            reason: canDive
                ? null
                : g.diving(0)
                ? _notYet
                : 'You are out until the next round',
            child: ToonButton(
              key: const Key('dive'),
              tooltip: Desktop.keyTip(null, 'D'),
              color: safe ? Deep.shallow : Color.lerp(Deep.shallow, Toon.red, min(1, risk * 1.6))!,
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
              onPressed: canDive ? c.dive : null,
              child: _Two(
                'Dive',
                !g.diving(0)
                    ? 'out this round'
                    : safe
                    ? 'safe'
                    : '${(risk * 100).round()}% to sink',
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Two extends StatelessWidget {
  const _Two(this.big, this.small);
  final String big, small;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(big, maxLines: 1, style: Toon.text(17, weight: FontWeight.w700)),
        Text(small, maxLines: 1, style: Toon.text(11, weight: FontWeight.w600)),
      ],
    ),
  );
}

// --- The first game: a walkthrough --------------------------------------------

/// Four short steps before your first dive: diving, twins sinking you, the
/// drift, the strip. Skip or Next; the last is "Let's dive" (`intro ok`;
/// Skip closes too).
class SunkIntro extends StatefulWidget {
  const SunkIntro({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  State<SunkIntro> createState() => _SunkIntroState();
}

class _SunkIntroState extends State<SunkIntro> {
  var _page = 0;

  static SunkCard _t(int v) => SunkCard(SunkKind.treasure, v);

  List<(String, List<String>, Widget)> get _pages => [
    (
      'Dive for treasure',
      [
        'On your turn, dive: flip the top card of the sea. Treasures go in your bag.',
        'Or surface: bank your bag and sit out the rest of the round.',
      ],
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SeaPile(count: 31, width: 52),
          const SizedBox(width: 10),
          Icon(Icons.arrow_forward_rounded, color: Toon.muted),
          const SizedBox(width: 6),
          SunkCardView(card: _t(5), width: 52),
          const SizedBox(width: 6),
          Icon(Icons.arrow_forward_rounded, color: Toon.muted),
          const SizedBox(width: 6),
          const _MiniBag([2, 5]),
        ],
      ),
    ),
    (
      'Twins sink you',
      [
        'Each number fits in your bag once. A second 5 can\'t go in.',
        'If there\'s nothing you can keep, you sink and lose your bag for the round.',
      ],
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _MiniBag([2, 5]),
          const SizedBox(width: 10),
          Stack(
            alignment: Alignment.center,
            children: [
              SunkCardView(card: _t(5), width: 52, mark: Deep.danger),
              const Icon(Icons.close_rounded, size: 48, color: Deep.danger),
            ],
          ),
        ],
      ),
    ),
    (
      'Keep one of two',
      [
        'One card always lies face up: the drift. When you dive, keep the new card or the drift.',
        'The other is left face up for the next diver. If the drift fits your bag, diving is safe.',
      ],
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SunkCardView(card: _t(3), width: 52, mark: Toon.green),
              const SizedBox(height: 4),
              Text(
                'drift',
                style: Toon.text(12, weight: FontWeight.w700, color: Toon.muted),
              ),
            ],
          ),
          const SizedBox(width: 8),
          Text('or', style: Toon.text(16, weight: FontWeight.w700)),
          const SizedBox(width: 8),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SunkCardView(card: _t(7), width: 52, mark: Toon.green),
              const SizedBox(height: 4),
              Text(
                'new',
                style: Toon.text(12, weight: FontWeight.w700, color: Toon.muted),
              ),
            ],
          ),
        ],
      ),
    ),
    (
      'Count the sea',
      [
        'There\'s one 1, two 2s … eight 8s. Big treasures score more but have more twins.',
        'The strip shows what\'s left in the sea: red dots can sink you. Six different treasures: +$sunkHaulBonus. '
            'Most treasure after the last round wins.',
      ],
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: Deep.abyss, borderRadius: BorderRadius.circular(12)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var n = 1; n <= sunkTop; n++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TreasureToken(n, size: 24, empty: n != 2 && n != 5),
                    const SizedBox(height: 3),
                    _Dots(count: [1, 1, 2, 4, 3, 5, 6, 8][n - 1], red: n == 2 || n == 5, width: 26),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final pages = _pages;
    final (title, lines, picture) = pages[_page];
    final last = _page == pages.length - 1;
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('${_page + 1} of ${pages.length}', style: Toon.text(12, color: Toon.muted)),
        Text(title, style: Toon.text(24, weight: FontWeight.w700)),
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
                child: Text('Let\'s dive!', style: Toon.text(17, weight: FontWeight.w700)),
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
          final shown = FittedBox(fit: BoxFit.scaleDown, child: picture);
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: side ? 660 : 380),
                child: ToonBox(
                  key: ValueKey('intro page $_page'),
                  color: Toon.paper,
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                  child: side
                      ? Row(
                          children: [
                            SizedBox(width: 270, child: shown),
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

/// A little bag of treasure tokens, for the walkthrough.
class _MiniBag extends StatelessWidget {
  const _MiniBag(this.values);
  final List<int> values;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
    decoration: Toon.box(Deep.abyss, radius: 12, shadow: 2),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'bag',
          style: Toon.text(11, weight: FontWeight.w700, color: Colors.white70),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final v in values)
              Padding(padding: const EdgeInsets.all(2), child: TreasureToken(v, size: 26)),
          ],
        ),
      ],
    ),
  );
}

/// A greyed-out button, tapped while someone else is playing.
const _notYet = 'Not your turn yet';

/// The game, for a tap on a face ([PlayerTap]).
TableInfo _info(SunkController c) => TableInfo(
  gameId: 'sunk',
  title: 'Sunk',
  notes: const SunkNotes(),
  difficulty: c.link != null ? null : c.difficulty,
  color: const Color(0xFF2B8FB3),
);
