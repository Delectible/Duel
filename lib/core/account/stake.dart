import 'package:flutter/material.dart';

import 'package:duel_engine/difficulty.dart';
import '../theme/sheet.dart';
import '../theme/toon.dart';
import '../session/bot_game_save.dart';
import 'account.dart';

/// The staking rules, in plain words (the preview's (i) and Settings).
/// The rules, in your currency's words.
List<String> stakeRules(CurrencyChoice currency) => [
  'Free games cost nothing and win nothing.',
  'Your stake is taken when the game starts.',
  'Win: you get your stake back plus stake × the number of opponents, times what '
      'the bots\' level pays: Easy 0.6, Normal 1.25, Hard 1.75, Extra Hard 2.5.',
  'A tie gives your stake back.',
  'Lose, or leave a game early, and the stake is gone.',
  'Out of ${currency.noun}? You can always stake 1 on credit against bots. It goes on '
      'your debt, which your winnings pay off first. No time limit.',
  'Online, everyone puts in the same stake, bots too, and the winner takes '
      'the whole pot (partners split it). Difficulty doesn\'t count online. If a '
      'bot wins, the pot goes to the bank. You need enough ${currency.noun} for the stake.',
];

/// The rules as a bulleted list.
class StakeRules extends StatelessWidget {
  const StakeRules({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final rule in stakeRules((AccountScope.maybeRead(context) ?? Account()).currency))
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 9,
                height: 9,
                margin: const EdgeInsets.only(top: 6, right: 10),
                decoration: BoxDecoration(
                  color: Toon.yellow,
                  shape: BoxShape.circle,
                  border: Border.all(color: Toon.ink, width: 2),
                ),
              ),
              Expanded(
                child: Text(rule, style: Toon.text(15, weight: FontWeight.w500)),
              ),
            ],
          ),
        ),
    ],
  );
}

/// "How staking works" as a sheet over the screen.
Future<void> showStakeRules(BuildContext context) => showToonSheet<void>(
  context,
  fit: true,
  builder: (context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        key: const Key('stake rules'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('How staking works', style: Toon.text(24, weight: FontWeight.w700)),
          const SizedBox(height: 12),
          const StakeRules(),
        ],
      ),
    ),
  ),
);

/// One game's stake: taken when the game starts (Play! / Play again),
/// settled once when it ends, or lost if you leave early.
class StakeTicket {
  StakeTicket({
    required this.account,
    required this.gameId,
    required this.stake,
    required this.opponents,
    required this.difficulty,
    this.paid,
  });

  final Account account;
  final String gameId;

  /// Already taken from the balance (0 = free play).
  final int stake;
  final int opponents;
  final Difficulty difficulty;

  /// Online: what the server paid out for an outcome, as a balance change
  /// (it moves the pips; the ticket only keeps the stats and the result).
  final int Function(Outcome outcome)? paid;

  /// The balance change once settled: +winnings, 0, or -stake.
  int? result;

  bool get settled => result != null;

  /// Left for later: the game goes on another time.
  bool kept = false;

  /// What a win would pay on top of the stake.
  int get winnings => Account.winnings(stake, opponents, difficulty);

  /// Settles once; later calls do nothing. Free games still count in stats.
  int settle(Outcome outcome) => result ??= account.settle(
    gameId: gameId,
    stake: stake,
    outcome: outcome,
    opponents: opponents,
    difficulty: difficulty,
    paid: paid?.call(outcome),
  );

  /// Settles once with a prize (tournaments, bosses): [prize] is all that
  /// comes back, the stake included.
  int settlePrize(int prize) => result ??= account.settlePrize(gameId: gameId, stake: stake, prize: prize);

  /// Leaving before the end counts as a loss.
  void forfeit() {
    if (settled) return;
    account.walkOut(gameId);
    settle(Outcome.loss);
  }

  /// Another game at the same stake (capped at what you can stake now).
  StakeTicket again() => _next = StakeTicket(
    account: account,
    gameId: gameId,
    stake: account.placeStake(stake),
    opponents: opponents,
    difficulty: difficulty,
  );

  StakeTicket? _next;

  /// The game being played now: this one, or the last [again].
  StakeTicket get latest => _next?.latest ?? this;
}

/// What leaving a game now costs, in plain words.
String leaveCost(StakeTicket ticket, {bool online = false}) => ticket.stake > 0 && !ticket.settled
    ? "Leaving now counts as a loss: you'll lose your ${ticket.account.money(ticket.stake)} stake."
    : online
    ? 'Leaving now counts as a loss.'
    : "This game won't count.";

/// "Stake 10 pips" for a game's top bar.
class StakeBadge extends StatelessWidget {
  const StakeBadge(this.ticket, {super.key});

  final StakeTicket ticket;

  @override
  Widget build(BuildContext context) => ticket.stake == 0
      ? const SizedBox.shrink()
      : Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: Toon.box(Toon.yellow, radius: 10, shadow: 2),
          child: Text(
            'Stake ${ticket.account.money(ticket.stake)}',
            style: Toon.text(13, weight: FontWeight.w700, color: Toon.inkLight),
          ),
        );
}

/// The money line on a game-over card: "+45 pips", "−10 pips", "Free game".
class StakeResult extends StatelessWidget {
  const StakeResult(this.ticket, {super.key, this.on});

  final StakeTicket ticket;

  /// On this colour (a win's gold band): in ink, where green and grey
  /// wouldn't read.
  final Color? on;

  @override
  Widget build(BuildContext context) {
    final r = ticket.result ?? 0;
    final money = ticket.account.money(r.abs());
    final (text, color) = ticket.stake == 0 && r <= 0
        ? ('Free game: no stake, no winnings', Toon.muted)
        : r > 0
        ? ('+$money', Toon.green)
        : r < 0
        ? ('−$money', Toon.red)
        : ('Stake back: ${ticket.account.money(ticket.stake)}', Toon.muted);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.5, end: 1),
      duration: Motion.of(const Duration(milliseconds: 500)),
      curve: Curves.elasticOut,
      builder: (context, s, child) => Transform.scale(scale: s, child: child),
      child: Text(
        text,
        key: const Key('stake result'),
        textAlign: TextAlign.center,
        style: Toon.text(
          ticket.stake == 0 && r <= 0 ? 13 : 24,
          weight: FontWeight.w800,
          color: on == null ? color : Toon.on(on!),
        ),
      ),
    );
  }
}

/// A yes / no question in the app's look (leaving, ending a game).
Future<bool> askToon(
  BuildContext context, {
  required String title,
  required String body,
  String no = 'Stay',
  String yes = 'Leave',
}) async => await _ask(context, title: title, body: body, no: no, yes: yes) == true;

/// Yes (true), no (false), [later] (null, or closed: false).
Future<bool?> _ask(
  BuildContext context, {
  required String title,
  required String body,
  required String no,
  required String yes,
  String? later,
}) async {
  final answer = await showToonDialog<String>(
    context: context,
    builder: (context) => Dialog(
      backgroundColor: Colors.transparent,
      child: ToonBox(
        color: Toon.paper,
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: Toon.text(22, weight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              body,
              textAlign: TextAlign.center,
              style: Toon.text(16, weight: FontWeight.w500),
            ),
            const SizedBox(height: 16),
            if (later != null) ...[
              SizedBox(
                width: double.infinity,
                child: ToonButton(
                  key: const Key('keep for later'),
                  color: Toon.green,
                  onPressed: () => Navigator.pop(context, 'later'),
                  child: FittedBox(child: Text(later, maxLines: 1)),
                ),
              ),
              const SizedBox(height: 10),
            ],
            Row(
              children: [
                Expanded(
                  child: ToonButton(
                    key: const Key('stay'),
                    color: Toon.card,
                    onPressed: () => Navigator.pop(context, 'no'),
                    child: FittedBox(child: Text(no, maxLines: 1)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ToonButton(
                    key: const Key('leave'),
                    color: Toon.red,
                    onPressed: () => Navigator.pop(context, 'yes'),
                    child: FittedBox(child: Text(yes, maxLines: 1)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  return switch (answer) {
    'yes' => true,
    'later' => null,
    _ => false,
  };
}

/// The leave-game question; with a stake it says what leaving costs. A
/// game against bots can be kept for later instead ([canKeep]: a game that
/// keeps itself, like the lounge's; else its [BotGameSlot]): home offers
/// it again, stake and all.
Future<bool> confirmLeave(
  BuildContext context,
  StakeTicket ticket, {
  String? online,
  bool canKeep = false,
}) async {
  final cost = leaveCost(ticket, online: online != null);
  final keeps =
      canKeep ||
      (online == null &&
          !ticket.settled &&
          BotGameSlot.of(context) != null &&
          ticket.account.botGame?['game'] == ticket.gameId);
  final leave = await _ask(
    context,
    title: 'Leave the game?',
    body: online != null
        ? '$online $cost'
        : keeps
        ? 'Keep it, and it waits on the home screen just as it is. ${ticket.stake > 0 ? 'End it, and you lose your '
                        '${ticket.account.money(ticket.stake)} stake.' : ''}'
              .trim()
        : cost,
    no: 'Stay',
    yes: keeps ? 'End it' : 'Leave',
    later: keeps ? 'Keep for later' : null,
  );
  // Kept: gone from the table, nothing settled.
  if (leave == null) {
    ticket.kept = true;
    if (!canKeep) ticket.account.keepBotGame(ticket.gameId);
    return true;
  }
  if (leave) ticket.forfeit();
  return leave;
}
