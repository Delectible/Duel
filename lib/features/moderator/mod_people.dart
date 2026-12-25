import 'dart:async';
import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/online/party.dart';
import '../../core/theme/sheet.dart';
import '../../core/theme/toon.dart';
import '../../core/web/desktop.dart';
import 'mod_bits.dart';
import 'mod_controller.dart';
import 'mod_log.dart';
import 'mod_parties.dart';

/// A player in a list; tap for details and actions.
class PlayerRow extends StatelessWidget {
  const PlayerRow({super.key, required this.player, required this.controller});

  final Doc player;
  final ModController controller;

  @override
  Widget build(BuildContext context) {
    final p = player;
    final live = isLive(p);
    return ModRow(
      key: Key('mod player ${p['uid']}'),
      leading: faceOf(p['face']),
      title: '${p['name'] ?? 'Player'}',
      tags: [
        if (live) const Tag('live', color: Toon.green),
        if (p['platform'] != null) Tag('${p['platform']}', color: Toon.teal),
        if (p['version'] != null) Tag('${p['version']}', color: Toon.card),
        if (WhoIs.of(p) case final w?)
          Tag(
            w.label.toLowerCase(),
            color: switch (w) {
              WhoIs.real => Toon.yellow,
              WhoIs.fresh => Toon.card,
              WhoIs.visit => Toon.grey,
            },
          ),
      ],
      lines: [
        live ? doing(p['doing']) : '${didLast(p['doing'])} · seen ${ago(asInt(p['seen']))}',
        '${short(p['uid'])}${p['friendCode'] != null ? ' · ${p['friendCode']}' : ''}'
            '${WhoIs.why(p).isEmpty ? '' : ' · ${WhoIs.why(p)}'}',
      ],
      onTap: () => showPlayerSheet(context, controller, '${p['uid']}'),
    );
  }
}

/// Every player, newest seen first, 50 at a time; search by name, friend
/// code or the start of a uid.
class PlayersTab extends StatefulWidget {
  const PlayersTab({super.key, required this.controller});

  final ModController controller;

  @override
  State<PlayersTab> createState() => _PlayersTabState();
}

class _PlayersTabState extends State<PlayersTab> {
  late final _field = TextEditingController(text: widget.controller.query);

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  final _focus = FocusNode();

  void _find() {
    widget.controller.search(_field.text);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    if (c.wantSearch) {
      // The search button, from another tab: straight to typing.
      c.wantSearch = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
    final busy = c.loading.contains(ModTab.players);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('mod search'),
                controller: _field,
                focusNode: _focus,
                textInputAction: TextInputAction.search,
                style: Toon.text(16),
                decoration: modInput(
                  'Name, friend code, uid or party code',
                  icon: Icons.search_rounded,
                  suffix: _field.text.isEmpty
                      ? null
                      : GestureDetector(
                          key: const Key('mod search clear'),
                          onTap: () {
                            _field.clear();
                            _find();
                          },
                          child: Icon(Icons.close_rounded, color: Toon.muted),
                        ).clickable,
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _find(),
              ),
            ),
            const SizedBox(width: 8),
            ToonButton(
              key: const Key('mod search go'),
              color: Toon.yellow,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              onPressed: _find,
              child: const Text('Find'),
            ),
          ],
        ),
        if (c.query.isNotEmpty && c.foundParties.isNotEmpty) ...[
          const ModHeading('Parties', note: 'by code or id'),
          for (final p in c.foundParties) Appear(key: ValueKey(p['id']), child: partyCard(context, c, p)),
        ],
        ModHeading(
          c.query.isEmpty ? 'Players' : 'Players found',
          note: c.query.isEmpty && c.looked != null
              ? '${c.players.length} of the last ${c.looked} seen'
              : c.query.isEmpty
              ? 'last seen first'
              : 'names start with what you typed (capitals count)',
        ),
        if (c.query.isEmpty) ...[
          ModChoice<WhoIs?>(
            name: 'players who',
            options: [('Everyone', null), for (final w in WhoIs.values) (w.label, w)],
            value: c.who,
            onChanged: (w) => c.filterPlayers(who: w, platform: c.platform),
          ),
          const SizedBox(height: 8),
          ModChoice<String?>(
            name: 'players on',
            options: const [
              ('Any device', null),
              ('Android', 'android'),
              ('iPhone', 'ios'),
              ('Browser', 'web'),
            ],
            value: c.platform,
            onChanged: (p) => c.filterPlayers(who: c.who, platform: p),
          ),
          const SizedBox(height: 8),
          Text(switch (c.who) {
            WhoIs.real => 'Came back another day, has a friend, finished games, or backed up: robots don’t.',
            WhoIs.fresh => 'First seen in the last day, with nothing yet to tell a person from a robot.',
            WhoIs.visit =>
              'Came one day, did nothing a robot wouldn’t, and hasn’t been back: mostly the stores’ test '
                  'robots and reviewers (new ones with every build).',
            null =>
              'Store robots and reviewers visit once. Real people come back, add friends or finish games.',
          }, style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted)),
          if (c.who == WhoIs.visit && c.players.isNotEmpty) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: ToonButton(
                key: const Key('mod remove visits'),
                color: Toon.card,
                radius: 10,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                onPressed: () => unawaited(_forgetVisits(context, c)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.person_off_rounded, size: 18),
                    const SizedBox(width: 6),
                    Text('Remove these ${min(c.players.length, 200)}', style: Toon.text(14)),
                  ],
                ),
              ),
            ),
          ],
        ],
        const SizedBox(height: 8),
        if (c.players.isEmpty && !busy)
          ModBlank(
            c.query.isEmpty && c.looked != null
                ? 'Nobody like that'
                : c.query.isEmpty
                ? 'No players yet'
                : 'Nobody by “${c.query}”',
            note: c.query.isEmpty
                ? null
                : 'Try the start of their name as they wrote it, or their friend code.',
            icon: Icons.person_search_rounded,
          ),
        for (final p in c.players)
          Appear(
            key: ValueKey(p['uid']),
            child: PlayerRow(player: p, controller: c),
          ),
        if (c.nextPlayers != null)
          Center(
            child: ToonButton(
              key: const Key('mod more players'),
              color: Toon.card,
              onPressed: () => unawaited(c.more(ModTab.players)),
              child: Text(c.looked != null ? 'Look further back' : '50 more'),
            ),
          ),
      ],
    );
  }
}

/// Removes the one-visit players listed (200 at a time). The referee looks
/// at each again first: anyone who has shown up since stays.
Future<void> _forgetVisits(BuildContext context, ModController c) async {
  final uids = [for (final p in c.players.take(200)) '${p['uid']}'];
  final reason = await confirmAction(
    context,
    title: 'Remove ${uids.length == 1 ? 'this player' : 'these ${uids.length} players'}?',
    text:
        'They came on one day, showed no sign of a person and haven’t been back. Their player, friend '
        'code, pips and synced progress go. Anyone back since, with friends or in a game is kept. If a '
        'real person returns, their app starts again online as a new player.',
    go: 'Remove',
    icon: Icons.person_off_rounded,
  );
  if (reason == null || !context.mounted) return;
  await runAction(
    context,
    () => c.act({'kind': 'forgetVisits', 'uids': uids, if (reason.isNotEmpty) 'reason': reason}),
    'Removed (the log says how many)',
  );
}

// --- What a moderator does about a player (the sheet and the reports share these) ---

/// Suspends [uid]: how long, and why (required). The snack bar can undo.
Future<bool> suspendPlayer(BuildContext context, ModController c, String uid, String name) async {
  final a = await askAction<int>(
    context,
    title: 'Suspend $name?',
    text:
        'No playing with other people: parties, the shared tables, invites, adding friends. They leave '
        'their party and seat now (chips back). Bot games and their pips carry on, and their app says '
        'how long.',
    icon: Icons.pause_circle_rounded,
    choices: const [('1 hour', 1), ('1 day', 24), ('7 days', 168), ('Until lifted', 0)],
    choice: 24,
    needReason: true,
    go: 'Suspend',
  );
  if (a == null || !context.mounted) return false;
  return runAction(
    context,
    () => c.act({'kind': 'suspend', 'uid': uid, 'hours': a.choice, 'reason': a.reason}),
    '$name suspended ${a.choice == 0 ? 'until lifted' : 'for ${spanWords(hours: a.choice)}'}',
    undo: () => c.act({'kind': 'unsuspend', 'uid': uid, 'reason': 'Undo'}),
  );
}

/// Resets [uid]'s name to a neutral one: how long, and whether the old
/// name is blocked for everyone. The snack bar can undo.
Future<bool> resetPlayerName(BuildContext context, ModController c, String uid, String name) async {
  final a = await askAction<int>(
    context,
    title: 'Reset $name’s name?',
    text:
        'Everyone sees a neutral name (Player and a number) instead, whatever their app sends. At a '
        'shared table they’re stood up to sit again under it. Their app tells them.',
    icon: Icons.badge_rounded,
    color: Toon.orange,
    choices: const [('1 day', 1), ('7 days', 7), ('30 days', 30), ('Until lifted', 0)],
    choice: 7,
    tick: 'Also block “$name” for everyone',
    go: 'Reset name',
  );
  if (a == null || !context.mounted) return false;
  Doc? done;
  return runAction(
    context,
    () async => done = await c.act({
      'kind': 'resetName',
      'uid': uid,
      'days': a.choice,
      'block': a.tick,
      if (a.reason.isNotEmpty) 'reason': a.reason,
    }),
    '$name’s name reset',
    undo: () async {
      await c.act({'kind': 'unlockName', 'uid': uid, 'reason': 'Undo'});
      final was = done?['was'];
      if (a.tick && was is String) {
        await c.act({
          'kind': 'words',
          'unblock': [was],
          'reason': 'Undo',
        });
      }
    },
  );
}

/// A private note on [uid] for the other moderators.
Future<bool> notePlayer(BuildContext context, ModController c, String uid, String name) async {
  final a = await askAction<void>(
    context,
    title: 'Note on $name',
    text: 'Only moderators see it, in this player’s history and the log, for 90 days.',
    icon: Icons.sticky_note_2_rounded,
    color: Toon.yellow,
    needReason: true,
    reasonHint: 'e.g. Second warning about stalling',
    go: 'Save note',
  );
  if (a == null || !context.mounted) return false;
  return runAction(context, () => c.act({'kind': 'note', 'uid': uid, 'text': a.reason}), 'Noted');
}

/// One player: who they are, what's held against them, what a moderator
/// can do, then the facts, reports and history.
Future<void> showPlayerSheet(BuildContext context, ModController c, String uid) => showToonSheet<void>(
  context,
  builder: (context) => _PlayerSheet(controller: c, uid: uid),
);

class _PlayerSheet extends StatefulWidget {
  const _PlayerSheet({required this.controller, required this.uid});

  final ModController controller;
  final String uid;

  @override
  State<_PlayerSheet> createState() => _PlayerSheetState();
}

class _PlayerSheetState extends State<_PlayerSheet> {
  late Future<Doc> _info = widget.controller.player(widget.uid);

  /// The last answer: stays up while the next one loads.
  Doc? _last;

  ModController get _c => widget.controller;

  void _reload() => setState(() {
    _info = widget.controller.player(widget.uid);
  });

  Future<void> _act(
    String title,
    String text,
    Doc body,
    String done, {
    String go = 'Do it',
    IconData icon = Icons.help_rounded,
    Doc? undo,
  }) async {
    final reason = await confirmAction(context, title: title, text: text, go: go, icon: icon);
    if (reason == null || !mounted) return;
    await runAction(
      context,
      () => _c.act({...body, if (reason.isNotEmpty) 'reason': reason}),
      done,
      undo: undo == null ? null : () => _c.act({...undo, 'reason': 'Undo'}),
    );
    if (mounted) _reload();
  }

  /// For a robot with a name or a test player: gone for good, then back to
  /// the list.
  Future<void> _remove(String name) async {
    final reason = await confirmAction(
      context,
      title: 'Remove $name for good?',
      text:
          'Their player, pips, friend code, synced account and friends go. If a real person is behind it, '
          'their app starts again online as a new player. This can’t be undone.',
      go: 'Remove',
      icon: Icons.person_remove_rounded,
      needReason: true,
    );
    if (reason == null || !mounted) return;
    final nav = Navigator.of(context);
    final ok = await runAction(
      context,
      () => _c.act({'kind': 'forgetPlayer', 'uid': widget.uid, 'reason': reason}),
      '$name removed',
    );
    if (ok && mounted) nav.pop();
  }

  static int? _amount(String text) => int.tryParse(text.replaceAll(',', '').trim());

  Future<void> _wallet(String name) async {
    final a = await askAction<void>(
      context,
      title: 'Change $name’s pips',
      text: 'Their app shows it at once.',
      icon: Icons.savings_rounded,
      color: Toon.yellow,
      field: 'Amount (minus to take)',
      fieldKeys: const TextInputType.numberWithOptions(signed: true),
      fieldFormat: [FilteringTextInputFormatter.allow(RegExp('[-0-9,]'))],
      fieldOk: (t) => (_amount(t) ?? 0) != 0,
      goFor: (t) {
        final n = _amount(t) ?? 0;
        return n < 0 ? 'Take ${chips(-n)}' : 'Give ${chips(n)}';
      },
      needReason: true,
    );
    final n = a == null ? null : _amount(a.text);
    if (a == null || n == null || !mounted) return;
    await runAction(
      context,
      () => _c.act({'kind': 'wallet', 'uid': widget.uid, 'delta': n, 'reason': a.reason}),
      n < 0 ? 'Took ${chips(-n)} pips' : 'Gave ${chips(n)} pips',
      undo: () async {
        await _c.act({'kind': 'wallet', 'uid': widget.uid, 'delta': -n, 'reason': 'Undo: ${a.reason}'});
        if (mounted) _reload();
      },
    );
    if (mounted) _reload();
  }

  Widget _held(Doc held, String name) {
    final sus = doc(held['sus']), lock = doc(held['name']);
    Widget strip(
      Color color,
      IconData icon,
      String title,
      String line,
      String lift,
      VoidCallback onLift,
      Key key,
    ) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ToonBox(
        color: Color.alphaBlend(color.withValues(alpha: 0.28), Toon.card),
        shadow: 3,
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: Row(
          children: [
            Icon(icon, size: 26, color: Toon.fg),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Toon.text(15, weight: FontWeight.w700, color: Toon.fg),
                  ),
                  Text(
                    line,
                    style: Toon.text(13, weight: FontWeight.w500, color: Toon.fg),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            RowButton(lift, key: key, color: Toon.card, onPressed: onLift),
          ],
        ),
      ),
    );
    String by(Doc h) => [
      'by ${h['byName'] ?? 'a moderator'} ${ago(asInt(h['at']))}',
      if (h['reason'] != null) '“${h['reason']}”',
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Fold(
          child: sus.isEmpty
              ? null
              : strip(
                  Toon.red,
                  Icons.pause_circle_rounded,
                  'Suspended · ${left(sus['until'])}',
                  by(sus),
                  'Lift',
                  () => unawaited(
                    _act(
                      'Lift $name’s suspension?',
                      'They can play with other people again straight away.',
                      {'kind': 'unsuspend', 'uid': widget.uid},
                      'Suspension lifted',
                      go: 'Lift it',
                      icon: Icons.play_circle_rounded,
                    ),
                  ),
                  const Key('mod lift'),
                ),
        ),
        Fold(
          child: lock.isEmpty
              ? null
              : strip(
                  Toon.orange,
                  Icons.badge_rounded,
                  'Name reset · ${left(lock['until'])}',
                  '${lock['was'] != null ? 'was “${lock['was']}” · ' : ''}${by(lock)}',
                  'Give back',
                  () => unawaited(
                    _act(
                      'Give $name their name back?',
                      'Everyone sees the name their app sends again${lock['was'] != null ? ' (“${lock['was']}”)' : ''}.',
                      {'kind': 'unlockName', 'uid': widget.uid},
                      'Name given back',
                      go: 'Give it back',
                      icon: Icons.badge_rounded,
                    ),
                  ),
                  const Key('mod unlock name'),
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Doc>(
    future: _info,
    builder: (context, snap) {
      if (snap.hasError && _last == null) return ModEmpty(error: '${snap.error}');
      final d = snap.connectionState == ConnectionState.done && snap.hasData ? (_last = snap.data) : _last;
      if (d == null) return const ModEmpty(loading: true);
      final p = doc(d['player']);
      final name = '${p['name'] ?? 'Player'}';
      final table = d['table'] as String?;
      final party = d['party'] as String?;
      final held = doc(d['held']);
      final reports = doc(d['reports']);
      final history = docs(d['history']);
      final isMod = d['mod'] == true;
      final known = p['known'] != false;
      String when(Object? ms) => ms is int ? '${day(ms)} (${ago(ms)})' : '—';
      final facts = <(String, String)>[
        (
          'Device',
          '${p['platform'] ?? '?'} · Duel ${p['version'] ?? '?'}${p['push'] == true ? ' · push on' : ''}',
        ),
        if (isLive(p)) ('Doing', doing(p['doing'])) else ('Last', didLast(p['doing'])),
        ('Last seen', when(p['seen'])),
        ('Joined', when(p['created'])),
        if (WhoIs.of(p) case final w?)
          (
            'A person?',
            switch (w) {
              WhoIs.real => 'Likely: ${WhoIs.why(p)}',
              WhoIs.fresh => 'Too new to tell',
              WhoIs.visit => 'Probably not: one visit, no sign of one',
            },
          ),
        ('Pips', d['balance'] == null ? 'no wallet yet' : chips(asInt(d['balance'])!)),
        // A report from their device was over what play can make (1.13).
        if (d['walletFlag'] case final Map<Object?, Object?> f)
          (
            'Wallet flags',
            '${f['n'] ?? 1} · last ${ago(asInt(f['at']))}: asked ${chips(asInt(f['asked']) ?? 0)}, '
                'given ${chips(asInt(f['given']) ?? 0)}',
          ),
      ];
      Widget action(String label, IconData icon, Color color, VoidCallback? onPressed, {Key? key}) =>
          ToonButton(
            key: key,
            color: color,
            radius: 12,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            onPressed: onPressed,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18),
                const SizedBox(width: 6),
                Text(label, style: Toon.text(14)),
              ],
            ),
          );
      Future<void> then(Future<bool> did) async {
        if (await did && mounted) _reload();
      }

      final total = asInt(reports['total']) ?? 0, open = asInt(reports['open']) ?? 0;
      return ListView(
        key: const Key('mod player sheet'),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          Row(
            children: [
              faceOf(p['face'], size: 64),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      runSpacing: 4,
                      children: [
                        Text(name, style: Toon.text(26, weight: FontWeight.w700)),
                        if (isLive(p)) const Tag('live', color: Toon.green),
                        if (isMod) const Tag('moderator', color: Toon.purple),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        CopyId(widget.uid),
                        if (p['friendCode'] != null) CopyId('${p['friendCode']}', label: 'the friend code'),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (!known)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'No player record for this uid (an older app, or not yet signed in).',
                style: Toon.text(13, color: Toon.muted),
              ),
            ),
          const SizedBox(height: 12),
          _held(held, name),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (held['sus'] == null && !isMod)
                action(
                  'Suspend',
                  Icons.pause_circle_rounded,
                  Toon.red,
                  () => unawaited(then(suspendPlayer(context, _c, widget.uid, name))),
                  key: const Key('mod suspend'),
                ),
              if (held['name'] == null && !isMod && known)
                action(
                  'Reset name',
                  Icons.badge_rounded,
                  Toon.orange,
                  () => unawaited(then(resetPlayerName(context, _c, widget.uid, name))),
                  key: const Key('mod reset name'),
                ),
              action(
                'Note',
                Icons.sticky_note_2_rounded,
                Toon.yellow,
                () => unawaited(then(notePlayer(context, _c, widget.uid, name))),
                key: const Key('mod note'),
              ),
              action(
                'Pips',
                Icons.savings_rounded,
                Toon.card,
                d['balance'] == null ? null : () => unawaited(_wallet(name)),
                key: const Key('mod pips'),
              ),
              if (table != null)
                action(
                  'Stand up from ${table.split(':').last}',
                  Icons.event_seat_rounded,
                  Toon.card,
                  () => unawaited(
                    _act(
                      'Stand $name up?',
                      'They leave the table; their chips go back to their pips (mid-hand: once it’s over).',
                      {'kind': 'standUp', 'table': table, 'uid': widget.uid},
                      'Stood up',
                      go: 'Stand up',
                      icon: Icons.event_seat_rounded,
                    ),
                  ),
                ),
              if (party != null)
                action(
                  'Kick from party',
                  Icons.logout_rounded,
                  Toon.card,
                  () => unawaited(
                    _act(
                      'Kick $name from the party?',
                      'As if they left: a game they’re in carries on without them (their stake is lost).',
                      {'kind': 'kick', 'party': party, 'uid': widget.uid},
                      'Kicked',
                      go: 'Kick',
                      icon: Icons.logout_rounded,
                    ),
                  ),
                ),
              if (isMod)
                action(
                  'Revoke moderator',
                  Icons.shield_rounded,
                  Toon.card,
                  () => unawaited(
                    _act(
                      'Revoke $name?',
                      'They lose the dashboard (within a few minutes on every server).',
                      {'kind': 'revokeMod', 'uid': widget.uid},
                      'Revoked',
                      go: 'Revoke',
                      icon: Icons.shield_rounded,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          for (final (k, v) in facts)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 104,
                    child: Text(k, style: Toon.text(14, color: Toon.muted)),
                  ),
                  Expanded(
                    child: Text(v, style: Toon.text(15, weight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          ModHeading(
            'Reports',
            note: total == 0
                ? 'none against them'
                : '$total against${open > 0 ? ' · $open open' : ''} · in the last 30 days',
          ),
          for (final r in docs(reports['latest']))
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.flag_rounded,
                      size: 16,
                      color: r['open'] == true ? Toon.orange : Toon.muted,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      [
                        reasonWords(r['reason']),
                        if (r['aboutName'] != null && r['aboutName'] != name) 'as “${r['aboutName']}”',
                        '${doc(r['where'])['label'] ?? ''}',
                        'by ${r['byName'] ?? short(r['by'])}',
                        ago(asInt(r['at'])),
                        if (r['open'] != true) closedWords(doc(r['closed'])['how']),
                      ].where((x) => x.isNotEmpty).join(' · '),
                      style: Toon.text(13, weight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ),
          if ((asInt(reports['made']) ?? 0) > 0)
            Text(
              'Has sent ${reports['made']} ${reports['made'] == 1 ? 'report' : 'reports'} about others.',
              style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
            ),
          ModHeading(
            'History',
            note: history.isEmpty ? 'nothing done or noted' : 'what moderators did and noted',
          ),
          for (final e in history)
            Appear(
              key: ValueKey(e['id']),
              child: LogRow(entry: e, byLine: false),
            ),
          if (docs(d['devices']).isNotEmpty)
            ModMore(
              title: 'Devices',
              note: '${docs(d['devices']).length}',
              children: [
                const SizedBox(height: 6),
                for (final dv in docs(d['devices']))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '${dv['label'] ?? dv['platform'] ?? '?'} · added ${when(dv['added'])} · seen ${when(dv['seen'])}'
                      '${dv['push'] == true ? ' · push on' : ''}',
                      style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
                    ),
                  ),
              ],
            ),
          if (known && !isMod) ...[
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: action(
                'Remove player for good',
                Icons.person_remove_rounded,
                Toon.card,
                () => unawaited(_remove(name)),
                key: const Key('mod forget player'),
              ),
            ),
          ],
        ],
      );
    },
  );
}

/// Why someone was reported, in words.
String reasonWords(Object? reason) => switch (reason) {
  'name' => 'Offensive name',
  'play' => 'Cheating or stalling',
  _ => 'Something else',
};

/// How a report was dealt with.
String closedWords(Object? how) => switch (how) {
  'dismissed' => 'dismissed',
  'suspend' => 'suspended for it',
  'resetName' => 'name reset',
  _ => 'closed',
};
