import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/recap/mastery.dart';
import '../../core/recap/mastery_view.dart';
import '../../core/recap/rating.dart';
import '../../core/recap/recap_view.dart';
import '../../core/theme/desktop.dart';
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
            'Achievements and rivals: in the Poker Lounge.',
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
    if (played.isNotEmpty) _Totals(account: account, all: all),
    for (final g in played) _GameCard(game: g, stats: account.stats(g.id), account: account),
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

/// One game: its mastery ring, how it has gone, and your rank once ranks
/// are yours. A tap opens its whole record.
class _GameCard extends StatelessWidget {
  const _GameCard({required this.game, required this.stats, required this.account});

  final GameInfo game;
  final GameStats stats;
  final Account account;

  @override
  Widget build(BuildContext context) {
    final record = account.notebook.record(game.id);
    final m = record.mastery;
    final ranked = account.hasRanks && rankedGames.containsKey(game.id);
    final left = Ratings.placing - record.rating.games;
    final tasks = game.notes?.mastery ?? const [];
    final done = m.complete || tasks.isEmpty
        ? 0
        : [for (final (i, t) in tasks[m.layer].indexed) m.done[i] >= t.need].where((x) => x).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Tappable(
        key: Key('record ${game.id}'),
        radius: Toon.radius,
        onTap: () => showLeaderboard(context, game.id, game.name, notes: game.notes, color: game.color),
        child: ToonBox(
          padding: const EdgeInsets.fromLTRB(10, 9, 12, 9),
          shadow: 3,
          child: Row(
            children: [
              if (tasks.isEmpty)
                SizedBox(
                  width: 50,
                  child: Center(
                    child: Container(
                      width: 12,
                      height: 40,
                      decoration: BoxDecoration(color: game.color, borderRadius: BorderRadius.circular(6)),
                    ),
                  ),
                )
              else
                MasteryRing(m, color: game.color, size: 50),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(game.name, style: Toon.text(16.5, weight: FontWeight.w800)),
                        if (m.layer > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                            decoration: BoxDecoration(
                              color: game.color,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              Mastery.title(m.layer),
                              style: Toon.text(11.5, weight: FontWeight.w800, color: Toon.on(game.color)),
                            ),
                          ),
                      ],
                    ),
                    // (The win rate is in the whole record.)
                    Text(
                      '${stats.won} won of ${stats.played}'
                      '${stats.net == 0 ? '' : ' · ${stats.net > 0 ? '+' : ''}${account.money(stats.net)}'}',
                      style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
                    ),
                    if (tasks.isNotEmpty && !m.complete) ...[
                      const SizedBox(height: 2),
                      _NextLayer(done: done, name: Mastery.names[m.layer]),
                    ],
                  ],
                ),
              ),
              if (ranked) ...[
                const SizedBox(width: 8),
                TextCap(
                  max: 1.3,
                  child: Column(
                    key: Key('rank ${game.id}'),
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (record.rating.placed) ...[
                        Text(
                          '${record.rating.shown}',
                          style: Toon.text(20, weight: FontWeight.w800).copyWith(height: 1.1),
                        ),
                        Text(
                          'Rank',
                          style: Toon.text(11.5, weight: FontWeight.w600, color: Toon.muted),
                        ),
                      ] else ...[
                        Text(
                          'Rank in',
                          style: Toon.text(11.5, weight: FontWeight.w600, color: Toon.muted),
                        ),
                        Text(
                          '$left game${left == 1 ? '' : 's'}',
                          style: Toon.text(13, weight: FontWeight.w800, color: Toon.muted),
                        ),
                      ],
                    ],
                  ),
                ),
              ] else
                Icon(Icons.chevron_right_rounded, color: Toon.muted, size: 22),
            ],
          ),
        ),
      ),
    );
  }
}

/// The three tasks as three ticks, and the title they lead to.
class _NextLayer extends StatelessWidget {
  const _NextLayer({required this.done, required this.name});

  final int done;
  final String name;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$done of 3 tasks done. Next: $name',
    child: ExcludeSemantics(
      child: Row(
        children: [
          for (var i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: Icon(
                i < done ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                size: 15,
                color: i < done ? Toon.green : Toon.muted,
              ),
            ),
          const SizedBox(width: 4),
          Flexible(
            child: Text('Next: $name', style: Toon.text(13, weight: FontWeight.w600)),
          ),
        ],
      ),
    ),
  );
}

/// Everything at once: games, wins and how many of all the mastery layers
/// are cleared.
class _Totals extends StatelessWidget {
  const _Totals({required this.account, required this.all});

  final Account account;
  final List<GameInfo> all;

  @override
  Widget build(BuildContext context) {
    var played = 0, won = 0, layers = 0, of = 0;
    for (final g in all) {
      final s = account.stats(g.id);
      played += s.played;
      won += s.won;
      if (g.notes?.mastery.isNotEmpty ?? false) {
        of += Mastery.layers;
        layers += account.notebook.record(g.id).mastery.layer;
      }
    }
    Widget stat(String value, String label) => Expanded(
      child: Column(
        children: [
          OneLine(value, style: Toon.text(22, weight: FontWeight.w800)),
          Text(
            label,
            style: Toon.text(12.5, weight: FontWeight.w600, color: Toon.muted),
          ),
        ],
      ),
    );
    return Padding(
      key: const Key('record totals'),
      padding: const EdgeInsets.only(bottom: 12),
      child: ToonBox(
        shadow: 3,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          children: [
            Row(
              children: [
                stat('$played', 'played'),
                stat('$won', 'won'),
                stat(played == 0 ? '–' : '${(100 * won / played).round()}%', 'win rate'),
              ],
            ),
            if (of > 0) ...[
              const SizedBox(height: 9),
              Row(
                children: [
                  const Icon(Icons.workspace_premium_rounded, size: 20, color: Toon.orange),
                  const SizedBox(width: 6),
                  Text('Mastery', style: Toon.text(14, weight: FontWeight.w800)),
                  const SizedBox(width: 10),
                  Expanded(child: ToonMeter(value: layers / of, height: 12)),
                  const SizedBox(width: 10),
                  Text('$layers of $of', style: Toon.text(13, weight: FontWeight.w700)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
