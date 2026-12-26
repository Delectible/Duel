import 'package:flutter/material.dart';

import 'package:duel_engine/poker/poker_hand.dart' show PokerVariant;
import 'package:duel_engine/poker/tournament.dart';

import '../../../core/account/account.dart';
import '../../../core/account/stake.dart';
import '../../../core/avatars/faces.dart';
import '../../../core/online/doing.dart';
import '../../../core/sound/sound.dart';
import 'package:duel_engine/difficulty.dart';

import '../../../core/table/table_bits.dart';
import '../../../core/theme/toon.dart';
import '../../../features/party/party_call.dart';
import '../ui/final_table.dart';
import '../ui/lounge_games.dart';
import '../ui/poker_screen.dart';
import 'lounge_modes.dart';

/// Opens a lounge game: a new one ([stake] taken now), or the saved one.
/// Bots only: in a party it asks, then leaves the party first.
Future<void> openLoungeGame(
  BuildContext context,
  LoungeGame game, {
  int? stake,
  double pace = 1,
  int? seed,
}) async {
  if (!await playWithoutParty(context) || !context.mounted) return;
  final account = AccountScope.read(context);
  final ticket = stake == null
      ? null
      : StakeTicket(
          account: account,
          gameId: game.gameId,
          stake: account.placeStake(stake),
          opponents: game.finale ? game.bots : (game.boss != null ? 3 : tournamentPlayers - 1),
          difficulty: game.finale ? Difficulty.hard : game.boss?.tableDifficulty ?? game.tier!.difficulty,
        );
  if (game.tier == TournamentTier.freeroll && game.saved == null) account.enterFreeroll();
  Sound.play(Sfx.tap, gain: 0.6);
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => DoingMark(
        doing: const DoingNow('bot', game: 'holdem'),
        child: PokerScreen.lounge(lounge: game, stake: ticket, pace: pace, seed: seed),
      ),
    ),
  );
}

/// The Tournament page: pick a buy-in.
class TournamentScreen extends StatelessWidget {
  const TournamentScreen({super.key, this.pace = 1, this.seed});

  final double pace;

  /// Fixed shuffles (tests).
  final int? seed;

  @override
  Widget build(BuildContext context) => LoungeModeScreen(
    mode: LoungeMode.tournament,
    play: _Tiers(pace: pace, seed: seed),
  );
}

/// The Boss Tables page: the ladder.
class BossTablesScreen extends StatelessWidget {
  const BossTablesScreen({super.key, this.pace = 1, this.seed});

  final double pace;

  /// Fixed shuffles (tests).
  final int? seed;

  @override
  Widget build(BuildContext context) => LoungeModeScreen(
    mode: LoungeMode.bosses,
    play: _Ladder(pace: pace, seed: seed),
  );
}

TextStyle _text(double size, {FontWeight weight = FontWeight.w600, Color color = Lounge.cream}) =>
    TextStyle(fontFamily: 'Fredoka', fontSize: size, fontWeight: weight, color: color, height: 1.3);

/// A row to pick: a face or icon, name and details, and its button (or why
/// not).
class _Row extends StatelessWidget {
  const _Row({
    required this.id,
    required this.leading,
    required this.name,
    required this.lines,
    required this.button,
    required this.onPlay,
    this.locked = false,
    this.done = false,
    this.color = Lounge.gold,
    this.background = Lounge.night,
  });

  final String id;
  final Widget leading;
  final String name;
  final List<String> lines;
  final String button;
  final VoidCallback? onPlay;
  final bool locked, done;
  final Color color, background;

  /// The Final Table's row: its own red.
  bool get finale => color == FinaleColors.blood;

  @override
  Widget build(BuildContext context) => Container(
    key: Key('lounge row $id'),
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: done ? Lounge.gold : color.withValues(alpha: locked ? 0.25 : 0.6), width: 2),
    ),
    child: Row(
      children: [
        Opacity(opacity: locked ? 0.45 : 1, child: leading),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The trophy follows the name, wrapped or not.
              Text.rich(
                TextSpan(
                  text: name,
                  children: [
                    if (done)
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Icon(
                            Icons.emoji_events_rounded,
                            size: 18,
                            color: color == FinaleColors.blood ? FinaleColors.ember : Lounge.gold,
                          ),
                        ),
                      ),
                  ],
                ),
                style: _text(17, weight: FontWeight.w700, color: locked ? Lounge.dim : Lounge.lamp),
              ),
              for (final l in lines)
                Text(
                  l,
                  style: _text(13, weight: FontWeight.w500, color: Lounge.dim),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 120),
          // Can't play it now: why, in words (a grey button doesn't read).
          child: onPlay == null
              ? Text(
                  button,
                  key: Key('play $id'),
                  textAlign: TextAlign.center,
                  style: _text(13, weight: FontWeight.w700, color: locked ? Lounge.dim : Lounge.lamp),
                )
              : ToonButton(
                  key: Key('play $id'),
                  color: finale ? FinaleColors.blood : Lounge.gold,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  onPressed: onPlay,
                  child: Text(
                    button,
                    textAlign: TextAlign.center,
                    style: _text(14, weight: FontWeight.w700, color: finale ? Lounge.cream : Lounge.night),
                  ),
                ),
        ),
      ],
    ),
  );
}

class _Tiers extends StatefulWidget {
  const _Tiers({required this.pace, this.seed});

  final double pace;
  final int? seed;

  @override
  State<_Tiers> createState() => _TiersState();
}

class _TiersState extends State<_Tiers> {
  var _variant = PokerVariant.holdem;

  double get pace => widget.pace;
  int? get seed => widget.seed;

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final busy = account.loungeGame('tournament') != null;
    final mainOpen = account.tourneyRecord(TournamentTier.regular.name).cashes > 0;
    return Column(
      key: const Key('tournament tiers'),
      children: [
        ContinueLoungeGame('tournament', pace: pace),
        // Hold'em or five-card draw: the same switch as the Sit & Go's.
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: ToonSegmented<PokerVariant>(
            values: PokerVariant.values,
            value: _variant,
            keyOf: (v) => Key('poker ${v.name}'),
            label: (v) => v.short,
            onChanged: (v) => setState(() => _variant = v),
          ),
        ),
        for (final tier in TournamentTier.values)
          () {
            final rec = account.tourneyRecord(tier.name);
            final locked = tier == TournamentTier.main && !mainOpen;
            final today = tier == TournamentTier.freeroll && account.freerollPlayed;
            final short = account.balance < tier.buyIn;
            final why = locked
                ? 'Cash in a Regular first'
                : busy
                ? 'Finish your game first'
                : today
                ? 'Back tomorrow'
                : short
                ? 'Not enough ${account.currency.noun}'
                : null;
            return _Row(
              id: tier.name,
              color: Lounge.sky,
              locked: locked,
              done: rec.wins > 0,
              leading: Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: Lounge.sky,
                  shape: BoxShape.circle,
                  border: Border.all(color: Lounge.night, width: 2.5),
                ),
                child: const Icon(Icons.emoji_events_rounded, color: Lounge.night),
              ),
              name: tier.label,
              lines: [
                '${tier.buyIn == 0 ? 'Free' : 'Buy-in ${account.money(tier.buyIn)}'} · pool ${account.money(tier.pool)}',
                'Top 3: ${[for (var p = 1; p <= 3; p++) account.money(Tournament.prize(tier.pool, p))].join(' / ')}',
                if (rec.played > 0)
                  'Played ${rec.played} · in the money ${rec.cashes} · best ${_ordinal(rec.best)}'
                else if (tier == TournamentTier.freeroll)
                  'Once a day'
                else if (locked)
                  'Unlocks once you finish top 3 in a Regular',
              ],
              button: why ?? (tier.buyIn == 0 ? 'Play free' : 'Buy in'),
              onPlay: why != null
                  ? null
                  : () => openLoungeGame(
                      context,
                      LoungeGame.tournament(tier, variant: _variant),
                      stake: tier.buyIn,
                      pace: pace,
                      seed: seed,
                    ),
            );
          }(),
      ],
    );
  }
}

/// The Final Table's colours: near-black plum, blood red.
abstract final class FinaleColors {
  static const plum = Color(0xFF1C1022);
  static const blood = Color(0xFFD0414F);
  static const ember = Color(0xFFFF8A80);
}

class _Ladder extends StatefulWidget {
  const _Ladder({required this.pace, this.seed});

  final double pace;
  final int? seed;

  @override
  State<_Ladder> createState() => _LadderState();
}

class _LadderState extends State<_Ladder> {
  final _finale = GlobalKey();

  double get pace => widget.pace;
  int? get seed => widget.seed;

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final busy = account.loungeGame('bosses') != null;
    final finale = FinalTable.open(account.bossesBeaten);
    return Column(
      key: const Key('boss ladder'),
      children: [
        ContinueLoungeGame('bosses', pace: pace),
        // Just unlocked: a word of warning (once), pointing the way.
        if (finale && !account.sawTip(FinalTable.tip))
          _FinaleTip(
            onOk: () {
              // Seen (tips don't tell the account's listeners): gone, and
              // the way down to the table.
              setState(() => account.tipShown(FinalTable.tip));
              WidgetsBinding.instance.addPostFrameCallback((_) {
                final row = _finale.currentContext;
                if (row != null && row.mounted) {
                  Scrollable.ensureVisible(row, duration: const Duration(milliseconds: 500), alignment: 0.5);
                }
              });
            },
          ),
        for (final b in Boss.ladder)
          () {
            final rec = account.rivalRecord(b.name);
            final beaten = account.bossesBeaten > b.rung;
            final locked = b.rung > account.bossesBeaten;
            final short = account.balance < b.stake;
            final why = locked
                ? 'Locked'
                : busy
                ? 'Finish your game first'
                : short
                ? 'Not enough ${account.currency.noun}'
                : null;
            return _Row(
              id: 'boss ${b.rung}',
              color: Lounge.ruby,
              locked: locked,
              done: beaten,
              leading: Face(b.rival.persona, size: 46),
              name: '${b.rung + 1}. ${b.name}',
              lines: [
                b.habit,
                'Stake ${account.money(b.stake)} · beat them for ${account.money(b.prize)}',
                if (rec.wins + rec.losses > 0)
                  'You ${rec.wins}–${rec.losses} ${b.name}'
                else if (locked)
                  'Beat ${Boss.ladder[b.rung - 1].name} to unlock',
              ],
              button: why ?? (beaten ? 'Rematch' : 'Challenge'),
              onPlay: why != null
                  ? null
                  : () => openLoungeGame(context, LoungeGame.boss(b), stake: b.stake, pace: pace, seed: seed),
            );
          }(),
        if (finale)
          () {
            final rec = account.rivalRecord(FinalTable.record);
            final why = busy
                ? 'Finish your game first'
                : account.balance < FinalTable.stake
                ? 'Not enough ${account.currency.noun}'
                : null;
            return KeyedSubtree(
              key: _finale,
              child: _Row(
                id: 'finale',
                color: FinaleColors.blood,
                background: FinaleColors.plum,
                done: rec.wins > 0,
                leading: const _BossCrowd(),
                name: FinalTable.name,
                lines: [
                  'All five bosses at once, ${chips(FinalTable.bossStack)} chips each to your 1,500. '
                      'Last one standing wins.',
                  'Stake ${account.money(FinalTable.stake)} · win it for ${account.money(FinalTable.prize)}',
                  if (rec.wins + rec.losses > 0)
                    'Tried ${rec.wins + rec.losses} · won ${rec.wins}'
                  else
                    'They have been expecting you.',
                ],
                button: why ?? (rec.wins > 0 ? 'Rematch' : 'Sit down'),
                onPlay: why != null
                    ? null
                    : () => openLoungeGame(
                        context,
                        const LoungeGame.finale(),
                        stake: FinalTable.stake,
                        pace: pace,
                        seed: seed,
                      ),
              ),
            );
          }(),
      ],
    );
  }
}

/// The five bosses huddled together (the Final Table's face).
class _BossCrowd extends StatelessWidget {
  const _BossCrowd();

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 46,
    height: 46,
    child: Stack(
      children: [
        for (final (k, at) in const [
          Offset(0, 0),
          Offset(22, 0),
          Offset(0, 22),
          Offset(22, 22),
          Offset(11, 11),
        ].indexed)
          Positioned(left: at.dx, top: at.dy, child: Face(Boss.ladder[k].rival.persona, size: 24)),
      ],
    ),
  );
}

/// The note once the Final Table unlocks: something is waiting below.
class _FinaleTip extends StatelessWidget {
  const _FinaleTip({required this.onOk});

  final VoidCallback onOk;

  @override
  Widget build(BuildContext context) => Pop(
    child: Container(
      key: const Key('finale tip'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
        color: FinaleColors.plum,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: FinaleColors.blood, width: 2.5),
        boxShadow: const [BoxShadow(color: Lounge.night, offset: Offset(0, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.local_fire_department_rounded, color: FinaleColors.blood, size: 30),
              const SizedBox(width: 10),
              Expanded(
                child: Text(FinalTable.unlocked, style: _text(15, color: Lounge.cream)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ToonButton(
            key: const Key('intro ok'),
            color: FinaleColors.blood,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            onPressed: onOk,
            child: Text(
              'Gulp. Show me',
              style: _text(14, weight: FontWeight.w700, color: Lounge.cream),
            ),
          ),
        ],
      ),
    ),
  );
}

/// "Continue" for the lounge game left mid-way (the app closed): on the
/// lounge and on its mode's page.
class ContinueLoungeGame extends StatelessWidget {
  const ContinueLoungeGame(this.kind, {super.key, this.pace = 1});

  /// `bosses` or `tournament`: each page offers its own only.
  final String kind;

  final double pace;

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final game = LoungeGame.fromSave(account.loungeGame(kind));
    if (game == null) return const SizedBox.shrink();
    final left = game.tier != null && game.saved != null ? Tournament.fromJson(game.saved!).left : null;
    return Container(
      key: const Key('lounge continue'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Lounge.felt,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Lounge.gold, width: 2.5),
        boxShadow: const [BoxShadow(color: Lounge.night, offset: Offset(0, 4))],
      ),
      child: Row(
        children: [
          if (game.boss case final b?)
            Face(b.rival.persona, size: 44)
          else if (game.finale)
            const _BossCrowd()
          else
            const Icon(Icons.emoji_events_rounded, color: Lounge.gold, size: 40),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Game in progress', style: _text(13, color: Lounge.lamp)),
                Text(
                  game.boss != null ? 'vs ${game.label}' : game.label,
                  style: _text(17, weight: FontWeight.w700),
                ),
                if (left != null) Text('$left players left', style: _text(13, color: Lounge.dim)),
              ],
            ),
          ),
          ToonButton(
            key: const Key('continue lounge game'),
            color: Lounge.gold,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            onPressed: () => openLoungeGame(context, game, pace: pace),
            child: Text(
              'Continue',
              style: _text(15, weight: FontWeight.w700, color: Lounge.night),
            ),
          ),
        ],
      ),
    );
  }
}

/// The trophy shelf: a trophy for each boss beaten and each tournament
/// you've finished in the money (gold, silver, bronze: your best).
class TrophyShelf extends StatelessWidget {
  const TrophyShelf({super.key});

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    Widget slot({required Widget child, required String label, required bool lit, Key? key}) => SizedBox(
      key: key,
      width: 64,
      child: Column(
        children: [
          Opacity(opacity: lit ? 1 : 0.3, child: child),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 2,
            textAlign: TextAlign.center,
            style: _text(10, weight: FontWeight.w600, color: lit ? Lounge.lamp : Lounge.dim),
          ),
        ],
      ),
    );
    Color medal(int best) => switch (best) {
      1 => Lounge.gold,
      2 => Lounge.silver,
      3 => Lounge.bronze,
      _ => Lounge.dim,
    };
    return Container(
      key: const Key('trophy shelf'),
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
      decoration: BoxDecoration(
        color: Lounge.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Lounge.gold.withValues(alpha: 0.55), width: 2),
        boxShadow: const [BoxShadow(color: Lounge.night, offset: Offset(0, 4))],
      ),
      child: Column(
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 4,
            runSpacing: 8,
            children: [
              for (final b in Boss.ladder)
                slot(
                  key: Key('trophy ${b.rung}'),
                  lit: account.bossesBeaten > b.rung,
                  label: b.name,
                  child: Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      Face(b.rival.persona, size: 40),
                      if (account.bossesBeaten > b.rung)
                        const Icon(Icons.emoji_events_rounded, size: 18, color: Lounge.gold),
                    ],
                  ),
                ),
              // The Final Table: only once it's open.
              if (FinalTable.open(account.bossesBeaten))
                () {
                  final won = account.rivalRecord(FinalTable.record).wins > 0;
                  return slot(
                    key: const Key('trophy finale'),
                    lit: won,
                    label: won ? FinalTable.title : 'Final Table',
                    child: Icon(
                      Icons.workspace_premium_rounded,
                      size: 40,
                      color: won ? FinaleColors.ember : Lounge.dim,
                    ),
                  );
                }(),
              for (final t in TournamentTier.values)
                () {
                  final best = account.tourneyRecord(t.name).best;
                  final cashed = best >= 1 && best <= 3;
                  return slot(
                    key: Key('trophy ${t.name}'),
                    lit: cashed,
                    label: t.label,
                    child: Icon(
                      Icons.emoji_events_rounded,
                      size: 40,
                      color: cashed ? medal(best) : Lounge.dim,
                    ),
                  );
                }(),
            ],
          ),
          // A plank under the trophies.
          Container(
            height: 6,
            margin: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(color: Lounge.wood, borderRadius: BorderRadius.circular(3)),
          ),
        ],
      ),
    );
  }
}

String _ordinal(int n) => switch (n) {
  1 => '1st',
  2 => '2nd',
  3 => '3rd',
  _ => '${n}th',
};
