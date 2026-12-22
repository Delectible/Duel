import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/avatars/faces.dart';
import '../../core/online/blocks.dart';
import '../../core/online/party.dart';
import '../../core/theme/context_menu.dart';
import '../../core/theme/sheet.dart';
import '../../core/theme/toon.dart';
import '../../core/web/desktop.dart';
import '../friends/add_friend.dart';

/// Where you and another player are together: what the referee checks a
/// report against ('party', 'match', 'cash' or 'bj', and its id).
typedef Met = ({String kind, String id});

/// Why a player is reported: what the referee takes, and how it reads.
const reportReasons = [
  ('name', 'Offensive name', Icons.badge_rounded),
  ('play', 'Cheating or stalling', Icons.hourglass_bottom_rounded),
  ('other', 'Something else', Icons.more_horiz_rounded),
];

/// Another player's card: who they are, add them as a friend, or report
/// them to the moderators (three reasons, nothing typed).
Future<void> showPlayerCard(
  BuildContext context, {
  required String uid,
  required Persona persona,
  required Met met,
}) => showToonSheet<void>(
  context,
  fit: true,
  builder: (context) => _PlayerCard(uid: uid, persona: persona, met: met),
);

/// "Report" for a right-click menu on another player.
ContextItem reportMenuItem(
  BuildContext context, {
  required String uid,
  required Persona persona,
  required Met met,
}) => ContextItem(
  'Report',
  key: const Key('menu report'),
  icon: Icons.flag_rounded,
  danger: true,
  onTap: () => showPlayerCard(context, uid: uid, persona: persona, met: met),
);

/// A quiet "Report" line for a card that's already about one player.
class ReportLink extends StatelessWidget {
  const ReportLink({super.key, required this.uid, required this.persona, required this.met});

  final String uid;
  final Persona persona;
  final Met met;

  @override
  Widget build(BuildContext context) => GestureDetector(
    key: Key('report $uid'),
    behavior: HitTestBehavior.opaque,
    onTap: () => showPlayerCard(context, uid: uid, persona: persona, met: met),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.flag_rounded, size: 18, color: Toon.muted),
          const SizedBox(width: 6),
          Text(
            'Report ${persona.name}',
            style: Toon.text(14, weight: FontWeight.w600, color: Toon.muted),
          ),
        ],
      ),
    ),
  ).clickable;
}

enum _Step { card, why, sent, block, blocked }

class _PlayerCard extends StatefulWidget {
  const _PlayerCard({required this.uid, required this.persona, required this.met});

  final String uid;
  final Persona persona;
  final Met met;

  @override
  State<_PlayerCard> createState() => _PlayerCardState();
}

class _PlayerCardState extends State<_PlayerCard> {
  var _step = _Step.card;
  String? _sending;
  String? _error;

  /// "Also block them" on the report step.
  var _alsoBlock = false;
  var _blocking = false;

  Blocks? get _blocks => Blocks.of(PartyScope.read(context));
  bool get _isBlocked => _blocks?.has(widget.uid) ?? false;

  /// Blocks or unblocks them; the card says what happened.
  Future<void> _block(bool on) async {
    final blocks = _blocks;
    if (blocks == null || _blocking) return;
    setState(() {
      _blocking = true;
      _error = null;
    });
    final error = await blocks.set(widget.uid, on: on);
    if (!mounted) return;
    setState(() {
      _blocking = false;
      _error = error;
      if (error == null) _step = on ? _Step.blocked : _Step.card;
    });
  }

  Future<void> _send(String reason) async {
    final party = PartyScope.read(context);
    if (party == null || _sending != null) return;
    setState(() {
      _sending = reason;
      _error = null;
    });
    try {
      await party.backend.call('/v1/report', {
        'uid': widget.uid,
        'reason': reason,
        'where': {'kind': widget.met.kind, 'id': widget.met.id},
        'name': party.account.name,
      });
      // "Report and block": the report first (it needs you both there).
      if (_alsoBlock) await Blocks.of(party)?.set(widget.uid, on: true);
      if (mounted) setState(() => _step = _Step.sent);
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _sending = null);
    }
  }

  Widget _close(String label) => ToonButton(
    // The sweep closes what's open by this key.
    key: const Key('intro ok'),
    color: Toon.card,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
    onPressed: () => Navigator.of(context).maybePop(),
    child: Text(label, style: Toon.text(16)),
  );

  List<Widget> _body() {
    final name = widget.persona.name;
    switch (_step) {
      case _Step.card:
        return [
          Row(
            children: [
              Expanded(
                child: ToonButton(
                  key: const Key('report start'),
                  color: Toon.card,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  onPressed: () => setState(() => _step = _Step.why),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.flag_rounded, size: 20),
                      const SizedBox(width: 8),
                      Text('Report', style: Toon.text(16)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ToonButton(
                  key: Key(_isBlocked ? 'unblock' : 'block start'),
                  color: Toon.card,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  onPressed: _blocking
                      ? null
                      : _isBlocked
                      ? () => unawaited(_block(false))
                      : () => setState(() => _step = _Step.block),
                  child: Pending(
                    on: _blocking,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(_isBlocked ? Icons.undo_rounded : Icons.block_rounded, size: 20),
                        const SizedBox(width: 8),
                        Text(_isBlocked ? 'Unblock' : 'Block', style: Toon.text(16)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: Toon.text(14, weight: FontWeight.w600, color: Toon.red),
              ),
            ),
          const SizedBox(height: 10),
          Align(alignment: Alignment.centerRight, child: _close('Close')),
        ];
      case _Step.block:
        final together = widget.met.kind == 'party';
        final host = PartyScope.read(context)?.isHost ?? false;
        return [
          Text('Block $name?', style: Toon.text(18, weight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            'They can’t add you, invite you or join your party, and you can’t join theirs. At a shared '
            'table they show as “Player”, with nothing they say. $name isn’t told.'
            '${together ? (host ? ' They leave your party now.' : ' You leave this party now.') : ''}',
            style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                key: const Key('block error'),
                style: Toon.text(14, weight: FontWeight.w600, color: Toon.red),
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _close('Not now')),
              const SizedBox(width: 10),
              Expanded(
                child: ToonButton(
                  key: const Key('block go'),
                  color: Toon.red,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  onPressed: _blocking ? null : () => unawaited(_block(true)),
                  child: Pending(
                    on: _blocking,
                    child: Text('Block', style: Toon.text(16)),
                  ),
                ),
              ),
            ],
          ),
        ];
      case _Step.blocked:
        return [
          Row(
            key: const Key('block done'),
            children: [
              const Icon(Icons.block_rounded, size: 34, color: Toon.red),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Blocked', style: Toon.text(19, weight: FontWeight.w700)),
                    Text(
                      'Change your mind under Settings, Blocked players.',
                      style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Align(alignment: Alignment.centerRight, child: _close('Done')),
        ];
      case _Step.why:
        return [
          Text('What’s wrong?', style: Toon.text(18, weight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            'The moderators get $name’s name, where you met and the reason you pick. Nothing else is sent, '
            'and $name isn’t told who reported them.',
            style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
          ),
          const SizedBox(height: 12),
          for (final (id, label, icon) in reportReasons)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ToonButton(
                key: Key('report why $id'),
                color: Toon.card,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                onPressed: _sending == null ? () => unawaited(_send(id)) : null,
                child: Row(
                  children: [
                    Icon(icon, size: 22),
                    const SizedBox(width: 12),
                    Expanded(child: Text(label, style: Toon.text(17))),
                    if (_sending == id)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    else
                      Icon(Icons.chevron_right_rounded, color: Toon.muted),
                  ],
                ),
              ),
            ),
          if (!_isBlocked)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GestureDetector(
                key: const Key('report also block'),
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _alsoBlock = !_alsoBlock),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('Block $name too', style: Toon.text(16, weight: FontWeight.w600)),
                    ),
                    ToonSwitch(
                      value: _alsoBlock,
                      onChanged: (v) => setState(() => _alsoBlock = v),
                      label: 'Block $name too',
                    ),
                  ],
                ),
              ).clickable,
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _error!,
                key: const Key('report error'),
                style: Toon.text(14, weight: FontWeight.w600, color: Toon.red),
              ),
            ),
          Align(alignment: Alignment.centerRight, child: _close('Not now')),
        ];
      case _Step.sent:
        return [
          Row(
            key: const Key('report sent'),
            children: [
              const Icon(Icons.check_circle_rounded, size: 34, color: Toon.green),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Thanks, sent', style: Toon.text(19, weight: FontWeight.w700)),
                    Text(
                      'A moderator will take a look. You won’t hear back, but it counts.'
                      '${_isBlocked ? ' $name is blocked.' : ''}',
                      style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Align(alignment: Alignment.centerRight, child: _close('Done')),
        ];
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    key: const Key('player card'),
    padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.paddingOf(context).bottom),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Face(widget.persona, size: 56),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(widget.persona.name, style: Toon.text(24, weight: FontWeight.w700)),
                ),
                AddFriendButton(uid: widget.uid, size: 28),
              ],
            ),
            const SizedBox(height: 14),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              alignment: Alignment.topCenter,
              child: Column(
                key: ValueKey(_step),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _body(),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
