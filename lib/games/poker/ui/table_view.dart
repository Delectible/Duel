import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/cards/card_view.dart';
import 'package:duel_engine/cards.dart';
import '../../../core/table/felts.dart';
import '../../../core/table/table_bits.dart';
import '../../../core/theme/toon.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import '../../../core/account/account.dart';
import '../../../core/avatars/faces.dart';
import 'hand_chart.dart';
import 'shuffle_deck.dart';
import 'chips.dart';
import 'poker_controller.dart';
import 'table_stats.dart';
import '../../../core/web/desktop.dart';
import '../../../core/theme/slow_ticker.dart';

/// Where each seat sits, as fractions of the table area, clockwise from you
/// at the bottom (action passes to your left, up the left side).
const _spots = <int, List<Offset>>{
  2: [Offset(0.5, 0.85), Offset(0.5, 0.13)],
  3: [Offset(0.5, 0.85), Offset(0.18, 0.2), Offset(0.82, 0.2)],
  4: [Offset(0.5, 0.85), Offset(0.14, 0.29), Offset(0.5, 0.13), Offset(0.86, 0.29)],
  5: [Offset(0.5, 0.85), Offset(0.14, 0.65), Offset(0.22, 0.17), Offset(0.78, 0.17), Offset(0.86, 0.65)],
  6: [
    Offset(0.5, 0.85), Offset(0.14, 0.65), Offset(0.14, 0.29), //
    Offset(0.5, 0.13), Offset(0.86, 0.29), Offset(0.86, 0.65),
  ],
};

const _center = Offset(0.5, 0.47);
const _potSpot = Offset(0.5, 0.34);

/// The table: felt, seats, board, bets and pot.
class TableView extends StatelessWidget {
  const TableView({super.key, required this.c, this.felt = Felt.green});

  final PokerController c;

  /// The table's colour (cash tables: by stake).
  final Felt felt;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final size = Size(box.maxWidth, box.maxHeight);
        final seats = c.personas.length;
        final spots = _spots[seats]!;
        Offset px(Offset f) => Offset(f.dx * size.width, f.dy * size.height);
        // Five-card draw: your five cards in a row, you under them.
        final five = c.isDraw && !c.spectating
            ? _FiveCards.fit(size, seats, wide: GameLayout.wide(context))
            : null;
        // A seat's middle (your five cards kept on the screen).
        Offset seatAt(int s) {
          final at = px(spots[s]);
          return s == 0 && five != null ? Offset(at.dx, min(at.dy, size.height - 2 - five.height / 2)) : at;
        }

        // On a phone on its side the table is short: smaller board cards a
        // little higher up, and bots show their cards beside them.
        final wide = GameLayout.wide(context);
        final center = wide ? const Offset(0.5, 0.43) : _center;
        // In front of each player: further in for side seats, whose name
        // plates stick out towards the middle.
        Offset betSpot(int seat) {
          final side = (spots[seat].dx - 0.5).abs() > 0.2;
          return Offset.lerp(spots[seat], center, seat == 0 ? 0.36 : (side ? 0.52 : 0.42))!;
        }

        // Where a seat's bet sits, in pixels. On its side the table is short:
        // yours goes just above your cards (straight in, it would sit on
        // them) and the top middle seat's beside it (in front, on its name).
        Offset betFirst(int seat) {
          final spot = spots[seat];
          if (seat == 0 && five != null) return seatAt(0) - Offset(wide ? 24 : 0, five.height / 2 + 18);
          if (wide && seat == 0) return px(spot) + const Offset(-24, -86);
          if (wide && spot.dy < 0.2 && (spot.dx - 0.5).abs() < 0.1) return px(spot) + const Offset(-84, 22);
          return px(betSpot(seat));
        }

        final h = c.hand;
        // A full table leaves a little room beside the board for the low
        // side seats' cards.
        final boardCard = min(
          size.width * (seats >= 5 && !wide ? 0.105 : 0.12),
          wide ? size.height * 0.13 : 56.0,
        ).clamp(36.0, 56.0);
        final potAt = wide ? px(center) - Offset(0, boardCard * 0.7 + 16) : px(_potSpot);
        // Who won: just under the board (five-card draw: where the deck was),
        // narrow enough to clear the side seats.
        final noteAt = px(center).dy + (c.isDraw ? -boardCard * 0.6 : boardCard * 0.7 + 12);
        final bets = _betSpots(
          size: size,
          spots: [for (var s = 0; s < seats; s++) seatAt(s)],
          first: [for (var s = 0; s < seats; s++) betFirst(s)],
          board: _boardRect(px(center), boardCard, draw: c.isDraw),
          potAt: potAt,
          five: five,
        );
        Offset betAt(int seat) => bets[seat];
        // Everybody folded to one player: nothing's put together in the
        // middle only to come back. What's out there goes straight to them.
        final over =
            h?.result != null && h!.result!.shown.isEmpty && h.players.where((p) => !p.folded).length == 1;
        final walkover = over ? c.game.handSeats[h.players.indexWhere((p) => !p.folded)] : null;
        final children = <Widget>[
          Positioned.fill(
            child: RepaintBoundary(child: CustomPaint(painter: _FeltPainter(felt))),
          ),
        ];

        // Your deal: the deck to shuffle.
        if (c.phase == TablePhase.shuffle) {
          children.add(
            _At(
              key: const ValueKey('shuffle deck'),
              px(wide ? const Offset(0.5, 0.56) : center),
              child: ShuffleDeck(shuffles: c.shuffles, onShuffle: c.shuffleDeck, cardWidth: boardCard),
            ),
          );
        }

        // Board and pot.
        if (h != null) {
          final winning = c.phase == TablePhase.payout ? c.winningCards() : const <PlayingCard>{};
          children.add(
            _At(
              key: const ValueKey('board'),
              px(center),
              // Five-card draw shares nothing: the deck you swap with.
              child: c.isDraw
                  ? AnimatedOpacity(
                      opacity: c.phase == TablePhase.payout ? 0 : 1,
                      duration: Motion.of(Motion.normal),
                      child: _DrawDeck(width: boardCard),
                    )
                  : _Board(cards: h.board, hand: c.handNumber, winning: winning, width: boardCard),
            ),
          );
          // The bets melt into it chip by chip as they're collected.
          final collecting = c.phase == TablePhase.collecting;
          final bets = [
            if (collecting)
              for (var s = 0; s < seats; s++)
                if (c.handPlayer(s)?.bet case final b? when b > 0) (at: betAt(s), amount: b),
          ];
          final pot = h.collectedPot + bets.fold<int>(0, (sum, b) => sum + b.amount);
          if (pot > 0 && c.phase != TablePhase.payout && walkover == null) {
            children.add(
              ChipMeld(
                key: ValueKey('pot ${c.handNumber}'),
                at: potAt,
                amount: pot,
                label: 'Pot ',
                stacks: 3,
                perStack: 5,
                from: bets,
              ),
            );
          }
        }

        // The deal: from the dealer, one card at a time round the table
        // (starting on the dealer's left), twice.
        _Deal? dealFor(int s) {
          final i = c.handIndex(s);
          if (h == null || i == null) return null;
          final n = h.players.length;
          final dealer = px(Offset.lerp(spots[c.game.handSeats[h.button]], center, 0.35)!);
          final order = (i - h.button - 1) % n;
          // Where this seat's (first) card lands, from the seat's centre.
          final card = s == 0 && five != null
              ? five.cardAt(0)
              : s == 0 && !c.spectating
              ? const Offset(-2, -19)
              : const Offset(30, -17);
          return _Deal(
            from: dealer - (seatAt(s) + card),
            delays: [for (var k = 0; k < c.variant.cards; k++) (k * n + order) * c.dealGap],
            hand: c.handNumber,
          );
        }

        // On its side the table is short: seats along the top and up the
        // sides show turned-up cards beside them (towards the middle), on
        // screen and clear of the board.
        _CardsAt cardsAt(int s) => s == 0
            // Watching: the bottom seat's cards turn up beside it.
            ? _CardsAt.right
            : wide && spots[s].dy < 0.5
            ? (spots[s].dx > 0.5 ? _CardsAt.left : _CardsAt.right)
            : spots[s].dy > 0.5 && !wide
            // Low down the sides: above, out towards the edge (below would
            // run into your hand).
            ? (spots[s].dx > 0.5 ? _CardsAt.lowLeft : _CardsAt.lowRight)
            : (_cardsAbove(spots[s]) ? _CardsAt.above : _CardsAt.below);

        // Seats.
        // (Five-card draw: yours last, so a card you lift is on top.)
        for (final s in [if (five == null) 0, for (var s = 1; s < seats; s++) s, if (five != null) 0]) {
          children.add(
            _At(
              // Keyed: things before the seats (the pot, banners) come and
              // go, and the seats must keep their animations' state.
              key: ValueKey('seat $s'),
              seatAt(s),
              child: s == 0 && five != null
                  ? _YourFive(c: c, fit: five, deal: dealFor(0), deck: px(center) - seatAt(0))
                  : s == 0 && !c.spectating
                  ? _YourSeat(c: c, deal: dealFor(0))
                  : _BotSeat(
                      c: c,
                      seat: s,
                      deal: dealFor(s),
                      // Folded cards slide off to the middle.
                      muck: px(center) - (seatAt(s) + const Offset(30, -17)),
                      cards: cardsAt(s),
                      // Too near the top (a phone on its side) for the
                      // action badge over the face: beside it. (The seat's
                      // box is 118 high, centred on its spot.)
                      badgeBeside: seatAt(s).dy - 59 - 6 < 0,
                    ),
            ),
          );
        }

        // Five-card draw: cards going back to the deck and new ones coming.
        if (h != null && c.isDraw && (h.drawing || (h.street == Street.river && h.pot == h.collectedPot))) {
          for (var s = 0; s < seats; s++) {
            final n = c.handPlayer(s)?.swapped ?? 0;
            if (n == 0 || (c.handPlayer(s)?.folded ?? true)) continue;
            final you = s == 0 && five != null;
            children.add(
              Positioned(
                key: ValueKey('swap${c.handNumber}-$s'),
                left: px(center).dx,
                top: px(center).dy,
                child: IgnorePointer(
                  child: _SwapFlight(
                    from: [
                      if (you)
                        for (final (at, k) in c.yourOrder.indexed)
                          if (c.handPlayer(0)!.swapMask & (1 << k) != 0)
                            seatAt(0) + five.cardAt(at) - px(center),
                      if (!you)
                        for (var k = 0; k < n; k++)
                          seatAt(s) + Offset(30 + (k - (n - 1) / 2) * 6, -17) - px(center),
                    ],
                    width: you ? five.card : 22,
                    // (Yours land in your hand, face up: _YourFive.)
                    back: !you,
                  ),
                ),
              ),
            );
          }
        }

        // Table talk, on its own layer (never faded with a folded seat).
        // Each bubble takes the first spot round its seat that's clear of
        // the seats, cards, board, pot, bets and the other bubbles: above
        // the seat down the sides, beside it (towards the middle) along the
        // top, else below or the other side.
        if (c.talk.isNotEmpty) {
          final busy = _busyRects(
            c: c,
            size: size,
            wide: wide,
            spots: [for (var s = 0; s < seats; s++) seatAt(s)],
            five: five,
            cardsAt: cardsAt,
            board: _boardRect(px(center), boardCard, draw: c.isDraw),
            potAt: potAt,
            betAt: betAt,
            under: noteAt,
          );
          // Notices over the felt: your deal's deck and its prompts, Blinds
          // up!, a big win.
          final mid = size.width / 2;
          // The board and the notices: what the Final Table may talk over.
          final middle = [busy.hard.first];
          if (c.phase == TablePhase.shuffle) {
            middle.add(
              Rect.fromCenter(
                center: px(wide ? const Offset(0.5, 0.56) : center),
                width: 250,
                height: boardCard * 1.4 + 110,
              ),
            );
            busy.hard.add(middle.last);
          }
          if (c.banner != null && c.phase == TablePhase.dealing) {
            middle.add(Rect.fromLTWH(mid - 120, size.height * 0.22, 240, 44));
            busy.hard.add(middle.last);
          }
          if (c.phase == TablePhase.payout && c.bigWin != null) {
            middle.add(Rect.fromLTWH(mid - 140, px(center).dy - boardCard * 0.7 - 70, 280, 70));
            busy.hard.add(middle.last);
          }
          // A bubble stays where it first went (while that's still clear):
          // it doesn't hop about as bets come and go.
          final placed = _placed[c] ??= {};
          placed.removeWhere((id, _) => !c.talk.values.any((t) => t.id == id));
          for (final s in c.talk.keys.toList()..sort()) {
            final said = c.talk[s]!;
            final was = placed[said.id];
            final at = was != null && was.size == size && !busy.hard.any((b) => b.overlaps(was.at))
                ? was.at
                : _talkSpot(
                    said.text,
                    context,
                    seatAt(s),
                    spots[s],
                    size,
                    busy,
                    always: c.finale,
                    middle: middle,
                  );
            if (at == null) continue;
            placed[said.id] = (size: size, at: at);
            final bubble = BubbleAt(
              at,
              bubble: IgnorePointer(child: SpeechBubble(said.text, key: ValueKey('talk${said.id}'))),
            );
            busy.hard.add(at);
            children.add(bubble);
          }
        }

        if (h != null) {
          // Bets in front of the players; collected into the pot.
          for (var s = 0; s < seats; s++) {
            final p = c.handPlayer(s);
            // (Being collected: on their way into the pot, above.)
            if (p == null || p.bet == 0 || c.phase == TablePhase.payout || c.phase == TablePhase.collecting) {
              continue;
            }
            final at = betAt(s);
            // Pushed out from the player's seat, onto what's there, each
            // time they put more in.
            children.add(
              ChipMeld(
                key: ValueKey('bet${c.handNumber}-${h.street}-$s'),
                at: at,
                amount: p.bet,
                pushedFrom: Offset.lerp(seatAt(s), at, 0.15),
                ms: 420,
              ),
            );
          }
          // Pots flying to their winners.
          final r = h.result;
          if (walkover != null && (c.phase == TablePhase.collecting || c.phase == TablePhase.payout)) {
            final from = [
              if (h.collectedPot > 0) (at: potAt, amount: h.collectedPot),
              for (var s = 0; s < seats; s++)
                if (c.handPlayer(s)?.bet case final b? when b > 0) (at: betAt(s), amount: b),
            ];
            if (from.isNotEmpty) {
              children.add(
                // One go of it, over the sweep and the payout: in front of
                // the winner, then on into their stack.
                ChipMeld(
                  key: ValueKey('walk ${c.handNumber}'),
                  from: from,
                  fromLabel: h.collectedPot > 0 ? 'Pot ' : '',
                  fromStacks: h.collectedPot > 0 ? 3 : 1,
                  fromPerStack: h.collectedPot > 0 ? 5 : 6,
                  at: betAt(walkover),
                  amount: from.fold(0, (sum, b) => sum + b.amount),
                  stacks: 3,
                  perStack: 5,
                  leaveTo: seatAt(walkover) + Offset(0, walkover == 0 && !c.spectating ? 30 : 34),
                  ms: 1300,
                ),
              );
            }
          }
          if (r != null && c.phase == TablePhase.payout) {
            for (final (k, pot) in walkover != null ? const <(int, PotResult)>[] : r.pots.indexed) {
              final share = pot.amount ~/ pot.winners.length;
              for (final w in pot.winners) {
                final seat = c.game.handSeats[w];
                children.add(
                  ChipMeld(
                    key: ValueKey('pay${c.handNumber}-$k-$w'),
                    from: [(at: potAt, amount: share)],
                    fromLabel: 'Pot ',
                    fromStacks: 3,
                    fromPerStack: 5,
                    // In front of the winner (where their bets go, clear of
                    // their face and name), then on into their stack.
                    at: betAt(seat),
                    amount: share,
                    stacks: 3,
                    perStack: 5,
                    leaveTo: seatAt(seat) + Offset(0, seat == 0 && !c.spectating ? 30 : 34),
                    ms: 1300,
                  ),
                );
              }
            }
            final lines = c.resultLines();
            if (lines.isNotEmpty) {
              children.add(
                Positioned(
                  left: 0,
                  right: 0,
                  top: noteAt,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: size.width * 0.5),
                      child: _ResultNote(lines: lines),
                    ),
                  ),
                ),
              );
            }
          }
        }

        // All in: a banner under the board while it runs out.
        // (Watching with every hand face up, the chances show all along:
        // the banner's only for a real all in.)
        if (c.odds.isNotEmpty &&
            c.phase != TablePhase.payout &&
            (!c.spectating || (h?.isAllInRunout ?? false) || (h?.ranOut ?? false))) {
          children.add(
            Positioned(
              key: const ValueKey('all in'),
              left: 0,
              right: 0,
              // Under the board, where the result goes later.
              top: px(center).dy + boardCard * 0.7 + 14,
              child: const Center(child: _AllInBanner()),
            ),
          );
        }

        // A big pot: the splash and a shower of chips.
        if (c.phase == TablePhase.payout && c.bigWin != null) {
          children.add(
            Positioned.fill(
              child: IgnorePointer(
                child: ClipRect(child: _ChipShower(key: ValueKey('shower${c.handNumber}'))),
              ),
            ),
          );
          children.add(
            Positioned(
              left: 0,
              right: 0,
              top: px(center).dy - boardCard * 0.7 - 70,
              child: Center(
                child: _BigWin(
                  key: ValueKey('big${c.handNumber}'),
                  title: c.bigWin!,
                  who: c.bigWinSeat == 0 ? null : c.personas[c.bigWinSeat!].name,
                ),
              ),
            ),
          );
        }

        // "Blinds up!" notice.
        children.add(
          Positioned(
            left: 0,
            right: 0,
            top: size.height * 0.22,
            child: Center(
              child: AnimatedSwitcher(
                duration: Motion.of(const Duration(milliseconds: 300)),
                // Once, as the hand is dealt (not again on the flop: the same
                // notice twice at once would clash).
                child:
                    c.banner == null || c.phase != TablePhase.dealing || (c.hand?.board.isNotEmpty ?? false)
                    ? const SizedBox.shrink()
                    : ToonBox(
                        key: ValueKey(c.banner),
                        color: Toon.yellow,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        child: Text(c.banner!, style: Toon.text(17, weight: FontWeight.w700)),
                      ),
              ),
            ),
          ),
        );

        // You showed: your cards land face up on the felt, between you and
        // the board.
        final mine = c.handPlayer(0);
        if (c.showedCards && mine != null && mine.hole.isNotEmpty && c.phase == TablePhase.payout) {
          final land = px(Offset.lerp(spots[0], center, wide ? 0.42 : 0.36)!);
          children.add(
            _At(
              key: ValueKey('thrown ${c.handNumber}'),
              land,
              child: _Thrown(
                cards: c.isDraw ? [for (final k in c.yourOrder) mine.hole[k]] : mine.hole,
                from: seatAt(0) + const Offset(40, -19) - land,
                width: boardCard * (mine.hole.length > 2 ? 0.95 : 1.15),
              ),
            ),
          );
        }

        return Stack(clipBehavior: Clip.none, children: children);
      },
    );
  }
}

/// Where a bot's speech bubble saying [text] goes, round its seat (centred
/// on [at]; [spot] as a fraction of the table): above it down the sides,
/// beside it (towards the middle) along the top, else below or the other
/// side ([bubbleSpot]).
/// [always]: placed even where nothing's clear (the least in the way):
/// the Final Table's lines are the point of it, never dropped.
Rect? _talkSpot(
  String text,
  BuildContext context,
  Offset at,
  Offset spot,
  Size size,
  _Busy busy, {
  bool always = false,
  List<Rect> middle = const [],
}) {
  final inwards = spot.dx <= 0.5 ? BubbleSide.right : BubbleSide.left;
  final outwards = spot.dx <= 0.5 ? BubbleSide.left : BubbleSide.right;
  return bubbleSpot(
    text: text,
    context: context,
    // Action badge above, face, name plate below.
    seat: Rect.fromLTRB(at.dx - 56, at.dy - 68, at.dx + 56, at.dy + 54),
    // Beside the face, clear of the name plate.
    level: at.dy - 18,
    area: size,
    sides: spot.dy <= 0.2
        ? [inwards, outwards, BubbleSide.below, BubbleSide.above]
        : [BubbleSide.above, inwards, BubbleSide.below, outwards],
    // The Final Table: over the board or a notice sooner than over a face.
    hard: always ? busy.hard.where((r) => !middle.contains(r)).toList() : busy.hard,
    soft: always ? [...busy.soft, ...middle, ...middle] : busy.soft,
    always: always,
  );
}

typedef _Busy = ({List<Rect> hard, List<Rect> soft});

/// Where each table's bubbles went (by the line's id).
final _placed = Expando<Map<int, ({Size size, Rect at})>>();

/// What table talk must stay clear of: every seat (face, name, action
/// badge, cards in hand or turned up), yours, the board and the note under
/// it ([hard]); best clear of the pot and the bets too ([soft]).
_Busy _busyRects({
  required PokerController c,
  required Size size,
  required bool wide,
  required List<Offset> spots,
  required _FiveCards? five,
  required _CardsAt Function(int) cardsAt,
  required Rect board,
  required Offset potAt,
  required Offset Function(int) betAt,
  required double under,
}) {
  final payout = c.phase == TablePhase.payout;
  final busy = <Rect>[board];
  final soft = <Rect>[];
  // Yours: avatar, cards and the hand's name (which sticks out on the
  // right), the action badge above (on its side) or to the left.
  // (Shuffling: no cards yet, only the face and name.)
  if (c.phase == TablePhase.shuffle) {
    busy.add(Rect.fromCenter(center: spots[0], width: 120, height: 136));
  } else if (five != null) {
    final you = Rect.fromCenter(center: spots[0], width: five.width, height: five.height);
    busy.add(Rect.fromLTRB(you.left, you.top - 14, you.right, you.bottom));
  } else {
    final you = Rect.fromCenter(center: spots[0], width: 236, height: 136);
    busy.add(Rect.fromLTRB(you.left, you.top - 20, you.right + 30, you.bottom));
  }
  if (!wide && five == null && c.handPlayer(0)?.lastAction != null) {
    final you = Rect.fromCenter(center: spots[0], width: 236, height: 136);
    busy.add(Rect.fromLTWH(you.left - 76, you.top + 34, 72, 24));
  }
  for (var s = 1; s < spots.length; s++) {
    final at = spots[s];
    busy.add(Rect.fromLTRB(at.dx - 56, at.dy - 68, at.dx + 56, at.dy + 54));
    if (c.revealed.contains(s)) {
      final where = cardsAt(s);
      final low = where == _CardsAt.lowLeft || where == _CardsAt.lowRight;
      final w = low ? 28.0 : 34.0;
      if (c.isDraw) {
        final at0 = _fiveUp(where);
        busy.add(Rect.fromLTWH(at.dx - 46 + at0.dx, at.dy - 59 + at0.dy, _fiveUpWidth, _fiveUpCard * 1.4));
        continue;
      }
      final dx = switch (where) {
        _CardsAt.left => -66.0,
        _CardsAt.right => 86.0,
        _CardsAt.lowLeft => 26.0,
        _CardsAt.lowRight => 8.0,
        _ => 10.0,
      };
      final dy = switch (where) {
        _CardsAt.above => -40.0,
        _CardsAt.below => 112.0,
        _CardsAt.lowLeft || _CardsAt.lowRight => -34.0,
        _ => 22.0,
      };
      // The chance badge hangs under them.
      busy.add(Rect.fromLTWH(at.dx - 46 + dx, at.dy - 59 + dy, w * 2.05, w * 1.4 + 18));
    }
  }
  final h = c.hand;
  if (h != null && !payout) {
    if (h.collectedPot > 0) soft.add(Rect.fromCenter(center: potAt, width: 130, height: 44));
    for (var s = 0; s < spots.length; s++) {
      if ((c.handPlayer(s)?.bet ?? 0) == 0) continue;
      soft.add(Rect.fromCenter(center: betAt(s), width: 100, height: 40));
    }
  }
  if (c.odds.isNotEmpty || (payout && c.resultLines().isNotEmpty)) {
    busy.add(Rect.fromLTWH(size.width * 0.25, under, size.width * 0.5, 60));
  }
  return (hard: busy, soft: soft);
}

/// The five board cards, with the gaps between them.
/// ([draw]: just the deck.)
Rect _boardRect(Offset center, double card, {bool draw = false}) =>
    Rect.fromCenter(center: center, width: draw ? card + 8 : card * 5 + 24, height: card * 1.4);

/// Five-card draw: how big your five cards are, side by side with you under
/// them, in the room there is.
class _FiveCards {
  const _FiveCards(this.card);

  /// Between the seats down the sides (five and six at the table) and over
  /// the bottom edge.
  factory _FiveCards.fit(Size size, int seats, {required bool wide}) {
    final crowded = seats >= 5;
    final across = wide && crowded ? size.width * 0.72 - 104 : size.width - 12;
    // Upright, the lowest seats' name plates are above them.
    final up = crowded && !wide ? size.height * 0.2 + 10 : (wide ? size.height * 0.4 : 146.0);
    return _FiveCards(min((across - 4 * gap) / 5, (up - under) / 1.4).clamp(36.0, 64.0));
  }

  final double card;
  static const gap = 6.0, under = 50.0;

  double get width => card * 5 + gap * 4;
  double get height => card * 1.4 + under;

  /// Card [k]'s middle, from the seat's.
  Offset cardAt(int k) => Offset((k - 2) * (card + gap), card * 0.7 - height / 2);
}

/// Five cards, high to low.
List<PlayingCard> _highFirst(List<PlayingCard> cards) =>
    [...cards]..sort((a, b) => a.rank != b.rank ? b.rank - a.rank : a.suit.index - b.suit.index);

/// Face down in a seat's hand, one card's step to the next.
const _fiveDownStep = 4.0;

/// Five cards turned up by a seat: how big, how far apart, and where (from
/// the corner of its 92 by 118 box).
const _fiveUpCard = 27.0, _fiveUpStep = 16.0, _fiveUpWidth = _fiveUpCard + 4 * _fiveUpStep;
Offset _fiveUp(_CardsAt at) => switch (at) {
  _CardsAt.above => const Offset(0, -28),
  _CardsAt.below => const Offset(0, 112),
  _CardsAt.left => const Offset(-88, 26),
  _CardsAt.right => const Offset(86, 26),
  _CardsAt.lowLeft || _CardsAt.lowRight => const Offset(0, -28),
};

/// A bet lying at [at]: its chips and the amount.
@visibleForTesting
Rect betRect(Offset at) => Rect.fromCenter(center: at, width: 80, height: 36);

/// Where each seat's bet goes: its [first] spot, or, where that's on the
/// board (a short table), the nearest one that's off the cards. Clear of the
/// pot, the seats and the other bets too where there's room.
List<Offset> _betSpots({
  required Size size,
  required List<Offset> spots,
  required List<Offset> first,
  required Rect board,
  required Offset potAt,
  _FiveCards? five,
}) {
  final out = [...first];
  final cards = board.inflate(3);
  if (!first.any((at) => betRect(at).overlaps(cards))) return out;
  final pot = Rect.fromCenter(center: potAt, width: 96, height: 32);
  // Yours: your two cards. Theirs: face and name.
  Rect seat(int s) => s == 0
      ? Rect.fromCenter(center: spots[0], width: five?.width ?? 200, height: five?.height ?? 120)
      : Rect.fromCenter(center: spots[s] + const Offset(0, -4), width: 92, height: 108);
  for (var s = 0; s < first.length; s++) {
    if (!betRect(first[s]).overlaps(cards)) continue;
    double cost(Offset at) {
      final r = betRect(at);
      if (r.overlaps(cards) || r.left < 0 || r.top < 0 || r.right > size.width || r.bottom > size.height) {
        return double.infinity;
      }
      double on(Rect other) {
        final i = r.intersect(other);
        return i.width <= 0 || i.height <= 0 ? 0 : i.width * i.height;
      }

      var over = on(pot);
      for (var o = 0; o < spots.length; o++) {
        over += on(seat(o));
        if (o != s) over += on(betRect(out[o]));
      }
      return over + (at - first[s]).distance;
    }

    var best = double.infinity;
    for (var dy = -120.0; dy <= 120; dy += 6) {
      for (var dx = -60.0; dx <= 60; dx += 6) {
        final at = first[s] + Offset(dx, dy);
        final c = cost(at);
        if (c >= best) continue;
        best = c;
        out[s] = at;
      }
    }
  }
  return out;
}

/// Side seats in the upper half show turned-up cards above the avatar;
/// the rest below the name plate. Either way clear of the board.
bool _cardsAbove(Offset spot) => spot.dy > 0.2 && spot.dy < 0.5;

/// Where a bot's turned-up cards go: above / below it upright, beside it
/// (towards the middle) in landscape; low down the sides, above it and out
/// towards the edge (`lowLeft`: a seat on the right).
enum _CardsAt { above, below, left, right, lowLeft, lowRight }

/// Centres [child] on [at].
class _At extends StatelessWidget {
  const _At(this.at, {super.key, required this.child});

  final Offset at;
  final Widget child;

  @override
  Widget build(BuildContext context) => Positioned(
    left: at.dx,
    top: at.dy,
    child: FractionalTranslation(translation: const Offset(-0.5, -0.5), child: child),
  );
}

/// Your two cards thrown face up onto the table from [from] (relative to
/// where they land): a quick arc, a spin, a little bounce as they hit.
class _Thrown extends StatelessWidget {
  const _Thrown({required this.cards, required this.from, required this.width});

  final List<PlayingCard> cards;
  final Offset from;
  final double width;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    key: const Key('thrown cards'),
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 520),
    curve: Curves.easeOutCubic,
    builder: (context, t, _) {
      // Up and over, then down: a lob, landing a touch big and settling.
      final lift = sin(t * pi) * 34;
      final scale = 1.25 - 0.25 * Curves.easeOutBack.transform(t);
      return Transform.translate(
        offset: from * (1 - t) - Offset(0, lift),
        child: Transform.scale(
          scale: scale,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (cards.length == 2)
                for (var k = 0; k < 2; k++)
                  Transform.translate(
                    offset: Offset(k == 0 ? 6 : -6, 0),
                    child: Transform.rotate(
                      // A spin in the air, landing slightly fanned.
                      angle: (k == 0 ? -0.22 : 0.18) + (1 - t) * (k == 0 ? -2.4 : 2.0),
                      child: CardView(card: cards[k], width: width),
                    ),
                  )
              else
                for (var k = 0; k < cards.length; k++)
                  Align(
                    widthFactor: k == cards.length - 1 ? 1 : 0.62,
                    child: Transform.translate(
                      offset: Offset(0, (k - 2) * (k - 2) * 2.0),
                      child: Transform.rotate(
                        angle: (k - 2) * 0.09 + (1 - t) * (k - 2) * 1.1,
                        child: CardView(card: cards[k], width: width),
                      ),
                    ),
                  ),
            ],
          ),
        ),
      );
    },
  );
}

class _FeltPainter extends CustomPainter {
  _FeltPainter(this.colours);

  final Felt colours;

  @override
  void paint(Canvas canvas, Size size) {
    final felt = Rect.fromLTRB(size.width * 0.08, size.height * 0.07, size.width * 0.92, size.height * 0.86);
    final r = Radius.circular(felt.width / 2);
    final rail = RRect.fromRectAndRadius(felt.inflate(12), Radius.circular(felt.width / 2 + 12));
    final ink = Paint()
      ..color = Toon.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = Toon.outline;
    canvas.drawRRect(rail.shift(const Offset(0, 6)), Paint()..color = Toon.ink);
    canvas.drawRRect(rail, Paint()..color = colours.rail);
    if (colours.gold) {
      canvas.drawRRect(
        rail.deflate(4),
        Paint()
          ..color = colours.line.withValues(alpha: 0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
    canvas.drawRRect(rail, ink);
    final inner = RRect.fromRectAndRadius(felt, r);
    canvas.drawRRect(inner, Paint()..color = colours.felt);
    // A lighter centre, like a lamp over the table.
    canvas.drawRRect(inner.deflate(felt.width * 0.08), Paint()..color = colours.lit);
    canvas.drawRRect(inner, ink);
    // Betting line.
    canvas.drawRRect(
      inner.deflate(felt.width * 0.16),
      Paint()
        ..color = (colours == Felt.green ? Colors.white : colours.line).withValues(
          alpha: colours == Felt.green ? 0.18 : 0.4,
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_FeltPainter old) => old.colours != colours;
}

class _Board extends StatelessWidget {
  const _Board({required this.cards, required this.hand, required this.winning, required this.width});

  final List<PlayingCard> cards;
  final int hand;
  final Set<PlayingCard> winning;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width * 5 + 6 * 4,
      height: width * 1.4,
      child: Row(
        children: [
          for (var i = 0; i < 5; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            i < cards.length
                ? FlipIn(
                    key: ValueKey('board$hand-$i'),
                    delay: i < 3 ? i * 90 : 0,
                    child: CardView(
                      card: cards[i],
                      width: width,
                      glow: winning.contains(cards[i]),
                      dim: winning.isNotEmpty && !winning.contains(cards[i]),
                    ),
                  )
                : Container(
                    width: width,
                    height: width * 1.4,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(width * 0.14),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.25), width: 2),
                    ),
                  ),
          ],
        ],
      ),
    );
  }
}

/// How a seat's two cards are dealt: from where (relative to the first
/// card's spot) and when each goes out.
class _Deal {
  const _Deal({required this.from, required this.delays, required this.hand});

  final Offset from;
  final List<int> delays;
  final int hand;
}

class _ResultNote extends StatelessWidget {
  const _ResultNote({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0.6, end: 1),
    duration: const Duration(milliseconds: 350),
    curve: Curves.easeOutBack,
    builder: (context, s, child) => Transform.scale(scale: s, child: child),
    child: ToonBox(
      color: Toon.paper,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [for (final l in lines) Text(l, textAlign: TextAlign.center, style: Toon.text(14))],
      ),
    ),
  );
}

/// The speech bubble for a player's last action.
class _ActionBubble extends StatelessWidget {
  const _ActionBubble(this.action);

  final LastAction action;

  @override
  Widget build(BuildContext context) {
    final (text, color) = switch (action.label) {
      ActionLabel.smallBlind => ('SB', Toon.paper),
      ActionLabel.bigBlind => ('BB', Toon.paper),
      ActionLabel.fold => ('Fold', Toon.grey),
      ActionLabel.check => ('Check', Toon.blue),
      ActionLabel.call => ('Call', Toon.green),
      ActionLabel.bet => ('Bet', Toon.orange),
      ActionLabel.raise => ('Raise', Toon.orange),
      ActionLabel.allIn => ('All-in!', Toon.red),
      ActionLabel.swap =>
        action.amount == 0 ? ('Kept all', Toon.orange) : ('Swapped ${action.amount}', Toon.blue),
    };
    return AnimatedSwitcher(
      duration: Motion.of(const Duration(milliseconds: 200)),
      transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
      child: Container(
        key: ValueKey('$text${action.amount}'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: Toon.box(color, radius: 10, shadow: 2),
        child: Text(
          text,
          style: Toon.text(12, weight: FontWeight.w700, color: Toon.on(color)),
        ),
      ),
    );
  }
}

class _DealerButton extends StatelessWidget {
  const _DealerButton();

  @override
  Widget build(BuildContext context) => Container(
    width: 22,
    height: 22,
    decoration: Toon.box(Colors.white, radius: 11, shadow: 2),
    alignment: Alignment.center,
    child: Text(
      'D',
      style: Toon.text(12, weight: FontWeight.w700, color: Toon.inkLight),
    ),
  );
}

/// Avatar in a ring: yellow and pulsing while it's their turn.
class _Avatar extends StatelessWidget {
  const _Avatar({required this.persona, required this.size, required this.acting, required this.winner});

  final Persona persona;
  final double size;
  final bool acting;
  final bool winner;

  @override
  Widget build(BuildContext context) {
    final ring = acting ? Toon.yellow : (winner ? Toon.green : Toon.card);
    final avatar = AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: size,
      height: size,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: ring,
        shape: BoxShape.circle,
        border: Border.all(color: Toon.ink, width: Toon.outline),
        boxShadow: [BoxShadow(color: Toon.ink, offset: const Offset(0, 3))],
      ),
      child: Face(persona, size: size - 11),
    );
    return acting ? _Pulse(child: avatar) : avatar;
  }
}

/// On the chip leader: a little trophy badge on the avatar.
class _Crown extends StatelessWidget {
  const _Crown();

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('chip leader'),
    width: 24,
    height: 24,
    decoration: BoxDecoration(
      color: Toon.yellow,
      shape: BoxShape.circle,
      border: Border.all(color: Toon.ink, width: 2),
    ),
    child: const Icon(Icons.emoji_events_rounded, size: 15, color: Toon.inkLight),
  );
}

class _Pulse extends StatefulWidget {
  const _Pulse({required this.child});

  final Widget child;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SlowTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 700))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  // Looping: on its own layer, so only it redraws each frame.
  Widget build(BuildContext context) => RepaintBoundary(
    child: ScaleTransition(
      scale: Tween(begin: 1.0, end: 1.08).animate(CurvedAnimation(parent: _a, curve: Curves.easeInOut)),
      child: RepaintBoundary(child: widget.child),
    ),
  );
}

class _NamePlate extends StatelessWidget {
  const _NamePlate({
    required this.name,
    required this.stack,
    this.note,
    this.bounty = false,
    this.rival = false,
  });

  final String name;
  final int stack;
  final String? note;

  /// The bot with a price on its head (bot games).
  final bool bounty;

  /// Your rival (bot games).
  final bool rival;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: Toon.box(Toon.card, radius: 10, shadow: 2),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (rival)
              const Icon(
                Icons.local_fire_department_rounded,
                key: Key('rival'),
                size: 13,
                color: Toon.orange,
              ),
            if (bounty) const Icon(Icons.gps_fixed_rounded, key: Key('bounty'), size: 13, color: Toon.red),
            Flexible(
              child: Text(name, style: Toon.text(12), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        // Stacks count up (and down) as chips arrive and go.
        TweenAnimationBuilder<double>(
          tween: Tween(end: stack.toDouble()),
          duration: const Duration(milliseconds: 800),
          curve: Curves.easeOutCubic,
          builder: (context, v, _) => Text(
            note ?? chips(v.round()),
            style: Toon.text(13, weight: FontWeight.w700, color: note == null ? Toon.fg : Toon.muted),
          ),
        ),
      ],
    ),
  );
}

String _ordinal(int n) => switch (n % 100) {
  11 || 12 || 13 => '${n}th',
  _ => switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  },
};

class _BotSeat extends StatelessWidget {
  const _BotSeat({
    required this.c,
    required this.seat,
    required this.cards,
    required this.muck,
    this.deal,
    this.badgeBeside = false,
  });

  final PokerController c;
  final int seat;
  final _CardsAt cards;
  final _Deal? deal;

  /// The action badge (and thinking dots) beside the face, not over it:
  /// on the side away from its cards.
  final bool badgeBeside;

  /// From the seat's cards to the middle of the table.
  final Offset muck;

  @override
  Widget build(BuildContext context) {
    final table = c.game.players[seat];
    // Cash tables: nobody here (yet).
    if (table.empty) {
      return SizedBox(
        width: 92,
        height: 118,
        child: Center(
          child: Container(
            key: Key('open seat $seat'),
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Toon.ink.withValues(alpha: 0.25), width: 2.5),
            ),
            alignment: Alignment.center,
            child: Text(
              'Open',
              style: Toon.text(11, weight: FontWeight.w600, color: Toon.muted),
            ),
          ),
        ),
      );
    }
    final persona = c.personas[seat];
    final p = c.handPlayer(seat);
    final out = p == null && table.stack == 0;
    final folded = p?.folded ?? false;
    final r = c.hand?.result;
    final i = c.handIndex(seat);
    final winner = c.phase == TablePhase.payout && r != null && i != null && (r.winnings[i] ?? 0) > 0;
    final showCards = p != null && !folded && p.hole.isNotEmpty;
    final five = c.isDraw;
    final faceUp = c.revealed.contains(seat);
    final winning = c.phase == TablePhase.payout ? c.winningCards() : const <PlayingCard>{};
    // Beside the face: left of it, unless its cards are turned up there.
    final besideRight = faceUp && cards == _CardsAt.left;

    return SizedBox(
      width: 92,
      height: 118,
      child: Opacity(
        opacity: out ? 0.4 : (folded ? 0.55 : 1),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            // Tap for your read on them.
            Positioned(
              top: 14,
              child: GestureDetector(
                key: Key('read $seat'),
                onTap: () => showReadCard(context, c, seat),
                // A right click reads them too (a mouse).
                onSecondaryTap: () => showReadCard(context, c, seat),
                child: _Avatar(persona: persona, size: 54, acting: c.actingSeat == seat, winner: winner),
              ).clickable.named(persona.name),
            ),
            if (!out && chipLeader(c) == seat) const Positioned(top: 50, right: 12, child: _Crown()),
            // Face down: tucked beside the avatar. Turned up: above or
            // below, clear of the board.
            if (showCards)
              Positioned(
                key: const ValueKey('cards'),
                top: faceUp && five
                    ? _fiveUp(cards).dy
                    : faceUp
                    ? switch (cards) {
                        _CardsAt.above => -40,
                        _CardsAt.below => 112,
                        _CardsAt.lowLeft || _CardsAt.lowRight => -34,
                        _ => 22,
                      }
                    : 26,
                left: faceUp && five
                    ? _fiveUp(cards).dx
                    : faceUp
                    ? switch (cards) {
                        _CardsAt.left => -66,
                        _CardsAt.right => 86,
                        // Out towards the edge, clear of the board.
                        _CardsAt.lowLeft => 26,
                        _CardsAt.lowRight => 8,
                        _ => 10,
                      }
                    : 60,
                child: _HoleCards(
                  // Five turned up: high to low, pairs together.
                  cards: five && faceUp ? _highFirst(p.hole) : p.hole,
                  faceUp: faceUp,
                  width: five
                      ? (faceUp ? _fiveUpCard : 19)
                      : faceUp
                      ? (cards == _CardsAt.lowLeft || cards == _CardsAt.lowRight ? 28 : 34)
                      : 22,
                  winning: winning,
                  deal: deal,
                  seat: seat,
                  chance: c.fromMemory ? null : c.odds[seat],
                  // Cards turned up above the seat: the chance over them,
                  // clear of the seat's badges.
                  chanceAbove:
                      cards == _CardsAt.above || cards == _CardsAt.lowLeft || cards == _CardsAt.lowRight,
                ),
              ),
            // Just folded: the cards slide into the middle and vanish.
            if (folded && p!.hole.isNotEmpty)
              Positioned(
                key: const ValueKey('muck'),
                top: 26,
                left: 60,
                child: IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey('muck${c.handNumber}-$seat'),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 520),
                    curve: Curves.easeInCubic,
                    builder: (context, t, child) => Opacity(
                      opacity: (1 - t).clamp(0.0, 1.0),
                      child: Transform.translate(
                        offset: muck * t,
                        child: Transform.rotate(angle: t * 1.6, child: child),
                      ),
                    ),
                    child: _HoleCards(cards: p.hole, faceUp: false, width: 22, winning: const {}, seat: seat),
                  ),
                ),
              ),
            Positioned(
              top: 70,
              child: _NamePlate(
                name: persona.name,
                stack: p?.stack ?? table.stack,
                note: out ? (c.isCash ? 'Next hand' : 'Out · ${_ordinal(table.place ?? 0)}') : null,
                bounty: c.bountySeat == seat && !out,
                rival: (c.rival != null && seat == c.rivalSeat) || c.bossAt(seat) != null,
              ),
            ),
            if (c.actingSeat == seat)
              Positioned(
                top: badgeBeside ? 38 : -8,
                left: badgeBeside && besideRight ? 74 : null,
                right: badgeBeside && !besideRight ? 74 : null,
                child: const _ThinkingDots(),
              )
            else if (p?.lastAction != null && c.phase != TablePhase.payout)
              Positioned(
                top: badgeBeside ? 36 : -6,
                left: badgeBeside && besideRight ? 74 : null,
                right: badgeBeside && !besideRight ? 74 : null,
                child: _ActionBubble(p!.lastAction!),
              ),
            if (p != null && c.hand!.players[c.hand!.button] == p)
              const Positioned(top: 10, left: 2, child: _DealerButton()),
          ],
        ),
      ),
    );
  }
}

class _HoleCards extends StatelessWidget {
  const _HoleCards({
    required this.cards,
    required this.faceUp,
    required this.width,
    required this.winning,
    required this.seat,
    this.deal,
    this.chance,
    this.chanceAbove = false,
  });

  final bool chanceAbove;

  final List<PlayingCard> cards;
  final bool faceUp;
  final double width;
  final Set<PlayingCard> winning;
  final int seat;
  final _Deal? deal;

  /// All in: this hand's chance to win, shown on the cards.
  final double? chance;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: _five ? width + 4 * (faceUp ? _fiveUpStep : _fiveDownStep) : width * (faceUp ? 2.05 : 1.45),
    height: width * 1.4 + 4,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        for (var k = 0; k < cards.length; k++)
          Positioned(
            left: _step * k,
            top: faceUp ? 0 : (_five ? (k - 2).abs() * 1.0 : k * 3.0),
            child: _dealt(
              k,
              Transform.rotate(
                angle: faceUp ? 0 : (_five ? (k - 2) * 0.09 : (k == 0 ? -0.12 : 0.1)),
                child: CardView(
                  card: cards[k],
                  width: width,
                  faceUp: faceUp,
                  glow: winning.contains(cards[k]),
                  dim: winning.isNotEmpty && !winning.contains(cards[k]),
                ),
              ),
            ),
          ),
        if (faceUp && chance != null)
          chanceAbove
              ? Positioned(left: 0, right: 0, top: -16, child: Center(child: _ChanceBadge(chance!)))
              : Positioned(left: 0, right: 0, bottom: -14, child: Center(child: _ChanceBadge(chance!))),
      ],
    ),
  );
}

/// A hand's chance to win while all in: green when ahead, red when behind.
class _ChanceBadge extends StatelessWidget {
  const _ChanceBadge(this.chance);

  final double chance;

  @override
  Widget build(BuildContext context) {
    final pct = (chance * 100).round();
    final color = chance >= 0.5 ? Toon.green : (chance >= 0.25 ? Toon.yellow : Toon.red);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: chance),
      duration: const Duration(milliseconds: 500),
      builder: (context, v, _) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
        decoration: Toon.box(color, radius: 9, shadow: 2),
        child: Text(
          '${(v * 100).round().clamp(0, 100)}%',
          key: ValueKey('chance $pct'),
          style: Toon.text(13, weight: FontWeight.w800, color: Toon.on(color)),
        ),
      ),
    );
  }
}

extension on _HoleCards {
  bool get _five => cards.length == 5;
  double get _step => _five ? (faceUp ? _fiveUpStep : _fiveDownStep) : width * (faceUp ? 1.05 : 0.45);

  Widget _dealt(int k, Widget card) {
    final d = deal;
    if (d == null) return card;
    return DealCard(
      key: ValueKey('deal${d.hand}-$seat-$k'),
      from: d.from - Offset(k * _step, 0),
      delay: d.delays[k],
      width: width,
      child: card,
    );
  }
}

/// You, at the bottom: avatar, stack, and your two cards big.
class _YourSeat extends StatelessWidget {
  const _YourSeat({required this.c, this.deal});

  final PokerController c;
  final _Deal? deal;

  @override
  Widget build(BuildContext context) {
    final p = c.handPlayer(0);
    final table = c.game.players[0];
    final folded = p?.folded ?? false;
    final r = c.hand?.result;
    final winner = c.phase == TablePhase.payout && r != null && (r.winnings[c.handIndex(0) ?? -1] ?? 0) > 0;
    final winning = c.phase == TablePhase.payout ? c.winningCards() : const <PlayingCard>{};
    final helped = !c.fromMemory && (AccountScope.maybeRead(context)?.pokerOdds ?? true);
    final name = _handName(context, c);

    return SizedBox(
      width: 236,
      height: 136,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            top: 16,
            child: Column(
              children: [
                GestureDetector(
                  key: const Key('read 0'),
                  // Shared tables: your face is how you talk to the table.
                  onTap: () => c.canChat ? showChatSheet(context, c) : showReadCard(context, c, 0),
                  onSecondaryTap: () => showReadCard(context, c, 0),
                  child: _Avatar(persona: c.personas[0], size: 54, acting: c.yourTurn, winner: winner),
                ).clickable.named(c.personas[0].name),
                const SizedBox(height: 4),
                _NamePlate(
                  name: c.personas[0].name,
                  stack: p?.stack ?? table.stack,
                  note: c.isCash && p == null && table.stack == 0 ? 'Next hand' : null,
                ),
              ],
            ),
          ),
          if (chipLeader(c) == 0) const Positioned(left: 38, top: 52, child: _Crown()),
          if (c.phase == TablePhase.shuffle || (p != null && c.hand!.players[c.hand!.button] == p))
            const Positioned(left: 50, top: 12, child: _DealerButton()),
          if (p?.lastAction != null && c.phase != TablePhase.payout)
            // Upright, beside your avatar: above it would run into the seat
            // on your left.
            GameLayout.wide(context)
                ? Positioned(left: 4, top: -8, child: _ActionBubble(p!.lastAction!))
                : Positioned(right: 240, top: 34, child: _ActionBubble(p!.lastAction!)),
          if (p != null && p.hole.length == 2)
            Positioned(
              // Keyed so the deal plays once, whatever comes and goes beside.
              key: const ValueKey('your cards'),
              left: 84,
              top: 4,
              child: Opacity(
                // Thrown on the table: they've left your hand.
                opacity: c.showedCards && c.phase == TablePhase.payout ? 0 : (folded ? 0.45 : 1),
                child: Row(
                  children: [
                    for (var k = 0; k < 2; k++)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Transform.rotate(
                          angle: k == 0 ? -0.05 : 0.05,
                          child: () {
                            final card = CardView(
                              card: p.hole[k],
                              width: 64,
                              glow: winning.contains(p.hole[k]),
                              dim: winning.isNotEmpty && !winning.contains(p.hole[k]),
                            );
                            final d = deal;
                            if (d == null) return card;
                            return DealCard(
                              key: ValueKey('deal${d.hand}-0-$k'),
                              from: d.from - Offset(k * 70.0, 0),
                              delay: d.delays[k],
                              width: 64,
                              flip: true,
                              child: card,
                            );
                          }(),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          // All in: your chance to win, over your cards.
          if (c.odds[0] case final chance? when !folded && helped)
            Positioned(left: 84, width: 134, top: -16, child: Center(child: _ChanceBadge(chance))),
          // Your hand's name: tap for the cheat sheet, your hand outlined.
          if (name != null) Positioned(left: 66, right: -30, top: 94, child: Center(child: name)),
        ],
      ),
    );
  }
}

/// Five-card draw, you at the bottom: your five cards in a row, big; you,
/// your chips and your hand's name under them. Your turn to swap: tap the
/// ones to change, and they lift.
class _YourFive extends StatelessWidget {
  const _YourFive({required this.c, required this.fit, required this.deck, this.deal});

  final PokerController c;
  final _FiveCards fit;
  final _Deal? deal;

  /// The deck, from the seat's middle.
  final Offset deck;

  @override
  Widget build(BuildContext context) {
    final p = c.handPlayer(0);
    final table = c.game.players[0];
    final folded = p?.folded ?? false;
    final r = c.hand?.result;
    final payout = c.phase == TablePhase.payout;
    final winner = payout && r != null && (r.winnings[c.handIndex(0) ?? -1] ?? 0) > 0;
    final winning = payout ? c.winningCards() : const <PlayingCard>{};
    final swapping = c.yourSwap;

    final order = c.yourOrder;

    // The card lying [k]th from the left.
    Widget card(int k) {
      final place = order[k];
      final it = p!.hole[place];
      final picked = swapping && c.swapPicks.contains(place);
      final fresh = p.swapMask & (1 << place) != 0;
      final view = CardView(
        card: it.isHidden ? null : it,
        faceUp: !it.isHidden,
        width: fit.card,
        glow: picked || winning.contains(it),
        dim: winning.isNotEmpty && !winning.contains(it),
      );
      final d = deal;
      final Widget dealt = d == null
          ? view
          : DealCard(
              key: ValueKey(fresh ? 'drawn${d.hand}-$k' : 'deal${d.hand}-0-$k'),
              from: fresh ? deck - fit.cardAt(k) : d.from - Offset(k * (fit.card + _FiveCards.gap), 0),
              delay: fresh ? 280 + k * 90 : d.delays[k],
              width: fit.card,
              flip: true,
              child: view,
            );
      return Positioned(
        key: ValueKey('yours $k'),
        left: k * (fit.card + _FiveCards.gap),
        top: 0,
        child: GestureDetector(
          key: Key('swap card $k'),
          onTap: swapping
              ? () {
                  Haptics.tick();
                  c.pickToSwap(place);
                }
              : null,
          child: AnimatedSlide(
            offset: Offset(0, picked ? -0.12 : 0),
            duration: Motion.of(const Duration(milliseconds: 160)),
            curve: Curves.easeOutBack,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.topCenter,
              children: [
                dealt,
                if (picked)
                  Positioned(
                    // Over the card, never on its number.
                    top: -22,
                    child: Pop(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                        decoration: Toon.box(Toon.yellow, radius: 9, shadow: 2),
                        child: Text(
                          'Swap',
                          style: Toon.text(12, weight: FontWeight.w700, color: Toon.inkLight),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ).named(it.isHidden ? 'New card' : '${cardName(it)}${picked ? ', to swap' : ''}'),
      );
    }

    return SizedBox(
      width: fit.width,
      height: fit.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (p != null && p.hole.length == 5)
            Positioned.fill(
              key: const ValueKey('your cards'),
              child: Opacity(
                // Thrown on the table: they've left your hand.
                opacity: c.showedCards && payout ? 0 : (folded ? 0.45 : 1),
                child: Stack(clipBehavior: Clip.none, children: [for (var k = 0; k < 5; k++) card(k)]),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: _FiveCards.under - 6,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      GestureDetector(
                        key: const Key('read 0'),
                        onTap: () => c.canChat ? showChatSheet(context, c) : showReadCard(context, c, 0),
                        onSecondaryTap: () => showReadCard(context, c, 0),
                        child: _Avatar(persona: c.personas[0], size: 42, acting: c.yourTurn, winner: winner),
                      ).clickable.named(c.personas[0].name),
                      if (chipLeader(c) == 0) const Positioned(right: -6, bottom: -6, child: _Crown()),
                      if (c.phase == TablePhase.shuffle ||
                          (p != null && c.hand!.players[c.hand!.button] == p))
                        const Positioned(left: -10, top: -4, child: _DealerButton()),
                    ],
                  ),
                  const SizedBox(width: 8),
                  _NamePlate(name: c.personas[0].name, stack: p?.stack ?? table.stack),
                  // (Named once the cards have turned over, not before.)
                  if (_handName(context, c) case final Widget name) ...[
                    const SizedBox(width: 8),
                    TweenAnimationBuilder<double>(
                      key: ValueKey('named ${c.handNumber} ${p?.swapMask}'),
                      tween: Tween(begin: 0, end: 1),
                      duration: Motion.of(
                        Duration(
                          milliseconds:
                              ((p?.swapMask ?? 0) != 0 ? 280 + 4 * 90 : deal?.delays.last ?? 0) + 570,
                        ),
                      ),
                      curve: const Threshold(1),
                      builder: (context, shown, child) => Opacity(opacity: shown, child: child),
                      child: name,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (p?.lastAction != null && !payout)
            Positioned(left: 0, top: -28, child: IgnorePointer(child: _ActionBubble(p!.lastAction!))),
        ],
      ),
    );
  }
}

/// Your hand's name, to tap for the cheat sheet with your hand outlined
/// (null: nothing to name). With odds and outs off you're on your own: the
/// chart, but not your hand.
Widget? _handName(BuildContext context, PokerController c) {
  final folded = c.handPlayer(0)?.folded ?? false;
  final yourName = folded ? null : c.yourHandName();
  if (yourName == null) return null;
  final helped = !c.fromMemory && (AccountScope.maybeRead(context)?.pokerOdds ?? true);
  final name = helped ? yourName : 'Hands';
  return ToonButton(
    key: const Key('hand chart'),
    color: Toon.yellow,
    radius: 12,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    tooltip: 'Poker hands',
    onPressed: () {
      final yours = helped ? c.yourHand() : null;
      showHandChart(
        context,
        category: yours?.category,
        royal: yours?.royal ?? false,
        cards: yours?.cards ?? const [],
        name: helped ? name : null,
      );
    },
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.format_list_numbered_rounded, size: 20),
          const SizedBox(width: 6),
          Text(name, maxLines: 1, style: Toon.text(16, weight: FontWeight.w700)),
        ],
      ),
    ),
  );
}

/// Five-card draw: the deck in the middle.
class _DrawDeck extends StatelessWidget {
  const _DrawDeck({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    key: const Key('draw deck'),
    width: width + 6,
    height: width * 1.4 + 6,
    child: Stack(
      children: [
        for (var k = 0; k < 4; k++)
          Positioned(
            left: k * 1.5,
            top: 6 - k * 2.0,
            child: CardView(card: null, width: width, faceUp: false),
          ),
      ],
    ),
  );
}

/// Five-card draw: cards going from a seat to the deck (at the
/// origin) and, with [back], as many new ones coming to it.
class _SwapFlight extends StatelessWidget {
  const _SwapFlight({required this.from, required this.width, required this.back});

  /// Where each card leaves from (the deck is the origin).
  final List<Offset> from;
  final double width;
  final bool back;

  int get count => from.length;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: Motion.of(Duration(milliseconds: 420 + (back ? 380 : 0) + count * 60)),
    builder: (context, t, _) {
      if (t >= 1) return const SizedBox.shrink();
      final total = 420 + (back ? 380 : 0) + count * 60;
      final ms = t * total;
      final flying = <Widget>[];
      void add(double start, bool home, int k) {
        final u = ((ms - start) / 360).clamp(0.0, 1.0);
        if (u <= 0 || u >= 1) return;
        final e = Curves.easeInOutCubic.transform(u);
        final at = from[k] * (home ? e : 1 - e);
        flying.add(
          Positioned(
            left: at.dx - width / 2,
            top: at.dy - width * 0.7 - sin(e * pi) * 14,
            child: Transform.rotate(
              angle: (home ? 1 - e : e) * 2.2,
              child: CardView(card: null, width: width, faceUp: false),
            ),
          ),
        );
      }

      for (var k = 0; k < count; k++) {
        add(k * 60, false, k);
        if (back) add(400 + k * 60, true, k);
      }
      return SizedBox(
        width: 1,
        height: 1,
        child: Stack(clipBehavior: Clip.none, children: flying),
      );
    },
  );
}

/// "…" in a bubble, the dots rising in turn: this player is thinking.
class _ThinkingDots extends StatefulWidget {
  const _ThinkingDots();

  @override
  State<_ThinkingDots> createState() => _ThinkingDotsState();
}

class _ThinkingDotsState extends State<_ThinkingDots> with SlowTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: Toon.box(Toon.cardFace, radius: 10, shadow: 2),
      child: AnimatedBuilder(
        animation: _a,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Transform.translate(
                offset: Offset(0, -3 * max(0, sin((_a.value - i * 0.18) * 2 * pi))),
                child: Container(
                  width: 6,
                  height: 6,
                  margin: const EdgeInsets.symmetric(horizontal: 1.5),
                  decoration: const BoxDecoration(color: Toon.inkLight, shape: BoxShape.circle),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// ALL IN! over the board while the cards run out, throbbing.
class _AllInBanner extends StatefulWidget {
  const _AllInBanner();

  @override
  State<_AllInBanner> createState() => _AllInBannerState();
}

class _AllInBannerState extends State<_AllInBanner> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 600))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Pop(
      child: ScaleTransition(
        scale: Tween(begin: 0.95, end: 1.06).animate(CurvedAnimation(parent: _a, curve: Curves.easeInOut)),
        child: ToonBox(
          color: Toon.red,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.local_fire_department_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 4),
              Text(
                'ALL IN!',
                style: Toon.text(18, weight: FontWeight.w800, color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The big-pot splash: slams in, wobbles, says who.
class _BigWin extends StatelessWidget {
  const _BigWin({super.key, required this.title, this.who});

  final String title;
  final String? who;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 900),
    builder: (context, t, child) {
      final slam = Curves.elasticOut.transform(t.clamp(0.0, 1.0));
      return Transform.rotate(
        angle: sin(t * pi * 4) * 0.06 * (1 - t),
        child: Transform.scale(scale: 0.3 + 0.7 * slam, child: child),
      );
    },
    child: ToonBox(
      color: Toon.yellow,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: Toon.text(26, weight: FontWeight.w800, color: Toon.inkLight),
          ),
          if (who != null) Text('for $who', style: Toon.text(14, color: Toon.inkLight)),
        ],
      ),
    ),
  );
}

/// Chips raining down over the table, tumbling as they fall.
class _ChipShower extends StatelessWidget {
  const _ChipShower({super.key});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 2600),
    builder: (context, t, _) => CustomPaint(painter: _ShowerPainter(t)),
  );
}

class _ShowerPainter extends CustomPainter {
  _ShowerPainter(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(5);
    final ink = Paint()
      ..color = Toon.inkLight
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    for (var i = 0; i < 36; i++) {
      final x = rng.nextDouble() * size.width;
      final start = rng.nextDouble() * 0.45;
      final speed = 0.8 + rng.nextDouble() * 0.6;
      final spin = (rng.nextDouble() - 0.5) * 10;
      final color = chipValues[rng.nextInt(5)].$2;
      final k = ((t - start) / (1 - start)).clamp(0.0, 1.0);
      if (k <= 0 || k >= 1) continue;
      final y = -20 + k * speed * (size.height + 40);
      final c = Offset(x + sin(k * 6 + i) * 12, y);
      // A chip flipping as it falls: its face squashes and opens.
      final w = 18.0, h = 18.0 * (0.25 + 0.75 * cos(k * spin).abs());
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(k * spin * 0.3);
      final face = Rect.fromCenter(center: Offset.zero, width: w, height: h);
      canvas.drawOval(face, Paint()..color = color.withValues(alpha: 1 - k * 0.3));
      canvas.drawOval(
        face.deflate(4).inflate(0),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      canvas.drawOval(face, ink);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ShowerPainter old) => old.t != t;
}
