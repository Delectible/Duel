import 'package:flutter/material.dart';

import '../../features/party/lobby.dart';
import '../../features/party/party_call.dart';
import '../../games/catalog.dart';
import '../avatars/faces.dart';
import '../table/table_bits.dart';
import '../theme/desktop.dart';
import '../theme/toon.dart';
import 'party.dart';

/// Watching the party's game live: someone who joined the party after it
/// started reads the match (the rules let the party's members) and sees
/// the table from the host's chair with every hidden card face down; they
/// play the next one. The game screens that can show it take an
/// [OnlineLink] with `watching` set; the rest show [WatchCard].

/// Round a game you watch (not seated): the top bar says "Watching"
/// instead of a stake.
class WatchingScope extends InheritedWidget {
  const WatchingScope({super.key, required super.child});

  static bool of(BuildContext context) => context.getInheritedWidgetOfExactType<WatchingScope>() != null;

  @override
  bool updateShouldNotify(WatchingScope oldWidget) => false;
}

/// "Watching", as a badge (the live card's top).
class WatchingBadge extends StatelessWidget {
  const WatchingBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: Toon.box(Toon.blue, radius: 10, shadow: 2),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.visibility_rounded, size: 16, color: Toon.on(Toon.blue)),
        const SizedBox(width: 4),
        Text(
          'Watching',
          style: Toon.text(13, weight: FontWeight.w700, color: Toon.on(Toon.blue)),
        ),
      ],
    ),
  );
}

/// A top bar's subtitle while you watch: an eye, "Watching", then [text].
class WatchingLine extends StatelessWidget {
  const WatchingLine(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text.rich(
    key: const Key('watching'),
    TextSpan(
      children: [
        const WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: EdgeInsets.only(right: 4),
            child: Icon(Icons.visibility_rounded, size: 16, color: Toon.blue),
          ),
        ),
        TextSpan(
          text: 'Watching',
          style: Toon.text(14, weight: FontWeight.w700, color: Toon.blue),
        ),
        TextSpan(text: ' · $text'),
      ],
    ),
    style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
  );
}

/// Who sits at match seat [i]: a bot by its look, a person by their face
/// in the party.
Persona seatPersona(PartyService party, Doc m, int i) {
  final bots = (m['bots'] as List?) ?? const [];
  final bot = i < bots.length ? bots[i] : null;
  if (bot is Map) return PartyBot.fromJson(bot).persona;
  final uid = ((m['seats'] as List?) ?? const [])[i];
  final name = '${((m['names'] as List?) ?? const [])[i] ?? 'Player'}';
  final member = party.members.where((x) => x.uid == uid).firstOrNull;
  return Persona(name: name, look: Look.headband, avatar: member?.persona.avatar ?? Avatar.forName(name));
}

/// [name] ending a sentence ("Farkle.", "Bank!").
String _sentence(String name) => name.endsWith('!') ? name : '$name.';

/// "Luca", "Luca and Sam", "Luca, Sam and Kit".
String nameList(List<String> names) =>
    names.length < 2 ? names.join() : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';

/// How a finished match came out, for someone who watched it: "Sam won.",
/// "Sam and Kit won.", "A draw.", "The game was ended."
String watchedResult(PartyService party, Doc m) {
  final r = (m['result'] as Map?) ?? const {};
  if (r['reason'] == 'ended') return 'The game was ended.';
  if (r['draw'] == true) return 'It’s a draw.';
  final winners = [
    for (final w in ((r['winners'] as List?) ?? [?r['winner']]).whereType<int>())
      seatPersona(party, m, w).name,
  ];
  if (winners.isEmpty) return 'Game over.';
  return '${nameList(winners)} won${r['reason'] == 'forfeit' ? ': the others left' : ''}.';
}

/// Over a game you watched, once it's over: who won, and that you're in
/// the next one. [onLeave]: back to the party.
class WatchOverCard extends StatelessWidget {
  const WatchOverCard({super.key, required this.party, required this.match, required this.onLeave});

  final PartyService party;
  final Doc match;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final r = (match['result'] as Map?) ?? const {};
    final winners = [
      for (final w in ((r['winners'] as List?) ?? [?r['winner']]).whereType<int>()) w,
    ];
    final face = winners.isEmpty || r['reason'] == 'ended' ? null : seatPersona(party, match, winners.first);
    return ColoredBox(
      color: Toon.ink.withValues(alpha: 0.55),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ToonBox(
              key: const Key('watch over'),
              color: Toon.paper,
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (face != null) Center(child: Face(face, size: 72)),
                  const SizedBox(height: 10),
                  Text(
                    watchedResult(party, match),
                    textAlign: TextAlign.center,
                    style: Toon.text(26, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'You watched ${_sentence(gameName(match['game'] as String?))} You’re in the next game.',
                    textAlign: TextAlign.center,
                    style: Toon.text(16, weight: FontWeight.w500),
                  ),
                  const SizedBox(height: 14),
                  ToonButton(
                    key: const Key('watch back to party'),
                    color: Toon.green,
                    onPressed: onLeave,
                    child: const FittedBox(child: Text('Back to party', maxLines: 1)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A party game this app can't show to someone watching: how it stands,
/// live (who's playing, whose turn, who left, how it ended) and that
/// you're in the next one.
class WatchCard extends StatelessWidget {
  const WatchCard({super.key, required this.party, required this.matchId});

  final PartyService party;
  final String? matchId;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: party,
    builder: (context, _) {
      final m = party.match?['id'] == matchId ? party.match : null;
      return Scaffold(
        body: Zoom.game(
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, box) => ListView(
                padding: EdgeInsets.symmetric(horizontal: gutter(box.maxWidth, 520), vertical: 12),
                children: [
                  Row(
                    children: [
                      ToonButton(
                        key: const Key('watch leave'),
                        color: Toon.card,
                        padding: const EdgeInsets.all(8),
                        tooltip: 'Back to party',
                        onPressed: () => toParty(context),
                        child: const Icon(Icons.arrow_back_rounded),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          gameName(m?['game'] as String?),
                          style: Toon.text(20, weight: FontWeight.w700),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const WatchingBadge(),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (m == null)
                    Text('The game has moved on.', style: Toon.text(16, weight: FontWeight.w500))
                  else
                    _Standing(party: party, m: m),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _Standing extends StatelessWidget {
  const _Standing({required this.party, required this.m});

  final PartyService party;
  final Doc m;

  @override
  Widget build(BuildContext context) {
    final game = gameById(m['game']);
    final seats = ((m['seats'] as List?) ?? const []).length;
    final live = m['status'] == 'live';
    final turn = live ? m['turn'] as int? : null;
    final left = ((m['left'] as List?) ?? const []).cast<int>();
    final standIns = (m['standIns'] as Map?) ?? const {};
    final people = [for (var i = 0; i < seats; i++) seatPersona(party, m, i)];
    final line = !live
        ? watchedResult(party, m)
        : party.paused != null
        ? 'Paused: someone left, the host is deciding.'
        : turn != null
        ? '${people[turn].name}’s turn.'
        : 'Playing.';
    return ToonBox(
      key: const Key('watch card'),
      color: Toon.card,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                padding: const EdgeInsets.all(6),
                decoration: Toon.box(game?.color ?? Toon.green, radius: 12, shadow: 2),
                child: game == null ? null : FittedBox(child: game.art(context)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  line,
                  key: const Key('watch line'),
                  style: Toon.text(18, weight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < seats; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  FaceRing(people[i], size: 34, color: i == turn ? Toon.yellow : null),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      people[i].name,
                      style: Toon.text(16, weight: i == turn ? FontWeight.w700 : FontWeight.w500),
                    ),
                  ),
                  if (left.contains(i))
                    Text(
                      standIns.containsKey('$i') ? 'Left · a bot plays' : 'Left',
                      style: Toon.text(13, weight: FontWeight.w600, color: Toon.muted),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          Text(
            live
                ? 'This one shows on the players’ screens only. You’re in the next game.'
                : 'You’re in the next game.',
            style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
          ),
          const SizedBox(height: 10),
          ToonButton(
            key: const Key('watch back to party'),
            color: Toon.green,
            onPressed: () => toParty(context),
            child: const FittedBox(child: Text('Back to party', maxLines: 1)),
          ),
        ],
      ),
    );
  }
}

/// A party game screen that can't show a game to someone watching it
/// (one built on [PartyService] itself, not [OnlineGameFrame]): [WatchCard]
/// while they watch, the game once they're seated in it (the next one).
class WatchGate extends StatefulWidget {
  const WatchGate({super.key, required this.party, required this.gameId, required this.builder});

  final PartyService party;
  final String gameId;
  final Widget Function(PartyService party) builder;

  @override
  State<WatchGate> createState() => _WatchGateState();
}

class _WatchGateState extends State<WatchGate> {
  PartyService get party => widget.party;
  late bool _watching = party.watching;
  late String? _matchId = party.match?['id'] as String?;

  @override
  void initState() {
    super.initState();
    if (!_watching) return;
    party.showing(this, widget.gameId);
    party.addListener(_follow);
  }

  void _follow() {
    final m = party.match;
    if (!mounted || m?['game'] != widget.gameId) return;
    // A rematch (the same seats): watch that one too.
    if (party.seat < 0) {
      if (m?['id'] != _matchId) setState(() => _matchId = m?['id'] as String?);
      return;
    }
    party.removeListener(_follow);
    setState(() => _watching = false);
  }

  @override
  void dispose() {
    party.removeListener(_follow);
    party.hidden(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _watching ? WatchCard(party: party, matchId: _matchId) : widget.builder(party);
}
