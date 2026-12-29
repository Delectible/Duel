import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/avatars/faces.dart';
import '../../core/online/blocks.dart';
import '../../core/online/friends_service.dart';
import '../../core/online/party.dart';
import '../../core/online/social.dart';
import '../../core/session/places.dart';
import '../../core/session/play_setup.dart';
import '../../core/sound/sound.dart';
import '../../core/theme/desktop.dart' show OneLine;
import '../../core/theme/toon.dart';
import '../../games/catalog.dart';
import '../../games/poker/lounge/lounge_play.dart';
import '../../games/poker/ui/lounge_games.dart';
import '../friends/friends_screen.dart';
import '../friends/invites.dart';
import '../party/arrival.dart' show nameList;
import '../party/crew.dart';
import '../store/gifts.dart';
import '../store/store_screen.dart';
import 'home_screen.dart' show JumpBackIn, openGameFromHome;

/// One line on home for what's going on, the thing that matters most first:
/// a present to open, a friend's invite, a finished challenge, the people
/// from your last party, a friend who's on, one of today's challenges,
/// your next boss (not while Jump back in has something: one game to go to
/// is enough). More than one: dots under it, and a swipe (or a tap on the
/// dots) shows the next. It never turns by itself. Nothing to say: nothing
/// there.
///
/// In a party only presents and finished challenges: the party has its own
/// cards.
class HomeStrip extends StatefulWidget {
  const HomeStrip({super.key, required this.setup});

  final PlaySetup setup;

  /// How long who's online is believed after it was asked.
  static const believed = Duration(minutes: 10);

  @override
  State<HomeStrip> createState() => _HomeStripState();
}

class _HomeStripState extends State<HomeStrip> with WidgetsBindingObserver {
  FriendsService? _friends;
  Blocks? _blocks;

  /// The line swiped to (null: the first), and which way it came from.
  String? _at;
  String? _first;
  var _forward = true;

  /// For when an invite runs out or who's online gets old.
  Timer? _stale;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final party = PartyScope.of(context);
    final friends = Social.of(party)?.friends, blocks = Blocks.of(party);
    if (friends != _friends) {
      _friends?.removeListener(_changed);
      _friends = friends?..addListener(_changed);
    }
    if (blocks != _blocks) {
      _blocks?.removeListener(_changed);
      _blocks = blocks?..addListener(_changed);
    }
    // Home again (or still): who's on now?
    if (ModalRoute.isCurrentOf(context) ?? true) _freshen();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted && (ModalRoute.of(context)?.isCurrent ?? true)) {
      _freshen();
    }
  }

  /// Asks who's online, at most every few minutes, and only where it would
  /// show (in no party).
  void _freshen() {
    final party = PartyScope.read(context);
    if (party == null || party.inParty || AccountScope.read(context).partyId != null) return;
    final friends = _friends;
    // (Never asked: the first hello does.)
    if (friends == null || !friends.loaded) return;
    scheduleMicrotask(friends.freshen);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _friends?.removeListener(_changed);
    _blocks?.removeListener(_changed);
    _stale?.cancel();
    super.dispose();
  }

  void _say(String? text) {
    if (text != null && mounted) toonSnack(context, text);
  }

  void _push(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

  List<(String, Widget)> _lines(Account account, PartyService? party) {
    final social = Social.of(party), friends = social?.friends;
    final alone = widget.setup.mode != PlayMode.friends || party == null || !party.inParty;
    final free = alone && account.partyId == null;
    final gifts = friends?.gifts ?? const <Gift>[];
    final asked = friends?.at;
    final known = asked != null && DateTime.now().difference(asked) < HomeStrip.believed;
    final on = [
      if (known && free)
        for (final f in friends!.list)
          if (f.online && !(_blocks?.has(f.uid) ?? false)) f,
    ];
    final crew = CrewRow.crew(account, party);
    final crewLine = [if (crew.isNotEmpty) ('crew', const CrewRow())];
    // The last table first, unless it's others who are on now.
    final crewFirst = on.isEmpty || crew.any((m) => on.any((f) => f.uid == m.uid));
    final played = account.gamesPlayed > 0;
    final today = account.daily;
    // The challenge that's furthest along.
    int? next;
    for (var i = 0; i < today.length; i++) {
      if (account.dailyDone(i) || account.dailyClaimed(i)) continue;
      double share(int i) => account.dailyProgress(i) / today[i].goal;
      if (next == null || share(i) > share(next)) next = i;
    }
    // (After Hours, once that's yours and the first ladder's done.)
    final boss =
        Boss.ladder.elementAtOrNull(account.bossesBeaten) ??
        (account.hasAfterHours ? Boss.lateLadder.elementAtOrNull(account.lateBossesBeaten) : null);
    return [
      if (gifts.isNotEmpty)
        (
          'gift ${gifts.first.id}',
          _Line(
            id: 'gift',
            color: Toon.yellow,
            leading: GiftBox(size: 40, color: giftColor(gifts.first.id)),
            title: 'A present from ${gifts.first.from}',
            line: gifts.length == 1 ? 'Wrapped and waiting' : 'And ${gifts.length - 1} more',
            action: 'Open',
            onTap: () => unawaited(openGifts(context)),
          ),
        ),
      if (free && party != null)
        for (final i in friends?.invites ?? const <PendingInvite>[])
          (
            'invite ${i.uid}',
            _Line(
              id: 'invite',
              color: Toon.yellow,
              leading: Face(i.persona, size: 40),
              title: '${i.from} invites you',
              line: 'Join their party',
              action: 'Join',
              onTap: () => unawaited(openInvite(context, party, i.data)),
            ),
          ),
      for (var i = 0; i < today.length; i++)
        if (account.dailyDone(i) && !account.dailyClaimed(i))
          (
            'ready $i',
            _Line(
              id: 'ready',
              color: Toon.yellow,
              leading: const IconTile(Icons.emoji_events_rounded, Toon.green, size: 40),
              title: 'Challenge done!',
              line: '${today[i].title}: ${account.money(today[i].reward)}',
              action: 'Collect',
              onTap: () {
                if (!account.claimDaily(i)) return;
                Sound.play(Sfx.collect);
                Haptics.confirm();
              },
            ),
          ),
      if (free && crewFirst) ...crewLine,
      if (on.isNotEmpty)
        (
          'friend',
          _Line(
            id: 'friend',
            leading: SizedBox(
              width: 40.0 + 14 * (on.take(2).length - 1),
              height: 40,
              child: Stack(
                children: [
                  for (final (i, f) in on.take(2).indexed)
                    Positioned(left: 14.0 * i, child: Face(f.persona, size: 40)),
                ],
              ),
            ),
            title: on.length == 1 ? on.first.name : nameList([for (final f in on) f.name]),
            line: on.length == 1 ? friendStatus(on.first) : 'Online now',
            dot: true,
            action: on.length == 1 ? 'Invite' : 'See',
            onTap: () => on.length == 1
                ? unawaited(inviteFriend(context, social!, on.first, say: _say))
                : unawaited(
                    Navigator.of(context).push(placeRoute(Place.friends, (_) => const FriendsScreen())),
                  ),
          ),
        ),
      if (free && !crewFirst) ...crewLine,
      if (free && played && next != null)
        (
          'challenge',
          () {
            final c = today[next!];
            final game = widget.setup.mode == PlayMode.bots ? gameById(c.game) : null;
            return _Line(
              id: 'challenge',
              leading: const IconTile(Icons.flag_rounded, Toon.blue, size: 40),
              title: account.dailyProgress(next) > 0
                  ? 'Daily challenge ${account.dailyProgress(next)}/${c.goal}'
                  : 'Daily challenge',
              line: '${c.title} for ${account.money(c.reward)}',
              action: game != null ? 'Play' : 'See all',
              onTap: () => game != null
                  ? openGameFromHome(context, game, widget.setup)
                  : _push(const StoreScreen(tab: StoreTab.daily)),
            );
          }(),
        ),
      // The next boss, once you've played some poker.
      if (free &&
          boss != null &&
          (account.bossesBeaten > 0 || account.stats('holdem').played > 0) &&
          !JumpBackIn.any(account, widget.setup))
        (
          'boss',
          _Line(
            id: 'boss',
            leading: Face(boss.rival.persona, size: 40),
            title: '${boss.late ? 'After Hours' : 'Next boss'}: ${boss.name}',
            line: 'Beat them for ${account.money(boss.prize)}',
            action: 'Go',
            onTap: () => _push(BossTablesScreen(late: boss.late)),
          ),
        ),
    ];
  }

  void _watchClock() {
    _stale?.cancel();
    final friends = _friends;
    if (friends == null) return;
    final now = DateTime.now();
    final ends = [
      if (friends.at case final at?) at.add(HomeStrip.believed),
      for (final i in friends.invites) i.at.add(PendingInvite.life),
    ].where((t) => t.isAfter(now)).toList()..sort();
    if (ends.isEmpty) return;
    _stale = Timer(ends.first.difference(now) + const Duration(seconds: 1), _changed);
  }

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final lines = _lines(account, PartyScope.of(context));
    _watchClock();
    // Something new on top is worth seeing, wherever you'd swiped to.
    if (lines.firstOrNull?.$1 != _first) {
      _first = lines.firstOrNull?.$1;
      _at = null;
      _forward = true;
    }
    var at = lines.indexWhere((l) => l.$1 == _at);
    if (at < 0) at = 0;
    void go(int by) {
      if (lines.length < 2) return;
      Haptics.tick();
      setState(() {
        _forward = by > 0;
        _at = lines[(at + by) % lines.length].$1;
      });
    }

    return CrewKeeper(
      child: lines.isEmpty
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                key: const Key('home strip'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  GestureDetector(
                    onHorizontalDragEnd: lines.length < 2
                        ? null
                        : (d) {
                            final v = d.primaryVelocity ?? 0;
                            if (v.abs() > 60) go(v < 0 ? 1 : -1);
                          },
                    child: AnimatedSwitcher(
                      duration: Motion.of(Motion.normal),
                      switchInCurve: Motion.ease,
                      switchOutCurve: Motion.exit,
                      layoutBuilder: (current, previous) => Stack(
                        children: [
                          for (final p in previous)
                            Positioned(left: 0, right: 0, top: 0, child: IgnorePointer(child: p)),
                          ?current,
                        ],
                      ),
                      // In from the side it was swiped from.
                      transitionBuilder: (child, t) => FadeTransition(
                        opacity: t,
                        child: SlideTransition(
                          position: t.drive(
                            Tween(
                              begin: Offset(
                                (child.key == ValueKey('line ${lines[at].$1}')) == _forward ? 0.12 : -0.12,
                                0,
                              ),
                              end: Offset.zero,
                            ),
                          ),
                          child: child,
                        ),
                      ),
                      child: ConstrainedBox(
                        key: ValueKey('line ${lines[at].$1}'),
                        // (One height, whatever the line: the games don't move.)
                        constraints: const BoxConstraints(minHeight: 62, minWidth: double.infinity),
                        child: lines[at].$2,
                      ),
                    ),
                  ),
                  if (lines.length > 1)
                    Center(
                      child: Tappable(
                        key: const Key('strip dots'),
                        radius: 10,
                        label: 'Next, ${at + 1} of ${lines.length}',
                        onTap: () => go(1),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 9, 24, 5),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 6,
                            children: [
                              for (var i = 0; i < lines.length; i++)
                                AnimatedContainer(
                                  duration: Motion.of(Motion.normal),
                                  width: i == at ? 16 : 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: i == at ? Toon.fg : Toon.muted.withValues(alpha: 0.45),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

/// One of the strip's lines: a picture, two short lines, one button.
class _Line extends StatelessWidget {
  const _Line({
    required this.id,
    required this.leading,
    required this.title,
    required this.line,
    required this.action,
    required this.onTap,
    this.color,
    this.dot = false,
  });

  final String id;
  final Widget leading;
  final String title, line, action;
  final VoidCallback onTap;
  final Color? color;

  /// A green dot before [line]: online.
  final bool dot;

  @override
  Widget build(BuildContext context) {
    final fill = color ?? Toon.card;
    final fg = color == null ? Toon.fg : Toon.on(fill);
    return ToonBox(
      key: Key('strip $id'),
      color: fill,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Toon.text(16, weight: FontWeight.w700, color: fg),
                ),
                Row(
                  children: [
                    if (dot) ...[
                      Container(
                        width: 9,
                        height: 9,
                        decoration: const BoxDecoration(color: Toon.green, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 5),
                    ],
                    Expanded(
                      child: OneLine(
                        line,
                        style: Toon.text(13, weight: FontWeight.w600, color: color == null ? Toon.muted : fg),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ToonButton(
            key: Key('strip $id go'),
            color: Toon.green,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            onPressed: onTap,
            child: Text(
              action,
              style: Toon.text(15, weight: FontWeight.w700, color: Toon.on(Toon.green)),
            ),
          ),
        ],
      ),
    );
  }
}
