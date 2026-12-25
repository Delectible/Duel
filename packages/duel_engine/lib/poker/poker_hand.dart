import 'dart:math';

import '../cards.dart';
import 'hand_eval.dart';

enum Street { preflop, flop, turn, river, showdown }

/// What's dealt. The betting, the blinds and the pots are the same.
enum PokerVariant {
  /// Texas Hold'em: two cards each, five shared.
  holdem("Texas Hold'em", "Hold'em", 2),

  /// Five-card draw: five each and nothing shared; a round of betting, a
  /// swap of as many as you like, another round.
  draw('Five-card draw', 'Five-card draw', 5);

  const PokerVariant(this.label, this.short, this.cards);

  final String label;

  /// Where there's little room ("Hold'em").
  final String short;

  /// Cards dealt to each player.
  final int cards;
}

/// (New ones go last: moves are kept by index.)
enum MoveKind { fold, check, call, raise, swap }

/// A player's decision. For [MoveKind.raise], [amount] is the total the
/// player's bet this street goes up to ("raise to"); a bet into an unopened
/// street is a raise from 0.
class Move {
  const Move.fold() : kind = MoveKind.fold, amount = 0;
  const Move.check() : kind = MoveKind.check, amount = 0;
  const Move.call() : kind = MoveKind.call, amount = 0;
  const Move.raiseTo(this.amount) : kind = MoveKind.raise;

  /// Five-card draw: throws the cards in [mask] (bit k = the k-th card)
  /// for new ones; 0 keeps them all.
  const Move.swap(int mask) : kind = MoveKind.swap, amount = mask;

  /// [Move.swap] of the cards at [places].
  Move.swapAt(Iterable<int> places) : this.swap(places.fold(0, (m, k) => m | 1 << k));

  /// How many cards a swap's mask throws.
  static int count(int mask) {
    var n = 0;
    for (var m = mask & 31; m > 0; m >>= 1) {
      n += m & 1;
    }
    return n;
  }

  final MoveKind kind;
  final int amount;

  @override
  String toString() => switch (kind) {
    MoveKind.raise => 'raise to $amount',
    MoveKind.swap => 'swap ${count(amount)}',
    _ => kind.name,
  };
}

/// What a player just did, for the seat's speech bubble.
enum ActionLabel { smallBlind, bigBlind, fold, check, call, bet, raise, allIn, swap }

class LastAction {
  const LastAction(this.label, this.amount);

  final ActionLabel label;

  /// Chips the bet stands at after the action (0 for fold / check); for a
  /// swap, how many cards.
  final int amount;
}

/// One player in a hand. [seat] is the table seat (clockwise).
class HandPlayer {
  HandPlayer({required this.seat, required this.stack}) : startStack = stack;

  final int seat;
  final int startStack;
  int stack;

  /// Chips put in on the current street.
  int bet = 0;

  /// Chips put in this hand, all streets.
  int committed = 0;

  bool folded = false;
  final List<PlayingCard> hole = [];

  /// Five-card draw: how many cards they swapped (null: not yet), and
  /// which (a [Move.swap] mask).
  int? swapped;
  int swapMask = 0;
  bool _acted = false;
  int _lastActSeq = -1;
  LastAction? lastAction;

  bool get allIn => !folded && stack == 0;

  /// Still has decisions to make this hand.
  bool get canAct => !folded && stack > 0;

  void _pay(int chips) {
    assert(chips >= 0 && chips <= stack);
    stack -= chips;
    bet += chips;
    committed += chips;
  }
}

/// What the player to act may do.
class LegalMoves {
  const LegalMoves({
    required this.canCheck,
    required this.callAmount,
    required this.canRaise,
    required this.minRaiseTo,
    required this.maxRaiseTo,
    required this.isBet,
    this.swap = false,
  });

  /// Five-card draw, between the two rounds: time to swap cards
  /// ([MoveKind.swap]; a check keeps them all). Nothing else is allowed.
  final bool swap;

  final bool canCheck;

  /// Chips needed to call (capped at the stack: calling for less is all-in).
  final int callAmount;

  final bool canRaise;
  final int minRaiseTo;

  /// All-in.
  final int maxRaiseTo;

  /// Nobody has bet this street yet, so a raise is called a bet.
  final bool isBet;
}

/// One pot (main or side) and who took it.
class PotResult {
  const PotResult({required this.amount, required this.eligible, required this.winners, this.hand});

  final int amount;
  final List<int> eligible;

  /// Indexes into [PokerHand.players].
  final List<int> winners;

  /// The winning hand at a showdown, null when everyone else folded or only
  /// one player could win it (an uncalled bet coming back).
  final HandValue? hand;
}

class HandResult {
  const HandResult({required this.pots, required this.shown, required this.winnings});

  final List<PotResult> pots;

  /// Hands that went to showdown, by player index.
  final Map<int, HandValue> shown;

  /// Chips each player got back from the pots, by player index.
  final Map<int, int> winnings;

  bool get showdown => shown.isNotEmpty;
}

/// One hand of no-limit poker: Texas Hold'em, or five-card draw
/// ([variant]).
///
/// Five-card draw has two rounds of betting: [Street.preflop] (before the
/// swap) and [Street.river] (after it), with no board. Between them
/// everyone still in swaps cards in turn, all-in players too: [drawing] is
/// set, [toAct] is whoever is to swap, and [apply] takes a [Move.swap].
///
/// [toPlay] > 0 is the Kitchen Table's house rule: no blinds. Everyone is
/// dealt in for free and, before the flop, faces a bet of [toPlay]
/// (starting left of the button): put it in (a call) or raise to stay,
/// else fold. Nobody else staying, the last one in takes back what they
/// put in. After the flop it's the usual no-limit.
///
/// Usage: create, then while [result] is null: if [toAct] is set, [apply] that
/// player's move; else (betting round over) call [nextStreet]. The caller
/// paces the steps (dealing animations, bots thinking).
class PokerHand {
  PokerHand({
    required List<HandPlayer> players,
    required this.button,
    required this.smallBlind,
    required this.bigBlind,
    required Random rng,
    Deck? deck,
    this.toPlay = 0,
    this.variant = PokerVariant.holdem,
  }) : players = List.unmodifiable(players),
       _rng = rng,
       _deck = deck ?? Deck.shuffled(rng) {
    assert(players.length >= 2 && players.length <= (variant == PokerVariant.draw ? 6 : 10));
    assert(players.every((p) => p.stack > 0));
    _start();
  }

  /// Players in seat order (clockwise).
  final List<HandPlayer> players;

  /// Index of the dealer button in [players].
  final int button;
  final int smallBlind;
  final int bigBlind;

  /// No blinds: what it costs to play the hand (see the class doc); 0 for
  /// the usual blinds.
  final int toPlay;
  final PokerVariant variant;
  final Deck _deck;
  final Random _rng;

  /// Five-card draw: the betting is stopped for the swap.
  bool drawing = false;

  /// Cards thrown in the swap (shuffled back in if the deck runs short).
  final _thrown = <PlayingCard>[];

  /// Who posts the blinds. With [toPlay] nobody does: both are the button
  /// (it acts last before the flop, like the big blind).
  late final int smallBlindIndex;
  late final int bigBlindIndex;

  Street street = Street.preflop;
  final List<PlayingCard> board = [];

  /// The bet to match this street.
  int currentBet = 0;

  /// Size of the last full raise this street (a raise must be at least this).
  int minRaise = 0;

  /// Index of the player to act, or null when the betting round is over.
  int? toAct;

  HandResult? result;

  var _seq = 0;
  var _lastFullRaiseSeq = 0;

  bool get headsUp => players.length == 2;

  /// Everyone left was all in and the cards were turned up for the rest of
  /// the board: nobody can muck.
  bool ranOut = false;

  /// Once it's over: the hands that lost a showdown and may be mucked
  /// (never turned up for the table).
  Set<int> get muckable {
    final r = result;
    if (r == null || !r.showdown || ranOut) return const {};
    return {
      for (final i in r.shown.keys)
        if ((r.winnings[i] ?? 0) == 0) i,
    };
  }

  /// Once it's over: the winner when everyone else folded (they may show
  /// their cards if they like).
  int? get showable {
    final r = result;
    if (r == null || r.showdown) return null;
    final i = players.indexWhere((p) => !p.folded);
    return i < 0 ? null : i;
  }

  /// Everything in the middle, current-street bets included.
  int get pot => players.fold(0, (s, p) => s + p.committed);

  /// Pot not counting bets still in front of the players this street.
  int get collectedPot => players.fold(0, (s, p) => s + p.committed - p.bet);

  int get _contenders => players.where((p) => !p.folded).length;

  /// Betting's over with two or more players in and at most one who could
  /// still bet: the hands are turned up and the board runs out.
  /// (Never in five-card draw: nothing's shared, and the swap is secret.)
  bool get isAllInRunout =>
      variant == PokerVariant.holdem &&
      result == null &&
      toAct == null &&
      _contenders >= 2 &&
      players.where((p) => p.canAct).length <= 1;

  int _next(int i) => (i + 1) % players.length;

  void _start() {
    if (toPlay > 0) {
      smallBlindIndex = bigBlindIndex = button;
      _dealHoles();
      currentBet = toPlay;
      minRaise = max(toPlay, bigBlind);
      toAct = _firstToAct(_next(button));
      return;
    }
    if (headsUp) {
      // Heads-up: the button posts the small blind and acts first preflop.
      smallBlindIndex = button;
      bigBlindIndex = _next(button);
    } else {
      smallBlindIndex = _next(button);
      bigBlindIndex = _next(smallBlindIndex);
    }
    _dealHoles();
    _post(smallBlindIndex, smallBlind, ActionLabel.smallBlind);
    _post(bigBlindIndex, bigBlind, ActionLabel.bigBlind);
    currentBet = bigBlind;
    minRaise = bigBlind;
    toAct = _firstToAct(_next(bigBlindIndex));
  }

  void _dealHoles() {
    for (var round = 0; round < variant.cards; round++) {
      for (var k = 1; k <= players.length; k++) {
        players[(button + k) % players.length].hole.add(_deck.draw());
      }
    }
  }

  void _post(int i, int amount, ActionLabel label) {
    final p = players[i];
    p._pay(min(amount, p.stack));
    p.lastAction = LastAction(label, p.bet);
  }

  bool _needsAction(HandPlayer p) => p.canAct && (!p._acted || p.bet < currentBet);

  /// The first player from [from] (inclusive, clockwise) who has to act, or
  /// null when the betting round is complete.
  int? _firstToAct(int from) {
    final able = players.where((p) => p.canAct).toList();
    // Only one player can still bet and nothing to call: no decision left.
    if (able.length <= 1 && (able.isEmpty || able.first.bet >= currentBet)) return null;
    for (var k = 0; k < players.length; k++) {
      final i = (from + k) % players.length;
      if (_needsAction(players[i])) return i;
    }
    return null;
  }

  LegalMoves legalMoves() {
    final i = toAct;
    if (i == null) throw StateError('Nobody to act');
    final p = players[i];
    if (drawing) {
      return const LegalMoves(
        canCheck: true,
        callAmount: 0,
        canRaise: false,
        minRaiseTo: 0,
        maxRaiseTo: 0,
        isBet: true,
        swap: true,
      );
    }
    final toCall = min(currentBet - p.bet, p.stack);
    final maxTo = p.bet + p.stack;
    // A raise needs chips beyond the call, someone left who could call it,
    // and the right to raise (not re-opened by an incomplete all-in).
    final othersCanAct = players.any((o) => o != p && o.canAct);
    final mayRaise = !p._acted || p._lastActSeq < _lastFullRaiseSeq;
    final canRaise = p.stack > toCall && othersCanAct && mayRaise;
    return LegalMoves(
      canCheck: p.bet >= currentBet,
      callAmount: toCall,
      canRaise: canRaise,
      minRaiseTo: min(currentBet + minRaise, maxTo),
      maxRaiseTo: maxTo,
      isBet: currentBet == 0,
    );
  }

  void apply(Move move) {
    final i = toAct;
    if (i == null) throw StateError('Nobody to act');
    if (drawing) return _swap(i, move);
    final p = players[i];
    final legal = legalMoves();
    switch (move.kind) {
      case MoveKind.swap:
        throw ArgumentError('No swapping now');
      case MoveKind.fold:
        p.folded = true;
        p.lastAction = const LastAction(ActionLabel.fold, 0);
      case MoveKind.check:
        if (!legal.canCheck) throw ArgumentError('Cannot check facing a bet');
        p.lastAction = const LastAction(ActionLabel.check, 0);
      case MoveKind.call:
        if (legal.canCheck) {
          p.lastAction = const LastAction(ActionLabel.check, 0);
        } else {
          p._pay(legal.callAmount);
          p.lastAction = LastAction(p.allIn ? ActionLabel.allIn : ActionLabel.call, p.bet);
        }
      case MoveKind.raise:
        if (!legal.canRaise) throw ArgumentError('Cannot raise now');
        final to = move.amount.clamp(legal.minRaiseTo, legal.maxRaiseTo);
        final raiseBy = to - currentBet;
        p._pay(to - p.bet);
        if (raiseBy >= minRaise) {
          minRaise = raiseBy;
          _lastFullRaiseSeq = _seq + 1;
        }
        final wasBet = currentBet == 0;
        currentBet = max(currentBet, to);
        p.lastAction = LastAction(
          p.allIn ? ActionLabel.allIn : (wasBet ? ActionLabel.bet : ActionLabel.raise),
          p.bet,
        );
    }
    p._acted = true;
    p._lastActSeq = ++_seq;

    if (_contenders == 1) {
      toAct = null;
      _finish();
      return;
    }
    toAct = _firstToAct(_next(i));
  }

  /// [i] throws the cards in [move] and is dealt as many new ones, in the
  /// same places.
  void _swap(int i, Move move) {
    if (move.kind != MoveKind.swap && move.kind != MoveKind.check) {
      throw ArgumentError('Swap or keep: no betting now');
    }
    final p = players[i];
    final mask = move.kind == MoveKind.swap ? move.amount & 31 : 0;
    final n = Move.count(mask);
    if (_deck.remaining < n) {
      _deck.restock([
        ..._thrown,
        for (final o in players)
          if (o.folded) ...o.hole,
      ], _rng);
      _thrown.clear();
    }
    final out = <PlayingCard>[];
    for (var k = 0; k < p.hole.length; k++) {
      if (mask & (1 << k) == 0) continue;
      out.add(p.hole[k]);
      p.hole[k] = _deck.draw();
    }
    _thrown.addAll(out);
    p
      ..swapped = n
      ..swapMask = mask
      ..lastAction = LastAction(ActionLabel.swap, n);
    toAct = _nextToSwap(_next(i));
    if (toAct != null) return;
    // Everyone has: the second round.
    drawing = false;
    street = Street.river;
    toAct = _firstToAct(_next(button));
  }

  int? _nextToSwap(int from) {
    for (var k = 0; k < players.length; k++) {
      final i = (from + k) % players.length;
      if (!players[i].folded && players[i].swapped == null) return i;
    }
    return null;
  }

  /// Deals the next street (or settles the showdown after the river). Only
  /// when the betting round is over.
  void nextStreet() {
    if (toAct != null || result != null) throw StateError('Betting round still open');
    if (isAllInRunout) ranOut = true;
    for (final p in players) {
      p.bet = 0;
      p._acted = false;
      if (!p.folded && !p.allIn) p.lastAction = null;
    }
    currentBet = 0;
    minRaise = bigBlind;
    if (variant == PokerVariant.draw &&
        street == Street.river &&
        players.where((p) => p.canAct).length <= 1) {
      ranOut = true;
    }
    switch (street) {
      case Street.preflop when variant == PokerVariant.draw:
        drawing = true;
        toAct = _nextToSwap(_next(button));
        return;
      case Street.preflop:
        _deck.draw(); // burn
        board.addAll([_deck.draw(), _deck.draw(), _deck.draw()]);
        street = Street.flop;
      case Street.flop:
        _deck.draw();
        board.add(_deck.draw());
        street = Street.turn;
      case Street.turn:
        _deck.draw();
        board.add(_deck.draw());
        street = Street.river;
      case Street.river:
        street = Street.showdown;
        _finish();
        return;
      case Street.showdown:
        throw StateError('Hand is over');
    }
    // After the flop the first player left of the button speaks.
    toAct = _firstToAct(_next(button));
  }

  /// Splits the pots and pays the winners.
  void _finish() {
    final contenders = [
      for (var i = 0; i < players.length; i++)
        if (!players[i].folded) i,
    ];
    final shown = <int, HandValue>{};
    if (contenders.length > 1) {
      street = Street.showdown;
      for (final i in contenders) {
        shown[i] = evaluateHand([...players[i].hole, ...board]);
      }
    }

    // Build pots level by level from what each player put in.
    final levels = {for (final p in players) p.committed}.where((c) => c > 0).toList()..sort();
    final pots = <({int amount, List<int> eligible})>[];
    var prev = 0;
    for (final level in levels) {
      var amount = 0;
      for (final p in players) {
        amount += min(p.committed, level) - min(p.committed, prev);
      }
      final eligible = [
        for (final i in contenders)
          if (players[i].committed >= level) i,
      ];
      if (pots.isEmpty && eligible.isEmpty) {
        pots.add((amount: amount, eligible: contenders));
      } else if (eligible.isEmpty || (pots.isNotEmpty && _sameList(pots.last.eligible, eligible))) {
        // Dead money with nobody left at this level, or the same players as
        // the pot below: one pot.
        final last = pots.removeLast();
        pots.add((amount: last.amount + amount, eligible: last.eligible));
      } else {
        pots.add((amount: amount, eligible: eligible));
      }
      prev = level;
    }
    // Nothing went in (no blinds, and everyone else folded before paying
    // to play): the last one in wins an empty pot.
    if (pots.isEmpty) pots.add((amount: 0, eligible: contenders));

    final winnings = <int, int>{};
    final results = <PotResult>[];
    for (final pot in pots) {
      List<int> winners;
      HandValue? hand;
      if (pot.eligible.length == 1) {
        winners = pot.eligible;
      } else {
        final best = pot.eligible.map((i) => shown[i]!.score).reduce(max);
        winners = [
          for (final i in pot.eligible)
            if (shown[i]!.score == best) i,
        ];
        hand = shown[winners.first];
      }
      // Odd chips go to the first winners left of the button.
      winners.sort((a, b) => _fromButton(a).compareTo(_fromButton(b)));
      final share = pot.amount ~/ winners.length;
      var odd = pot.amount - share * winners.length;
      for (final w in winners) {
        final won = share + (odd-- > 0 ? 1 : 0);
        players[w].stack += won;
        winnings[w] = (winnings[w] ?? 0) + won;
      }
      results.add(PotResult(amount: pot.amount, eligible: pot.eligible, winners: winners, hand: hand));
    }
    result = HandResult(pots: results, shown: shown, winnings: winnings);
    toAct = null;
  }

  int _fromButton(int i) => (i - button - 1) % players.length;

  static bool _sameList(List<int> a, List<int> b) =>
      a.length == b.length && Iterable<int>.generate(a.length).every((k) => a[k] == b[k]);
}
