import 'package:duel/core/theme/desktop.dart';
import '../../../core/session/bot_game_save.dart';
import 'dart:math';

import 'package:duel_engine/bank/bank.dart';
import 'package:duel_engine/difficulty.dart';
import '../../../core/session/auto_skip.dart';
import 'package:flutter/material.dart';

import '../../../core/account/account.dart';
import '../../../core/account/stake.dart';
import '../../../core/help/game_guide.dart';
import '../../../core/online/online_link.dart';
import '../../../core/recap/player_card.dart';
import '../../../core/table/table_bits.dart';
import '../bank_notes.dart';
import '../../../core/theme/toon.dart';
import 'bank_bits.dart';
import 'bank_controller.dart';
import 'package:flutter/services.dart';
import '../../../core/web/desktop.dart';

const bankGuide = [
  GuideStage(
    'roll',
    'Rolling',
    'Players take turns rolling two dice, and every roll goes into the bank, which everyone shares. Bots roll by '
        'themselves; on your turn, swipe up on the table (or tap it) to throw the dice.',
    icon: Icons.casino_rounded,
  ),
  GuideStage(
    'safe',
    'The safe rolls',
    'The first three rolls of a round are safe: a 7 adds 70, doubles add their total like any roll.',
    icon: Icons.shield_rounded,
  ),
  GuideStage(
    'danger',
    'The danger zone',
    'From the fourth roll on, doubles double the whole bank, but a 7 ends the round and anyone still in gets '
        'nothing. One roll in six is a 7.',
    icon: Icons.warning_rounded,
  ),
  GuideStage(
    'bank',
    'BANK!',
    'Tap BANK! any time you\'re in, even on someone else\'s roll, to add the bank to your score and sit the rest of '
        'the round out. The round ends with a 7 or when everyone has banked.',
    icon: Icons.savings_rounded,
  ),
  GuideStage(
    'end',
    'Winning',
    'Highest score after the last round wins. A tie for the top is a tie: stakes go back.',
    icon: Icons.emoji_events_rounded,
  ),
];

/// Bank! against bots.
class BankScreen extends StatefulWidget {
  const BankScreen({
    super.key,
    required this.bots,
    required this.difficulty,
    this.rounds = 15,
    this.pace = 1,
    this.seed,
    this.stake,
  }) : link = null;

  /// With your party, online (inside an [OnlineGameFrame]).
  BankScreen.online({super.key, required OnlineLink this.link, required StakeTicket this.stake})
    : bots = link.n - 1,
      difficulty = Difficulty.normal,
      rounds = link.state['rounds'] as int? ?? 10,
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
  State<BankScreen> createState() => _BankScreenState();
}

class _BankScreenState extends State<BankScreen> {
  late final Account _account = AccountScope.maybeRead(context) ?? Account();
  late StakeTicket _ticket =
      widget.stake ??
      StakeTicket(
        account: _account,
        gameId: 'bank',
        stake: 0,
        opponents: widget.bots,
        difficulty: widget.difficulty,
      );

  /// A bot game: saved after every move (and maybe picked up again).
  late final BotGameSlot? _slot = widget.link == null ? BotGameSlot.of(context) : null;

  late final BankController _c = BankController(
    bots: widget.bots,
    difficulty: widget.difficulty,
    rounds: widget.rounds,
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
    if (_c.phase == BankPhase.over && !_ticket.settled) {
      final w = _c.game.winners;
      _ticket.settle(
        !w.contains(0)
            ? Outcome.loss
            : w.length == 1
            ? Outcome.win
            : Outcome.tie,
      );
    }
  }

  @override
  void dispose() {
    _slot?.stop();
    _c.dispose();
    super.dispose();
  }

  String? _stage() {
    final g = _c.game;
    if (_c.phase == BankPhase.over) return 'end';
    if (_c.canBank && !_c.yourRoll) return 'bank';
    return g.safe ? (g.rolls == 0 ? 'roll' : 'safe') : 'danger';
  }

  Future<void> _leave() async {
    final link = widget.link;
    if (link != null) return link.leave(context, _ticket, over: _c.phase == BankPhase.over);
    if (_c.phase == BankPhase.over || await confirmLeave(context, _ticket)) {
      if (mounted) Navigator.of(context).pop();
    }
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
                    title: 'Bank!',
                    subtitle: widget.link != null
                        ? 'Round ${_c.game.round} of ${_c.game.rounds} · with your party'
                        : 'Round ${_c.game.round} of ${_c.game.rounds} · ${widget.bots} ${widget.bots == 1 ? 'bot' : 'bots'} · ${widget.difficulty.label}',
                    onLeave: _leave,
                    ticket: _ticket,
                    guide: bankGuide,
                    stage: _stage,
                  ),
                  commentary: CommentaryStrip(
                    trailing: _c.link == null ? const AutoSkipPill() : null,
                    text: _c.commentary(),
                    yourMove: _c.yourRoll || _c.canBank,
                    leading: ScorePill(value: _c.game.scores[0], label: 'score'),
                  ),
                  table: _Table(c: _c),
                  // A keyboard: Space rolls, B banks.
                  controls: GameKeys(
                    keys: {
                      LogicalKeyboardKey.space: _c.yourRoll ? _c.roll : null,
                      LogicalKeyboardKey.keyB: _c.canBank ? _c.bank : null,
                    },
                    child: _Controls(c: _c),
                  ),
                ),
                if (_c.phase == BankPhase.over) Positioned.fill(child: _over(context)),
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
    final mine = g.scores[0], top = g.scores[w.first];
    return GameOverCard(
      face: _c.personas[w.contains(0) ? 0 : w.first],
      title: tie
          ? (w.contains(0) ? "It's a tie!" : 'A tie')
          : (won ? 'You won!' : '${_c.personas[w.first].name} won'),
      subtitle: won
          ? 'You banked $mine over ${g.rounds} rounds.'
          : tie
          ? '$top each${w.contains(0) ? ': your stake comes back.' : '. You banked $mine.'}'
          : '$top to your $mine.',
      ticket: _ticket,
      won: won,
      recap: _c.recap,
      onAgain: widget.link != null
          ? widget.link!.rematch
          : () {
              setState(() => _ticket = _ticket.again());
              _c.playAgain();
            },
      againLabel: widget.link?.rematchLabel ?? 'Play again',
      leaveLabel: widget.link == null ? 'Games' : 'Back to party',
      onLeave: widget.link == null ? () => Navigator.of(context).pop() : _leave,
    );
  }
}

/// The purple dice table: players along the top, the dice and the bank in
/// the middle.
class _Table extends StatelessWidget {
  const _Table({required this.c});

  final BankController c;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final g = c.game;
      final r = g.last;
      final wide = GameLayout.wide(context);
      final dice = min(box.maxWidth * 0.2, box.maxHeight * (wide ? 0.22 : 0.13)).clamp(48.0, 96.0);
      final reaction = !c.tumbling && r != null ? rollReaction(r) : null;
      // Shown as it was until the dice land.
      final stage = c.tumbling && r != null
          ? bankStageFor(r.before, safe: r.number - 1 < bankSafeRolls)
          : bankStage(g);
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: DramaBackdrop(stage: stage, child: const SizedBox.expand()),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: Toon.ink, width: Toon.outline),
                ),
              ),
            ),
          ),
          Positioned(
            left: 6,
            right: 6,
            top: 10,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var p = 0; p < g.players; p++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: _Player(c: c, p: p),
                    ),
                ],
              ),
            ),
          ),
          Positioned.fill(
            top: wide ? 110 : 130,
            child: SwipeToRoll(
              key: const Key('roll'),
              enabled: c.yourRoll,
              onRoll: c.roll,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      safetyChip(g),
                      SizedBox(height: dice * 0.45),
                      RollingDice(a: r?.a ?? 6, b: r?.b ?? 6, roll: c.rollId, size: dice, time: c.diceMs),
                      const SizedBox(height: 12),
                      Text(
                        'BANK',
                        style: Toon.text(15, weight: FontWeight.w700, color: Colors.white70),
                      ),
                      // The bank moves once the dice are down.
                      BankTotal(
                        value: c.tumbling ? (r?.before ?? 0) : g.bank,
                        size: (wide ? 46 : 58) * (1 + max(0, stage - 2) * 0.05),
                        color: bankStageInk(stage),
                        glow: stage >= 4,
                      ),
                      bankStageTag(stage),
                      Text(
                        g.rolls == 0 ? 'First roll coming' : 'Roll ${g.rolls}',
                        style: Toon.text(13, color: Colors.white70),
                      ),
                      const SizedBox(height: 10),
                      // Under the bank, in the same column, so it never covers it.
                      Opacity(
                        opacity: c.yourRoll ? 1 : 0,
                        child: SwipeHint(
                          'Swipe up to roll',
                          space: true,
                          key: ValueKey('hint${c.rollId}${c.yourRoll}'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (reaction != null && r!.kind == BankRollKind.bust && reaction.$3)
            Positioned.fill(
              child: Flash(key: ValueKey('flash${c.rollId}'), color: Toon.red),
            ),
          if (reaction != null)
            Positioned.fill(
              top: 100,
              child: IgnorePointer(
                child: RollPop(
                  key: ValueKey('pop${c.rollId}'),
                  text: reaction.$1,
                  color: reaction.$2,
                  big: reaction.$3,
                  shake: r!.kind == BankRollKind.bust,
                ),
              ),
            ),
          if (c.phase == BankPhase.roundOver)
            Positioned.fill(
              child: IgnorePointer(
                child: Align(
                  alignment: const Alignment(0, 0.85),
                  child: Pop(
                    child: ToonBox(
                      color: Toon.card,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      child: Text(
                        'Round ${g.round} done · next up: ${g.round + 1}',
                        style: Toon.text(16, weight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _Player extends StatelessWidget {
  const _Player({required this.c, required this.p});

  final BankController c;
  final int p;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final banked = g.banked[p];
    final rolling = g.roller == p && !g.roundOver && c.phase == BankPhase.rolling;
    final said = c.speech[p];
    return SizedBox(
      width: 74,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PlayerTap(
            table: _info(c),
            who: c.personas[p],
            you: c.isYou(p),
            bot: c.link == null ? p != 0 : c.link!.isBot(p),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    Opacity(
                      opacity: banked ? 0.75 : 1,
                      child: FaceRing(
                        c.personas[p],
                        size: 34,
                        color: rolling ? Toon.yellow : (banked ? Toon.green : null),
                      ),
                    ),
                    if (rolling)
                      const Positioned(
                        right: -6,
                        bottom: -4,
                        child: Icon(Icons.casino_rounded, size: 18, color: Colors.white),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                NamePlate(
                  c.isYou(p) ? 'You' : c.personas[p].name,
                  line: banked ? '+${g.bankedAt[p]}' : '${g.scores[p]}',
                  color: banked ? Toon.green : null,
                ),
              ],
            ),
          ),
          if (banked)
            Text(
              'total ${g.scores[p]}',
              style: Toon.text(12, weight: FontWeight.w700, color: Colors.white),
            ),
          if (said != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: SpeechBubble(said, key: ValueKey('say$p-${c.speechId}')),
            ),
        ],
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.c});

  final BankController c;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  c.yourRoll ? Icons.swipe_up_rounded : Icons.casino_rounded,
                  color: c.yourRoll ? Toon.green : Toon.muted,
                  size: 26,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: FittedBox(
                    child: Text(
                      c.yourRoll
                          ? 'Your roll'
                          : (c.isYou(c.game.roller) ? 'You roll' : '${_roller(c)} rolls'),
                      maxLines: 1,
                      style: Toon.text(18, weight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: ToonButton(
              key: const Key('bank'),
              color: Toon.yellow,
              tooltip: Desktop.keyTip(null, 'B'),
              onPressed: c.canBank ? c.bank : null,
              child: FittedBox(
                child: Text(
                  g.banked[0] && !c.watching
                      ? 'Banked ${g.bankedAt[0]}'
                      : (g.bank > 0 ? 'BANK! ${g.bank}' : 'BANK!'),
                  maxLines: 1,
                  style: Toon.text(18, weight: FontWeight.w700),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _roller(BankController c) => c.isYou(c.game.roller) ? 'You' : c.personas[c.game.roller].name;
}

/// The game, for a tap on a face ([PlayerTap]).
TableInfo _info(BankController c) => TableInfo(
  gameId: 'bank',
  title: 'Bank!',
  notes: const BankNotes(),
  difficulty: c.link != null ? null : c.difficulty,
  color: Toon.purple,
);
