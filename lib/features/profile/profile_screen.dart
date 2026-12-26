import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/theme/split_page.dart';
import '../../core/theme/toon.dart';
import '../../games/catalog.dart';
import '../friends/friends_screen.dart';
import '../store/store_bits.dart';
import '../store/store_screen.dart';
import 'face_screen.dart';
import '../../core/web/desktop.dart';

/// Your name, your face, your money and how each game has gone.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final _name = TextEditingController(text: AccountScope.read(context).name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _changeFace() =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FaceScreen()));

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    return Scaffold(
      body: SplitPage(
        left: [
          const PageHeader('Profile'),
          const SizedBox(height: 16),
          // Your face: tap it (or the button) to change it.
          Center(
            child: GestureDetector(
              onTap: _changeFace,
              child: FaceFrame(avatar: account.avatar, size: 124),
            ).clickable.named('Change your face'),
          ),
          const SizedBox(height: 14),
          Center(
            child: ToonButton(
              key: const Key('change face'),
              onPressed: _changeFace,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.brush_rounded, size: 20),
                  const SizedBox(width: 7),
                  Text('Change your face', style: Toon.text(16, weight: FontWeight.w700)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text('Name', style: Toon.text(16)),
          const SizedBox(height: 6),
          ToonField(
            fieldKey: const Key('name'),
            controller: _name,
            maxLength: 14,
            capitalization: TextCapitalization.words,
            hint: 'Your name',
            onChanged: (v) => account.name = v,
          ),
          // Online: your friend code and your friends.
          const FriendsCard(),
          const SizedBox(height: 16),
          if (account.collectionsDone.isNotEmpty) ...[
            Text('Badges', style: Toon.text(16)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in account.collectionsDone)
                  GestureDetector(
                    key: Key('badge ${c.id}'),
                    onTap: () => showSetBadge(context, c, account),
                    child: SetBadge(set: c, size: 38),
                  ).clickable,
              ],
            ),
          ],
          const SizedBox(height: 16),
        ],
        right: [
          _Wallet(account: account),
          const SizedBox(height: 20),
          Text('Your games', style: Toon.text(20, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          ..._record(account),
          const SizedBox(height: 12),
          Text(
            "Achievements, rivals and your poker record: in the Poker Lounge.",
            style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
          ),
        ],
      ),
    );
  }
}

/// How each game has gone: the ones you've played, most played first, then
/// the rest in one quiet line (a wall of "0 played" says nothing).
List<Widget> _record(Account account) {
  final all = games.where((g) => g.available).toList();
  final played = all.where((g) => account.stats(g.id).played > 0).toList()
    ..sort((a, b) => account.stats(b.id).played.compareTo(account.stats(a.id).played));
  final rest = all.where((g) => account.stats(g.id).played == 0).toList();
  return [
    if (played.isEmpty)
      const ToonBox(
        shadow: 3,
        child: EmptyState(
          key: Key('no games yet'),
          icon: Icons.emoji_events_rounded,
          tint: Toon.yellow,
          title: 'No games yet',
          line: 'Play one and your record starts here.',
        ),
      ),
    for (final g in played) _StatsRow(game: g, stats: account.stats(g.id), account: account),
    if (played.isNotEmpty && rest.isNotEmpty)
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          'Still to try: ${rest.map((g) => g.name).join(', ')}.',
          style: Toon.note.copyWith(fontSize: 14),
        ),
      ),
  ];
}

class _Wallet extends StatelessWidget {
  const _Wallet({required this.account});

  final Account account;

  @override
  Widget build(BuildContext context) {
    final debt = account.inDebt;
    return ToonBox(
      color: debt ? Toon.red : Toon.yellow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(debt ? 'In debt' : 'Balance', style: Toon.text(14, color: Toon.inkLight)),
          RollingNumber(
            key: const Key('balance'),
            value: debt ? -account.balance : account.balance,
            format: account.money,
            style: Toon.text(30, weight: FontWeight.w700, color: Toon.inkLight),
          ),
          const SizedBox(height: 4),
          Text(
            debt
                ? 'You can still stake 1 at a time. Winnings pay the debt off first, no rush.'
                : 'Stake some on a game to win more. Free games win nothing.',
            style: Toon.text(14, weight: FontWeight.w500, color: Toon.inkLight),
          ),
        ],
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.game, required this.stats, required this.account});

  final GameInfo game;
  final GameStats stats;
  final Account account;

  @override
  Widget build(BuildContext context) {
    final rate = stats.played == 0 ? '–' : '${(100 * stats.won / stats.played).round()}%';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ToonBox(
        padding: const EdgeInsets.all(10),
        shadow: 3,
        child: Row(
          children: [
            Container(
              width: 12,
              height: 40,
              decoration: BoxDecoration(color: game.color, borderRadius: BorderRadius.circular(6)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(game.name, style: Toon.text(16, weight: FontWeight.w700)),
                  Text(
                    '${stats.played} played · ${stats.won} won${stats.tied > 0 ? ' · ${stats.tied} tied' : ''} · $rate',
                    style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
                  ),
                ],
              ),
            ),
            Text(
              stats.net == 0 ? '–' : '${stats.net > 0 ? '+' : ''}${account.money(stats.net)}',
              style: Toon.text(
                15,
                weight: FontWeight.w700,
                color: stats.net > 0 ? Toon.green : (stats.net < 0 ? Toon.red : Toon.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
