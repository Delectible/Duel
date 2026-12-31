import 'dart:math';

import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/hearts/hearts.dart';
import '../../../core/session/auto_skip.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/account/account.dart';
import '../../../core/account/stake.dart';
import '../../../core/avatars/faces.dart';
import '../../../core/cards/card_view.dart';
import '../../../core/help/first_tips.dart';
import '../../../core/help/game_guide.dart';
import '../../../core/online/online_link.dart';
import '../../../core/session/bot_game_save.dart';
import '../../../core/table/table_bits.dart';
import '../../../core/theme/desktop.dart';
import '../../../core/recap/player_card.dart';
import '../hearts_notes.dart';
import '../../../core/theme/toon.dart';
import '../../../core/web/desktop.dart';
import 'hearts_controller.dart';

/// How to play Hearts, by stage (the ? button).
const heartsGuide = [
  GuideStage(
    'pass',
    'Passing',
    'Everyone gets 13 cards (17 with three players, without the 2 of diamonds) and picks three to pass on, all at '
        'the same time. First hand to the left, then right, then across, then a hand with no passing. Get rid of '
        'high cards: the Queen, King and Ace of spades above all.',
    icon: Icons.swap_horiz_rounded,
  ),
  GuideStage(
    'play',
    'Playing tricks',
    'The 2 of clubs leads. Each player plays one card, following the suit that was led if they can. The highest '
        'card of that suit takes the trick, and leads next. If you can\'t follow, throw away anything. No points '
        'in the first trick, and nobody leads hearts until one has been thrown.',
    icon: Icons.touch_app_rounded,
  ),
  GuideStage(
    'score',
    'Scoring',
    'Points are bad. Every heart you take is 1, the Queen of spades is 13. Take all 26 in one hand and you shoot '
        'the moon: nothing for you, 26 for everyone else. When someone reaches the target (50 or 100) the lowest '
        'score wins.',
    icon: Icons.emoji_events_rounded,
  ),
];

/// Hearts against two or three bots, or with the party: everyone for
/// themselves, the fewest points win.
class HeartsScreen extends StatefulWidget {
  const HeartsScreen({
    super.key,
    required this.bots,
    required this.difficulty,
    this.target = 50,
    this.pace = 1,
    this.seed,
    this.stake,
  }) : assert(bots == 2 || bots == 3),
       link = null;

  /// With your party, online (inside an [OnlineGameFrame]).
  HeartsScreen.online({super.key, required OnlineLink this.link, required StakeTicket this.stake})
    : bots = link.n - 1,
      difficulty = Difficulty.normal,
      target = link.options['target'] is int ? link.options['target']! as int : 50,
      pace = 1,
      seed = null;

  final OnlineLink? link;

  final int bots;
  final Difficulty difficulty;
  final int target;
  final double pace;
  final int? seed;
  final StakeTicket? stake;

  @override
  State<HeartsScreen> createState() => _HeartsScreenState();
}

class _HeartsScreenState extends State<HeartsScreen> {
  late final Account _account = AccountScope.maybeRead(context) ?? Account();
  late StakeTicket _ticket =
      widget.stake ??
      StakeTicket(
        account: _account,
        gameId: 'hearts',
        stake: 0,
        opponents: widget.bots,
        difficulty: widget.difficulty,
      );

  /// A bot game: saved after every move (and maybe picked up again).
  late final BotGameSlot? _slot = widget.link == null ? BotGameSlot.of(context) : null;

  @visibleForTesting
  HeartsController get controller => _c;

  late final HeartsController _c = HeartsController(
    bots: widget.bots,
    difficulty: widget.difficulty,
    target: widget.target,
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
    final w = _c.game.winners;
    if (w != null && !_ticket.settled) {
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

  Future<void> _leave() async {
    final link = widget.link;
    if (link != null) return link.leave(context, _ticket, over: _c.stage == HeartsStage.over);
    if (_c.stage == HeartsStage.over || await confirmLeave(context, _ticket)) {
      if (mounted) Navigator.of(context).pop();
    }
  }

  String? _stage() => switch (_c.stage) {
    HeartsStage.dealing || HeartsStage.passing || HeartsStage.swapping => 'pass',
    HeartsStage.playing || HeartsStage.trickDone => 'play',
    HeartsStage.handOver || HeartsStage.over => 'score',
  };

  @override
  void dispose() {
    _slot?.stop();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vs = _c.watching ? '${_c.players} players' : 'You vs ${widget.bots} bots';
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
                      title: 'Hearts',
                      subtitle: widget.link != null
                          ? '${_c.players} players · to ${widget.target}'
                                '${_c.yourPlay ? ' · ${widget.link!.secondsLeft}s' : ''}'
                          : '$vs · to ${widget.target} · ${widget.difficulty.label}',
                      onLeave: _leave,
                      ticket: _ticket,
                      guide: heartsGuide,
                      stage: _stage,
                    ),
                    commentary: FirstTips(
                      game: 'hearts',
                      on: !_c.watching,
                      tips: [
                        FirstTip(
                          'pass',
                          'Points are bad here. Pass on high cards, the Queen of spades first.',
                          when: _c.yourPick,
                        ),
                        FirstTip(
                          'follow',
                          'Follow the suit that was led. The highest card of it takes the trick.',
                          when: _c.yourPlay && _c.game.trick.isNotEmpty,
                        ),
                        FirstTip(
                          'lead',
                          'You lead: low cards are safest. Hearts wait until one is thrown.',
                          when: _c.yourPlay && _c.game.trick.isEmpty && _c.game.tricksPlayed > 0,
                        ),
                      ],
                      child: CommentaryStrip(
                        trailing: _c.link == null ? const AutoSkipPill() : null,
                        text: _c.commentary(),
                        yourMove: _c.yourPick || _c.yourPlay,
                        leading: ScorePill(
                          key: const Key('score'),
                          value: _c.game.scores[0],
                          label: _c.watching ? _c.personas[0].name : 'points',
                          plain: true,
                        ),
                      ),
                    ),
                    table: _Table(c: _c),
                    // A keyboard: ← → walk along your hand, Space (or 1–9)
                    // picks a card to pass or plays it, Enter passes once
                    // three are up.
                    controls: GameKeys(
                      keys: {
                        ..._c.focus.keys(_taps(_c), keep: _c.yourPick),
                        if (_c.yourPick) LogicalKeyboardKey.enter: () => _enter(_c)?.call(),
                        ...GameKeys.numbered(_taps(_c)),
                      },
                      child: _Controls(c: _c),
                    ),
                  ),
                  if (_c.stage == HeartsStage.handOver) Positioned.fill(child: _HandResult(c: _c)),
                  if (_c.stage == HeartsStage.over) Positioned.fill(child: _over(context)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _over(BuildContext context) {
    final g = _c.game, w = g.winners!;
    final won = w.contains(0), shared = w.length > 1;
    final low = g.scores[w.first];
    return GameOverCard(
      face: _c.personas[w.first],
      title: shared
          ? "It's a tie"
          : won
          ? 'You won!'
          : '${_c.name(w.single)} won',
      subtitle:
          '${shared ? 'The lowest score is shared, on' : 'The lowest score:'} $low, after ${g.handNumber} '
          'hand${g.handNumber == 1 ? '' : 's'}.',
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

/// Where the others sit (fractions of the table), by seat 1..3: your left,
/// across, your right.
const _spots = <int, List<Offset>>{
  3: [Offset(0.2, 0.14), Offset(0.8, 0.14)],
  4: [Offset(0.13, 0.42), Offset(0.5, 0.14), Offset(0.87, 0.42)],
};
const _spotsWide = <int, List<Offset>>{
  3: [Offset(0.12, 0.3), Offset(0.88, 0.3)],
  4: [Offset(0.1, 0.46), Offset(0.5, 0.17), Offset(0.9, 0.46)],
};

/// Seat [p] on the table: a tap says who's there ([PlayerTap]).
Widget _about(HeartsController c, int p, Widget child) => PlayerTap(
  table: TableInfo(
    gameId: 'hearts',
    title: 'Hearts',
    notes: const HeartsNotes(),
    difficulty: c.link == null ? c.difficulty : null,
    color: const Color(0xFFFF9DB8),
  ),
  who: c.personas[p],
  you: c.isYou(p),
  bot: c.link?.isBot(p) ?? p != 0,
  level: c.link?.levelOf(p),

  behavior: HitTestBehavior.deferToChild,
  child: child,
);

class _Table extends StatelessWidget {
  const _Table({required this.c});

  final HeartsController c;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final size = Size(box.maxWidth, box.maxHeight);
        final wide = GameLayout.wide(context);
        final g = c.game;
        final card = min(size.width * 0.15, size.height * (wide ? 0.14 : 0.13)).clamp(42.0, 64.0);
        final handHeight = card * 1.4 + 24;
        // Seats never poke out above the table.
        Offset px(Offset f) =>
            Offset((f.dx * size.width).clamp(46.0, size.width - 46), max(f.dy * size.height, 80.0));
        final spots = (wide ? _spotsWide : _spots)[g.players]!;
        // The trick sits midway between the top seats and your hand, as
        // spread out as the room allows (three players on their side:
        // nobody sits at the top).
        final trickCard = card * 0.85;
        final seatBottom = g.players == 3 && wide ? 8.0 : px(spots[g.players == 4 ? 1 : 0]).dy + 64;
        final handTop = size.height - handHeight - 22;
        final gap = handTop - seatBottom;
        final center = Offset(size.width / 2, seatBottom + gap / 2);
        final reach = min(trickCard * 1.4 * 0.5, max(0.0, (gap - trickCard * 1.4) / 2 - 4));
        Offset seat(int p) =>
            p == 0 ? Offset(size.width / 2, size.height - handHeight / 2) : px(spots[p - 1]);
        // Where each player's card lands in the trick: towards them. With no
        // room for one above the other (small phones on their side) the four
        // sit side by side.
        final flat = g.players == 4 && reach < trickCard * 0.5;
        Offset slot(int p) {
          final dx = card * 0.8, dy = reach;
          if (flat) {
            return center + Offset(const [-0.52, -1.56, 0.52, 1.56][p] * trickCard, p.isEven ? 0 : -dy);
          }
          return center +
              (g.players == 3
                  ? [Offset(0, dy), Offset(-dx, -dy * 0.5), Offset(dx, -dy * 0.5)]
                  : [Offset(0, dy), Offset(-dx, 0), Offset(0, -dy), Offset(dx, 0)])[p];
        }

        final children = <Widget>[const Positioned.fill(child: FeltPanel())];

        for (var p = 1; p < g.players; p++) {
          children.add(
            At(
              px(spots[p - 1]),
              child: _about(c, p, _Seat(c: c, player: p)),
            ),
          );
        }

        // The trick: cards slide in from their player; when it's over they
        // go to whoever took it.
        final shown = c.lastTrick?.cards ?? g.trick;
        final winner = c.lastTrick?.player;
        for (final (p, playing) in shown) {
          final key = 't${c.round}-${playing.id}';
          if (c.sweeping && winner != null) {
            children.add(
              SlidingCard(
                key: ValueKey('$key-sweep'),
                from: slot(p),
                to: seat(winner),
                fade: true,
                child: CardView(card: playing, width: trickCard),
              ),
            );
          } else {
            children.add(
              SlidingCard(
                key: ValueKey(key),
                from: seat(p),
                to: slot(p),
                child: CardView(
                  card: playing,
                  width: trickCard,
                  glow: c.stage == HeartsStage.trickDone && p == winner,
                ),
              ),
            );
          }
        }

        // Your points, and the hand.
        children.add(
          Positioned(
            left: 14,
            bottom: handHeight + 2,
            // (Passed cards come down over it too.)
            child: OnceDealt(
              key: ValueKey('tag${c.round}${c.stage == HeartsStage.swapping}'),
              child: _about(c, 0, _YourTag(c: c)),
            ),
          ),
        );
        children.add(
          Positioned(
            left: 0,
            right: 0,
            bottom: 4,
            child: _Hand(c: c, cardWidth: card),
          ),
        );

        // Everyone's three on their way round, face down.
        if (c.stage == HeartsStage.swapping) {
          for (var p = 0; p < g.players; p++) {
            children.add(
              FlyingCards(
                key: ValueKey('pass${c.round}-$p'),
                from: seat(p) - (p == 0 ? Offset(0, card) : Offset.zero),
                to: seat(g.passTo(p)) - (g.passTo(p) == 0 ? Offset(0, card) : Offset.zero),
                cards: List.filled(3, PlayingCard.hidden),
                width: card * 0.7,
              ),
            );
          }
        }

        // A bot's word, by its seat and clear of every face and card; on a
        // table with no room for it, unsaid.
        for (final MapEntry(key: p, value: said) in c.speech.entries) {
          Rect at(Offset o, double w, double h) => Rect.fromCenter(center: o, width: w, height: h);
          final spot = bubbleSpot(
            text: said,
            context: context,
            seat: at(seat(p), 112, 128),
            level: seat(p).dy - 14,
            area: size,
            sides: const [BubbleSide.right, BubbleSide.left, BubbleSide.below, BubbleSide.above],
            hard: [
              for (var q = 1; q < g.players; q++) at(seat(q), 112, 128),
              for (var q = 0; q < g.players; q++) ...[
                at(slot(q), trickCard, trickCard * 1.4),
                // The way there: a card may still be on it.
                Rect.fromPoints(seat(q), slot(q)).inflate(trickCard * 0.6),
              ],
              Rect.fromLTRB(0, size.height - handHeight - 26, size.width, size.height),
            ],
          );
          if (spot == null) continue;
          children.add(
            BubbleAt(
              spot,
              bubble: IgnorePointer(child: SpeechBubble(said, key: ValueKey('say$p-${c.speechId}'))),
            ),
          );
        }
        return Stack(clipBehavior: Clip.none, children: children);
      },
    );
  }
}

/// Someone else: cards, face, name, and what they're on.
class _Seat extends StatelessWidget {
  const _Seat({required this.c, required this.player});

  final HeartsController c;
  final int player;

  @override
  Widget build(BuildContext context) {
    final n = c.game.hands[player].length;
    final shown = min(n, 7);
    final took = c.lastTrick?.player == player && c.stage == HeartsStage.trickDone;
    return SizedBox(
      width: 112,
      height: 128,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          Positioned(
            top: 0,
            child: SizedBox(
              width: 112,
              height: 46,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  for (var i = 0; i < shown; i++)
                    Transform.translate(
                      offset: Offset((i - (shown - 1) / 2) * 8, ((i - (shown - 1) / 2).abs()) * 1.5),
                      child: Transform.rotate(
                        angle: (i - (shown - 1) / 2) * 0.12,
                        child: DealIn(
                          key: ValueKey('o${c.round}-$player-$i'),
                          delay: i * 80 + player * 30,
                          from: const Offset(0, 80),
                          child: const CardView(card: null, width: 22, faceUp: false),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 28,
            child: FaceRing(
              c.personas[player],
              color: took
                  ? (c.lastTrick!.points == 0 ? Toon.green : Toon.red)
                  : _lit(c, player)
                  ? Toon.yellow
                  : null,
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
                  Text(_line(c, player), style: Toon.text(11, weight: FontWeight.w700)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The table is waiting on [p].
bool _lit(HeartsController c, int p) => switch (c.stage) {
  HeartsStage.playing => c.game.turn == p,
  HeartsStage.passing => !c.ready.contains(p),
  _ => false,
};

/// "12 pts · took 5"; while passing, "Picking…" and "Ready".
String _line(HeartsController c, int p) {
  if (c.stage == HeartsStage.passing && c.game.passBy != 0) return c.ready.contains(p) ? 'Ready' : 'Picking…';
  final g = c.game, took = g.taken[p];
  // (The scores already hold a hand that's over.)
  final over = c.stage == HeartsStage.handOver || c.stage == HeartsStage.over;
  return '${g.scores[p]} pts${took == 0 || over ? '' : ' · took $took'}';
}

/// Your points, just above your hand.
class _YourTag extends StatelessWidget {
  const _YourTag({required this.c});

  final HeartsController c;

  @override
  Widget build(BuildContext context) {
    final took = c.lastTrick?.player == 0 && c.stage == HeartsStage.trickDone;
    final color = took
        ? (c.lastTrick!.points == 0 ? Toon.green : Toon.red)
        // Watching: the host's seat, lit on their turn.
        : c.watching && _lit(c, 0)
        ? Toon.yellow
        : Toon.card;
    return AnimatedContainer(
      duration: Motion.of(const Duration(milliseconds: 200)),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: Toon.box(color, radius: 10, shadow: 2),
      child: Text(
        '${c.watching ? c.personas[0].name : 'You'} · ${_line(c, 0)}',
        key: const Key('your tag'),
        style: Toon.text(12, weight: FontWeight.w700, color: Toon.on(color)),
      ),
    );
  }
}

/// What a tap on each card of your hand does, left to right (null: nothing
/// now): lifts it to pass (or puts it back), or plays it.
List<VoidCallback?> _taps(HeartsController c) {
  final playable = c.yourPlayable.toSet();
  return [
    for (final card in sortBySuit(c.game.hands[0]))
      if (c.yourPick)
        c.picked.length < 3 || c.picked.contains(card)
            ? () {
                Haptics.tick();
                c.toggle(card);
              }
            : null
      else if (playable.contains(card))
        () {
          Haptics.tap();
          c.play(card);
        }
      else
        null,
  ];
}

/// Enter while passing: picks the card the keyboard is on if it isn't up
/// yet, otherwise passes the three that are.
VoidCallback? _enter(HeartsController c) {
  final taps = _taps(c), i = c.focus.on(taps);
  if (i != null && !c.picked.contains(sortBySuit(c.game.hands[0])[i])) return taps[i];
  return c.canPass ? c.pass : null;
}

/// Your cards, sorted by suit ([suitOrder]) and rank. Cards you've picked
/// to pass, may play now or have just been passed are up.
class _Hand extends StatelessWidget {
  const _Hand({required this.c, required this.cardWidth});

  final HeartsController c;
  final double cardWidth;

  @override
  Widget build(BuildContext context) {
    final hand = sortBySuit(c.game.hands[0]);
    final playable = c.yourPlayable.toSet();
    final up = c.watching
        ? const <PlayingCard>{}
        : switch (c.stage) {
            HeartsStage.passing => {...c.picked, ...?c.sent},
            HeartsStage.swapping => {...c.game.received[0]},
            _ => playable,
          };
    final taps = _taps(c);
    final dealing = c.stage == HeartsStage.dealing;
    return LayoutBuilder(
      builder: (context, box) {
        final n = hand.length;
        // Many cards on a narrow phone (17 with three players): a bit
        // smaller, so each still shows its whole corner.
        final w = min(cardWidth, (box.maxWidth - 16) / (1 + 0.42 * (n - 1)));
        final room = box.maxWidth - 16 - w;
        final step = n <= 1 ? 0.0 : min(w * 0.62, room / (n - 1));
        final total = w + step * (n - 1);
        final left = (box.maxWidth - total) / 2;
        return SizedBox(
          height: cardWidth * 1.4 + 20,
          child: HandFan(
            children: [
              for (final (i, card) in hand.indexed)
                AnimatedPositioned(
                  // (Watching, they're all alike.)
                  key: ValueKey('h${card.isHidden ? 'x$i' : card.id}'),
                  duration: Motion.of(const Duration(milliseconds: 250)),
                  curve: Curves.easeOut,
                  left: left + i * step,
                  top: up.contains(card) ? 0 : 16,
                  child: DealIn(
                    key: ValueKey('hd${c.round}-${card.isHidden ? 'x$i' : card.id}'),
                    delay: dealing ? i * HeartsController.dealGap : 0,
                    from: const Offset(0, -160),
                    // Watching: the host's hand, face down.
                    child: c.watching
                        ? CardView(card: null, width: w, faceUp: false)
                        : GestureDetector(
                            key: ValueKey('card ${card.id}'),
                            onTap: taps[i],
                            child: CardView(
                              card: card,
                              width: w,
                              glow: up.contains(card) && c.sent == null,
                              dim: c.yourPlay && !up.contains(card) || (c.sent?.contains(card) ?? false),
                            ),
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

/// Under the table: Pass, or whose turn it is.
class _Controls extends StatelessWidget {
  const _Controls({required this.c});

  final HeartsController c;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    Widget body;
    if (c.yourPick) {
      final n = c.picked.length;
      body = WhyNot(
        reason: n == 3 ? null : Desktop.words('Tap three cards in your hand first'),
        child: ToonButton(
          key: const Key('pass'),
          color: Toon.green,
          tooltip: Desktop.keyTip(null, 'Enter; ← → and Space pick cards'),
          onPressed: c.canPass ? c.pass : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.swap_horiz_rounded),
              const SizedBox(width: 8),
              Flexible(
                child: FittedBox(
                  child: Text(
                    n == 3 ? 'Pass to ${c.personas[g.passTo(0)].name}' : 'Pick three cards ($n of 3)',
                    maxLines: 1,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    } else {
      final text = switch (c.stage) {
        HeartsStage.dealing => 'Dealing…',
        HeartsStage.passing => switch (c.stillPicking) {
          [final p] when g.passBy != 0 => 'Waiting for ${c.personas[p].name}…',
          [_, _, ...] when g.passBy != 0 => 'Waiting for the others…',
          _ => 'Passing…',
        },
        HeartsStage.swapping => c.watching ? 'Passing…' : 'Your new cards are up',
        HeartsStage.playing =>
          c.yourPlay ? Desktop.words('Tap a lifted card to play it') : "${c.name(g.turn)}'s turn",
        HeartsStage.trickDone || HeartsStage.handOver || HeartsStage.over => '',
      };
      body = SizedBox(
        height: 50,
        child: Center(
          child: KeyTip(
            '1–9 play a card; ${KeyTip.hand}',
            child: Text(text, style: Toon.text(16, color: Toon.muted)),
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

/// Between hands: what everyone took, lowest score first, and Next hand.
class _HandResult extends StatelessWidget {
  const _HandResult({required this.c});

  final HeartsController c;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final scored = g.handEvents.whereType<HandScored>().last;
    final moon = scored.moon;
    final queen = g.handEvents
        .whereType<TrickTaken>()
        .where((t) => t.cards.any((x) => x.$2 == Hearts.queen))
        .firstOrNull
        ?.player;
    final order = [for (var p = 0; p < g.players; p++) p]
      ..sort((a, b) => scored.scores[a].compareTo(scored.scores[b]));

    String took(int p) {
      if (moon != null) return p == moon ? 'Took all 26: shot the moon' : 'Took nothing';
      final hearts = scored.taken[p] - (p == queen ? 13 : 0);
      final parts = [if (p == queen) 'the Queen', if (hearts > 0) '$hearts heart${hearts == 1 ? '' : 's'}'];
      return parts.isEmpty ? 'Took nothing' : 'Took ${parts.join(' and ')}';
    }

    Widget row(int p) {
      final points = scored.points[p];
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: ToonBox(
          color: Toon.card,
          shadow: 2,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            children: [
              Face(c.personas[p], size: 32),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.name(p),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Toon.text(16, weight: FontWeight.w700),
                    ),
                    Text(took(p), style: Toon.text(13, weight: FontWeight.w500)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '+$points',
                style: Toon.text(15, weight: FontWeight.w700, color: points == 0 ? Toon.green : Toon.red),
              ),
              SizedBox(
                width: 44,
                child: Text(
                  '${scored.scores[p]}',
                  textAlign: TextAlign.right,
                  style: Toon.text(20, weight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ColoredBox(
      color: Toon.ink.withValues(alpha: 0.5),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Pop(
              child: ToonBox(
                color: Toon.paper,
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      moon != null ? '${c.name(moon)} shot the moon!' : 'Hand ${g.handNumber}',
                      textAlign: TextAlign.center,
                      style: Toon.text(24, weight: FontWeight.w700),
                    ),
                    Text(
                      'Playing to ${g.target}. Lowest wins.',
                      textAlign: TextAlign.center,
                      style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
                    ),
                    const SizedBox(height: 12),
                    for (final p in order) row(p),
                    // Watching, the next hand comes along by itself.
                    if (!c.watching)
                      ToonButton(
                        key: const Key('next hand'),
                        color: Toon.green,
                        onPressed: c.nextHand,
                        child: Text(c.nextIn == null ? 'Next hand' : 'Next hand · ${c.nextIn}'),
                      ),
                    if (c.nextIn != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        c.scoresNote,
                        textAlign: TextAlign.center,
                        style: Toon.text(13, weight: FontWeight.w600, color: Toon.muted),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
