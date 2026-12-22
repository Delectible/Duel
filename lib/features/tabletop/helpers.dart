import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/online/doing.dart';
import '../../core/online/party.dart';
import '../../core/session/play_setup.dart';
import '../../core/session/seats.dart';
import '../../core/sound/sound.dart';
import '../../core/theme/toon.dart';
import '../../games/bank/ui/bank_companion.dart';
import '../../games/tile_art.dart';
import '../party/lobby.dart';
import 'helper_session.dart';
import 'scorer/scorer_screen.dart';
import 'tool_art.dart';
import 'tools/card_dealer.dart';
import 'tools/chip_bank.dart';
import 'tools/dice_tray.dart';
import 'tools/flip_spin.dart';
import 'tools/team_picker.dart';
import 'tools/turn_picker.dart';
import '../../core/session/places.dart';

/// A Tabletop helper: its tile and its page. In a party the host opens it
/// for everyone ([HelperKind.id] is the party's `helper.kind`); [party]
/// false: one screen only (fingers on the screen), never shared.
class HelperInfo extends HelperKind {
  const HelperInfo({
    required super.id,
    required super.title,
    required super.called,
    required this.line,
    required this.icon,
    required this.art,
    required this.color,
    required this.tileKey,
    required this.page,
    super.gameLike,
    this.party = true,
    this.panel,
  });

  /// Under the tile's title.
  final String line;

  /// Its glyph, beside its name in a button.
  final IconData icon;

  /// Its picture (`tool_art.dart`), one of the games' family: on its tile
  /// and wherever there's room for it.
  final Widget Function() art;
  final Color color;

  /// The tile's key ('tool chips').
  final String tileKey;
  final WidgetBuilder page;
  final bool party;

  /// The panel the host opens it on (the chip bank: on everyone's phones,
  /// or one in the middle).
  final String? Function(BuildContext context)? panel;
}

/// Every helper, in the Tabletop screen's order (the Score counter first,
/// on its own big tile).
final List<HelperInfo> helpers = [
  HelperInfo(
    id: 'scorer',
    title: 'Score counter',
    called: 'the score counter',
    line: 'So nobody has to do the maths.',
    icon: Icons.scoreboard_rounded,
    art: () => const ScoreArt(),
    color: Toon.blue,
    tileKey: 'score counter',
    page: (_) => const ScorerEntry(),
  ),
  HelperInfo(
    id: 'first',
    title: 'Who goes first',
    called: 'who goes first',
    line: 'Ends the argument.',
    icon: Icons.touch_app_rounded,
    art: () => const FirstArt(),
    color: Toon.red,
    tileKey: 'tool first',
    page: (_) => const TurnPicker(),
    party: false,
  ),
  HelperInfo(
    id: 'teams',
    title: 'Team picker',
    called: 'the team picker',
    line: 'Nobody\'s picked last.',
    icon: Icons.groups_rounded,
    art: () => const TeamsArt(),
    color: Toon.green,
    tileKey: 'tool teams',
    page: (_) => const TeamPicker(),
  ),
  HelperInfo(
    id: 'dice',
    title: 'Dice tray',
    called: 'the dice tray',
    line: 'No dice on the floor.',
    icon: Icons.casino_rounded,
    art: () => const DiceArt(),
    color: Toon.orange,
    tileKey: 'tool dice',
    page: (_) => const DiceTray(),
  ),
  HelperInfo(
    id: 'coin',
    title: 'Coin flip',
    called: 'the coin flip',
    line: 'Call it in the air.',
    icon: Icons.monetization_on_rounded,
    art: () => const CoinArt(),
    color: Toon.yellow,
    tileKey: 'tool coin',
    page: (_) => const FlipSpin(),
  ),
  HelperInfo(
    id: 'wheel',
    title: 'Spinner',
    called: 'the spinner',
    line: 'Let the wheel decide.',
    icon: Icons.donut_large_rounded,
    art: () => const WheelArt(),
    color: Toon.purple,
    tileKey: 'tool wheel',
    page: (_) => const FlipSpin(wheel: true),
  ),
  HelperInfo(
    id: 'dealer',
    title: 'Card dealer',
    called: 'the card dealer',
    line: 'Deals. Never peeks.',
    icon: Icons.style_rounded,
    art: () => const DealerArt(),
    color: Toon.teal,
    tileKey: 'tool dealer',
    page: (_) => const CardDealer(),
    gameLike: true,
  ),
  HelperInfo(
    id: 'chips',
    title: 'Chip bank',
    called: 'the chip bank',
    line: 'The pot, kept honest.',
    icon: Icons.toll_rounded,
    art: () => const ChipsArt(),
    color: Toon.blue,
    tileKey: 'tool chips',
    page: (_) => const ChipBank(),
    gameLike: true,
    panel: chipsPanel,
  ),
  HelperInfo(
    id: 'bank',
    title: 'Bank! helper',
    called: 'Bank!',
    line: 'You roll. It counts.',
    icon: Icons.savings_rounded,
    art: () => const BankArt(),
    color: Toon.red,
    tileKey: 'tool bank helper',
    page: (_) => const BankCompanionSetup(),
    gameLike: true,
    panel: (_) => 'setup',
  ),
];

HelperInfo? helperById(String? id) => helpers.where((h) => h.id == id).firstOrNull;

/// A helper's page, as a route: alone ([alone]: even in a party, with the
/// party out of sight) or the party's session.
Route<void> helperRoute(HelperInfo h, {bool alone = false}) => MaterialPageRoute<void>(
  settings: RouteSettings(name: 'helper ${h.id}', arguments: Place.helper(h.id)),
  builder: (context) {
    final page = HelperFrame(
      kind: h,
      child: Builder(builder: h.page),
    );
    if (!alone) return page;
    return PlaySetupScope(
      setup: PlaySetup()..mode = PlaySetupScope.read(context)?.mode ?? PlayMode.bots,
      child: page,
    );
  },
);

void _say(BuildContext context, String text) => toonSnack(context, text);

/// Opens helper [id] from a tile (or a game's "Play at home"). Alone it
/// just opens. In a party only the host opens one, for everyone (one at a
/// time); a member gets the one the host has open, or is told only the
/// host opens them (ask the host, or leave the party to use it alone).
Future<void> openHelper(BuildContext context, String id) async {
  final h = helperById(id);
  if (h == null) return;
  final nav = Navigator.of(context);
  final p = PlaySetupScope.read(context)?.party;
  if (p == null || p.party == null || !h.party) {
    await nav.push(helperRoute(h));
    return;
  }
  final running = p.helper;
  final open = helperById(running?.kind);
  if (!p.isHost) {
    if (open != null) {
      if (open.id != id) _say(context, '${p.hostName} has ${open.called} open: here it is.');
      await HelperSessions.push(p, nav, running!.id, helperRoute(open));
      return;
    }
    final pick = await showToonDialog<String>(
      context: context,
      builder: (context) => _OnlyTheHost(host: p.hostName, helper: h),
    );
    if (!context.mounted) return;
    switch (pick) {
      case 'ask':
        final error = await p.helperCall(ask: id);
        if (context.mounted) _say(context, error ?? 'Asked ${p.hostName} for ${h.called}.');
      case 'leave':
        if (await p.leave() case final error?) {
          if (context.mounted) _say(context, error);
          return;
        }
        if (context.mounted) await nav.push(helperRoute(h, alone: true));
    }
    return;
  }
  // The host. A game first: this one's just for you meanwhile.
  if (p.playing) {
    _say(context, 'Your party is playing ${gameName(p.match?['game'] as String?)}: this is just for you.');
    await nav.push(helperRoute(h, alone: true));
    return;
  }
  if (open != null && open.id != id && open.gameLike) {
    final ok = await askToonSwitch(context, from: open, to: h);
    if (!ok || !context.mounted) return;
  }
  final error = open?.id == id ? null : await p.helperCall(kind: id, panel: h.panel?.call(context));
  if (!context.mounted) return;
  if (error != null) {
    _say(context, '$error (${h.called} is just for you for now)');
    await nav.push(helperRoute(h, alone: true));
    return;
  }
  final session = p.helper;
  if (session == null) {
    await nav.push(helperRoute(h));
  } else {
    await HelperSessions.push(p, nav, session.id, helperRoute(h));
  }
}

/// The host, moving the party from one game-like helper to another.
Future<bool> askToonSwitch(BuildContext context, {required HelperKind from, required HelperKind to}) async {
  final ok = await showToonDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: Toon.paper,
      title: Text('Close ${from.called} for everyone?', style: Toon.text(20, weight: FontWeight.w700)),
      content: Text(
        'Your party moves to ${to.called} with you.',
        style: Toon.text(16, weight: FontWeight.w500),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        TextButton(
          key: const Key('helper switch'),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Switch'),
        ),
      ],
    ),
  );
  return ok == true;
}

/// A member: helpers open from the host.
class _OnlyTheHost extends StatelessWidget {
  const _OnlyTheHost({required this.host, required this.helper});

  final String host;
  final HelperInfo helper;

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Colors.transparent,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: ToonBox(
        color: Toon.paper,
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: 52, child: FittedBox(child: helper.art())),
            const SizedBox(height: 6),
            Text(
              'Only the host opens helpers',
              textAlign: TextAlign.center,
              style: Toon.text(22, weight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              'In a party, $host opens a helper for everyone and your screen follows it. '
              'Ask $host for ${helper.called}, or leave the party to use it on your own.',
              textAlign: TextAlign.center,
              style: Toon.text(15, weight: FontWeight.w500),
            ),
            const SizedBox(height: 16),
            ToonButton(
              key: const Key('helper ask'),
              color: Toon.green,
              onPressed: () => Navigator.pop(context, 'ask'),
              child: FittedBox(child: Text('Ask $host', maxLines: 1)),
            ),
            const SizedBox(height: 8),
            ToonButton(
              key: const Key('helper leave party'),
              color: Toon.card,
              onPressed: () => Navigator.pop(context, 'leave'),
              child: const FittedBox(child: Text('Leave the party', maxLines: 1)),
            ),
            const SizedBox(height: 8),
            ToonButton(
              key: const Key('helper cancel'),
              color: Toon.card,
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Opens the party's running helper (a member's app following the host,
/// or the host back into it): a jump, so back from it goes up (to home, or
/// to Tabletop if that's where you were), not back through the menus.
void openPartyHelper(NavigatorState nav, PartyService p) {
  final h = p.helper;
  final info = helperById(h?.kind);
  if (h == null || info == null || HelperSessions.showing(p, h.id)) return;
  unawaited(
    jump(
      nav,
      Place.helper(info.id),
      over: const {Place.tabletop},
      open: () => HelperSessions.push(p, nav, h.id, helperRoute(info)),
    ),
  );
}

/// Around home: a member's app opens each helper the host opens, by
/// itself, once (not over a game or a table); the host hears when someone
/// asks for one.
class HelperWatcher extends StatefulWidget {
  const HelperWatcher({super.key, required this.child});

  final Widget child;

  @override
  State<HelperWatcher> createState() => _HelperWatcherState();
}

class _HelperWatcherState extends State<HelperWatcher> {
  PartyService? _party;
  Object? _asked;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final party = PartyScope.of(context);
    if (party == _party) return;
    _party?.removeListener(_check);
    _party = party?..addListener(_check);
    // An ask from before this app opened isn't news.
    _asked = party?.helperAsk?['at'];
    _check();
  }

  @override
  void dispose() {
    _party?.removeListener(_check);
    super.dispose();
  }

  void _check() {
    final p = _party;
    if (p == null || !mounted || p.party == null) return;
    final ask = p.helperAsk;
    if (p.isHost && ask != null && ask['at'] != _asked) {
      _asked = ask['at'];
      final h = helperById(ask['kind'] as String?);
      final who = p.members.where((m) => m.uid == ask['by']).firstOrNull?.persona.name;
      if (h != null && who != null && p.helper?.kind != h.id) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ScaffoldMessenger.maybeOf(context)
            ?..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text('$who asks for ${h.called}'),
                duration: const Duration(seconds: 8),
                action: SnackBarAction(
                  key: const Key('helper ask open'),
                  label: 'Open',
                  onPressed: () => unawaited(openHelper(context, h.id)),
                ),
              ),
            );
        });
      }
    }
    final h = p.helper;
    if (h == null || p.isHost || HelperSessions.opened(p, h.id) || HelperSessions.showing(p, h.id)) return;
    // Not over a game, a table or a game against bots.
    if (p.inGame || Seats.current != null || !const {'home', 'menu', 'party'}.contains(Doing.now.kind)) {
      return;
    }
    if (helperById(h.kind) == null) return;
    HelperSessions.markOpened(p, h.id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || p.helper?.id != h.id) return;
      Sound.play(Sfx.tap, gain: 0.6);
      openPartyHelper(Navigator.of(context), p);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Home, the party and friends: the party's helper, when it's open and
/// not on screen ("Bank! is open · Join"); the host sees what members ask
/// for.
class HelperBanner extends StatelessWidget {
  const HelperBanner({super.key, this.padding = const EdgeInsets.only(bottom: 12)});

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final p = PartyScope.of(context);
    if (p == null) return const SizedBox.shrink();
    // Rebuilt as its pages open and close too.
    return ListenableBuilder(
      listenable: HelperSessions.listenable(p),
      builder: (context, _) => _build(context, p),
    );
  }

  Widget _build(BuildContext context, PartyService p) {
    if (p.party == null) return const SizedBox.shrink();
    final h = p.helper;
    final info = helperById(h?.kind);
    if (h != null && info != null) {
      if (HelperSessions.showing(p, h.id)) return const SizedBox.shrink();
      return _banner(
        context,
        key: const Key('helper banner'),
        info: info,
        text: p.isHost ? '${info.title} is open for your party' : '${p.hostName} has ${info.called} open',
        button: p.isHost ? 'Back to it' : 'Join',
        onTap: () => openPartyHelper(Navigator.of(context), p),
        onClose: p.isHost ? () => unawaited(p.helperCall(id: h.id)) : null,
      );
    }
    final ask = p.helperAsk;
    final asked = helperById(ask?['kind'] as String?);
    final who = p.members.where((m) => m.uid == ask?['by']).firstOrNull?.persona.name;
    if (!p.isHost || asked == null || who == null) return const SizedBox.shrink();
    return _banner(
      context,
      key: const Key('helper asked'),
      info: asked,
      text: '$who asks for ${asked.called}',
      button: 'Open',
      onTap: () => unawaited(openHelper(context, asked.id)),
      // Not now: the ask goes.
      onClose: () => unawaited(p.helperCall()),
    );
  }

  Widget _banner(
    BuildContext context, {
    required Key key,
    required HelperInfo info,
    required String text,
    required String button,
    required VoidCallback onTap,
    VoidCallback? onClose,
  }) => Padding(
    padding: padding,
    child: ToonBox(
      key: key,
      color: info.color,
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      child: Row(
        children: [
          SizedBox(height: 30, child: FittedBox(child: info.art())),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Toon.text(15, weight: FontWeight.w700, color: Toon.on(info.color)),
            ),
          ),
          const SizedBox(width: 6),
          ToonButton(
            key: const Key('helper banner go'),
            color: Toon.yellow,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            onPressed: onTap,
            child: Text(
              button,
              style: Toon.text(15, weight: FontWeight.w700, color: Toon.inkLight),
            ),
          ),
          if (onClose != null)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: ToonButton(
                key: const Key('helper banner close'),
                color: Toon.card,
                padding: const EdgeInsets.all(6),
                tooltip: 'Close it for everyone',
                onPressed: onClose,
                child: const Icon(Icons.close_rounded, size: 18),
              ),
            ),
        ],
      ),
    ),
  );
}
