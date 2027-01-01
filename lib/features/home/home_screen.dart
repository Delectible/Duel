import '../../core/table/tally_line.dart';
import 'dart:async';
import 'dart:math';

import 'package:duel_engine/poker/poker_hand.dart' show PokerVariant;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../../core/account/account.dart';
import '../../core/account/stake.dart';
import '../../core/app_info.dart';
import '../../core/avatars/faces.dart';
import '../../core/online/party.dart';
import '../../core/online/social.dart';
import '../../core/session/seats.dart';
import '../../core/session/play_setup.dart';
import '../../core/sound/sound.dart';
import '../../core/startup/launch_curtain.dart';
import '../../core/theme/poke.dart';
import '../../core/theme/sheet.dart';
import '../../core/theme/desktop.dart';
import '../../core/theme/poker_room.dart';
import '../../core/theme/toon.dart';
import '../../games/bot_game_route.dart';
import '../../games/catalog.dart';
import '../../games/poker/lounge/lounge_modes.dart';
import '../../games/poker/lounge/lounge_play.dart';
import '../../games/poker/lounge/lounge_screen.dart';
import '../../games/poker/lounge/poker_switch.dart';
import '../../games/poker/ui/poker_screen.dart' show LoungeGame;
import '../../games/poker/ui/tourney_party.dart';
import '../friends/backup.dart';
import '../friends/link_device.dart';
import '../friends/other_devices.dart';
import '../tabletop/helpers.dart';
import '../tabletop/tabletop_screen.dart';
import '../../games/tile_art.dart';
import '../moderator/notice_banner.dart';
import '../party/lobby.dart';
import '../party/party_call.dart';
import '../party/party_screen.dart';
import '../party/version_notice.dart';
import '../preview/game_preview_screen.dart';
import '../profile/profile_screen.dart';
import '../settings/settings_screen.dart';
import '../store/store_screen.dart';
import 'rate_window.dart';
import 'update_gate.dart';
import 'connection_bar.dart';
import 'daily_streak.dart';
import 'device_follow.dart';
import 'get_the_app.dart';
import 'home_strip.dart';
import 'party_game_card.dart';
import '../../core/web/desktop.dart';
import '../../core/session/places.dart';

/// The connection bar, then the games. Games that don't fit the table
/// (you + bots, or your party) are greyed out.
/// Who chooses the party's next game, as home says it.
String _whoPicks(PartyService party) => switch (party.mode) {
  'vote' =>
    party.votes.isEmpty ? 'vote for a game' : '${party.votes.length} of ${party.members.length} voted',
  'first' => 'anyone can pick a game',
  _ => party.isHost ? 'you pick the game' : '${party.hostName} picks the game',
};

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.dailyStreak = false});

  /// The daily streak's bonus pops up (the real app; not tests).
  final bool dailyStreak;

  /// The games have made their entrance (the first time home shows, they
  /// arrive one after another; never again, not even scrolling new ones in).
  static var _arrived = false;

  @visibleForTesting
  static void debugArriveAgain() => _arrived = false;

  // What acts on a change stays live (opening the party's game, following
  // your other device, the daily bonus); what's only drawn goes quiet
  // while another screen covers home: it used to be rebuilt, all of it, on
  // every move of an online game and every tick of a slider in Settings.
  @override
  Widget build(BuildContext context) => _MatchWatcher(
    child: DeviceFollower(
      child: DailyStreak(
        on: dailyStreak,
        child: QuietWhenCovered(child: _HomePage(dailyStreak: dailyStreak)),
      ),
    ),
  );
}

/// Home's page itself: you, the connection bar, the games.
class _HomePage extends StatelessWidget {
  const _HomePage({required this.dailyStreak});

  final bool dailyStreak;

  @override
  Widget build(BuildContext context) {
    final setup = PlaySetupScope.of(context);
    final account = AccountScope.of(context);
    final arrive = !HomeScreen._arrived;
    if (arrive) WidgetsBinding.instance.addPostFrameCallback((_) => HomeScreen._arrived = true);
    // Pinned games first (newest pin first), the rest as ever.
    final onHome = [
      for (final g in games)
        if (g.id != 'holdem' && !g.tabletop) g,
    ];
    final shown = [
      for (final id in account.pinned) ...onHome.where((g) => g.id == id),
      ...onHome.where((g) => !account.isPinned(g.id)),
    ];
    final header = [
      const _TopBar(),
      // A new device (the real app): "Already play on another device?"
      if (dailyStreak) const LinkOffer(),
      // The browser: Duel is an app too.
      const GetTheApp(),
      const SizedBox(height: 12),
      const NoticeBanner(),
      // A newer Duel is out (a moderators' switch): once a day at most.
      const UpdateNudge(),
      // After a win with friends: the store's own rating window.
      const RateWindow(),
      // Once, after a few games: back this player up.
      const BackupOffer(),
      // Your other devices in the app (a phone, a browser): what each is up to.
      const OtherDevicesBanner(),
      // The party's Tabletop helper, open and not on screen: back into it.
      const HelperBanner(),
      const ConnectionBar(),
      // Your party is playing a game: which, and the way back to it.
      if (setup.mode == PlayMode.friends && setup.party != null) PartyGameCard(party: setup.party!),
      // In a party: how the night stands, across its games.
      if (setup.mode == PlayMode.friends && setup.party != null)
        TallyLine(party: setup.party, boxed: true, padding: const EdgeInsets.only(top: 12)),
      // One line for what's going on: a present, an invite, a friend who's
      // on, the people from your last party, your next boss.
      HomeStrip(setup: setup),
      // The games you left open, one tap away.
      JumpBackIn(account: account, setup: setup),
      const SizedBox(height: 18),
      // (Against bots the bar above says most of it: a note on the same line.)
      if (setup.mode == PlayMode.bots)
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text('Pick a game', style: Toon.text(26, weight: FontWeight.w700)),
            const SizedBox(width: 12),
            Expanded(
              child: OneLine(
                'You + ${setup.botCount} ${setup.botCount == 1 ? 'bot' : 'bots'} · ${setup.players} players',
                style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
              ),
            ),
          ],
        )
      else ...[
        Text('Pick a game', style: Toon.text(26, weight: FontWeight.w700)),
        Text(
          setup.party?.returning ?? false
              ? 'Getting back to your party… Tap Bots to play without it.'
              : setup.partySize < 2
              ? 'Party of ${setup.partySize}: invite a friend to play'
              : 'Party of ${setup.partySize} · ${_whoPicks(setup.party!)}',
          style: Toon.text(15, weight: FontWeight.w500, color: Toon.muted),
        ),
      ],
      const SizedBox(height: 12),
    ];
    // Landscape tiles are squarer so two rows fit the short screen.
    Widget grid(
      double width, {
      EdgeInsets padding = const EdgeInsets.fromLTRB(16, 0, 16, 24),
      bool wide = false,
    }) => SliverPadding(
      padding: padding,
      sliver: SliverGrid.count(
        // Phones: 2–4 columns; big windows: more, no tile over ~250 wide.
        crossAxisCount: max(
          ((width - 32) / (wide ? 150 : 200)).floor().clamp(2, 4),
          ((width - 32) / 250).ceil(),
        ),
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        // (Larger text: taller tiles, so the pictures keep their size.)
        childAspectRatio: (wide ? 1.0 : 0.82) / (1 + (textRoom(context) - 1) * 0.25),
        children: [
          for (final (i, tile) in <Widget>[
            _LoungeTile(setup: setup),
            for (final g in shown) GameTile(key: ValueKey('tile ${g.id}'), game: g, setup: setup),
          ].indexed)
            Appear(
              key: tile.key == null ? null : ValueKey('arrive ${tile.key}'),
              on: arrive,
              // Each a beat after the last (the far ones all together).
              delay: Duration(milliseconds: 40 * min(i, 8)),
              wait: LaunchCurtain.covering,
              child: tile,
            ),
        ],
      ),
    );
    // How to pin: said once, quietly, under the games.
    final pinHint = SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.push_pin_rounded, size: 15, color: Toon.muted),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                '${Desktop.hints ? 'Right-click' : 'Hold'} a game to pin it to the front.',
                textAlign: TextAlign.center,
                style: Toon.note,
              ),
            ),
          ],
        ),
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            // On its side: you and the connection bar on the left, the
            // games on the right.
            // A big window: more margin round it all.
            final m = roomy(box.maxWidth);
            if (box.maxWidth > box.maxHeight * 1.15 && box.maxWidth >= 600) {
              final side = (box.maxWidth * 0.42).clamp(340.0, 400.0) + m;
              return Row(
                children: [
                  SizedBox(
                    width: side,
                    child: ListView(
                      padding: EdgeInsets.fromLTRB(16 + m, 12 + m / 3, 8, 16),
                      children: header,
                    ),
                  ),
                  Expanded(
                    child: _Ahead(
                      on: dailyStreak,
                      slivers: [
                        grid(
                          box.maxWidth - side - m,
                          padding: EdgeInsets.fromLTRB(8, 14 + m / 3, 16 + m, 16),
                          wide: true,
                        ),
                        pinHint,
                      ],
                    ),
                  ),
                ],
              );
            }
            return _Ahead(
              on: dailyStreak,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(16 + m, 12, 16 + m, 0),
                  sliver: SliverList.list(children: header),
                ),
                grid(box.maxWidth - 2 * m, padding: EdgeInsets.fromLTRB(16 + m, 0, 16 + m, 16)),
                pinHint,
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Home's scrolling page, which gets its games ready before you scroll to
/// them: a row at a time once the launch is over, so the first scroll has
/// nothing left to build (it used to stop for a moment at each new row).
class _Ahead extends StatefulWidget {
  const _Ahead({required this.on, required this.slivers});

  /// The real app (tests build what's on screen).
  final bool on;
  final List<Widget> slivers;

  @override
  State<_Ahead> createState() => _AheadState();
}

class _AheadState extends State<_Ahead> {
  static const _step = 250.0, _most = 3500.0;

  /// How far past the screen's edge is built (kept while the app runs).
  static var _far = _step;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (!widget.on || _far >= _most) return;
    _timer = Timer.periodic(const Duration(milliseconds: 150), (_) {
      // Not under the launch animation, nor behind another screen.
      if (LaunchCurtain.covering.value || !TickerMode.getValuesNotifier(context).value.enabled) return;
      setState(() => _far += _step);
      if (_far >= _most) _timer?.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomScrollView(
    scrollCacheExtent: ScrollCacheExtent.pixels(widget.on ? _far : _step),
    slivers: widget.slivers,
  );
}

/// Your profile (face, name, money) and the settings gear.
class _TopBar extends StatelessWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    // Narrow: Tabletop and Store as icons only.
    return LayoutBuilder(builder: (context, box) => _bar(context, account, narrow: box.maxWidth < 460));
  }

  Widget _bar(BuildContext context, Account account, {required bool narrow}) {
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: ToonButton(
              key: const Key('profile'),
              color: Toon.card,
              padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
              tooltip: 'Profile',
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ProfileScreen())),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Face(account.persona, size: 40),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          account.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Toon.text(16),
                        ),
                        RollingNumber(
                          value: account.balance,
                          format: (b) => b < 0 ? 'Debt ${account.money(-b)}' : account.money(b),
                          style: Toon.text(
                            14,
                            weight: FontWeight.w700,
                            color: account.inDebt ? Toon.red : Toon.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        ToonButton(
          key: const Key('tabletop'),
          color: Toon.green,
          padding: EdgeInsets.fromLTRB(10, 10, narrow ? 10 : 14, 10),
          tooltip: 'Tabletop',
          onPressed: () =>
              Navigator.of(context).push(placeRoute(Place.tabletop, (_) => const TabletopScreen())),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.table_restaurant_rounded, size: 26, color: Toon.on(Toon.green)),
              if (!narrow) ...[
                const SizedBox(width: 6),
                Text(
                  'Tabletop',
                  style: Toon.text(16, weight: FontWeight.w700, color: Toon.on(Toon.green)),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 10),
        _StoreButton(ready: account.dailyReady, narrow: narrow),
        const SizedBox(width: 10),
        ToonButton(
          key: const Key('settings'),
          color: Toon.card,
          padding: const EdgeInsets.all(10),
          tooltip: 'Settings',
          onPressed: () =>
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
          child: const Icon(Icons.settings_rounded, size: 26),
        ),
      ],
    );
  }
}

/// The store, with a dot when a daily challenge is ready to collect.
class _StoreButton extends StatelessWidget {
  const _StoreButton({required this.ready, this.narrow = false});

  final int ready;
  final bool narrow;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      ToonButton(
        key: const Key('store'),
        color: Toon.yellow,
        padding: EdgeInsets.fromLTRB(10, 10, narrow ? 10 : 14, 10),
        tooltip: 'Store',
        onPressed: () =>
            Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const StoreScreen())),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.storefront_rounded, size: 26, color: Toon.inkLight),
            if (!narrow) ...[
              const SizedBox(width: 6),
              Text(
                'Store',
                style: Toon.text(16, weight: FontWeight.w700, color: Toon.inkLight),
              ),
            ],
          ],
        ),
      ),
      if (ready > 0)
        Positioned(right: -5, top: -5, child: CountDot(ready, key: const Key('store ready'), size: 22)),
    ],
  );
}

/// The way into the Poker Lounge (Hold'em in all its forms): a tile in the
/// lounge's own night colours. With your party it asks which: the Sit &
/// Go (its preview) or the tournament (its setup).
class _LoungeTile extends StatelessWidget {
  const _LoungeTile({required this.setup});

  final PlaySetup setup;

  static const _gold = Color(0xFFF2C14E);

  @override
  Widget build(BuildContext context) {
    final party = setup.mode == PlayMode.friends;
    final holdem = games.firstWhere((g) => g.id == 'holdem');
    // Your party is at the Sit & Go or the tournament: the tile is the
    // way back in.
    final online = party ? setup.party : null;
    final current = online != null && _poker.contains(partyGameOn(online));
    final why = current
        ? GameInfo.playingBadge(online)
        : party
        ? holdem.blocked(setup, tile: true)?.$1
        : null;
    final lit = why == null || current;
    return Semantics(
      button: true,
      label: party ? "Poker Lounge, Sit & Go${why == null ? '' : ', $why'}" : 'Poker Lounge',
      child: GestureDetector(
        key: const Key('poker lounge'),
        onTap: () {
          Sound.play(Sfx.tap, gain: 0.6);
          if (current) return _backIn(context, online, holdem);
          if (party && setup.party != null) {
            unawaited(_partyPoker(context, setup.party!, holdem));
            return;
          }
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => party ? GamePreviewScreen(game: holdem) : const LoungeScreen(),
            ),
          );
        },
        child: Squish(
          child: FadeRoom(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: lit ? 1 : 0.5,
              child: Stack(
                children: [
                  Positioned.fill(child: _face(party)),
                  if (why != null) Positioned(right: 10, top: 10, child: _Badge(why, now: current)),
                ],
              ),
            ),
          ),
        ),
      ).tileLift,
    );
  }

  static const _poker = {'holdem', 'tourney'};

  /// Back to the party's poker as home's card does it (Back to it,
  /// Rejoin, Watch once you're out of the tournament); not in it, its page
  /// says you're in the next one.
  static void _backIn(BuildContext context, PartyService party, GameInfo holdem) {
    final out = outOf(party.match, party.uid) != null;
    if (party.leftGame && !out) {
      unawaited(rejoin(context, party));
    } else if (party.seat >= 0) {
      openGame(context, party);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => partyGameOn(party) == 'tourney'
              ? PartyTourneyScreen(party: party)
              : GamePreviewScreen(game: holdem),
        ),
      );
    }
  }

  Widget _face(bool party) => ToonBox(
    color: Lounge.navy,
    padding: const EdgeInsets.all(10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: PokerRoom.mix(Toon.green, Toon.red),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _gold, width: 2),
            ),
            child: const Padding(
              padding: EdgeInsets.all(10),
              child: FittedBox(child: LoungeArt()),
            ),
          ),
        ),
        const SizedBox(height: 8),
        OneLine(
          'Poker Lounge',
          style: Toon.text(17, weight: FontWeight.w700, color: _gold),
        ),
        OneLine(
          party ? 'Table or tournament' : "Hold'em and five-card draw",
          style: Toon.text(13, weight: FontWeight.w500, color: const Color(0xFFF7F1E3)),
        ),
      ],
    ),
  );
}

/// Poker with the party: the Sit & Go (one table) or the tournament (the
/// party in a field of bots).
Future<void> _partyPoker(BuildContext context, PartyService party, GameInfo holdem) async {
  TextStyle text(double size, {FontWeight weight = FontWeight.w600, Color color = Lounge.cream}) =>
      TextStyle(fontFamily: 'Fredoka', fontSize: size, fontWeight: weight, color: color, height: 1.25);
  Widget row(BuildContext ctx, String key, IconData icon, String name, String line, Widget Function() open) =>
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: ToonButton(
          key: Key(key),
          color: Lounge.night,
          radius: 14,
          padding: const EdgeInsets.all(12),
          onPressed: () {
            final nav = Navigator.of(ctx)..pop();
            nav.push(MaterialPageRoute<void>(builder: (_) => open()));
          },
          child: Row(
            children: [
              Icon(icon, color: Lounge.gold, size: 30),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: text(18, weight: FontWeight.w700, color: Lounge.lamp),
                    ),
                    Text(
                      line,
                      style: text(13, weight: FontWeight.w500, color: Lounge.dim),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
  await showToonDialog<void>(
    context: context,
    builder: (_) => PokerRoomLight(
      child: Builder(
        builder: (ctx) => Dialog(
          backgroundColor: Lounge.navy,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: Lounge.gold, width: 2),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Column(
                key: const Key('party poker'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Poker with your party',
                    style: text(22, weight: FontWeight.w700, color: Lounge.gold),
                  ),
                  const SizedBox(height: 12),
                  const PokerSwitch(),
                  row(
                    ctx,
                    'lounge sitgo',
                    Icons.groups_rounded,
                    "Sit & Go",
                    'One table, everyone at it. Last one with chips wins.',
                    () => GamePreviewScreen(game: holdem),
                  ),
                  row(
                    ctx,
                    'lounge party tourney',
                    Icons.emoji_events_rounded,
                    'Tournament',
                    'Your party in a field of 12 to 27. Every table live.',
                    () => PartyTourneyScreen(party: party),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class GameTile extends StatelessWidget {
  const GameTile({super.key, required this.game, required this.setup});

  final GameInfo game;
  final PlaySetup setup;

  @override
  Widget build(BuildContext context) {
    // A guest sees every game as it is: only Play! (in the preview) waits
    // for the host.
    final blocked = game.blocked(setup, tile: true);
    // The game your party is playing stays lit: its preview is the way
    // back in.
    final party = setup.mode == PlayMode.friends ? setup.party : null;
    final current = party != null && partyGameOn(party) == game.id;
    final playable = blocked == null || current;
    final why = blocked?.$1;

    final account = AccountScope.of(context);
    final pinned = account.isPinned(game.id);
    void tap() {
      Sound.play(Sfx.tap, gain: 0.6);
      openGameFromHome(context, game, setup);
    }

    // Held (or right-clicked): pinned to the front of home, or let go.
    void pin() {
      Haptics.thud();
      Sound.play(Sfx.pin, gain: pinned ? 0.4 : 0.7);
      account.togglePin(game.id);
      toonSnack(
        context,
        pinned ? '${game.name} unpinned.' : '${game.name} pinned to the front.',
        icon: pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
      );
    }

    return Semantics(
      button: true,
      enabled: playable,
      label: '${game.name}, ${game.playersLabel}${why == null ? '' : ', $why'}${pinned ? ', pinned' : ''}',
      onLongPressHint: pinned ? 'Unpin' : 'Pin to the front',
      child: GestureDetector(
        onTap: tap,
        onLongPress: pin,
        onSecondaryTap: pin,
        child: Squish(
          child: FadeRoom(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: playable ? 1 : 0.5,
              child: ToonBox(
                color: playable ? game.color : Toon.grey,
                padding: const EdgeInsets.all(10),
                child: Stack(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: Toon.paper.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            // The picture grows with the tile.
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: FittedBox(child: game.art(context)),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        OneLine(game.name, style: Toon.text(17, weight: FontWeight.w700)),
                        OneLine(game.playersLabel, style: Toon.text(13, weight: FontWeight.w500)),
                      ],
                    ),
                    if (why != null) Positioned(right: 0, top: 0, child: _Badge(why, now: current)),
                    if (pinned)
                      Positioned(
                        left: 0,
                        top: 0,
                        child: Container(
                          key: Key('pinned ${game.id}'),
                          padding: const EdgeInsets.all(3),
                          decoration: Toon.box(Toon.yellow, radius: 9, shadow: 2),
                          child: const Icon(Icons.push_pin_rounded, size: 14, color: Toon.inkLight),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ).tileLift,
    );
  }
}

/// Opens [game] as its tile does: its preview first (only Play! there
/// starts one); a direct one (Blackjack) opens itself (with the party:
/// its preview, for the stake and the rounds). Hold'em is the Poker
/// Lounge against bots.
void openGameFromHome(BuildContext context, GameInfo game, PlaySetup setup) {
  final bots = setup.mode != PlayMode.friends;
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => game.id == 'holdem' && bots
          ? const LoungeScreen()
          : game.direct && game.open != null && bots
          ? game.open!(
              setup,
              StakeTicket(
                account: AccountScope.read(context),
                gameId: game.id,
                stake: 0,
                opponents: 0,
                difficulty: setup.difficulty,
              ),
              null,
            )
          : GamePreviewScreen(game: game),
    ),
  );
}

/// "Jump back in": the games you left open against bots, each picking up
/// just where it was: kept for later, or a boss table or tournament in the
/// Poker Lounge. One takes a line with its button; more sit side by side on
/// that same line (swipe for the rest). Nothing here when nothing's open.
class JumpBackIn extends StatelessWidget {
  const JumpBackIn({super.key, required this.account, required this.setup});

  final Account account;
  final PlaySetup setup;

  /// Something is open to go back to (and it shows).
  static bool any(Account a, PlaySetup setup) =>
      setup.mode != PlayMode.friends &&
      (a.botGame != null ||
          a.kept.isNotEmpty ||
          const [
            'tournament',
            'tournament.draw',
            'bosses',
            'bosses.draw',
          ].any((k) => a.loungeGame(k) != null));

  @override
  Widget build(BuildContext context) {
    // With a party it's the party's games that matter here.
    if (setup.mode == PlayMode.friends) return const SizedBox.shrink();
    final holdem = gameById('holdem')!;
    final open = [
      // One the app closed on that couldn't come back up by itself (you
      // were in a party).
      if (account.botGame case final save?)
        if (gameById(save['game'] == 'cash' ? 'holdem' : '${save['game']}') case final g?)
          (
            id: '${save['game']}',
            game: g,
            name: save['game'] == 'cash' ? 'Poker cash table' : g.name,
            line: save['bots'] is int ? keptLine(account, save) : 'Your seat is still yours',
            go: () => reopenBotGame(context),
          ),
      for (final MapEntry(:key, :value) in account.kept.entries.toList().reversed)
        if (gameById(key) case final g?)
          (
            id: key,
            game: g,
            name: key == 'holdem' ? 'Poker Sit & Go' : g.name,
            line: keptLine(account, value),
            go: () => openKept(context, key),
          ),
      for (final kind in const ['tournament', 'tournament.draw', 'bosses', 'bosses.draw'])
        if (LoungeGame.fromSave(account.loungeGame(kind)) case final g?)
          (
            id: kind,
            game: holdem,
            name: g.boss != null ? 'vs ${g.label}' : g.label,
            line: g.variant == PokerVariant.draw ? 'Five-card draw' : "Texas Hold'em",
            go: () {
              // (The room's lit for the game you're going back to.)
              account.poker = g.variant;
              openLoungeGame(context, g);
            },
          ),
    ];
    if (open.isEmpty) return const SizedBox.shrink();
    Widget card(int i) {
      final o = open[i];
      return ToonButton(
        key: Key('continue ${o.id}'),
        color: Toon.card,
        radius: 16,
        padding: const EdgeInsets.fromLTRB(8, 8, 10, 8),
        onPressed: o.go,
        child: Row(
          children: [
            Container(
              width: 54,
              height: 44,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: o.game.color,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: Toon.ink, width: 2),
              ),
              child: FittedBox(child: o.game.art(context)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OneLine(o.name, style: Toon.text(16, weight: FontWeight.w700)),
                  OneLine(
                    o.line,
                    style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: Toon.box(Toon.green, radius: 11, shadow: 2),
              child: Text(
                'Continue',
                style: Toon.text(14, weight: FontWeight.w700, color: Toon.on(Toon.green)),
              ),
            ),
          ],
        ),
      );
    }

    // Several: the whole card is the button, its picture says Play.
    Widget small(int i) {
      final o = open[i];
      return ToonButton(
        key: Key('continue ${o.id}'),
        color: Toon.card,
        radius: 16,
        padding: const EdgeInsets.fromLTRB(8, 8, 10, 8),
        tooltip: '${o.name}: ${o.line}',
        onPressed: o.go,
        child: Row(
          children: [
            SizedBox(
              width: 48,
              height: 44,
              child: Stack(
                children: [
                  Container(
                    width: 44,
                    height: 40,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: o.game.color,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: Toon.ink, width: 2),
                    ),
                    child: FittedBox(child: o.game.art(context)),
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Toon.green,
                        shape: BoxShape.circle,
                        border: Border.all(color: Toon.ink, width: 2),
                      ),
                      child: Icon(Icons.play_arrow_rounded, size: 17, color: Toon.on(Toon.green)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OneLine(o.name, style: Toon.text(15, weight: FontWeight.w700)),
                  Text(
                    'Continue',
                    maxLines: 1,
                    style: Toon.text(13, weight: FontWeight.w600, color: Toon.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      key: const Key('jump back in'),
      padding: const EdgeInsets.only(top: 12),
      child: open.length == 1
          ? card(0)
          : LayoutBuilder(
              builder: (context, box) {
                // Two fill the line; of more, the third peeks in.
                final w = open.length == 2 ? (box.maxWidth - 10) / 2 : (box.maxWidth - 20) / 2.25;
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  // Upright they run on to the screen's edge; on its side the games
                  // are right there.
                  clipBehavior: MediaQuery.orientationOf(context) == Orientation.landscape
                      ? Clip.hardEdge
                      : Clip.none,
                  physics: open.length == 2 ? const NeverScrollableScrollPhysics() : null,
                  child: Row(
                    spacing: 10,
                    children: [for (var i = 0; i < open.length; i++) SizedBox(width: w, child: small(i))],
                  ),
                );
              },
            ),
    );
  }
}

/// A tile's corner note ("Needs 3+", "After the game"); [now]: the game
/// your party is playing, in yellow.
class _Badge extends StatelessWidget {
  const _Badge(this.text, {this.now = false});

  final String text;
  final bool now;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: Toon.box(now ? Toon.yellow : Toon.card, radius: 8, shadow: 2),
    child: Text(text, style: Toon.text(12, color: now ? Toon.inkLight : null)),
  );
}

/// Version and what's new in each version.
void showAboutSheet(BuildContext context) {
  showToonSheet<void>(
    context,
    fit: true,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        children: [
          Row(
            children: [
              const PokeGhost(size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(AppInfo.name, style: Toon.text(24, weight: FontWeight.w700)),
                    Text('Version ${AppInfo.version}', style: Toon.note.copyWith(fontSize: 14)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          for (final (version, notes) in AppInfo.revisions) ...[
            Text(version, style: Toon.text(16, weight: FontWeight.w700)),
            const SizedBox(height: 2),
            for (final note in notes)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text('• $note', style: Toon.body),
              ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    ),
  );
}

/// When the host starts a game, every phone in the party goes to it, once.
/// Sitting at a table (cash, Blackjack, a game against bots), it asks first
/// ([PartyCall]) and gets you up from that table properly. On launch it
/// also takes you back to a cash or Blackjack table you're still seated at.
class _MatchWatcher extends StatefulWidget {
  const _MatchWatcher({required this.child});

  final Widget child;

  @override
  State<_MatchWatcher> createState() => _MatchWatcherState();
}

class _MatchWatcherState extends State<_MatchWatcher> {
  PartyService? _party;

  /// The party game you were asked to join, and the call on screen.
  String? _called;
  OverlayEntry? _call;
  var _callIn = false;

  /// You said Not now to this match: it isn't opened by itself.
  String? _declined;

  /// The game you left on another device (closed here once).
  String? _leftThere;

  @override
  void initState() {
    super.initState();
    // Reopening the app: back into the bot game left mid-way (an online
    // game or table you're in comes first; in a party, the bot game waits
    // for later: it isn't the party's).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final account = AccountScope.read(context);
      if (!mounted || account.seatedAt != null || account.partyId != null || (_party?.inGame ?? false)) {
        return;
      }
      reopenBotGame(context);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Depends on the scope: online can come up after home is showing.
    final party = PartyScope.of(context);
    if (party == _party) return;
    _party?.removeListener(_check);
    _party = party?..addListener(_check);
    _check();
    if (party != null) unawaited(_backToTable(party));
  }

  @override
  void dispose() {
    _party?.removeListener(_check);
    _hangUp();
    super.dispose();
  }

  void _check() {
    final party = _party;
    // Someone in the party has a newer Duel: say so, once per version.
    final newer = party?.newerVersion;
    if (party != null && newer != null && newer != party.versionNoticeSeen) {
      party.versionNoticeSeen = newer;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(showVersionNotice(context, party, newer));
      });
    }
    _backToParty(party);
    // You left this game on another of your devices: back home here too
    // (alone, the game's own card offers Rejoin).
    final mine = Social.of(party)?.mine;
    if (party != null && party.onScreen && party.leftElsewhere && (mine?.othersHere ?? false)) {
      final id = party.match?['id'] as String?;
      if (_leftThere != id) {
        _leftThere = id;
        final game = gameName(party.match?['game'] as String?);
        final by = mine!.others.first.name;
        debugPrint('devices: left $game on the $by: back home here');
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          Navigator.of(context).popUntil((r) => r.isFirst);
          ScaffoldMessenger.maybeOf(context)
            ?..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text('You left $game on your $by.')));
        });
      }
      return _hangUp();
    }
    // Open the game for everyone playing it (not for someone who left it:
    // they come back through Rejoin, on home's card or the game's preview).
    if (party == null || !party.inGame) return _hangUp();
    final game = gameById(party.match!['game']);
    final open = game?.openOnline;
    if (open == null) return _hangUp();
    // Still showing the last game (its result, say) while the party has
    // moved on to another: close it, then open the new one.
    final stale = party.screenGame != null && party.screenGame != game!.id;
    final id = party.match!['id'] as String?;
    if (party.onScreen && !stale) {
      if (_declined == id) _declined = null;
      return _hangUp();
    }
    // Sitting at a table, or said Not now: ask (the call stays up).
    if (!stale && (Seats.current != null || _declined == id)) return _ring(party, id);
    _hangUp();
    party.screenGame = null;
    party.onScreen = true;
    // Another of your devices is playing it already (this one just came
    // on): say so as it opens.
    final by = mine?.atWith('match', id);
    if (by != null) debugPrint('devices: joining ${game!.id} with the ${by.name}');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        party.onScreen = false;
        return;
      }
      PlaySetupScope.read(context)?.mode = PlayMode.friends;
      final nav = Navigator.of(context);
      if (stale) nav.popUntil((r) => r.isFirst);
      unawaited(pushGame(nav, party, open));
      if (by != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(showDeviceNote(context, deviceNote(by, 'match')));
        });
      }
    });
  }

  /// "Your party started …" over whatever you're at.
  void _ring(PartyService party, String? id) {
    if (_call != null && _called == id) return;
    _hangUp();
    _called = id;
    final entry = OverlayEntry(
      builder: (_) => PartyCall(
        party: party,
        aside: _declined == id,
        onJoin: () => unawaited(_join(party)),
        onAside: () {
          _declined = id;
          unawaited(party.standAside());
        },
      ),
    );
    _call = entry;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _call != entry) return;
      Overlay.of(context, rootOverlay: true).insert(entry);
      _callIn = true;
    });
  }

  void _hangUp() {
    final call = _call;
    _call = null;
    _called = null;
    if (call == null) return;
    // Inserted a frame later: one hung up before then was never in.
    if (_callIn) call.remove();
    _callIn = false;
    call.dispose();
  }

  /// Join: up from the table you're at (its own leave: chips back, a bot
  /// game settled as a loss), then the party's game.
  Future<void> _join(PartyService party) async {
    _hangUp();
    final nav = Navigator.of(context);
    party.onScreen = true;
    // (A slow answer mustn't keep them from a turn that's running: the
    // getting up goes on by itself.)
    await Seats.leaveAll().timeout(const Duration(seconds: 2), onTimeout: () {});
    if (!mounted) return;
    _declined = null;
    nav.popUntil((r) => r.isFirst);
    final open = gameById(party.match?['game'])?.openOnline;
    if (open == null || !party.inGame) {
      party.onScreen = false;
      return;
    }
    PlaySetupScope.read(context)?.mode = PlayMode.friends;
    unawaited(pushGame(nav, party, open));
  }

  var _partyChecked = false;

  /// Reopening the app (a refresh in the browser): back on the party
  /// screen if that's where you were, once the party is back (a game the
  /// party is playing opens over it).
  void _backToParty(PartyService? party) {
    if (_partyChecked || party == null) return;
    final account = AccountScope.read(context);
    if (account.partyId == null) {
      _partyChecked = true;
      return;
    }
    if (!party.inParty) return;
    _partyChecked = true;
    final screen = account.partyScreen;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Back in your party: the bar says so (not Bots, as a fresh start).
      PlaySetupScope.read(context)?.mode = PlayMode.friends;
      final nav = Navigator.of(context);
      if (!screen || nav.canPop()) return;
      unawaited(nav.push(placeRoute(Place.party, (_) => const PartyScreen())));
    });
  }

  /// Reopening the app: back to the cash or Blackjack table you were
  /// seated at, if the referee still has you there (a party game comes
  /// first: [_check] opens it). Your other devices' seat opens here too
  /// ([DeviceFollower]); whichever comes first opens it, once.
  Future<void> _backToTable(PartyService party) async {
    final at = AccountScope.read(context).seatedAt;
    if (at == null) return;
    final i = at.indexOf(':');
    if (i < 0) return;
    await openSharedTable(context, party, at.substring(0, i), at.substring(i + 1));
  }

  @override
  // The party's helpers too: a member's app follows the host into them.
  Widget build(BuildContext context) => HelperWatcher(child: widget.child);
}
