import 'package:duel/core/theme/desktop.dart';
import '../../../core/session/bot_game_save.dart';
import 'dart:math';

import '../../../core/session/auto_skip.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/account/account.dart';
import '../../../core/account/stake.dart';
import '../../../core/avatars/faces.dart';
import '../../../core/cards/card_view.dart';
import 'package:duel_engine/cards.dart';
import '../../../core/help/game_guide.dart';
import 'package:duel_engine/difficulty.dart';
import '../../../core/table/table_bits.dart';
import '../../../core/theme/poke.dart';
import '../../../core/recap/player_card.dart';
import '../fish_notes.dart';
import '../../../core/theme/toon.dart';
import 'package:duel_engine/go_fish/go_fish.dart';
import 'fish_controller.dart';
import '../../../core/online/online_link.dart';
import '../../../core/web/desktop.dart';

const fishGuide = [
  GuideStage(
    'deal',
    'The deal',
    'Everyone gets 7 cards (5 each with 4 or more players). The rest are spread face down in the middle: '
        'the pond.',
    icon: Icons.style_rounded,
  ),
  GuideStage(
    'ask',
    'Your turn: ask',
    'Tap a rank you hold (say a 7), then tap a player to ask them for 7s. You can only ask for ranks you '
        'already have. If they have any, they hand them all over and you go again.',
    icon: Icons.record_voice_over_rounded,
  ),
  GuideStage(
    'fish',
    'Go fish!',
    "If they don't have any, they say \"Go fish!\": tap the pond to draw a card. If it's the rank you asked "
        'for, you go again; if not, the turn passes.',
    icon: Icons.phishing_rounded,
  ),
  GuideStage(
    'books',
    'Books',
    'All four of a rank make a book: they go down in front of you straight away. Run out of cards? You draw '
        'one from the pond on your turn.',
    icon: Icons.collections_bookmark_rounded,
  ),
  GuideStage(
    'tips',
    'Listen in',
    'Someone who asks for Kings has a King. Ask them for it later. Someone who said "Go fish" to 5s has none, '
        'until they draw again.',
    icon: Icons.hearing_rounded,
  ),
  GuideStage(
    'end',
    'Winning',
    'When all 13 books are made, whoever has the most wins. A tie for most is a tie: stakes go back.',
    icon: Icons.emoji_events_rounded,
  ),
];

/// Go Fish against [bots] bots (1-5).
class FishScreen extends StatefulWidget {
  const FishScreen({
    super.key,
    required this.bots,
    required this.difficulty,
    this.pace = 1,
    this.seed,
    this.stake,
  }) : link = null;

  /// With your party, online (inside an [OnlineGameFrame]).
  FishScreen.online({super.key, required OnlineLink this.link, required StakeTicket this.stake})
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
  State<FishScreen> createState() => _FishScreenState();
}

class _FishScreenState extends State<FishScreen> {
  late final Account _account = AccountScope.maybeRead(context) ?? Account();
  late StakeTicket _ticket =
      widget.stake ??
      StakeTicket(
        account: _account,
        gameId: 'gofish',
        stake: 0,
        opponents: widget.bots,
        difficulty: widget.difficulty,
      );

  /// A bot game: saved after every move (and maybe picked up again).
  late final BotGameSlot? _slot = widget.link == null ? BotGameSlot.of(context) : null;

  late final FishController _c = FishController(
    bots: widget.bots,
    difficulty: widget.difficulty,
    pace: widget.pace,
    rng: widget.seed == null ? null : Random(widget.seed),
    you: _account.persona,
    link: widget.link,
    saved: _slot?.take(),
  )..addListener(_settle);

  @override
  void initState() {
    super.initState();
    _slot?.follow(_c, () => _ticket);
  }

  void _settle() {
    if (_c.phase == FishPhase.over && !_ticket.settled) {
      final w = _c.game.winners!;
      _ticket.settle(
        !w.contains(0)
            ? Outcome.loss
            : w.length == 1
            ? Outcome.win
            : Outcome.tie,
      );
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
    if (c.phase == FishPhase.dealing) return 'deal';
    if (c.phase == FishPhase.over) return 'end';
    if (c.game.mustFish) return 'fish';
    if (c.lastBook != null && c.game.events.isNotEmpty && c.game.events.last is Booked) return 'books';
    return 'ask';
  }

  Future<void> _leave() async {
    final link = widget.link;
    if (link != null) return link.leave(context, _ticket, over: _c.phase == FishPhase.over);
    if (_c.phase == FishPhase.over || await confirmLeave(context, _ticket)) {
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
                      title: 'Go Fish',
                      subtitle: widget.link != null
                          ? 'With your party${_c.yourTurn ? ' · ${widget.link!.secondsLeft}s' : ''}'
                          : 'You + ${widget.bots} ${widget.bots == 1 ? 'bot' : 'bots'} · ${widget.difficulty.label}',
                      onLeave: _leave,
                      ticket: _ticket,
                      guide: fishGuide,
                      stage: _stage,
                    ),
                    commentary: CommentaryStrip(
                      trailing: _c.link == null ? const AutoSkipPill() : null,
                      text: _c.commentary(),
                      yourMove: _c.yourTurn || _c.fishing,
                      leading: ScorePill(value: _c.game.books[0].length, label: 'books', minWidth: 46),
                    ),
                    table: _Table(c: _c),
                    // A keyboard: ← → walk along your hand, Enter or Space
                    // picks that rank, 1–3 ask that player (left to
                    // right); F goes fishing.
                    controls: GameKeys(
                      keys: {
                        ..._c.focus.keys(_taps(_c)),
                        ...GameKeys.numbered([
                          for (var p = 1; p < _c.game.players; p++)
                            _c.yourTurn && _c.selected != null && _c.game.targets(0).contains(p)
                                ? () => _c.askPlayer(p)
                                : null,
                        ]),
                        LogicalKeyboardKey.keyF: _c.youMustFish ? _c.fish : null,
                      },
                      child: _Actions(c: _c),
                    ),
                  ),
                  if (_c.phase == FishPhase.over) Positioned.fill(child: _over(context)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _over(BuildContext context) {
    final w = _c.game.winners!;
    final books = _c.game.books[w.first].length;
    final mine = _c.game.books[0].length;
    final tie = w.length > 1;
    final won = w.contains(0) && !tie;
    return GameOverCard(
      face: _c.personas[w.contains(0) ? 0 : w.first],
      title: tie
          ? (w.contains(0) ? "It's a tie!" : 'A tie')
          : (won ? 'You won!' : '${_c.personas[w.first].name} won'),
      subtitle: won
          ? 'You made $books books.'
          : tie
          ? '$books books each${w.contains(0) ? ': your stake comes back.' : '. You made $mine.'}'
          : '$books books to your $mine.',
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

const _opponentSpots = <int, List<Offset>>{
  1: [Offset(0.5, 0.15)],
  2: [Offset(0.25, 0.16), Offset(0.75, 0.16)],
  3: [Offset(0.14, 0.4), Offset(0.5, 0.13), Offset(0.86, 0.4)],
  4: [Offset(0.14, 0.46), Offset(0.3, 0.14), Offset(0.7, 0.14), Offset(0.86, 0.46)],
  5: [Offset(0.14, 0.52), Offset(0.17, 0.17), Offset(0.5, 0.11), Offset(0.83, 0.17), Offset(0.86, 0.52)],
};

/// On a phone on its side the table is wide and short: players sit along
/// the top and at the ends.
const _opponentSpotsWide = <int, List<Offset>>{
  1: [Offset(0.5, 0.2)],
  2: [Offset(0.3, 0.2), Offset(0.7, 0.2)],
  3: [Offset(0.12, 0.42), Offset(0.5, 0.2), Offset(0.88, 0.42)],
  4: [Offset(0.11, 0.45), Offset(0.36, 0.2), Offset(0.64, 0.2), Offset(0.89, 0.45)],
  5: [Offset(0.1, 0.5), Offset(0.27, 0.2), Offset(0.5, 0.2), Offset(0.73, 0.2), Offset(0.9, 0.5)],
};

const _pondSpot = Offset(0.5, 0.5);
const _youSpot = Offset(0.5, 0.94);

/// Seat [p] on the table: a tap says who's there ([PlayerTap]).
Widget _about(FishController c, int p, Widget child, {bool on = true}) => PlayerTap(
  table: TableInfo(
    gameId: 'gofish',
    title: 'Go Fish',
    notes: const FishNotes(),
    difficulty: c.link == null ? c.difficulty : null,
    color: Toon.blue,
  ),
  who: c.personas[p],
  you: c.isYou(p),
  bot: c.link?.isBot(p) ?? p != 0,
  level: c.link?.levelOf(p),
  on: on,
  behavior: HitTestBehavior.deferToChild,
  child: child,
);

class _Table extends StatelessWidget {
  const _Table({required this.c});

  final FishController c;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final size = Size(box.maxWidth, box.maxHeight);
        final wide = GameLayout.wide(context);
        // Seats never poke out above the table.
        Offset px(Offset f) => Offset(f.dx * size.width, max(f.dy * size.height, f.dy < 0.9 ? 80.0 : 0));
        final spots = [_youSpot, ...(wide ? _opponentSpotsWide : _opponentSpots)[c.players - 1]!];
        final pond = wide ? const Offset(0.5, 0.47) : _pondSpot;
        Offset seat(int s) => s < 0 ? px(pond) : px(spots[s]);
        final g = c.game;
        final card = min(size.width * 0.15, size.height * (wide ? 0.14 : 0.15)).clamp(44.0, 66.0);

        final children = <Widget>[
          const Positioned.fill(child: FeltPanel()),
          At(px(pond), child: _Pond(c: c)),
        ];

        for (var p = 1; p < c.players; p++) {
          children.add(
            At(
              px(spots[p]),
              child: _Opponent(c: c, player: p),
            ),
          );
        }
        // Your books, bottom left above your hand.
        if (g.books[0].isNotEmpty) {
          children.add(
            Positioned(
              left: 22,
              bottom: card * 1.4 + 44,
              child: _BookRow(ranks: g.books[0], width: 22),
            ),
          );
        }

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
        // clear of the faces, the pond, the hands and each other: yours
        // over your hand; the others below the players along the top,
        // above the rest, else beside them.
        final n = g.hands[0].length;
        final step = n <= 1 ? 0.0 : min(card * 0.7, (size.width - 24 - card) / (n - 1));
        final hand = Rect.fromCenter(
          center: Offset(size.width / 2, size.height - 4 - (card * 1.4 + 22) / 2),
          width: card + step * (n - 1),
          height: card * 1.4 + 22,
        );
        final hard = <Rect>[
          Rect.fromCenter(center: px(pond), width: 154, height: 126),
          hand,
          if (g.books[0].isNotEmpty)
            Rect.fromLTWH(22, size.height - card * 1.4 - 44 - 31, g.books[0].length * 25.0, 31),
          for (var p = 1; p < c.players; p++) Rect.fromCenter(center: px(spots[p]), width: 108, height: 126),
        ];
        final yours = c.speech[0];
        if (yours != null && c.phase == FishPhase.playing) {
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
                bubble: SpeechBubble(yours, key: ValueKey('say0-${c.speechId}'), color: Toon.yellow),
              ),
            );
          }
        }
        for (var p = 1; p < c.players; p++) {
          final said = c.speech[p];
          if (said == null || c.phase != FishPhase.playing) continue;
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
            // What they say is the game: never left out (a remark can be).
            always: !c.asides.contains(p),
          );
          if (spot == null) continue;
          hard.add(spot);
          children.add(BubbleAt(spot, bubble: SpeechBubble(said, key: ValueKey('say$p-${c.speechId}'))));
        }

        // Cards changing hands.
        for (final f in c.flights) {
          children.add(
            FlyingCards(
              key: ValueKey('fly${f.id}'),
              from: seat(f.from),
              to: seat(f.to) - (f.to == 0 ? Offset(0, card) : Offset.zero),
              cards: f.cards,
              width: card * 0.7,
              faceUp: f.faceUp,
            ),
          );
        }

        // "Book of 7s!"
        final book = c.lastBook;
        if (book != null) {
          children.add(
            Positioned.fill(
              child: IgnorePointer(
                child: _BookPop(
                  key: ValueKey('book${book.player}-${book.rank}-${c.round}'),
                  text:
                      '${c.isYou(book.player) ? 'Your' : "${c.personas[book.player].name}'s"} book: ${rankPlural(book.rank)}!',
                  rank: book.rank,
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

/// Face-down cards scattered in the middle. Glows when you have to fish.
class _Pond extends StatelessWidget {
  const _Pond({required this.c});

  final FishController c;

  @override
  Widget build(BuildContext context) {
    final n = c.game.pond.length;
    final rng = Random(c.round);
    final shown = min(n, 12);
    final glow = c.youMustFish;
    final spots = [
      for (var i = 0; i < 12; i++)
        (dx: rng.nextDouble() * 90 - 45, dy: rng.nextDouble() * 40 - 20, a: rng.nextDouble() * 2 - 1),
    ];
    return GestureDetector(
      key: const Key('pond'),
      onTap: glow ? c.fish : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 150,
            height: 96,
            // Not your moment to fish: just water.
            child: Ripples(
              onTap: glow ? c.fish : null,
              child: AnimatedContainer(
                duration: Motion.of(const Duration(milliseconds: 250)),
                decoration: BoxDecoration(
                  color: Toon.blue.withValues(alpha: glow ? 0.55 : 0.3),
                  borderRadius: BorderRadius.circular(48),
                  border: Border.all(
                    color: glow ? Toon.yellow : Colors.white.withValues(alpha: 0.4),
                    width: glow ? 4 : 2,
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    for (var i = 0; i < shown; i++)
                      Transform.translate(
                        offset: Offset(spots[i].dx, spots[i].dy),
                        child: Transform.rotate(
                          angle: spots[i].a,
                          child: const CardView(card: null, width: 26, faceUp: false),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: glow ? Toon.yellow : Toon.inkLight.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              glow ? Desktop.words('Tap to fish!') : (n == 0 ? 'Pond empty' : 'Pond · $n'),
              style: Toon.text(12, color: glow ? Toon.inkLight : Colors.white),
            ),
          ),
        ],
      ),
    ).clickable;
  }
}

class _BookRow extends StatelessWidget {
  const _BookRow({required this.ranks, required this.width});

  final List<int> ranks;
  final double width;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final r in ranks)
        Padding(
          padding: const EdgeInsets.only(right: 3),
          child: Pop(
            child: CardView(card: PlayingCard(r, Suit.spades), width: width),
          ),
        ),
    ],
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
              color: Toon.yellow,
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
                  Text(
                    text,
                    style: Toon.text(18, weight: FontWeight.w700, color: Toon.inkLight),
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

  final FishController c;
  final int player;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final n = g.hands[player].length;
    final turn = g.turn == player && c.phase == FishPhase.playing && !g.isOver;
    final pickable = c.selected != null && c.yourTurn && g.targets(0).contains(player);
    final shown = min(n, 7);
    final ring = pickable ? Toon.yellow : (turn ? Toon.orange : Toon.card);
    return GestureDetector(
      key: Key('ask $player'),
      onTap: pickable
          ? () {
              Haptics.tap();
              c.askPlayer(player);
            }
          : null,
      child: _about(
        c,
        player,
        on: !pickable,
        SizedBox(
          width: 108,
          height: 132,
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
                          offset: Offset((i - (shown - 1) / 2) * 9, ((i - (shown - 1) / 2).abs()) * 1.5),
                          child: Transform.rotate(
                            angle: (i - (shown - 1) / 2) * 0.12,
                            child: DealIn(
                              key: ValueKey('o${c.round}-$player-$i'),
                              delay: i * 90 + player * 30,
                              child: const CardView(card: null, width: 23, faceUp: false),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 28,
                child: AnimatedContainer(
                  duration: Motion.of(const Duration(milliseconds: 200)),
                  padding: EdgeInsets.all(pickable ? 5 : 3),
                  decoration: BoxDecoration(
                    color: ring,
                    shape: BoxShape.circle,
                    border: Border.all(color: Toon.ink, width: Toon.outline),
                    boxShadow: [BoxShadow(color: Toon.ink, offset: const Offset(0, 3))],
                  ),
                  child: Face(c.personas[player], size: 44),
                ),
              ),
              Positioned(
                top: 86,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: Toon.box(Toon.card, radius: 10, shadow: 2),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(c.personas[player].name, style: Toon.text(12)),
                      Text(
                        '$n card${n == 1 ? '' : 's'} · ${g.books[player].length} bk',
                        style: Toon.text(11, weight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
              if (pickable)
                Positioned(
                  top: 18,
                  right: -6,
                  child: Pop(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: Toon.box(Toon.yellow, radius: 8, shadow: 2),
                      child: Text(
                        // On a desktop: the key that asks them.
                        Desktop.hints ? 'Ask · $player' : 'Ask',
                        style: Toon.text(12, weight: FontWeight.w700, color: Toon.inkLight),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ).clickable;
  }
}

/// What a tap on each card of your hand does, left to right (null: not
/// now): asks for its rank.
List<VoidCallback?> _taps(FishController c) {
  final canPick = !c.watching && c.yourTurn && !c.game.mustFish;
  return [
    for (final card in sortByRank(c.game.hands[0]))
      canPick
          ? () {
              Haptics.tick();
              c.pick(card.rank);
            }
          : null,
  ];
}

/// Your cards, sorted by rank. On your turn tap one to ask for its rank;
/// the chosen rank lifts.
class _Hand extends StatelessWidget {
  const _Hand({required this.c, required this.cardWidth});

  final FishController c;
  final double cardWidth;

  @override
  Widget build(BuildContext context) {
    final hand = sortByRank(c.game.hands[0]);
    final taps = _taps(c);
    // Watching: the host's hand, face down, with their name.
    final watching = c.watching;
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
                  key: // (Watching, they're all alike.)
                  ValueKey(
                    'h${card.isHidden ? 'x$i' : card.id}',
                  ),
                  duration: Motion.of(const Duration(milliseconds: 250)),
                  curve: Curves.easeOut,
                  left: left + i * step,
                  top: c.selected == card.rank ? 0 : 18,
                  child: DealIn(
                    key: ValueKey('hd${c.round}-${card.isHidden ? 'x$i' : card.id}'),
                    delay: c.phase == FishPhase.dealing ? i * 100 : 0,
                    from: const Offset(0, -160),
                    child: watching
                        ? CardView(card: null, width: w, faceUp: false)
                        : GestureDetector(
                            key: ValueKey('card ${card.id}'),
                            onTap: taps[i],
                            child: CardView(card: card, width: w, glow: c.selected == card.rank),
                          ).liftsAt(c.focus, i),
                  ),
                ),
              if (watching)
                Positioned(
                  left: 0,
                  right: 0,
                  top: -6,
                  child: Center(
                    child: _about(
                      c,
                      0,
                      NamePlate(
                        c.personas[0].name,
                        line: '$n card${n == 1 ? '' : 's'}',
                        color: c.game.turn == 0 && !c.game.isOver ? Toon.yellow : null,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({required this.c});

  final FishController c;

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (c.youMustFish) {
      body = ToonButton(
        key: const Key('go fish'),
        color: Toon.blue,
        tooltip: Desktop.keyTip(null, 'F'),
        onPressed: c.fish,
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [Icon(Icons.phishing_rounded), SizedBox(width: 8), Text('Go fish!')],
        ),
      );
    } else if (c.yourTurn && c.selected != null) {
      body = ToonButton(
        key: const Key('cancel ask'),
        color: Toon.card,
        tooltip: Desktop.keyTip(null, '1–${c.game.players - 1} ask that player'),
        onPressed: () => c.pick(c.selected!),
        child: Text('Not ${rankPlural(c.selected!)} after all'),
      );
    } else {
      body = SizedBox(
        height: 48,
        child: Center(
          child: KeyTip(
            KeyTip.hand,
            child: Text(
              c.phase == FishPhase.dealing
                  ? 'Dealing…'
                  : c.fishing
                  ? 'Fishing…'
                  : c.yourTurn
                  ? Desktop.words('Tap a card to ask for its rank')
                  : (c.game.isOver
                        ? ''
                        : c.isYou(c.game.turn)
                        ? 'Your turn'
                        : "${c.personas[c.game.turn].name}'s turn"),
              style: Toon.text(16, color: Toon.muted),
            ),
          ),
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
