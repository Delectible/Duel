import '../../../core/session/auto_skip.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/recap/player_card.dart' show NoHelpNote;
import '../../../core/table/table_bits.dart';
import '../../../core/theme/toon.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import '../../../core/account/account.dart';
import 'poker_controller.dart';
import 'table_stats.dart';
import '../../../core/web/desktop.dart';

/// Fold / Check or Call / Raise, with a raise panel: − and + in big-blind
/// steps (hold to repeat), and Min, ½ Pot, Pot, All-in.
class ActionBar extends StatefulWidget {
  const ActionBar({super.key, required this.c});

  final PokerController c;

  @override
  State<ActionBar> createState() => _ActionBarState();
}

/// A move ticked ahead of your turn (shared tables).
enum _Pre { checkFold, call, callAny }

class _ActionBarState extends State<ActionBar> {
  var _raising = false;
  var _amount = 0;
  var _turnSeen = false;

  /// The move ticked ahead, the bet it was ticked at, and the hand.
  _Pre? _pre;
  var _preBet = 0;
  var _preHand = -1;

  PokerController get c => widget.c;

  @override
  void initState() {
    super.initState();
    _syncTurn();
  }

  @override
  void didUpdateWidget(ActionBar old) {
    super.didUpdateWidget(old);
    _syncTurn();
  }

  /// A fresh turn starts with the raise panel shut at the minimum.
  void _syncTurn() {
    if (_pre != null && _preHand != c.handNumber) _pre = null;
    // "Call" was for a bet that's since been raised: untick it.
    if (_pre == _Pre.call && c.hand != null && c.hand!.currentBet != _preBet) _pre = null;
    if (c.yourTurn && !_turnSeen) {
      _turnSeen = true;
      _raising = false;
      final legal = c.hand!.legalMoves();
      _amount = legal.minRaiseTo;
      final pre = _pre;
      _pre = null;
      final Move? m = switch (pre) {
        _Pre.checkFold => legal.canCheck ? const Move.check() : const Move.fold(),
        _Pre.call || _Pre.callAny => legal.canCheck ? const Move.check() : const Move.call(),
        null => null,
      };
      if (m != null) {
        // Your ticked move, as soon as your turn comes.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && c.yourTurn) _act(m);
        });
      } else {
        Haptics.confirm();
      }
    } else if (!c.yourTurn) {
      _turnSeen = false;
    }
  }

  /// In the hand, waiting your turn (shared tables): tick a move ahead.
  bool get _canPre {
    final h = c.hand, me = c.handPlayer(0);
    return c.preActions &&
        h != null &&
        h.result == null &&
        me != null &&
        !me.folded &&
        me.stack > 0 &&
        !c.yourTurn;
  }

  Widget _preActions() {
    final h = c.hand!, me = c.handPlayer(0)!;
    final toCall = h.currentBet - me.bet;
    Widget tick(_Pre p, String label) {
      final on = _pre == p;
      return Expanded(
        child: ToonButton(
          key: Key('pre ${p.name}'),
          color: on ? Toon.yellow : Toon.card,
          radius: 10,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          onPressed: () => setState(() {
            _pre = on ? null : p;
            _preBet = h.currentBet;
            _preHand = c.handNumber;
          }),
          child: FittedBox(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(on ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, size: 16),
                const SizedBox(width: 4),
                Text(label, maxLines: 1, style: Toon.text(13, weight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        tick(_Pre.checkFold, toCall > 0 ? 'Fold' : 'Check / Fold'),
        const SizedBox(width: 6),
        tick(_Pre.call, toCall > 0 ? '${_toPlay(h) ? 'Play' : 'Call'} ${chips(toCall)}' : 'Check'),
        const SizedBox(width: 6),
        tick(_Pre.callAny, 'Call any'),
      ],
    );
  }

  /// Sitting out: your seat's kept; back from the next hand.
  Widget _sittingOut() => SizedBox(
    height: 60,
    child: Row(
      children: [
        Expanded(
          child: Text(
            "You're sitting out. Your seat and chips are kept.",
            style: Toon.text(15, weight: FontWeight.w500, color: Toon.muted),
          ),
        ),
        const SizedBox(width: 8),
        ToonButton(
          key: const Key('back in'),
          color: Toon.green,
          onPressed: () => c.setSittingOut(false),
          child: Text("I'm back", style: Toon.text(17, weight: FontWeight.w700)),
        ),
      ],
    ),
  );

  /// No blinds (the Kitchen Table), before the flop with nobody raising:
  /// calling is paying to play the hand ("Play 5").
  static bool _toPlay(PokerHand h) => h.toPlay > 0 && h.street == Street.preflop && h.currentBet == h.toPlay;

  void _act(Move m) {
    setState(() => _raising = false);
    c.act(m);
  }

  /// A keyboard: F fold, C check / call, R raise (A: the raise panel at
  /// all-in); in the panel ↑ ↓ change it, Enter bets, Esc shuts it. Enter
  /// for the next hand or the deal.
  Map<LogicalKeyboardKey, VoidCallback?> _keys() {
    if (c.waitingForYou) return {LogicalKeyboardKey.enter: c.nextHand, LogicalKeyboardKey.keyN: c.nextHand};
    if (c.phase == TablePhase.shuffle) return {LogicalKeyboardKey.enter: c.shuffles > 0 ? c.deal : null};
    if (!c.yourTurn || c.sittingOut || c.hand == null) return const {};
    final legal = c.hand!.legalMoves();
    if (legal.swap) {
      const digits = [
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit2,
        LogicalKeyboardKey.digit3,
        LogicalKeyboardKey.digit4,
        LogicalKeyboardKey.digit5,
      ];
      return {
        for (final (k, d) in digits.indexed) d: () => c.pickToSwap(c.yourOrder[k]),
        LogicalKeyboardKey.enter: c.swapPicked,
        LogicalKeyboardKey.keyK: _keepAll,
        LogicalKeyboardKey.escape: c.swapPicks.isEmpty ? null : c.unpickSwaps,
      };
    }
    void raisePanel(int to) => setState(() {
      _raising = true;
      _amount = to.clamp(legal.minRaiseTo, legal.maxRaiseTo);
    });
    if (_raising) {
      final bb = c.hand!.bigBlind;
      void step(int by) => setState(() => _amount = (_amount + by).clamp(legal.minRaiseTo, legal.maxRaiseTo));
      return {
        LogicalKeyboardKey.arrowUp: () => step(bb),
        LogicalKeyboardKey.arrowRight: () => step(bb),
        LogicalKeyboardKey.arrowDown: () => step(-bb),
        LogicalKeyboardKey.arrowLeft: () => step(-bb),
        LogicalKeyboardKey.enter: () => _act(Move.raiseTo(_amount)),
        LogicalKeyboardKey.escape: () => setState(() => _raising = false),
        LogicalKeyboardKey.keyA: () => setState(() => _amount = legal.maxRaiseTo),
        LogicalKeyboardKey.keyF: () => _act(const Move.fold()),
      };
    }
    return {
      LogicalKeyboardKey.keyF: () => _act(const Move.fold()),
      LogicalKeyboardKey.keyC: () => _act(legal.canCheck ? const Move.check() : const Move.call()),
      LogicalKeyboardKey.keyK: legal.canCheck ? () => _act(const Move.check()) : null,
      LogicalKeyboardKey.keyR: legal.canRaise ? () => raisePanel(_amount) : null,
      LogicalKeyboardKey.keyA: legal.canRaise ? () => raisePanel(legal.maxRaiseTo) : null,
    };
  }

  @override
  Widget build(BuildContext context) {
    return GameKeys(keys: _keys(), child: _bar(context));
  }

  Widget _bar(BuildContext context) {
    return AnimatedSize(
      duration: Motion.size(const Duration(milliseconds: 200)),
      curve: Curves.easeOut,
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: c.waitingForYou
            ? (c.canShowCards && !c.showedCards
                  ? Row(
                      children: [
                        Expanded(child: _showButton()),
                        const SizedBox(width: 8),
                        Expanded(child: _nextHandButton()),
                      ],
                    )
                  : _nextHandButton())
            : c.showedCards && c.phase == TablePhase.payout
            ? SizedBox(
                height: 60,
                child: Center(
                  child: Text('You showed your cards.', style: Toon.text(17, color: Toon.muted)),
                ),
              )
            : c.sittingOut
            ? _sittingOut()
            : c.phase == TablePhase.shuffle
            ? _dealButton()
            : (c.yourTurn ? _withClock(_raising ? _raisePanel() : _buttons()) : _status()),
      ),
    );
  }

  /// Show cards: throws yours face up on the table and goes on to the next
  /// hand. Next hand beside it keeps them down (the default).
  Widget _showButton() => SizedBox(
    height: 60,
    child: ToonButton(
      key: const Key('show cards'),
      color: Toon.yellow,
      radius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      tooltip: 'Show your cards to the table',
      onPressed: c.showCards,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.visibility_rounded),
            const SizedBox(width: 6),
            Text('Show cards', style: Toon.text(16, weight: FontWeight.w700)),
          ],
        ),
      ),
    ),
  );

  /// Online, on your turn: the time you have left, as a bar running down
  /// over the buttons (red for the last ten seconds).
  Widget _withClock(Widget buttons) {
    final left = c.turnSecondsLeft;
    if (left == null) return buttons;
    // On its side the panel is short: a thin bar, the seconds on it.
    final wide = GameLayout.wide(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _TurnClock(left: left, of: c.turnSeconds, thin: wide),
        SizedBox(height: wide ? 3 : 6),
        buttons,
      ],
    );
  }

  /// After a showdown: the table waits for this (online: counts down).
  Widget _nextHandButton() {
    final left = c.secondsLeft;
    // You're out, or someone has every chip: the results come next.
    final me = c.handPlayer(0);
    final last = (me != null && me.stack == 0) || c.hand!.players.where((p) => p.stack > 0).length <= 1;
    return SizedBox(
      height: 60,
      child: ToonButton(
        key: const Key('next hand'),
        color: Toon.green,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        tooltip: Desktop.keyTip(null, 'Enter'),
        onPressed: c.nextHand,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(last ? 'Continue' : 'Next hand', style: Toon.text(18, weight: FontWeight.w700)),
              const SizedBox(width: 6),
              const Icon(Icons.arrow_forward_rounded),
              if (left != null) ...[
                const SizedBox(width: 10),
                _Countdown(left: left, of: c.resultTimeout?.inSeconds ?? left),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Your deal: Deal lights up once you've shuffled.
  Widget _dealButton() => SizedBox(
    height: 60,
    child: ToonButton(
      key: const Key('deal'),
      color: Toon.green,
      tooltip: Desktop.keyTip(null, 'Enter'),
      onPressed: c.shuffles > 0 ? c.deal : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.style_rounded),
          const SizedBox(width: 8),
          Text(c.shuffles > 0 ? 'Deal' : 'Shuffle first', style: Toon.text(18, weight: FontWeight.w700)),
        ],
      ),
    ),
  );

  Widget _status() {
    String text;
    final seat = c.actingSeat;
    if (c.phase == TablePhase.finished) {
      text = '';
    } else if (seat != null) {
      final swap = c.hand?.drawing ?? false;
      final left = c.turnSecondsLeft;
      text = c.hurrying
          ? 'Hurrying the bots along…'
          : '${c.personas[seat].name} ${c.stillReading(seat)
                ? 'may still be reading the last hand'
                : swap
                ? 'is choosing what to swap'
                : 'is thinking'}…${left == null ? '' : ' ${left}s'}';
    } else if (c.handPlayer(0)?.folded ?? false) {
      text = 'You folded. Next hand soon…';
    } else {
      text = '';
    }
    if (_canPre) {
      return SizedBox(
        height: 60,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Toon.text(13, color: Toon.muted),
            ),
            const SizedBox(height: 4),
            _preActions(),
          ],
        ),
      );
    }
    return SizedBox(
      height: 60,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // (On its side the two buttons take the row; the seat's own "…"
          // says who's thinking.)
          if (!(c.canHurry && c.canAutoSkip && !AutoSkip.shown(context) && SidePanel.of(context)))
            Flexible(
              child: Text(
                text,
                maxLines: 2,
                textAlign: TextAlign.center,
                style: Toon.text(17, color: Toon.muted),
              ),
            ),
          // Bots take their time; this hurries them along.
          if (c.canHurry && !(c.canAutoSkip && AutoSkip.shown(context))) ...[
            const SizedBox(width: 10),
            ToonButton(
              key: const Key('hurry'),
              color: Toon.yellow,
              radius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              tooltip: 'Hurry the bots up',
              onPressed: c.hurry,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.fast_forward_rounded, size: 20),
                  const SizedBox(width: 4),
                  Text('Skip', style: Toon.text(15, weight: FontWeight.w700)),
                ],
              ),
            ),
            if (c.canAutoSkip) ...[
              const SizedBox(width: 8),
              AutoSkipButton(
                size: 15,
                onChanged: (on) {
                  if (on) c.hurry();
                },
              ),
            ],
          ],
        ],
      ),
    );
  }

  void _keepAll() {
    c.unpickSwaps();
    c.swapPicked();
  }

  /// Five-card draw, your swap: Keep all, or Swap with how many.
  Widget _swapButtons() {
    final n = c.swapPicks.length;
    final stacked = SidePanel.of(context);
    final keep = ToonButton(
      key: const Key('keep all'),
      color: n == 0 ? Toon.green : Toon.card,
      tooltip: Desktop.keyTip(null, n == 0 ? 'Enter or K' : 'K'),
      onPressed: _keepAll,
      child: const Text('Keep all', maxLines: 1),
    );
    final swap = ToonButton(
      key: const Key('swap'),
      color: Toon.green,
      tooltip: Desktop.keyTip(null, 'Enter; 1 to 5 pick cards'),
      onPressed: n == 0 ? null : c.swapPicked,
      child: Text(n == 0 ? 'Swap' : 'Swap $n', maxLines: 1),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              'Tap the cards you want to swap',
              key: const Key('swap hint'),
              style: Toon.text(14, weight: FontWeight.w600, color: Toon.muted),
            ),
          ),
        ),
        if (stacked) ...[
          swap,
          const SizedBox(height: 8),
          keep,
        ] else
          Row(
            children: [
              Expanded(child: keep),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: swap),
            ],
          ),
      ],
    );
  }

  Widget _buttons() {
    final h = c.hand!;
    final legal = h.legalMoves();
    if (legal.swap) return _swapButtons();
    final me = c.handPlayer(0)!;
    final callAll = !legal.canCheck && legal.callAmount >= me.stack;
    final onlyAllIn = legal.canRaise && legal.minRaiseTo >= legal.maxRaiseTo;
    final raiseWord = legal.isBet ? 'Bet' : 'Raise';
    // In the landscape side panel the three stack, under your thumb.
    final stacked = SidePanel.of(context);
    Widget slot(Widget b) => stacked ? b : Expanded(child: b);
    final gap = stacked ? const SizedBox(height: 8) : const SizedBox(width: 8);
    final buttons = [
      slot(
        ToonButton(
          key: const Key('fold'),
          color: Toon.red,
          tooltip: Desktop.keyTip(null, 'F'),
          onPressed: () => _act(const Move.fold()),
          child: const Text('Fold'),
        ),
      ),
      gap,
      slot(
        ToonButton(
          key: const Key('call'),
          color: legal.canCheck ? Toon.blue : Toon.green,
          tooltip: Desktop.keyTip(null, 'C'),
          onPressed: () => _act(legal.canCheck ? const Move.check() : const Move.call()),
          child: Text(
            legal.canCheck
                ? 'Check'
                : (callAll
                      ? 'All-in ${chips(legal.callAmount)}'
                      : '${_toPlay(h) ? 'Play' : 'Call'} ${chips(legal.callAmount)}'),
            maxLines: 1,
          ),
        ),
      ),
      gap,
      slot(
        ToonButton(
          key: const Key('raise'),
          color: Toon.orange,
          tooltip: Desktop.keyTip(null, onlyAllIn ? 'R or A' : 'R; A for all-in'),
          onPressed: !legal.canRaise
              ? null
              : onlyAllIn
              ? () => _act(Move.raiseTo(legal.maxRaiseTo))
              : () => setState(() {
                  _raising = true;
                  _amount = _amount.clamp(legal.minRaiseTo, legal.maxRaiseTo);
                }),
          child: Text(onlyAllIn ? 'All-in' : '$raiseWord…', maxLines: 1),
        ),
      ),
    ];
    final row = stacked
        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: buttons.reversed.toList())
        : Row(children: buttons);
    final side = SidePanel.of(context);
    final wanted = AccountScope.maybeRead(context)?.pokerOdds ?? true;
    // Extra Hard: said once, over the first hand; then nothing.
    if (wanted && c.fromMemory) {
      return c.handNumber > 1
          ? row
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: Center(child: NoHelpNote('Odds are off at Extra Hard')),
                ),
                row,
              ],
            );
    }
    final odds = wanted ? oddsLine(c, short: side) : null;
    if (odds == null) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: _oneLineIf(
            side,
            Text(
              odds,
              key: const Key('odds'),
              textAlign: TextAlign.center,
              style: Toon.text(13, weight: FontWeight.w600, color: Toon.muted),
            ),
          ),
        ),
        row,
      ],
    );
  }

  static Widget _oneLineIf(bool side, Widget child) =>
      side ? FittedBox(fit: BoxFit.scaleDown, child: child) : child;

  Widget _raisePanel() {
    final h = c.hand!;
    final legal = h.legalMoves();
    final bb = h.bigBlind;
    int clampTo(num v) => v.round().clamp(legal.minRaiseTo, legal.maxRaiseTo);
    // Pot-sized raise: call, then raise by the pot after the call.
    int potFraction(double f) {
      final to = h.currentBet + f * (h.pot + legal.callAmount);
      return clampTo((to / h.smallBlind).round() * h.smallBlind);
    }

    void set(int v) => setState(() => _amount = clampTo(v));
    final allIn = _amount >= legal.maxRaiseTo;
    final word = legal.isBet ? 'Bet' : 'Raise to';

    Widget quick(String label, int value) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: ToonButton(
          key: Key('quick $label'),
          color: _amount == value ? Toon.yellow : Toon.card,
          padding: const EdgeInsets.symmetric(vertical: 8),
          onPressed: () => set(value),
          child: Text(label, style: Toon.text(14), maxLines: 1),
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            ToonButton(
              repeat: true,
              color: Toon.card,
              tooltip: Desktop.keyTip(null, '↓'),
              onPressed: _amount > legal.minRaiseTo ? () => set(_amount - bb) : null,
              child: const Icon(Icons.remove_rounded, size: 26),
            ),
            Expanded(
              // A mouse wheel over the amount: up and down a big blind.
              child: WheelStep(
                onUp: () => set(_amount + bb),
                onDown: () => set(_amount - bb),
                child: Column(
                  children: [
                    Text(allIn ? 'All-in' : word, style: Toon.text(14, color: Toon.muted)),
                    Text(chips(_amount), style: Toon.text(30, weight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
            ToonButton(
              repeat: true,
              color: Toon.card,
              tooltip: Desktop.keyTip(null, '↑'),
              onPressed: _amount < legal.maxRaiseTo ? () => set(_amount + bb) : null,
              child: const Icon(Icons.add_rounded, size: 26),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            quick('Min', legal.minRaiseTo),
            quick('½ Pot', potFraction(0.5)),
            quick('Pot', potFraction(1)),
            quick('All-in', legal.maxRaiseTo),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            ToonButton(
              color: Toon.card,
              tooltip: Desktop.keyTip(null, 'Esc'),
              onPressed: () => setState(() => _raising = false),
              child: const Icon(Icons.arrow_back_rounded),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ToonButton(
                key: const Key('confirm raise'),
                color: allIn ? Toon.red : Toon.orange,
                tooltip: Desktop.keyTip(null, 'Enter; ↑ ↓ change it'),
                onPressed: () => _act(Move.raiseTo(_amount)),
                child: Text(allIn ? 'All-in ${chips(_amount)}' : '$word ${chips(_amount)}'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Your turn's clock (online): a bar running down and the seconds.
class _TurnClock extends StatelessWidget {
  const _TurnClock({required this.left, required this.of, this.thin = false});

  final int left;
  final int of;
  final bool thin;

  @override
  Widget build(BuildContext context) {
    final urgent = left <= 10;
    final color = urgent ? Toon.red : Toon.yellow;
    final label = Text(
      '${left}s',
      textAlign: TextAlign.right,
      style: Toon.text(thin ? 12 : 15, weight: FontWeight.w700, color: urgent ? Toon.red : Toon.fg),
    );
    return Row(
      key: const Key('turn clock'),
      children: [
        Expanded(
          child: Container(
            height: thin ? 7 : 10,
            decoration: BoxDecoration(
              color: Toon.grey,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: Toon.ink, width: 1.5),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: TweenAnimationBuilder<double>(
                // Slides smoothly from one second to the next.
                tween: Tween(end: of <= 0 ? 0 : (left / of).clamp(0.0, 1.0)),
                duration: const Duration(seconds: 1),
                builder: (context, t, _) => FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: t,
                  child: ColoredBox(color: color),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 34,
          height: thin ? 9 : null,
          child: thin ? OverflowBox(maxHeight: 20, child: label) : label,
        ),
      ],
    );
  }
}

/// Next hand's countdown: the seconds in a white disc, a ring running out
/// round it. Readable on the green button in light and dark.
class _Countdown extends StatelessWidget {
  const _Countdown({required this.left, required this.of});

  final int left;
  final int of;

  @override
  Widget build(BuildContext context) => SizedBox(
    key: const Key('next hand countdown'),
    width: 32,
    height: 32,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Container(
          decoration: BoxDecoration(
            color: Toon.cardFace,
            shape: BoxShape.circle,
            border: Border.all(color: Toon.inkLight, width: 1.5),
          ),
        ),
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: of <= 0 ? 0 : (left / of).clamp(0.0, 1.0)),
              duration: const Duration(seconds: 1),
              builder: (context, t, _) => CircularProgressIndicator(
                value: t,
                strokeWidth: 3,
                color: Toon.red,
                backgroundColor: Colors.transparent,
              ),
            ),
          ),
        ),
        Text(
          '$left',
          style: Toon.text(14, weight: FontWeight.w700, color: Toon.inkLight),
        ),
      ],
    ),
  );
}
