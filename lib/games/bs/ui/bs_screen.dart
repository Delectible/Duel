import 'package:duel/core/theme/desktop.dart';
import '../../../core/session/bot_game_save.dart';
import 'dart:math';

import 'package:duel_engine/bs/bs.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import '../../../core/session/auto_skip.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/account/account.dart';
import '../../../core/account/stake.dart';
import '../../../core/avatars/faces.dart';
import '../../../core/cards/card_view.dart';
import '../../../core/help/game_guide.dart';
import '../../../core/online/online_link.dart';
import '../../../core/recap/player_card.dart';
import '../../../core/table/table_bits.dart';
import '../bs_notes.dart';
import '../../../core/theme/ghost_mark.dart';
import '../../../core/theme/toon.dart';
import 'bs_controller.dart';
import '../../../core/web/desktop.dart';
import '../../../core/theme/slow_ticker.dart';

const bsGuide = [
  GuideStage(
    'deal',
    'The deal',
    'The deck is dealt out evenly and the cards left over go to the Ghost: face down, never played, never '
        'seen. That keeps everyone guessing: you can\'t work out the other hands from your own.',
    icon: Icons.style_rounded,
  ),
  GuideStage(
    'play',
    'Your turn: put cards down',
    'Each turn asks for the next rank: Aces, then 2s, 3s… Kings, and round again. Put 1 to 4 cards face '
        'down and say what they are: "Two 7s". They should be 7s. They don\'t have to be.',
    icon: Icons.layers_rounded,
  ),
  GuideStage(
    'call',
    'BS!',
    'After every play, anyone can call BS. The cards turn up: if any isn\'t what was said, the liar takes '
        'the whole pile. If they were all true, whoever called takes it. Several call? The first one round '
        'from the player counts.',
    icon: Icons.campaign_rounded,
  ),
  GuideStage(
    'ghost',
    'The Ghost',
    'The Ghost keeps the cards nobody was dealt, plus any four of a kind a player collects (out of the game). '
        'When a rank the Ghost has all four of comes round, there\'s nothing to claim: whoever\'s turn it is just '
        'gives the Ghost one card of their choice, and nobody can call it.',
    icon: Icons.blur_on_rounded,
  ),
  GuideStage(
    'tips',
    'Reading the table',
    'You know your own cards: hold three 9s and "Two 9s" can\'t be true. A long think, or someone protesting '
        'a bit much, can give a lie away. Bluff with cards you won\'t be asked for soon.',
    icon: Icons.psychology_rounded,
  ),
  GuideStage(
    'end',
    'Winning',
    'First to put down their last card wins, as long as nobody catches it: a last play that\'s called and '
        'false means picking up the pile.',
    icon: Icons.emoji_events_rounded,
  ),
];

/// BS against [bots] bots (1-5), or online with your party.
class BsScreen extends StatefulWidget {
  const BsScreen({
    super.key,
    required this.bots,
    required this.difficulty,
    this.pace = 1,
    this.seed,
    this.stake,
  }) : link = null;

  /// With your party, online (inside an [OnlineGameFrame]).
  BsScreen.online({super.key, required OnlineLink this.link, required StakeTicket this.stake})
    : bots = link.n - 1,
      difficulty = Difficulty.normal,
      pace = 1,
      seed = null;

  final OnlineLink? link;
  final int bots;
  final Difficulty difficulty;
  final double pace;
  final int? seed;
  final StakeTicket? stake;

  @override
  State<BsScreen> createState() => _BsScreenState();
}

class _BsScreenState extends State<BsScreen> {
  late final Account _account = AccountScope.maybeRead(context) ?? Account();
  late StakeTicket _ticket =
      widget.stake ??
      StakeTicket(
        account: _account,
        gameId: 'bs',
        stake: 0,
        opponents: widget.bots,
        difficulty: widget.difficulty,
      );

  /// A bot game: saved after every move (and maybe picked up again).
  late final BotGameSlot? _slot = widget.link == null ? BotGameSlot.of(context) : null;

  late final BsController _c = BsController(
    bots: widget.bots,
    difficulty: widget.difficulty,
    pace: widget.pace,
    rng: widget.seed == null ? null : Random(widget.seed),
    you: _account.persona,
    link: widget.link,
    wantsIntro: (id) => !_account.sawTip('bs.$id'),
    studied: () => _account.study('bs'),
    saved: _slot?.take(),
  )..addListener(_settle);

  @override
  void initState() {
    super.initState();
    _slot?.follow(_c, () => _ticket);
  }

  void _introRead() {
    if (_c.intro case final id?) _account.tipShown('bs.$id');
    _c.closeIntro();
  }

  void _settle() {
    if (_c.stage == BsStage.over && !_ticket.settled) {
      _ticket.settle(_c.game.winner == 0 ? Outcome.win : Outcome.loss);
    }
  }

  void _playAgain() {
    setState(() => _ticket = _ticket.again());
    _c.playAgain();
  }

  @override
  void dispose() {
    _slot?.stop();
    _c.dispose();
    super.dispose();
  }

  String? _stage() {
    final c = _c;
    return switch (c.stage) {
      BsStage.dealing => 'deal',
      BsStage.over => 'end',
      BsStage.reveal => 'call',
      BsStage.playing when c.feeding && c.game.phase == BsPhase.play => 'ghost',
      BsStage.playing when c.game.phase == BsPhase.answer => 'call',
      _ => 'play',
    };
  }

  Future<void> _leave() async {
    final link = widget.link;
    if (link != null) return link.leave(context, _ticket, over: _c.stage == BsStage.over);
    if (_c.stage == BsStage.over || await confirmLeave(context, _ticket)) {
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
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
                      title: 'BS',
                      subtitle: widget.link != null
                          ? 'With your party${_c.yourTurn ? ' · ${widget.link!.secondsLeft}s' : ''}'
                          : 'You + ${widget.bots} ${widget.bots == 1 ? 'bot' : 'bots'} · ${widget.difficulty.label}',
                      onLeave: _leave,
                      ticket: _ticket,
                      guide: bsGuide,
                      stage: _stage,
                    ),
                    commentary: CommentaryStrip(
                      trailing: _c.link == null ? const AutoSkipPill() : null,
                      text: _c.commentary(),
                      yourMove: _c.yourTurn || _c.canAnswer,
                      leading: ScorePill(
                        value: _c.game.hands[0].length,
                        label: 'cards',
                        plain: true,
                        minWidth: 46,
                      ),
                    ),
                    table: _Table(c: _c),
                    // A keyboard: ← → walk along your hand, Space picks
                    // that card (or puts it back), Enter picks it and then
                    // plays what you picked; B calls BS, L lets it go.
                    controls: GameKeys(
                      keys: {
                        ..._c.focus.keys(_taps(_c), keep: true),
                        LogicalKeyboardKey.enter: _c.yourTurn ? () => _enter(_c)?.call() : null,
                        LogicalKeyboardKey.keyB: _c.canAnswer ? _c.callBs : null,
                        LogicalKeyboardKey.keyL: _c.canAnswer ? _c.believe : null,
                      },
                      child: _Controls(c: _c),
                    ),
                    panelExtra: _ComingUp(c: _c),
                  ),
                  if (_c.intro != null && _c.stage != BsStage.over)
                    Positioned.fill(
                      child: _GhostIntro(c: _c, onDone: _introRead),
                    ),
                  if (_c.stage == BsStage.over) Positioned.fill(child: _over(context)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _over(BuildContext context) {
    final w = _c.game.winner!;
    final won = w == 0;
    final left = _c.game.hands[0].length;
    final awards = _c.awards;
    final size = MediaQuery.sizeOf(context);
    final side = size.width > size.height;
    return GameOverCard(
      face: _c.personas[w],
      title: won ? 'You won!' : '${_c.personas[w].name} won',
      subtitle: won
          ? 'Your last card went down and nobody caught it.'
          : side
          ? 'You had $left left.'
          : '${_c.personas[w].name} got rid of every card. You had $left left.',
      extra: awards.isEmpty ? null : _Awards(c: _c, awards: awards),
      ticket: _ticket,
      won: won,
      recap: _c.recap,
      onAgain: widget.link == null ? _playAgain : widget.link!.rematch,
      againLabel: widget.link?.rematchLabel ?? 'Play again',
      leaveLabel: widget.link == null ? 'Games' : 'Back to party',
      onLeave: widget.link == null ? () => Navigator.of(context).pop() : _leave,
    );
  }
}

/// The first time the Ghost matters, a card that explains it: at the
/// first deal (where the leftover cards go, and why), and at the first
/// Ghost turn (feed it one card, nobody can call it).
class _GhostIntro extends StatelessWidget {
  const _GhostIntro({required this.c, required this.onDone});

  final BsController c;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final feed = c.intro == 'feed';
    final g = c.game;
    final n = g.players;
    final rank = bsRankPlural(c.introRank);
    final yours = c.introSeat == 0;
    final who = c.personas[c.introSeat].name;
    final lines = feed
        ? [
            'All four $rank are with the Ghost, so nobody can have any to put down.',
            yours
                ? 'It\'s your turn: give the Ghost any one card. No claim, and nobody can call BS, so pick the '
                      'card you most want rid of.'
                : '$who just gives the Ghost one card of their choice. No claim, and nobody can call BS.',
            'Then play moves on to the next rank.',
          ]
        : [
            'Not every card gets dealt. ${bsGhostSize(n)} go to the Ghost, face down, and nobody ever sees them.',
            'That\'s what makes bluffing work: without the Ghost you could count your own hand and know exactly '
                'what everyone else holds.',
            'Collect all four of a rank and they go to the Ghost too, out of the game.',
          ];
    final picture = feed ? _FeedPicture(rank: c.introRank) : _DealPicture(players: n);
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(feed ? 'A Ghost turn' : 'Meet the Ghost', style: Toon.text(24, weight: FontWeight.w700)),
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
        ToonButton(
          key: const Key('intro ok'),
          onPressed: onDone,
          child: Text('Got it', style: Toon.text(17, weight: FontWeight.w700)),
        ),
      ],
    );
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.45),
      child: LayoutBuilder(
        builder: (context, box) {
          // On a short screen (a phone on its side) the picture sits beside the words.
          final side = box.maxHeight < 520 && box.maxWidth > 560;
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: side ? 640 : 380),
                child: Pop(
                  child: ToonBox(
                    color: Toon.paper,
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                    child: side
                        ? Row(
                            children: [
                              SizedBox(
                                width: 250,
                                child: FittedBox(fit: BoxFit.scaleDown, child: picture),
                              ),
                              const SizedBox(width: 16),
                              Expanded(child: words),
                            ],
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [picture, const SizedBox(height: 12), words],
                          ),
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

/// The deal split three ways: your hand, everyone else's, the Ghost's pile.
class _DealPicture extends StatelessWidget {
  const _DealPicture({required this.players});

  final int players;

  @override
  Widget build(BuildContext context) {
    final hand = bsHandSize(players);
    Widget pile(String label, int count, {Widget? over}) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 96,
          width: 76,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.bottomCenter,
            children: [
              for (var i = 0; i < 3; i++)
                Positioned(
                  bottom: i * 3.0,
                  left: 14 + i * 2.0,
                  child: const CardView(card: null, width: 44, faceUp: false),
                ),
              ?over,
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text('$count', style: Toon.text(20, weight: FontWeight.w700)),
        Text(
          label,
          style: Toon.text(12, weight: FontWeight.w500, color: Toon.muted),
        ),
      ],
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        pile('you', hand),
        pile(players == 2 ? 'them' : 'each of them', hand),
        pile(
          'the Ghost',
          bsGhostSize(players),
          over: const Positioned(top: -6, child: GhostMark(size: 48, split: 3, glint: 0.8)),
        ),
      ],
    );
  }
}

/// Four of a rank, gone to the Ghost.
class _FeedPicture extends StatelessWidget {
  const _FeedPicture({required this.rank});

  final int rank;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final s in Suit.values)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: CardView(card: PlayingCard(rank, s), width: 38),
        ),
      const SizedBox(width: 8),
      Icon(Icons.arrow_forward_rounded, color: Toon.muted),
      const SizedBox(width: 4),
      const GhostMark(size: 64, split: 3, glint: 0.8),
    ],
  );
}

/// The end-of-game awards: smoothest liar, sharpest eye, biggest pickup.
class _Awards extends StatelessWidget {
  const _Awards({required this.c, required this.awards});

  final BsController c;
  final List<(String, int, String)> awards;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // On its side the recap sits beside them: one short line each, so Play
    // again stays on screen.
    if (size.width > size.height) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, (title, seat, why)) in awards.indexed)
            DealIn(
              delay: 200 + i * 220,
              from: const Offset(0, 20),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$title: ${seat == 0 ? 'You' : c.personas[seat].name}',
                      style: Toon.text(13, weight: FontWeight.w700),
                    ),
                    TextSpan(
                      text: '  $why',
                      style: Toon.text(12, color: Toon.muted),
                    ),
                  ],
                ),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      );
    }
    return _cards();
  }

  Widget _cards() => Column(
    children: [
      for (final (i, (title, seat, why)) in awards.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: DealIn(
            delay: 200 + i * 220,
            from: const Offset(0, 30),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: Toon.box(Toon.card, radius: 12, shadow: 2),
              child: Row(
                children: [
                  Face(c.personas[seat], size: 30),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$title: ${seat == 0 ? 'You' : c.personas[seat].name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Toon.text(14, weight: FontWeight.w700),
                        ),
                        Text(why, style: Toon.text(12, color: Toon.muted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
    ],
  );
}

const _opponentSpots = <int, List<Offset>>{
  1: [Offset(0.5, 0.15)],
  2: [Offset(0.25, 0.16), Offset(0.75, 0.16)],
  3: [Offset(0.14, 0.4), Offset(0.5, 0.13), Offset(0.86, 0.4)],
  4: [Offset(0.14, 0.46), Offset(0.3, 0.14), Offset(0.7, 0.14), Offset(0.86, 0.46)],
  5: [Offset(0.14, 0.52), Offset(0.17, 0.17), Offset(0.5, 0.11), Offset(0.83, 0.17), Offset(0.86, 0.52)],
};

const _opponentSpotsWide = <int, List<Offset>>{
  1: [Offset(0.5, 0.2)],
  2: [Offset(0.3, 0.2), Offset(0.7, 0.2)],
  3: [Offset(0.12, 0.42), Offset(0.5, 0.2), Offset(0.88, 0.42)],
  4: [Offset(0.11, 0.45), Offset(0.36, 0.2), Offset(0.64, 0.2), Offset(0.89, 0.45)],
  5: [Offset(0.1, 0.5), Offset(0.27, 0.2), Offset(0.5, 0.2), Offset(0.73, 0.2), Offset(0.9, 0.5)],
};

const _youSpot = Offset(0.5, 0.94);

/// Where the Ghost floats, from the middle of the pile.
const _ghostAt = Offset(52, -38);

class _Table extends StatelessWidget {
  const _Table({required this.c});

  final BsController c;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final size = Size(box.maxWidth, box.maxHeight);
        final wide = GameLayout.wide(context);
        Offset px(Offset f) => Offset(f.dx * size.width, max(f.dy * size.height, f.dy < 0.9 ? 80.0 : 0));
        final spots = [_youSpot, ...(wide ? _opponentSpotsWide : _opponentSpots)[c.players - 1]!];
        final card = min(size.width * 0.15, size.height * (wide ? 0.14 : 0.15)).clamp(44.0, 66.0);
        // On its side the table's short: the middle sits between the top
        // row and your hand, smaller if it must.
        var centre = px(const Offset(0.5, 0.52));
        var scale = 1.0;
        if (wide) {
          final top = max(0.2 * size.height, 80.0) + 50;
          final room = size.height - (card * 1.4 + 26) - top;
          scale = (room / _Middle.short).clamp(0.6, 1.0);
          centre = Offset(size.width / 2, top + room / 2);
        }
        final ghostAt = centre + _ghostAt * scale;
        Offset seat(int s) => switch (s) {
          bsPileSeat => centre,
          bsGhostSeat => ghostAt,
          0 => Offset(size.width / 2, size.height - card),
          _ => px(spots[s]),
        };

        final children = <Widget>[
          const Positioned.fill(child: FeltPanel()),
          At(
            centre,
            child: Transform.scale(
              scale: scale,
              child: _Middle(c: c, strip: !wide),
            ),
          ),
        ];
        for (var p = 1; p < c.players; p++) {
          children.add(
            At(
              px(spots[p]),
              child: _Opponent(c: c, player: p),
            ),
          );
        }

        final ghost = c.speech[bsGhostSeat];

        // Your hand.
        children.add(
          Positioned(
            left: 0,
            right: 0,
            bottom: 4,
            child: _Hand(c: c, cardWidth: card),
          ),
        );

        // What everyone says, each by its player, kept on the felt and
        // clear of the faces, the pile, the Ghost, the hands and each
        // other: yours over your hand; the others below the players along
        // the top, above the rest, else beside them.
        final n = c.game.hands[0].whereType<Object>().length;
        final step = n <= 1 ? 0.0 : min(card * 0.7, (size.width - 24 - card) / (n - 1));
        final hand = Rect.fromCenter(
          center: Offset(size.width / 2, size.height - 4 - (card * 1.4 + 22) / 2),
          width: card + step * (n - 1),
          height: card * 1.4 + 22,
        );
        final hard = <Rect>[
          Rect.fromCenter(
            center: centre,
            width: 176 * scale,
            height: (wide ? _Middle.short : _Middle.tall) * scale,
          ),
          Rect.fromCenter(center: ghostAt, width: 56, height: 56),
          hand,
          for (var p = 1; p < c.players; p++) Rect.fromCenter(center: px(spots[p]), width: 108, height: 126),
        ];
        // The Ghost's word, by the Ghost.
        if (ghost != null && c.stage == BsStage.playing) {
          final spot = bubbleSpot(
            text: ghost,
            context: context,
            seat: Rect.fromCenter(center: ghostAt, width: 56, height: 56),
            area: size,
            sides: const [BubbleSide.above, BubbleSide.right, BubbleSide.left, BubbleSide.below],
            // It floats over the pile, so it may talk over it too.
            hard: hard.skip(1).toList(),
            always: true,
          );
          if (spot != null) {
            hard.add(spot);
            children.add(
              BubbleAt(
                spot,
                bubble: SpeechBubble(ghost, key: ValueKey('ghost-${c.speechId}'), color: Toon.cardFace),
              ),
            );
          }
        }
        final yours = c.speech[0];
        if (yours != null && c.stage != BsStage.over && c.stage != BsStage.dealing) {
          final spot = bubbleSpot(
            text: yours,
            context: context,
            seat: hand,
            area: size,
            sides: const [BubbleSide.above, BubbleSide.right, BubbleSide.left],
            gap: 8,
            hard: hard,
            always: true,
          );
          if (spot != null) {
            hard.add(spot);
            children.add(
              BubbleAt(
                spot,
                bubble: SpeechBubble(
                  yours,
                  key: ValueKey('say0-${c.speechId}'),
                  color: yours == 'BS!' ? Toon.red : Toon.yellow,
                ),
              ),
            );
          }
        }
        for (var p = 1; p < c.players; p++) {
          final said = c.thinking == p ? '…' : c.speech[p];
          if (said == null || c.stage == BsStage.over || c.stage == BsStage.dealing) continue;
          final at = px(spots[p]), f = spots[p];
          final inwards = f.dx <= 0.5 ? BubbleSide.right : BubbleSide.left;
          final outwards = f.dx <= 0.5 ? BubbleSide.left : BubbleSide.right;
          final spot = bubbleSpot(
            text: said,
            context: context,
            seat: Rect.fromCenter(center: at, width: 108, height: 126),
            level: at.dy - 10,
            area: size,
            sides: f.dy < 0.25
                ? [BubbleSide.below, inwards, outwards]
                : [BubbleSide.above, inwards, BubbleSide.below],
            hard: hard,
            // Claims and calls are the game: never left out.
            always: true,
          );
          if (spot == null) continue;
          hard.add(spot);
          children.add(
            BubbleAt(
              spot,
              bubble: SpeechBubble(
                said,
                key: ValueKey('say$p-${c.speechId}-${c.thinking == p}'),
                color: said == 'BS!' ? Toon.red : null,
              ),
            ),
          );
        }

        // Cards crossing the table.
        for (final f in c.flights) {
          final to = seat(f.to);
          children.add(
            FlyingCards(
              key: ValueKey('fly${f.id}'),
              from: seat(f.from),
              to: to,
              cards: f.cards ?? List.filled(f.count, const PlayingCard(2, Suit.spades)),
              width: card * 0.62,
              faceUp: f.cards != null,
            ),
          );
        }

        // The call: the cards turn up.
        final r = c.reveal;
        if (r != null) {
          children.add(
            Positioned.fill(
              child: IgnorePointer(
                child: Align(
                  alignment: Alignment(0, wide ? -0.1 : -0.05),
                  child: _Reveal(key: ValueKey('reveal-${r.hashCode}'), c: c, r: r, card: card),
                ),
              ),
            ),
          );
        }

        // "Four 9s for the Ghost!"
        final book = c.bookPop;
        if (book != null) {
          final (who, rank, id) = book;
          children.add(
            Positioned.fill(
              child: IgnorePointer(
                child: _BookPop(
                  key: ValueKey('book$id'),
                  text:
                      '${who == 0 ? 'Your' : "${c.personas[who].name}'s"} four ${bsRankPlural(rank)}: to the Ghost!',
                  rank: rank,
                ),
              ),
            ),
          );
        }

        return Stack(clipBehavior: Clip.none, children: children);
      },
    );
  }
}

/// The middle of the table: the pile, the rank to play, the next few, and
/// the Ghost peeking over it all.
class _Middle extends StatelessWidget {
  const _Middle({required this.c, required this.strip});

  final BsController c;

  /// With the next turns under it (on its side they're in the side panel).
  final bool strip;

  static const tall = 150.0, short = 124.0;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final answering = g.phase == BsPhase.answer && c.stage == BsStage.playing;
    final up = c.upcoming;
    final next = up.skip(1).take(3).toList();
    return SizedBox(
      width: 176,
      height: strip ? tall : short,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Positioned(top: 14, child: _Pile(c: c)),
          Positioned(
            left: 0,
            top: 4,
            child: _RankBadge(rank: g.rank, ghost: c.feeding, dim: answering),
          ),
          Positioned(
            left: 176 / 2 + _ghostAt.dx - 26,
            top: 75 + _ghostAt.dy - 30,
            child: _Ghost(count: g.ghostCount, hungry: c.feeding && c.stage == BsStage.playing),
          ),
          if (strip)
            Positioned(
              bottom: 0,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('then', style: Toon.text(11, color: Colors.white.withValues(alpha: 0.85))),
                  for (final (seat, rank) in next)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: _Upcoming(
                        persona: c.personas[seat],
                        rank: rank,
                        you: seat == 0,
                        ghost: g.booked.contains(rank),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// On its side: the next few turns, in the side panel.
class _ComingUp extends StatelessWidget {
  const _ComingUp({required this.c});

  final BsController c;

  @override
  Widget build(BuildContext context) {
    final next = c.upcoming.skip(1).take(3).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text('Next', style: Toon.text(13, color: Toon.muted)),
          for (final (seat, rank) in next)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: _Upcoming(
                persona: c.personas[seat],
                rank: rank,
                you: seat == 0,
                ghost: c.game.booked.contains(rank),
              ),
            ),
        ],
      ),
    );
  }
}

/// The pile: every card played since the last call, face down and messy.
class _Pile extends StatelessWidget {
  const _Pile({required this.c});

  final BsController c;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final n = g.pileSize;
    final shown = min(n, 16);
    final answering = g.phase == BsPhase.answer && c.stage == BsStage.playing;
    final last = g.last;
    return SizedBox(
      width: 110,
      height: 100,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          if (n == 0)
            Container(
              width: 42,
              height: 58,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: Colors.white.withValues(alpha: 0.45), width: 2),
              ),
            ),
          for (var i = 0; i < shown; i++)
            () {
              final r = Random(i * 31 + 7);
              return Transform.translate(
                offset: Offset(r.nextDouble() * 28 - 14, r.nextDouble() * 14 - 9),
                child: Transform.rotate(
                  angle: r.nextDouble() * 1.2 - 0.6,
                  child: const CardView(card: null, width: 40, faceUp: false),
                ),
              );
            }(),
          Positioned(
            bottom: -6,
            child: AnimatedContainer(
              duration: Motion.of(const Duration(milliseconds: 200)),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: answering ? Toon.yellow : Toon.inkLight.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                answering && last != null
                    ? '${bsClaim(last.count, last.rank)}?'
                    : (n == 0 ? 'Pile' : 'Pile · $n'),
                key: const Key('pile'),
                style: Toon.text(
                  12,
                  weight: FontWeight.w700,
                  color: answering ? Toon.inkLight : Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The rank being played, on a card-like badge.
class _RankBadge extends StatelessWidget {
  const _RankBadge({required this.rank, required this.ghost, required this.dim});

  final int rank;
  final bool ghost;
  final bool dim;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: Toon.box(ghost ? Toon.purple : Toon.yellow, radius: 8, shadow: 1),
        child: Text(
          ghost ? 'Ghost' : 'Now',
          style: Toon.text(10, weight: FontWeight.w700, color: Toon.on(ghost ? Toon.purple : Toon.yellow)),
        ),
      ),
      const SizedBox(height: 2),
      Pop(
        key: ValueKey('rank$rank'),
        child: AnimatedOpacity(
          duration: Motion.of(const Duration(milliseconds: 200)),
          opacity: dim ? 0.75 : 1,
          child: Container(
            width: 42,
            height: 54,
            alignment: Alignment.center,
            decoration: Toon.box(Toon.cardFace, radius: 8, shadow: 2),
            child: Text(
              bsRankShort(rank),
              style: Toon.text(rank == 10 ? 22 : 26, weight: FontWeight.w700, color: Toon.inkLight),
            ),
          ),
        ),
      ),
    ],
  );
}

/// One of the next turns: who, and the rank they'll be asked for.
class _Upcoming extends StatelessWidget {
  const _Upcoming({required this.persona, required this.rank, required this.you, required this.ghost});

  final Persona persona;
  final int rank;
  final bool you;
  final bool ghost;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(2, 2, 6, 2),
    decoration: BoxDecoration(
      color: you ? Toon.yellow : Toon.cardFace.withValues(alpha: 0.9),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: Toon.inkLight, width: 1.5),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Face(persona, size: 16),
        const SizedBox(width: 2),
        if (ghost)
          const GhostMark(size: 15, split: 2, glint: 0)
        else
          Text(
            bsRankShort(rank),
            style: Toon.text(12, weight: FontWeight.w700, color: Toon.inkLight),
          ),
      ],
    ),
  );
}

/// The Ghost: bobs about over the pile, holding its cards; gulps when
/// it's fed.
class _Ghost extends StatefulWidget {
  const _Ghost({required this.count, required this.hungry});

  final int count;
  final bool hungry;

  @override
  State<_Ghost> createState() => _GhostState();
}

class _GhostState extends State<_Ghost> with SlowTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(seconds: 3))
    ..repeat();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox(
      width: 52,
      height: 74,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          AnimatedBuilder(
            animation: _a,
            builder: (context, child) {
              final t = _a.value * 2 * pi;
              return Transform.translate(
                offset: Offset(sin(t) * 2, sin(t * 2) * 3),
                child: Transform.rotate(angle: sin(t) * 0.06, child: child),
              );
            },
            child: TweenAnimationBuilder<double>(
              key: ValueKey('gulp${widget.count}'),
              tween: Tween(begin: 1.25, end: 1),
              duration: const Duration(milliseconds: 500),
              curve: Curves.elasticOut,
              builder: (context, s, child) => Transform.scale(scale: s, child: child),
              child: AnimatedContainer(
                duration: Motion.of(const Duration(milliseconds: 300)),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    if (widget.hungry) BoxShadow(color: Toon.purple.withValues(alpha: 0.7), blurRadius: 18),
                  ],
                ),
                child: const GhostMark(size: 50, split: 4, glint: 0.8),
              ),
            ),
          ),
          Positioned(
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: Toon.box(Toon.cardFace, radius: 8, shadow: 1),
              child: Text(
                '${widget.count}',
                key: const Key('ghost count'),
                style: Toon.text(11, weight: FontWeight.w700, color: Toon.inkLight),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// A call: "BS!" stamps down, the cards turn over one by one with a tick or
/// a cross, then the verdict.
class _Reveal extends StatelessWidget {
  const _Reveal({super.key, required this.c, required this.r, required this.card});

  final BsController c;
  final BsResolved r;
  final double card;

  @override
  Widget build(BuildContext context) {
    final play = r.play;
    final w = card * 0.85;
    final lied = r.lied!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Stamp(caller: c.name(r.caller!)),
        const SizedBox(height: 6),
        ToonBox(
          color: Toon.paper,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${c.name(play.player)} said ${bsClaim(play.count, play.rank)}',
                style: Toon.text(14, weight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, card) in play.cards.indexed)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Column(
                        children: [
                          if (i < c.turned && card != null)
                            TurnOver(card: card, width: w, glow: card.rank != play.rank)
                          else
                            CardView(card: null, width: w, faceUp: false),
                          const SizedBox(height: 4),
                          SizedBox(
                            height: 22,
                            child: i < c.turned && card != null
                                ? Pop(
                                    child: Icon(
                                      card.rank == play.rank
                                          ? Icons.check_circle_rounded
                                          : Icons.cancel_rounded,
                                      color: card.rank == play.rank ? Toon.green : Toon.red,
                                      size: 22,
                                    ),
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              AnimatedSize(
                duration: Motion.size(const Duration(milliseconds: 200)),
                child: c.verdict
                    ? Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Pop(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            decoration: Toon.box(lied ? Toon.red : Toon.green, radius: 10, shadow: 2),
                            child: Text(
                              lied
                                  ? 'Lie! ${c.name(play.player)} ${play.player == 0 ? 'pick' : 'picks'} up ${r.pile}'
                                  : 'True! ${c.name(r.caller!)} ${r.caller == 0 ? 'pick' : 'picks'} up ${r.pile}',
                              style: Toon.text(
                                15,
                                weight: FontWeight.w700,
                                color: Toon.on(lied ? Toon.red : Toon.green),
                              ),
                            ),
                          ),
                        ),
                      )
                    : const SizedBox(width: 0),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// "BS!" slammed down in red.
class _Stamp extends StatelessWidget {
  const _Stamp({required this.caller});

  final String caller;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 380),
    curve: Curves.easeOutBack,
    builder: (context, t, child) => Transform.rotate(
      angle: -0.12,
      child: Transform.scale(
        scale: 2.2 - 1.2 * t,
        child: Opacity(opacity: t.clamp(0, 1), child: child),
      ),
    ),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      decoration: BoxDecoration(
        color: Toon.red,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Toon.inkLight, width: 3),
        boxShadow: const [BoxShadow(color: Toon.inkLight, offset: Offset(0, 4))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'BS!',
            style: Toon.text(34, weight: FontWeight.w700, color: Colors.white),
          ),
          Text(
            caller == 'You' ? 'you called it' : '$caller called it',
            style: Toon.text(11, weight: FontWeight.w700, color: Colors.white),
          ),
        ],
      ),
    ),
  );
}

class _BookPop extends StatelessWidget {
  const _BookPop({super.key, required this.text, required this.rank});

  final String text;
  final int rank;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 1500),
    builder: (context, t, _) {
      if (t >= 1) return const SizedBox.shrink();
      final grow = Curves.elasticOut.transform((t / 0.45).clamp(0, 1));
      return Center(
        child: Opacity(
          opacity: t < 0.75 ? 1 : (1 - t) / 0.25,
          child: Transform.scale(
            scale: 0.4 + 0.6 * grow,
            child: ToonBox(
              color: Toon.purple,
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final s in Suit.values)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: CardView(card: PlayingCard(rank, s), width: 34),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 260),
                    child: Text(
                      text,
                      textAlign: TextAlign.center,
                      style: Toon.text(17, weight: FontWeight.w700, color: Toon.on(Toon.purple)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _Opponent extends StatelessWidget {
  const _Opponent({required this.c, required this.player});

  final BsController c;
  final int player;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final n = g.hands[player].length;
    final playing = c.stage == BsStage.playing;
    final turn = playing && g.phase == BsPhase.play && g.turn == player;
    final claimed = playing && g.phase == BsPhase.answer && g.last?.player == player;
    final done = c.online && playing && g.phase == BsPhase.answer && !claimed && c.answered.contains(player);
    final shown = min(n, 9);
    final ring = claimed ? Toon.yellow : (turn ? Toon.orange : Toon.card);
    return SizedBox(
      width: 108,
      height: 132,
      child: PlayerTap(
        table: _info(c),
        who: c.personas[player],
        bot: c.isBot(player),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            Positioned(
              top: 0,
              child: SizedBox(
                width: 108,
                height: 44,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    for (var i = 0; i < shown; i++)
                      Transform.translate(
                        offset: Offset((i - (shown - 1) / 2) * 8, ((i - (shown - 1) / 2).abs()) * 1.4),
                        child: Transform.rotate(
                          angle: (i - (shown - 1) / 2) * 0.11,
                          child: DealIn(
                            key: ValueKey('o${c.round}-$player-$i'),
                            delay: c.stage == BsStage.dealing ? i * 90 + player * 30 : 0,
                            child: const CardView(card: null, width: 23, faceUp: false),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Positioned(top: 28, child: FaceRing(c.personas[player], color: ring)),
            Positioned(
              top: 86,
              child: NamePlate(
                c.personas[player].name,
                line: '$n card${n == 1 ? '' : 's'}',
                lineColor: n <= 2 && n > 0 ? Toon.red : null,
              ),
            ),
            if (done)
              Positioned(
                top: 24,
                right: 14,
                child: Pop(
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: Toon.box(Toon.green, radius: 10, shadow: 1),
                    child: const Icon(Icons.check_rounded, size: 14, color: Toon.inkLight),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Your hand, left to right.
List<PlayingCard> _sorted(BsController c) => sortByRank([for (final x in c.game.hands[0]) ?x]);

/// What a tap on each card of your hand does, left to right (null: not
/// now): picks it, or puts it back.
List<VoidCallback?> _taps(BsController c) => [
  for (final card in _sorted(c))
    c.yourTurn
        ? () {
            Haptics.tick();
            c.toggle(card);
          }
        : null,
];

/// Enter: picks the card the keyboard is on if it isn't picked yet,
/// otherwise plays what's picked (so it never plays a card you didn't
/// see lift).
VoidCallback? _enter(BsController c) {
  final taps = _taps(c);
  final i = c.focus.on(taps);
  if (i != null && !c.selected.contains(_sorted(c)[i])) return taps[i];
  if (!c.canPlaySelected) return null;
  return () {
    c.focus.clear();
    c.playSelected();
  };
}

/// Your cards, by rank (suits alternating). On your turn tap cards to pick
/// what goes down; picked cards lift.
class _Hand extends StatelessWidget {
  const _Hand({required this.c, required this.cardWidth});

  final BsController c;
  final double cardWidth;

  @override
  Widget build(BuildContext context) {
    final hand = _sorted(c);
    final taps = _taps(c);
    return LayoutBuilder(
      builder: (context, box) {
        final w = cardWidth;
        final n = hand.length;
        final room = box.maxWidth - 24 - w;
        final step = n <= 1 ? 0.0 : min(w * 0.7, room / (n - 1));
        final total = w + step * (n - 1);
        final left = (box.maxWidth - total) / 2;
        return SizedBox(
          height: w * 1.4 + 22,
          child: HandFan(
            children: [
              for (final (i, card) in hand.indexed)
                AnimatedPositioned(
                  key: ValueKey('h${card.id}'),
                  duration: Motion.of(const Duration(milliseconds: 220)),
                  curve: Curves.easeOut,
                  left: left + i * step,
                  top: c.selected.contains(card) ? 0 : 18,
                  child: DealIn(
                    key: ValueKey('hd${c.round}-${card.id}'),
                    delay: c.stage == BsStage.dealing ? i * 70 : 0,
                    from: const Offset(0, -160),
                    child: GestureDetector(
                      key: ValueKey('card ${card.id}'),
                      onTap: taps[i],
                      child: CardView(card: card, width: w, glow: c.selected.contains(card)),
                    ).liftsAt(c.focus, i),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.c});

  final BsController c;

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (c.yourTurn) {
      final n = c.selected.length;
      final rank = c.game.rank;
      final Color color;
      final IconData icon;
      final String label;
      if (c.feeding) {
        color = Toon.purple;
        icon = Icons.blur_on_rounded;
        label = n == 1 ? 'Feed the Ghost' : 'Pick a card for the Ghost';
      } else if (n == 0) {
        color = Toon.card;
        icon = Icons.touch_app_rounded;
        label = 'Pick 1 to 4 cards';
      } else if (c.bluffing) {
        color = Toon.orange;
        icon = Icons.theater_comedy_rounded;
        label = 'Bluff: ${bsClaim(n, rank)}';
      } else {
        color = Toon.green;
        icon = Icons.check_rounded;
        label = 'Play ${bsClaim(n, rank)}';
      }
      body = WhyNot(
        reason: c.canPlaySelected || !c.yourTurn
            ? null
            : Desktop.words('Tap the cards you want to play first'),
        child: ToonButton(
          key: const Key('play'),
          color: color,
          tooltip: Desktop.keyTip(null, 'Enter; ← → and Space pick cards'),
          onPressed: c.canPlaySelected ? c.playSelected : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon),
              const SizedBox(width: 8),
              Flexible(child: FittedBox(child: Text(label, maxLines: 1))),
            ],
          ),
        ),
      );
    } else if (c.canAnswer) {
      final last = c.game.last!;
      final held = c.heldOfClaim;
      final hint = c.impossible
          ? 'You hold $held ${bsRankPlural(last.rank)}: it can\'t be true!'
          : held == 0
          ? 'You hold no ${bsRankPlural(last.rank)}.'
          : 'You hold $held ${held == 1 ? bsRankName(last.rank) : bsRankPlural(last.rank)}.';
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            hint,
            key: const Key('hint'),
            style: Toon.text(14, weight: FontWeight.w700, color: c.impossible ? Toon.red : Toon.muted),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: ToonButton(
                        key: const Key('believe'),
                        color: Toon.card,
                        tooltip: Desktop.keyTip(null, 'L'),
                        onPressed: c.believe,
                        child: const FittedBox(child: Text('Let it go', maxLines: 1)),
                      ),
                    ),
                    Positioned(
                      left: 10,
                      right: 10,
                      bottom: 3,
                      child: IgnorePointer(
                        child: TweenAnimationBuilder<double>(
                          key: ValueKey('window${c.window}'),
                          tween: Tween(begin: 1, end: 0),
                          duration: c.answerTime,
                          builder: (context, t, _) => Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: t,
                              child: Container(
                                height: 4,
                                decoration: BoxDecoration(
                                  color: Toon.muted,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ToonButton(
                  key: const Key('call'),
                  color: Toon.red,
                  tooltip: Desktop.keyTip(null, 'B'),
                  onPressed: c.callBs,
                  child: const FittedBox(child: Text('BS!', maxLines: 1)),
                ),
              ),
            ],
          ),
        ],
      );
    } else {
      final g = c.game;
      final text = switch (c.stage) {
        BsStage.dealing => 'Dealing…',
        BsStage.over => '',
        BsStage.reveal => 'Turning them over…',
        BsStage.playing =>
          g.phase == BsPhase.answer
              ? (g.last?.player == 0 ? 'Waiting to see if anyone calls…' : 'Answers are in…')
              : g.turn == 0
              ? 'Your turn'
              : "${c.personas[g.turn].name}'s turn",
      };
      body = SizedBox(
        height: 48,
        child: Center(
          child: Text(text, style: Toon.text(16, color: Toon.muted)),
        ),
      );
    }
    return AnimatedSize(
      duration: Motion.size(const Duration(milliseconds: 200)),
      alignment: Alignment.bottomCenter,
      child: Padding(padding: const EdgeInsets.fromLTRB(12, 6, 12, 8), child: body),
    );
  }
}

/// The game, for a tap on a face ([PlayerTap]).
TableInfo _info(BsController c) => TableInfo(
  gameId: 'bs',
  title: 'BS',
  notes: const BsNotes(),
  difficulty: c.online ? null : c.difficulty,
  color: const Color(0xFFE0505E),
);
