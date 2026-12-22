import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/avatars/faces.dart';
import '../../core/games/gamer_link.dart';
import '../../core/online/party.dart';
import '../../core/online/screen_kind.dart';
import '../../core/online/social.dart';
import '../../core/theme/sheet.dart';
import '../../core/theme/toon.dart';

/// This device's link to Play Games or Game Center, or null: none here
/// (the browser, offline, not switched on).
GamerLink? gamerOf(BuildContext context) {
  final gamer = Social.of(PartyScope.of(context))?.gamer;
  return gamer != null && gamer.available ? gamer : null;
}

/// Settings: "Back up with Play Games" (Game Center on an iPhone), and the
/// achievements there. Nothing where there's no such service.
class BackupGroup extends StatelessWidget {
  const BackupGroup({super.key});

  @override
  Widget build(BuildContext context) {
    final gamer = gamerOf(context);
    if (gamer == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: gamer,
      builder: (context, _) => SettingsGroup(
        title: gamer.name,
        children: [
          SettingsRow.toggle(
            switchKey: const Key('back up'),
            icon: Icons.cloud_done_rounded,
            tint: Toon.green,
            label: 'Back up my player',
            // (Google's terms: people are told their results show there.)
            note:
                'One tap brings it back on a new ${ScreenKind.here.noun}. '
                'Achievements show in your ${gamer.name} profile'
                '${gamer.hub.hasFriends ? ', and friends there can find you' : ''}.',
            value: gamer.on,
            onChanged: (v) {
              if (gamer.busy) return;
              unawaited(v ? backUp(context, gamer) : _stop(context, gamer));
            },
            below: gamer.busy ? const Pending(on: true, child: SizedBox(height: 20)) : null,
          ),
          if (gamer.on)
            SettingsRow.link(
              key: const Key('store achievements'),
              icon: Icons.emoji_events_rounded,
              tint: Toon.yellow,
              label: 'Achievements in ${gamer.name}',
              onTap: () => unawaited(gamer.showAchievements()),
            ),
        ],
      ),
    );
  }

  static Future<void> _stop(BuildContext context, GamerLink gamer) async {
    final sure = await showToonDialog<bool>(
      context: context,
      builder: (context) => ToonDialog(
        icon: Icons.cloud_off_rounded,
        title: 'Stop backing up?',
        body:
            "${gamer.name} won't be able to bring this player back. "
            'Nothing else changes, and achievements already there stay.',
        actions: [
          ToonButton(
            color: Toon.card,
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('Keep it on', style: Toon.text(16)),
          ),
          ToonButton(
            key: const Key('stop backing up'),
            color: Toon.red,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Stop', style: Toon.text(16, color: Toon.on(Toon.red))),
          ),
        ],
      ),
    );
    if (sure != true) return;
    final error = await gamer.turnOff();
    if (error != null && context.mounted) _say(context, error, bad: true);
  }
}

void _say(BuildContext context, String text, {bool bad = false}) => toonSnack(
  context,
  text,
  color: bad ? null : Toon.green,
  icon: bad ? Icons.error_outline_rounded : Icons.check_rounded,
);

/// Backs this player up, asking which to keep if there's another one there
/// already.
Future<void> backUp(BuildContext context, GamerLink gamer) async {
  final done = await gamer.turnOn();
  if (!context.mounted) return;
  if (done.error case final e?) return _say(context, e, bad: true);
  final other = done.other;
  if (other == null) return _say(context, 'Backed up with ${gamer.name}.');
  final keepThis = await _pick(context, gamer, other);
  if (keepThis == null) return;
  final error = await (keepThis ? gamer.keepThis(other) : gamer.takeBack(other));
  if (!context.mounted) return;
  _say(
    context,
    error ?? (keepThis ? 'Backed up with ${gamer.name}.' : 'Welcome back, ${other.name}.'),
    bad: error != null,
  );
}

/// Two players, one [GamerLink.name]: which one goes on? True: this
/// device's; false: the one backed up; null: neither now.
Future<bool?> _pick(BuildContext context, GamerLink gamer, BackedUp other) {
  final account = gamer.social.account;
  final friends = gamer.social.friends.list.length;
  return showToonDialog<bool>(
    context: context,
    builder: (context) => ToonDialog(
      key: const Key('pick a player'),
      icon: Icons.people_alt_rounded,
      title: 'Which player is you?',
      body:
          '${gamer.name} already has a player of yours. Pick the one to go on with: '
          "they can't be added together.",
      actions: [
        ToonButton(
          key: const Key('pick not now'),
          color: Toon.card,
          onPressed: () => Navigator.of(context).pop(),
          child: Text('Not now', style: Toon.text(16)),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PlayerChoice(
            key: const Key('keep this player'),
            persona: Persona(name: account.name, look: Look.headband, avatar: account.avatar),
            title: '${account.name}, on this ${ScreenKind.here.noun}',
            detail: _worth(account, account.balance, friends),
            note: 'The other one is no longer backed up.',
            onTap: () => Navigator.of(context).pop(true),
          ),
          const SizedBox(height: Toon.gap12),
          _PlayerChoice(
            key: const Key('keep that player'),
            persona: other.persona,
            title: '${other.name}, backed up',
            detail: _worth(account, other.pips, other.friends),
            note: 'This ${ScreenKind.here.noun} leaves its own player behind.',
            onTap: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    ),
  );
}

String _worth(Account account, int? pips, int friends) => [
  if (pips != null) account.currency.format(pips),
  '$friends ${friends == 1 ? 'friend' : 'friends'}',
].join(' · ');

class _PlayerChoice extends StatelessWidget {
  const _PlayerChoice({
    super.key,
    required this.persona,
    required this.title,
    required this.detail,
    required this.note,
    required this.onTap,
  });

  final Persona persona;
  final String title, detail, note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ToonButton(
    color: Toon.card,
    padding: const EdgeInsets.all(10),
    onPressed: onTap,
    child: Row(
      children: [
        Face(persona, size: 46),
        const SizedBox(width: Toon.gap12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                textAlign: TextAlign.start,
                style: Toon.text(17, weight: FontWeight.w700),
              ),
              Text(detail, textAlign: TextAlign.start, style: Toon.text(15)),
              Text(note, textAlign: TextAlign.start, style: Toon.note),
            ],
          ),
        ),
      ],
    ),
  );
}

/// The welcome screen: "Welcome back, Luca?" when this person has a player
/// backed up (looked for by itself where that shows nothing), else a way to
/// look.
class WelcomeBack extends StatefulWidget {
  const WelcomeBack({super.key});

  @override
  State<WelcomeBack> createState() => _WelcomeBackState();
}

class _WelcomeBackState extends State<WelcomeBack> {
  Future<void> _say(Future<String?> what) async {
    final error = await what;
    if (error != null && mounted) toonSnack(context, error);
  }

  @override
  Widget build(BuildContext context) {
    final gamer = gamerOf(context);
    if (gamer == null) return const SizedBox.shrink();
    // (Once: it only looks the first time.)
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(gamer.lookForPlayer()));
    return ListenableBuilder(
      listenable: gamer,
      builder: (context, _) {
        final them = gamer.waiting;
        final account = AccountScope.read(context);
        return Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: them == null
              ? ToonButton(
                  key: const Key('look for player'),
                  color: Toon.card,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  onPressed: gamer.busy ? null : () => unawaited(_say(gamer.lookForPlayer(ask: true))),
                  child: Pending(
                    on: gamer.busy,
                    child: Text('Get my player back from ${gamer.name}', style: Toon.text(16)),
                  ),
                )
              : ToonBox(
                  key: const Key('welcome back'),
                  color: Toon.yellow,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Face(them.persona, size: 52),
                          const SizedBox(width: Toon.gap12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Welcome back, ${them.name}?',
                                  style: Toon.text(20, weight: FontWeight.w700, color: Toon.on(Toon.yellow)),
                                ),
                                Text(
                                  _worth(account, them.pips, them.friends),
                                  style: Toon.text(15, color: Toon.on(Toon.yellow)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: Toon.gap12),
                      ToonButton(
                        key: const Key('take player back'),
                        color: Toon.green,
                        onPressed: gamer.busy ? null : () => unawaited(_say(gamer.takeBack(them))),
                        child: Pending(
                          on: gamer.busy,
                          child: Text("That's me", style: Toon.text(18, weight: FontWeight.w700)),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'From ${gamer.name}. Or start as someone new below.',
                        textAlign: TextAlign.center,
                        style: Toon.text(13, weight: FontWeight.w500, color: Toon.on(Toon.yellow)),
                      ),
                    ],
                  ),
                ),
        );
      },
    );
  }
}

/// Home, once, after a few games: there's something worth keeping now.
class BackupOffer extends StatelessWidget {
  const BackupOffer({super.key});

  static const tip = 'backup.offer';

  /// Offered from this many games on.
  static const after = 5;

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final gamer = gamerOf(context);
    if (gamer == null || account.sawTip(tip)) return const SizedBox.shrink();
    if (account.notebook.records.values.fold(0, (n, r) => n + r.played) < after) {
      return const SizedBox.shrink();
    }
    return ListenableBuilder(
      listenable: gamer,
      builder: (context, _) => Fold(
        child: gamer.on
            ? null
            : Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ToonBox(
                  key: const Key('backup offer'),
                  padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                  child: Row(
                    children: [
                      const Icon(Icons.cloud_done_rounded),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Back up your player?', style: Toon.text(16, weight: FontWeight.w700)),
                            Text('Achievements show in your ${gamer.name} profile.', style: Toon.note),
                          ],
                        ),
                      ),
                      TextButton(
                        key: const Key('backup offer go'),
                        onPressed: gamer.busy
                            ? null
                            : () async {
                                await backUp(context, gamer);
                                if (gamer.on) account.tipShown(tip);
                              },
                        child: Text('Back up', style: Toon.text(15, color: Toon.purple)),
                      ),
                      IconButton(
                        key: const Key('backup offer close'),
                        tooltip: 'Not now',
                        onPressed: () => account.tipShown(tip),
                        icon: Icon(Icons.close_rounded, color: Toon.muted),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

/// Friends: "Find friends from Play Games" (Android). Looks only when
/// tapped.
class FindGamerFriends extends StatelessWidget {
  const FindGamerFriends({super.key});

  @override
  Widget build(BuildContext context) {
    final gamer = gamerOf(context);
    if (gamer == null || !gamer.hub.hasFriends) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: gamer,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: ToonButton(
          key: const Key('find gamer friends'),
          color: Toon.card,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          onPressed: gamer.busy ? null : () => unawaited(_find(context, gamer)),
          child: Pending(
            on: gamer.busy,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.person_search_rounded),
                const SizedBox(width: 8),
                Flexible(child: Text('Find friends from ${gamer.name}', style: Toon.text(16))),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Future<void> _find(BuildContext context, GamerLink gamer) async {
    final r = await gamer.findFriends();
    if (!context.mounted) return;
    if (r.error case final e?) return _say(context, e, bad: true);
    if (r.found.isEmpty) {
      // (Only backed-up players can be found.)
      toonSnack(
        context,
        'Nobody new. Friends show up here once they back up their player with ${gamer.name}.',
      );
      return;
    }
    await showToonSheet<void>(
      context,
      fit: true,
      builder: (_) => _FoundFriends(gamer: gamer, ticket: r.ticket, found: r.found),
    );
  }
}

class _FoundFriends extends StatelessWidget {
  const _FoundFriends({required this.gamer, required this.ticket, required this.found});

  final GamerLink gamer;
  final String ticket;
  final List<BackedFriend> found;

  @override
  Widget build(BuildContext context) {
    final friends = gamer.social.friends;
    return ListenableBuilder(
      listenable: friends,
      builder: (context, _) => ListView(
        key: const Key('found friends'),
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text('Playing Duel too', style: Toon.text(22, weight: FontWeight.w700)),
          Text("Add them and you're friends straight away. They're told.", style: Toon.note),
          const SizedBox(height: Toon.gap12),
          for (final f in found)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ToonBox(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    Face(f.persona, size: 42),
                    const SizedBox(width: Toon.gap12),
                    Expanded(
                      child: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Toon.text(18)),
                    ),
                    if (friends.isFriend(f.uid))
                      Text('Friends', style: Toon.text(15, color: Toon.muted))
                    else
                      ToonButton(
                        key: Key('add found ${f.name}'),
                        color: Toon.green,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        onPressed: friends.busy
                            ? null
                            : () async {
                                final error = await friends.addPlayer(f.uid, ticket: ticket);
                                if (error != null && context.mounted) _say(context, error, bad: true);
                              },
                        child: Text('Add', style: Toon.text(16, weight: FontWeight.w700)),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
