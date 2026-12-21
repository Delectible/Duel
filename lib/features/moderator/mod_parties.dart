import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/avatars/faces.dart';
import '../../core/online/party.dart';
import '../../core/theme/toon.dart';
import 'mod_bits.dart';
import 'mod_controller.dart';
import 'mod_people.dart';
import '../../core/web/desktop.dart';

/// Every party with who's in it: kick someone, end its game, end it.
/// Live games whose party isn't listed come after.
class PartiesTab extends StatelessWidget {
  const PartiesTab({super.key, required this.data, required this.controller});

  final Doc data;
  final ModController controller;

  @override
  Widget build(BuildContext context) {
    final parties = docs(data['parties']);
    final others = docs(data['others']);
    final stuck = docs(data['matches']).where((m) => m['stuck'] == true).length;
    final hours = asInt(data['hours']) ?? controller.hours;
    final lingering = asInt(data['lingeringParties']) ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatGrid(
          tiles: [
            ('Open', compact(asNum(data['partyCount']) ?? 0), null),
            ('Idle $hours h+', compact(lingering), lingering > 0 ? Toon.orange : null),
            ('Live games', compact(asNum(data['liveCount']) ?? 0), null),
            ('Stuck games', '$stuck', stuck > 0 ? Toon.red : null),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Idle after', style: Toon.text(15)),
            for (final h in const [1, 6, 24, 72])
              ToonButton(
                key: Key('mod hours $h'),
                color: h == hours ? Toon.yellow : Toon.card,
                radius: 10,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                onPressed: () => controller.lingerHours(h),
                child: Text('$h h', style: Toon.text(14)),
              ),
            ToonButton(
              key: const Key('mod clear lingering'),
              color: Toon.red,
              radius: 10,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              onPressed: () => unawaited(
                _partyDo(
                  context,
                  controller,
                  icon: Icons.cleaning_services_rounded,
                  title: 'Clear everything idle for $hours h?',
                  text:
                      'Live games nobody has touched for $hours hours end (stakes back to those still in), '
                      'and parties unchanged for $hours hours close (unless someone is looking at one).',
                  body: {'kind': 'clearLingering', 'hours': hours},
                  done: 'Cleared',
                  go: 'Clear',
                ),
              ),
              child: Text('Clear idle', style: Toon.text(14)),
            ),
          ],
        ),
        ModHeading('Parties', note: parties.length >= 50 ? 'the 50 changed last' : 'changed last first'),
        if (parties.isEmpty)
          const ModBlank(
            'No parties open',
            note: 'They show here as people make them.',
            icon: Icons.groups_rounded,
          ),
        for (final p in parties) Appear(key: ValueKey(p['id']), child: partyCard(context, controller, p)),
        if (others.isNotEmpty) ...[
          const ModHeading('Other live games', note: 'their party isn’t listed above'),
          for (final m in others)
            ModRow(
              key: Key('mod match ${m['id']}'),
              title: '${m['game']}',
              color: m['stuck'] == true ? stuckTint() : null,
              tags: _gameTags(m),
              lines: [((m['names'] as List?) ?? const []).join(', '), _gameLine(m)],
              trailing: RowButton('End', onPressed: () => _endGame(context, controller, m)),
            ),
        ],
      ],
    );
  }
}

Future<void> _partyDo(
  BuildContext context,
  ModController controller, {
  required String title,
  required String text,
  required Doc body,
  required String done,
  String go = 'Do it',
  IconData icon = Icons.help_rounded,
}) async {
  final reason = await confirmAction(context, title: title, text: text, go: go, icon: icon);
  if (reason == null || !context.mounted) return;
  await runAction(context, () => controller.act({...body, if (reason.isNotEmpty) 'reason': reason}), done);
}

void _endGame(BuildContext context, ModController controller, Doc game) => unawaited(
  _partyDo(
    context,
    controller,
    icon: Icons.sports_esports_rounded,
    title: 'End this ${game['game']} game?',
    text: 'Everyone still in gets their stake back, as when the host ends it. This can’t be undone.',
    body: {'kind': 'endMatch', 'match': game['id']},
    done: 'Game ended',
    go: 'End it',
  ),
);

/// A party's card with its buttons wired up: kick, end its game, end it;
/// a tap on a member opens their sheet.
Widget partyCard(BuildContext context, ModController controller, Doc p) => PartyCard(
  party: p,
  onEndGame: (g) => _endGame(context, controller, g),
  onMember: (m) => showPlayerSheet(context, controller, '${m['uid']}'),
  onKick: (m) => unawaited(
    _partyDo(
      context,
      controller,
      icon: Icons.logout_rounded,
      title: 'Kick ${m['name']}?',
      text:
          'Out of party ${p['code']}, as if they left: a game they’re in carries on without them '
          '(a bot or the others). They can join again with the code: to keep them out, suspend them.',
      body: {'kind': 'kick', 'party': p['id'], 'uid': m['uid']},
      done: '${m['name']} kicked',
      go: 'Kick',
    ),
  ),
  onEnd: () => unawaited(
    _partyDo(
      context,
      controller,
      icon: Icons.groups_rounded,
      title: 'End party ${p['code']}?',
      text:
          'Its live game ends (stakes back) and the party closes: its code stops working. This can’t be '
          'undone.',
      body: {'kind': 'endParty', 'party': p['id']},
      done: 'Party ended',
      go: 'End it',
    ),
  ),
);

List<Widget> _gameTags(Doc m) => [
  if (m['stuck'] == true) const Tag('stuck', color: Toon.red),
  if (m['paused'] == true) const Tag('paused', color: Toon.orange),
  if ((asInt(m['stake']) ?? 0) > 0) Tag('stake ${chips(asInt(m['stake'])!)}', color: Toon.yellow),
];

String _gameLine(Doc m) => [
  if (m['turn'] != null) '${m['turn']} to move',
  if (m['last'] != null) 'last move ${ago(asInt(m['last']))}',
  if ((asInt(m['left']) ?? 0) > 0) '${m['left']} left',
  if ((asInt(m['bots']) ?? 0) > 0) '${m['bots']} bots',
].join(' · ');

/// One party: its code, host and live game up top, then a row per member
/// with a Kick button, and End party.
class PartyCard extends StatelessWidget {
  const PartyCard({
    super.key,
    required this.party,
    required this.onKick,
    required this.onEndGame,
    required this.onEnd,
    this.onMember,
  });

  final Doc party;
  final void Function(Doc member) onKick;
  final void Function(Doc game) onEndGame;
  final VoidCallback onEnd;

  /// A tap on a member (their sheet).
  final void Function(Doc member)? onMember;

  @override
  Widget build(BuildContext context) {
    final p = party;
    final members = docs(p['members']);
    final game = p['game'] is Map ? doc(p['game']) : null;
    final bots = [for (final b in (p['botNames'] as List?) ?? const []) '$b'];
    final lingering = p['lingering'] == true;
    return Padding(
      key: Key('mod party ${p['id']}'),
      padding: const EdgeInsets.only(bottom: 10),
      child: ToonBox(
        shadow: 3,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    runSpacing: 4,
                    children: [
                      Text('${p['code'] ?? '?'}', style: Toon.text(20, weight: FontWeight.w700)),
                      Padding(padding: const EdgeInsets.only(left: 8), child: CopyId('${p['id']}')),
                      if (game != null) Tag('${game['game']}', color: Toon.green),
                      if (lingering) const Tag('idle', color: Toon.orange),
                    ],
                  ),
                ),
                RowButton('End party', key: Key('mod end party ${p['id']}'), onPressed: onEnd),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              [
                '${members.length} ${members.length == 1 ? 'person' : 'people'}',
                if (bots.isNotEmpty)
                  '${bots.length} ${bots.length == 1 ? 'bot' : 'bots'} (${bots.join(', ')})',
                'changed ${ago(asInt(p['last']))}',
              ].join(' · '),
              style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
            ),
            if (game != null) ...[
              const SizedBox(height: 8),
              _GameStrip(game: game, onEnd: () => onEndGame(game)),
            ],
            const SizedBox(height: 6),
            for (final m in members)
              _MemberRow(
                member: m,
                onKick: () => onKick(m),
                onTap: onMember == null ? null : () => onMember!(m),
                kickKey: Key('mod kick ${p['id']} ${m['uid']}'),
              ),
            if (members.isEmpty) Text('Nobody left in it.', style: Toon.text(14, color: Toon.muted)),
          ],
        ),
      ),
    );
  }
}

/// The party's live game: what, who's to move, End game.
class _GameStrip extends StatelessWidget {
  const _GameStrip({required this.game, required this.onEnd});

  final Doc game;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final stuck = game['stuck'] == true;
    final line = _gameLine(game);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
      decoration: BoxDecoration(
        color: (stuck ? Toon.red : Toon.green).withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.sports_esports_rounded, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 4,
                  children: [
                    Text('Playing ${game['game']}', style: Toon.text(15, weight: FontWeight.w700)),
                    ..._gameTags(game),
                  ],
                ),
                if (line.isNotEmpty) Text(line, style: Toon.text(13, weight: FontWeight.w500)),
              ],
            ),
          ),
          const SizedBox(width: 6),
          RowButton('End game', key: Key('mod end game ${game['id']}'), onPressed: onEnd),
        ],
      ),
    );
  }
}

/// A member: face (crowned for the host), name, here or away and what
/// they're doing, and Kick.
class _MemberRow extends StatelessWidget {
  const _MemberRow({required this.member, required this.onKick, required this.kickKey, this.onTap});

  final Doc member;
  final VoidCallback onKick;
  final VoidCallback? onTap;
  final Key kickKey;

  @override
  Widget build(BuildContext context) {
    final m = member;
    final online = m['online'] == true;
    final away = m['away'] == true;
    final host = m['host'] == true;
    final status = online
        ? doing(m['doing'])
        : away
        ? 'Away'
        : 'Not in the app';
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Row(
          children: [
            SizedBox(
              width: 40,
              height: 40,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(left: 2, top: 4, child: faceOf(m['face'], size: 34)),
                  if (host)
                    Positioned(
                      right: -6,
                      top: -8,
                      child: Transform.rotate(
                        angle: 0.35,
                        child: const Face.part(Avatar(hat: Hat.crown), FacePart.hat, size: 22),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    runSpacing: 4,
                    children: [
                      Text('${m['name'] ?? 'Player'}', style: Toon.text(16, weight: FontWeight.w700)),
                      if (host) const Tag('host', color: Toon.yellow),
                      if (online) const Tag('online', color: Toon.green),
                      if (away) Tag('away', color: Toon.grey),
                    ],
                  ),
                  Text(
                    [
                      status,
                      if (m['seen'] != null) 'checked in ${ago(asInt(m['seen']))}',
                      if (m['version'] != null) '${m['version']}',
                      if (m['platform'] != null) '${m['platform']}',
                    ].join(' · '),
                    style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            RowButton('Kick', key: kickKey, onPressed: onKick),
          ],
        ),
      ).clickable,
    );
  }
}
