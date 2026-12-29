import 'dart:math';

import 'package:flutter/material.dart';
import '../../../core/table/entrance.dart';
import '../../../core/theme/poker_room.dart';
import '../../tile_art.dart';

import 'package:duel_engine/poker/poker_hand.dart' show PokerVariant;
import 'package:duel_engine/poker/tournament.dart';

import '../../../core/account/account.dart';
import '../../../core/account/stake.dart';
import '../../../core/avatars/faces.dart';
import '../../../core/online/doing.dart';
import '../../../core/sound/sound.dart';
import '../../../core/table/felts.dart';
import 'package:duel_engine/difficulty.dart';

import '../../../core/table/table_bits.dart';
import '../../../core/theme/toon.dart';
import '../../../features/party/party_call.dart';
import '../ui/final_table.dart';
import '../ui/lounge_games.dart';
import '../ui/poker_screen.dart';
import 'lounge_modes.dart';
import 'lounge_room.dart';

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
    TableRoute<void>(
      game: 'holdem',
      color: game.finale ? Lounge.night : PokerRoom.mix(Toon.green, Toon.red),
      art: (_) => const LoungeArt(),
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
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final draw = account.poker == PokerVariant.draw;
    final busy = account.loungeGame(LoungeGame.slot('tournament', account.poker)) != null;
    final mainOpen = account.tourneyRecord(TournamentTier.regular.name).cashes > 0;
    return LoungeRoom(
      key: const Key('mode tournament'),
      alone: true,
      listKey: const Key('tournament tiers'),
      title: LoungeMode.tournament.name,
      line: LoungeMode.tournament.line,
      steps: LoungeMode.tournament.steps,
      onHow: () => openHow(context, LoungeMode.tournament),
      above: [ContinueLoungeGame('tournament', pace: pace)],
      offers: [
        for (final tier in TournamentTier.values)
          () {
            final rec = account.tourneyRecord(tier.name);
            final locked = tier == TournamentTier.main && !mainOpen;
            final today = tier == TournamentTier.freeroll && account.freerollPlayed;
            final why = locked
                ? 'Cash in a Regular first'
                : busy
                ? 'Finish your game first'
                : today
                ? 'Back tomorrow'
                : account.balance < tier.buyIn
                ? 'Not enough ${account.currency.noun}'
                : null;
            return LoungeOffer(
              key: Key('lounge row ${tier.name}'),
              playKey: Key('play ${tier.name}'),
              picture: LoungeHero(
                felt: (draw ? Felt.drawStakes : Felt.stakes)[tier.index + (tier.index == 2 ? 1 : 0)],
                hero: (size) => TrophyArt(
                  size: size,
                  color: const [Lounge.bronze, Lounge.silver, Lounge.gold][tier.index],
                ),
                company: Persona.bots(6, Random(31 + tier.index)),
                draw: draw,
              ),
              locked: locked,
              done: rec.wins > 0,
              name: tier.label,
              line: switch (tier) {
                TournamentTier.freeroll => 'Free to enter, once a day.',
                TournamentTier.regular => 'Something to lose this time.',
                TournamentTier.main => 'The big one.',
              },
              facts: [
                (
                  Icons.confirmation_number_rounded,
                  tier.buyIn == 0 ? 'Free' : 'Buy-in ${account.money(tier.buyIn)}',
                ),
                (Icons.emoji_events_rounded, 'First gets ${account.money(Tournament.prize(tier.pool, 1))}'),
                (Icons.smart_toy_rounded, '${tier.difficulty.label} bots'),
              ],
              footer: rec.played > 0
                  ? 'Played ${rec.played} · in the money ${rec.cashes} · best ${_ordinal(rec.best)}'
                  : null,
              button: why ?? (tier.buyIn == 0 ? 'Play free' : 'Buy in'),
              onPlay: why != null
                  ? null
                  : () => openLoungeGame(
                      context,
                      LoungeGame.tournament(tier, variant: account.poker),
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

/// The Boss Tables page: the ladder, and the After Hours one beside it once
/// it's yours ([late] picks which shows first; null: whichever you're on).
class BossTablesScreen extends StatefulWidget {
  const BossTablesScreen({super.key, this.pace = 1, this.seed, this.late});

  final bool? late;

  final double pace;

  /// Fixed shuffles (tests).
  final int? seed;

  @override
  State<BossTablesScreen> createState() => _BossTablesScreenState();
}

class _BossTablesScreenState extends State<BossTablesScreen> {
  final _finale = GlobalKey();

  /// The After Hours ladder is up.
  late bool? _late = widget.late;

  double get pace => widget.pace;
  int? get seed => widget.seed;

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final draw = account.poker == PokerVariant.draw;
    final busy = account.loungeGame(LoungeGame.slot('bosses', account.poker)) != null;
    final owned = account.hasAfterHours;
    final late = owned && (_late ?? account.bossesBeaten >= Boss.ladder.length);
    final ladder = late ? Boss.lateLadder : Boss.ladder;
    final up = late ? account.lateBossesBeaten : account.bossesBeaten;
    final finale = !late && FinalTable.open(account.bossesBeaten);
    return LoungeRoom(
      key: const Key('mode bosses'),
      alone: true,
      listKey: const Key('boss ladder'),
      title: LoungeMode.bosses.name,
      line: late ? LoungeMode.lateLine : LoungeMode.bosses.line,
      steps: LoungeMode.bosses.steps,
      onHow: () => openHow(context, LoungeMode.bosses, how: late ? LoungeMode.lateHow : null),
      above: [
        if (owned) ...[
          _LadderSwitch(late: late, onPick: (v) => setState(() => _late = v)),
          const SizedBox(height: 14),
        ],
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
      ],
      offers: [
        for (final b in ladder)
          () {
            final rec = account.rivalRecord(b.record);
            final beaten = up > b.rung;
            final locked = b.rung > up;
            final why = locked
                ? 'Beat ${ladder[b.rung - 1].name} first'
                : busy
                ? 'Finish your game first'
                : account.balance < b.stake
                ? 'Not enough ${account.currency.noun}'
                : null;
            return LoungeOffer(
              key: Key('lounge row ${late ? 'late' : 'boss'} ${b.rung}'),
              playKey: Key('play ${late ? 'late' : 'boss'} ${b.rung}'),
              // (The lamps are out.)
              background: late ? Lounge.night : null,
              picture: LoungeHero(
                felt: (draw ? Felt.drawStakes : Felt.stakes)[const [0, 1, 1, 2, 3][b.rung]],
                hero: (size) => Face(b.rival.persona, size: size),
                company: Persona.bots(2, Random((late ? 40 : 7) + b.rung)),
                draw: draw,
                pot: b.stake,
              ),
              locked: locked,
              done: beaten,
              name: b.name,
              line: draw ? b.drawHabit : b.habit,
              facts: [
                (Icons.toll_rounded, 'Stake ${account.money(b.stake)}'),
                (Icons.emoji_events_rounded, 'Win ${account.money(b.prize)}'),
              ],
              footer: rec.wins + rec.losses > 0 ? 'You ${rec.wins}–${rec.losses} ${b.name}' : null,
              button: why ?? (beaten ? 'Rematch' : 'Challenge'),
              onPlay: why != null
                  ? null
                  : () => openLoungeGame(
                      context,
                      LoungeGame.boss(b, variant: account.poker),
                      stake: b.stake,
                      pace: pace,
                      seed: seed,
                    ),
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
              child: LoungeOffer(
                key: const Key('lounge row finale'),
                playKey: const Key('play finale'),
                accent: FinaleColors.blood,
                background: FinaleColors.plum,
                picture: LoungeHero(
                  felt: Felt.finale,
                  hero: (size) => Face(Boss.ladder.last.rival.persona, size: size),
                  company: [
                    for (final k in const [2, 3, 0, 1]) Boss.ladder[k].rival.persona,
                  ],
                  draw: draw,
                  pot: FinalTable.stake,
                ),
                done: rec.wins > 0,
                name: FinalTable.name,
                line: 'All five at once, with more chips than you.',
                facts: [
                  (Icons.toll_rounded, 'Stake ${account.money(FinalTable.stake)}'),
                  (Icons.emoji_events_rounded, 'Win ${account.money(FinalTable.prize)}'),
                ],
                footer: rec.wins + rec.losses > 0
                    ? 'Tried ${rec.wins + rec.losses} · won ${rec.wins}'
                    : 'They have been expecting you.',
                button: why ?? (rec.wins > 0 ? 'Rematch' : 'Sit down'),
                onPlay: why != null
                    ? null
                    : () => openLoungeGame(
                        context,
                        LoungeGame.finale(variant: account.poker),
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

/// The two boss ladders, once After Hours is yours: a gold plate that slides
/// from one to the other, as the lounge's poker switch does.
class _LadderSwitch extends StatelessWidget {
  const _LadderSwitch({required this.late, required this.onPick});

  final bool late;
  final ValueChanged<bool> onPick;

  @override
  Widget build(BuildContext context) {
    Widget half(bool v) {
      final on = v == late;
      final color = on ? Lounge.night : Lounge.dim;
      return Expanded(
        child: Tappable(
          key: Key(v ? 'ladder late' : 'ladder first'),
          radius: 13,
          selected: on,
          onTap: on
              ? null
              : () {
                  Haptics.tick();
                  Sound.play(Sfx.tap, gain: 0.6);
                  onPick(v);
                },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(v ? Icons.nightlight_round : Icons.stairs_rounded, size: 18, color: color),
                const SizedBox(width: 6),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      v ? 'After Hours' : 'The ladder',
                      maxLines: 1,
                      style: Toon.text(16, weight: FontWeight.w700, color: color),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      key: const Key('ladder switch'),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Lounge.night,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: Lounge.gold, width: 2),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedAlign(
              duration: Motion.of(Motion.normal),
              curve: Motion.ease,
              alignment: Alignment(late ? 1 : -1, 0),
              child: FractionallySizedBox(
                widthFactor: 0.5,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Lounge.gold, borderRadius: BorderRadius.circular(13)),
                ),
              ),
            ),
          ),
          Row(children: [half(false), half(true)]),
        ],
      ),
    );
  }
}

/// A trophy in its light (bronze, silver, gold).
class TrophyArt extends StatelessWidget {
  const TrophyArt({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color.withValues(alpha: 0.5), color.withValues(alpha: 0)]),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // An outline under it, as everything drawn here has.
          Icon(Icons.emoji_events_rounded, size: size * 1.02, color: Toon.inkLight),
          Icon(Icons.emoji_events_rounded, size: size * 0.88, color: color),
        ],
      ),
    ),
  );
}

TextStyle _text(double size, {FontWeight weight = FontWeight.w600, Color color = Lounge.cream}) =>
    TextStyle(fontFamily: 'Fredoka', fontSize: size, fontWeight: weight, color: color, height: 1.3);

/// The Final Table's colours: near-black plum, blood red.
abstract final class FinaleColors {
  static const plum = Color(0xFF1C1022);
  static const blood = Color(0xFFD0414F);
  static const ember = Color(0xFFFF8A80);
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
        boxShadow: [BoxShadow(color: Lounge.night, offset: const Offset(0, 4))],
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
    final game = LoungeGame.fromSave(account.loungeGame(LoungeGame.slot(kind, account.poker)));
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
        boxShadow: [BoxShadow(color: Lounge.night, offset: const Offset(0, 4))],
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
                Text(
                  game.variant == PokerVariant.draw ? 'Five-card draw in progress' : 'Game in progress',
                  style: _text(13, color: Lounge.lamp),
                ),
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
        boxShadow: [BoxShadow(color: Lounge.night, offset: const Offset(0, 4))],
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
                      // Beaten After Hours too: the moon over them.
                      if (account.lateBossesBeaten > b.rung)
                        const Positioned(
                          left: 0,
                          top: 0,
                          child: Icon(Icons.nightlight_round, size: 16, color: Lounge.lamp),
                        ),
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
