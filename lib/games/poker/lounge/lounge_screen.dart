import 'package:duel_engine/poker/poker_hand.dart' show PokerVariant;
import 'package:flutter/material.dart';

import '../../../core/account/account.dart';
import '../../../core/account/achievements.dart';
import '../../../core/avatars/faces.dart';
import '../../../core/help/home_guide.dart';
import '../../../core/online/wake.dart';
import '../../../core/recap/recap_view.dart';
import '../../../core/session/play_setup.dart';
import '../../../core/sound/sound.dart';
import '../../../core/theme/desktop.dart';
import '../../../core/theme/poker_room.dart';
import '../../../core/theme/toon.dart';
import '../../../features/home/connection_bar.dart';
import '../../../features/preview/game_preview_screen.dart';
import '../../catalog.dart';
import '../poker_notes.dart';
import '../ui/final_table.dart';
import '../ui/hand_chart.dart';
import '../ui/rivals.dart';
import 'cash_lobby.dart';
import 'lounge_kit.dart';
import 'lounge_modes.dart';
import 'lounge_play.dart';
import 'poker_switch.dart';
import '../../../core/web/desktop.dart';

/// The Poker Lounge: Duel's back room. The ways to play poker (Sit & Go,
/// cash games, tournaments, boss tables), your record and trophies, the
/// rivals' board, the achievements, and a few things to read. The
/// connection bar is here too, so you always know who you're playing with.
/// [PokerSwitch] on top picks the poker for all of it: blue for Hold'em, red
/// for five-card draw.
class LoungeScreen extends StatelessWidget {
  const LoungeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final setup = PlaySetupScope.of(context);
    final holdem = games.firstWhere((g) => g.id == 'holdem');
    final won = account.earned.containsKey(Achievement.finalTable);
    final left = [
      LoungeHeader(
        title: 'Poker Lounge',
        // The Final Table's title, once won.
        subtitle: won ? FinalTable.title : "Duel's back room",
        subtitleKey: won ? const Key('lounge title') : null,
        subtitleColor: won ? Lounge.loss : null,
        balance: account.money(account.balance),
      ),
      const SizedBox(height: 12),
      // The bots you'd sit down with (it keeps its own colours). No Friend:
      // the lounge is for you alone, a party plays from home.
      const ConnectionBar(botsOnly: true),
      const SizedBox(height: 14),
      const PokerSwitch(),
      const SizedBox(height: 16),
      // A boss table and a tournament left mid-way (this poker's).
      for (final kind in const ['bosses', 'tournament']) ContinueLoungeGame(kind),
      const LoungeHeading('Tables'),
      _Modes(holdem: holdem, setup: setup),
      const SizedBox(height: 18),
      const LoungeHeading('Lounge corner'),
      _Corner(holdem: holdem),
    ];
    final right = [
      const LoungeHeading('Your poker'),
      _Record(account: account),
      const SizedBox(height: 18),
      const LoungeHeading('Mastery'),
      LoungePanel(
        child: MasteryTasks(
          gameId: 'holdem',
          notes: const PokerNotes(),
          color: Lounge.gold,
          ink: Lounge.cream,
          faint: Lounge.dim,
        ),
      ),
      const SizedBox(height: 18),
      const LoungeHeading('Trophies'),
      const TrophyShelf(),
      const SizedBox(height: 18),
      const LoungeHeading('Rivals'),
      _Rivals(account: account),
      const SizedBox(height: 18),
      LoungeHeading('Achievements  ${account.earned.length} / ${_Achievements.shown(account).length}'),
      _Achievements(account: account),
    ];
    return WakesReferee(
      child: PokerRoomLight(
        child: Builder(
          builder: (context) =>
              LoungePage(skin: LoungeSkin.poker, listKey: const Key('lounge'), left: left, right: right),
        ),
      ),
    );
  }
}

class _Modes extends StatelessWidget {
  const _Modes({required this.holdem, required this.setup});

  final GameInfo holdem;
  final PlaySetup setup;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final cols = box.maxWidth >= 520 ? 4 : 2;
      final w = (box.maxWidth - (cols - 1) * 10) / cols;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final m in LoungeMode.all)
            SizedBox(
              width: w,
              child: _ModeCard(
                mode: m,
                badge: m.id == 'sitgo' ? holdem.blocked(setup, tile: true)?.$1 : (m.open ? null : 'Soon'),
                onTap: () {
                  Sound.play(Sfx.tap, gain: 0.6);
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => switch (m.id) {
                        'sitgo' => GamePreviewScreen(game: holdem),
                        'cash' => const CashLobbyScreen(),
                        'tournament' => const TournamentScreen(),
                        _ => const BossTablesScreen(),
                      },
                    ),
                  );
                },
              ),
            ),
        ],
      );
    },
  );
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({required this.mode, required this.onTap, this.badge});

  final LoungeMode mode;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '${mode.name}${badge == null ? '' : ', $badge'}',
    child: GestureDetector(
      key: Key('lounge ${mode.id}'),
      onTap: onTap,
      child: Container(
        height: 150 + 60 * (textRoom(context) - 1),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: mode.open ? Lounge.felt : Lounge.panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: mode.open ? Lounge.gold : mode.color.withValues(alpha: 0.7), width: 2.5),
          boxShadow: [BoxShadow(color: Lounge.night, offset: const Offset(0, 4))],
        ),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: mode.open ? Lounge.gold : mode.color,
                    shape: BoxShape.circle,
                    border: Border.all(color: Lounge.night, width: 2.5),
                  ),
                  child: Icon(mode.icon, size: 26, color: Lounge.night),
                ),
                const Spacer(),
                OneLine(
                  mode.name,
                  style: Toon.text(17, weight: FontWeight.w700, color: Lounge.cream),
                ),
                const SizedBox(height: 2),
                Text(
                  mode.tagline,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Toon.text(12, weight: FontWeight.w500, color: Lounge.dim),
                ),
              ],
            ),
            if (badge != null)
              Positioned(
                right: 0,
                top: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: Lounge.gold, borderRadius: BorderRadius.circular(8)),
                  child: Text(
                    badge!,
                    style: Toon.text(11, weight: FontWeight.w700, color: Lounge.night),
                  ),
                ),
              ),
          ],
        ),
      ),
    ).tileLift,
  );
}

/// Your Hold'em record (every Sit & Go, bots and online).
class _Record extends StatelessWidget {
  const _Record({required this.account});

  final Account account;

  @override
  Widget build(BuildContext context) {
    final s = account.stats('holdem');
    final rate = s.played == 0 ? '–' : '${(100 * s.won / s.played).round()}%';
    var best = (name: '', diff: -1 << 30);
    for (final r in Rival.all) {
      final rec = account.rivalRecord(r.name);
      if (rec.wins + rec.losses > 0 && rec.wins - rec.losses > best.diff) {
        best = (name: r.name, diff: rec.wins - rec.losses);
      }
    }
    Widget number(String value, String label, {Color? color}) => LoungeNumber(value, label, color: color);
    return LoungePanel(
      child: Column(
        children: [
          Row(
            key: const Key('lounge record'),
            children: [
              number('${s.played}', 'games'),
              number('${s.won}', 'wins'),
              number(rate, 'win rate'),
              number(
                s.net == 0 ? '–' : '${s.net > 0 ? '+' : '−'}${chips(s.net.abs())}',
                account.currency == CurrencyChoice.pips ? 'pips won' : 'won',
                color: s.net > 0 ? Toon.green : (s.net < 0 ? Lounge.loss : Lounge.cream),
              ),
            ],
          ),
          if (best.name.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              best.diff > 0
                  ? 'You have ${best.name}\'s number.'
                  : best.diff == 0
                  ? 'Dead even with ${best.name}.'
                  : '${best.name} has your number. For now.',
              style: Toon.text(13, weight: FontWeight.w500, color: Lounge.lamp),
            ),
          ],
        ],
      ),
    );
  }
}

/// The rivals' board, best record first.
class _Rivals extends StatelessWidget {
  const _Rivals({required this.account});

  final Account account;

  @override
  Widget build(BuildContext context) {
    final list = [...Rival.all]
      ..sort((a, b) {
        final ra = account.rivalRecord(a.name), rb = account.rivalRecord(b.name);
        return (rb.wins - rb.losses).compareTo(ra.wins - ra.losses);
      });
    return LoungePanel(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        key: const Key('lounge rivals'),
        children: [
          for (final r in list)
            () {
              final rec = account.rivalRecord(r.name);
              final met = rec.wins + rec.losses > 0;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Face(r.persona, size: 38),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.name,
                            style: Toon.text(16, weight: FontWeight.w700, color: Lounge.cream),
                          ),
                          Text(
                            met ? 'Plays like a ${r.style.label}' : 'Sits in at a Sit & Go soon',
                            style: Toon.text(12, weight: FontWeight.w500, color: Lounge.dim),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      met ? '${rec.wins}–${rec.losses}' : '–',
                      style: Toon.text(
                        18,
                        weight: FontWeight.w800,
                        color: !met || rec.wins == rec.losses
                            ? Lounge.dim
                            : (rec.wins > rec.losses ? Toon.green : Lounge.loss),
                      ),
                    ),
                  ],
                ),
              );
            }(),
        ],
      ),
    );
  }
}

class _Achievements extends StatelessWidget {
  const _Achievements({required this.account});

  final Account account;

  /// The achievements listed: the Final Table's stays secret until it opens.
  static List<Achievement> shown(Account account) => [
    for (final a in Achievement.values)
      if (!a.secret || FinalTable.open(account.bossesBeaten) || account.earned.containsKey(a)) a,
  ];

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final a in shown(account))
        LoungeAchievement(
          key: Key('achievement ${a.name}'),
          title: a.title,
          text: a.text,
          earned: account.earned.containsKey(a),
        ),
    ],
  );
}

/// Things to read between games: the hands, learning at home, and a tip
/// that changes every day.
class _Corner extends StatelessWidget {
  const _Corner({required this.holdem});

  final GameInfo holdem;

  /// Five-card draw's own.
  static const drawTips = [
    'Jacks or better is a fair start. Fold a small pair if somebody raises first.',
    'With a pair, swap the other three: it gives you the most ways to improve.',
    'Never keep an odd ace beside your pair. Three new cards beat one pretty one.',
    'Two pair? Swap one. A full house comes about one time in twelve.',
    'Four to a flush fills about one time in five. Only pay for it when it\'s cheap.',
    'Four in a row, open at both ends, fills about one time in six. A gap in the middle: half that.',
    'Watch the swap: three new cards is a pair, one is two pair or a draw, none is trouble (or a lie).',
    'Keep all your cards and bet big: the best bluff in five-card draw.',
    'Three of a kind? Swap two for the best chance, or one to look like two pair.',
    'Act last if you can: you see how many everybody else swaps first.',
    'Missed your draw? Bet it only against someone who swapped three.',
    'Nothing is shared, so nobody can see your hand coming. Raise your big ones early.',
  ];

  static const tips = [
    'Position is power: the later you act, the more hands you can play.',
    'Fold more before the flop than feels natural. Most hands lose money.',
    'Raise or fold before the flop; just calling lets everyone in cheaply.',
    'Bet about half to three quarters of the pot: big enough to matter, small enough to risk.',
    'A bluff needs a story. Bet like you have the hand the board shows.',
    'Short stack (under 10 big blinds)? Push or fold, nothing in between.',
    'Watch how long the bots take. Some think hard only when they\'re strong.',
    'The Rock rarely bluffs: when it bets big, believe it.',
    'Against a Maniac, let it bet into you and call down with good hands.',
    'Count your outs: about 4% each with two cards to come, 2% with one.',
    'Pot odds: if a call is a quarter of the final pot, you need to win one time in four.',
    'Don\'t chase every draw. Only call when the price is right.',
    'After a bad beat, take a breath. Tilt costs more chips than bad luck.',
    'Show a bluff now and then: the bots will call you lighter next time.',
    'Pocket pairs flop a set about one time in eight.',
  ];

  @override
  Widget build(BuildContext context) {
    final draw = AccountScope.of(context).poker == PokerVariant.draw;
    Widget button(String key, IconData icon, String label, VoidCallback onTap) => Expanded(
      child: LoungeCornerButton(key: Key(key), icon: icon, label: label, onTap: onTap),
    );
    return Column(
      children: [
        LoungeTip(tips: draw ? drawTips : tips, tipKey: const Key('lounge tip')),
        const SizedBox(height: 10),
        Row(
          children: [
            button(
              'lounge hands',
              Icons.format_list_numbered_rounded,
              'The hands',
              () => showHandChart(context),
            ),
            const SizedBox(width: 10),
            button(
              'lounge at home',
              Icons.home_rounded,
              'Play at home',
              () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => HomeGuideScreen(
                    name: draw ? PokerVariant.draw.label : holdem.name,
                    color: draw ? Toon.red : holdem.color,
                    guide: draw ? holdem.choice!.pages[PokerVariant.draw.index]!.atHome : holdem.atHome,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
