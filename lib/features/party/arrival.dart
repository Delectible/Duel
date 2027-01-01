import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/avatars/faces.dart';
import '../../core/online/join_link.dart';
import '../../core/online/party.dart';
import '../../core/table/table_bits.dart';
import '../../core/theme/toon.dart';
import '../../games/catalog.dart';
import 'lobby.dart';

/// Arriving by an invite (a link, a notification): the moments that say
/// where you've landed. [InviteHello] on the first-run screen says whose
/// party the link leads to before you've a name; [ArrivalCard] heads the
/// party screen once you're in; [firstGameHint] points at the rules the
/// first time a game of the party's is new to you. None of them waits for
/// a tap.
abstract final class Arrival {
  /// The party you just came into by an invite (its id), until the card
  /// has been seen.
  static final party = ValueNotifier<String?>(null);

  static void came(String? partyId) => party.value = partyId;

  /// The card has had its moment (you left the party screen, or a game
  /// opened).
  static void seen() => party.value = null;
}

/// "Luca", "Luca and Sam", "Luca, Sam and Kit".
String nameList(List<String> names) =>
    names.length < 2 ? names.join() : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';

/// Heads the party screen for someone who just came in by an invite:
/// whose party, who else is here, what happens next.
class ArrivalCard extends StatelessWidget {
  const ArrivalCard({super.key, required this.party});

  final PartyService party;

  /// Whether it shows: you arrived in this party a moment ago and aren't
  /// its host.
  static bool shows(PartyService party) =>
      party.inParty && !party.isHost && Arrival.party.value == party.partyId;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: Arrival.party,
    builder: (context, _, _) {
      if (!shows(party)) return const SizedBox.shrink();
      final host = party.members.where((m) => m.host).firstOrNull;
      final others = [
        for (final m in party.members)
          if (!m.you && !m.host) m.persona.name,
      ];
      final on = party.nowPlaying?['game'] as String?;
      final next = on != null
          ? '${gameName(on)} is mid-game. You’re dealt into the next one.'
          : switch (party.mode) {
              'vote' => 'Everyone votes for a game on home. The winner opens here.',
              'first' => 'Whoever picks a game first, picks. It opens here.',
              _ => 'The game opens here when ${party.hostName} picks one.',
            };
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Pop(
          child: ToonBox(
            key: const Key('arrival'),
            color: Toon.green,
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                if (host != null) Face(host.persona, size: 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'You’re in ${party.hostName}’s party',
                        style: Toon.text(19, weight: FontWeight.w700, color: Toon.inkLight),
                      ),
                      Text(
                        '${others.isEmpty ? '' : '${nameList(others)} ${others.length == 1 ? 'is' : 'are'} here too. '}$next',
                        style: Toon.text(14, weight: FontWeight.w500, color: Toon.inkLight),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// On the first-run screen, when an invite link opened Duel: whose party
/// it leads to and what's on there, so the name box reads as the last
/// step in, not the first step of a sign-up. Nothing without a link, or
/// while the referee hasn't answered.
class InviteHello extends StatefulWidget {
  const InviteHello({super.key, this.onHost});

  /// Told whose party it is, once known and open to join.
  final ValueChanged<String>? onHost;

  @override
  State<InviteHello> createState() => _InviteHelloState();
}

class _InviteHelloState extends State<InviteHello> {
  PartyService? _party;
  String? _asked;
  Map<String, Object?>? _peek;
  String? _gone;

  @override
  void initState() {
    super.initState();
    JoinLink.pending.addListener(_look);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Online can come up after the screen shows.
    _party = PartyScope.of(context);
    _look();
  }

  @override
  void dispose() {
    JoinLink.pending.removeListener(_look);
    super.dispose();
  }

  void _look() {
    final code = JoinLink.pending.value, party = _party;
    if (code == null || party == null || code == _asked) return;
    _asked = code;
    unawaited(_ask(party, code));
  }

  Future<void> _ask(PartyService party, String code) async {
    try {
      await party.signedIn();
      final r = await party.backend.call('/v1/parties/peek', {'code': code});
      if (!mounted || code != _asked) return;
      setState(() => (_peek = r, _gone = null));
      if (r['full'] != true) widget.onHost?.call('${r['host'] ?? 'Player'}');
    } on OnlineError catch (e) {
      // Over, or never was: said plainly, before a name is asked for.
      if (mounted && code == _asked && e.status == 404) setState(() => (_peek = null, _gone = e.message));
    } on Object {
      // No word: the screen is as it was; joining says what's wrong.
    }
  }

  @override
  Widget build(BuildContext context) {
    final peek = _peek;
    if (JoinLink.pending.value == null || (peek == null && _gone == null)) return const SizedBox.shrink();
    final face = peek?['face'];
    final host = '${peek?['host'] ?? 'Player'}';
    final game = peek?['game'] as String?;
    final (title, line) = peek == null
        ? ('That invite has run out', 'The party it led to is over. Duel is still open.')
        : peek['full'] == true
        ? ('$host’s party is full', 'Six is the limit. You can still look around.')
        : (
            '$host dealt you in',
            game == null
                ? 'A name, and you’re in.'
                : '${gameName(game)} is on. A name, and you’re at the table.',
          );
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: ToonBox(
        key: const Key('invite hello'),
        color: peek == null || peek['full'] == true ? Toon.card : Toon.green,
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            if (peek != null) ...[
              Face.of(
                face is Map && face.isNotEmpty
                    ? Avatar.fromJson(face.cast<String, dynamic>())
                    : const Avatar(),
                size: 44,
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Toon.text(
                      18,
                      weight: FontWeight.w700,
                      color: peek == null || peek['full'] == true ? null : Toon.inkLight,
                    ),
                  ),
                  Text(
                    line,
                    style: Toon.text(
                      14,
                      weight: FontWeight.w500,
                      color: peek == null || peek['full'] == true ? Toon.muted : Toon.inkLight,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The first time one of the party's games is new to you: a slim line
/// under the top bar pointing at the rules, for a few seconds. It takes no
/// taps and holds nothing up (friends are waiting).
void firstGameHint(NavigatorState nav, Account account, String? gameId) {
  final game = gameById(gameId);
  if (game == null || account.stats(game.id).played > 0) return;
  final tip = 'hint.${game.id}';
  if (account.sawTip(tip)) return;
  account.tipShown(tip);
  _hint(nav, 'New to ${game.name}? Rules');
}

/// The vote behind the game now opening was a tie: which ones, in the same
/// slim line. True if it was (said once a game).
bool tieHint(NavigatorState nav, PartyService party) {
  final vote = party.lastVote, match = party.match;
  if (vote == null || match == null || vote['tossed'] != true || vote['match'] != match['id']) return false;
  if (_tieSaid == match['id'] || (match['version'] as int? ?? 0) > 3) return false;
  _tieSaid = match['id'];
  _hint(nav, 'A tie: the coin chose ${gameById(vote['game'] as String?)?.name ?? 'this one'}');
  return true;
}

Object? _tieSaid;

void _hint(NavigatorState nav, String text) {
  final overlay = nav.overlay;
  if (overlay == null) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => _Hint(
      text: text,
      onDone: () {
        if (entry.mounted) entry.remove();
        entry.dispose();
      },
    ),
  );
  overlay.insert(entry);
}

class _Hint extends StatefulWidget {
  const _Hint({required this.text, required this.onDone});

  final String text;
  final VoidCallback onDone;

  @override
  State<_Hint> createState() => _HintState();
}

class _HintState extends State<_Hint> {
  /// In, a read, out. Timers, not a running animation: the table under
  /// it stays at rest (no frames asked for while it's up).
  var _on = false;
  late final Timer _out;
  Timer? _gone;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _on = true);
    });
    _out = Timer(const Duration(seconds: 6), () {
      if (!mounted) return;
      setState(() => _on = false);
      _gone = Timer(Motion.slow, widget.onDone);
    });
  }

  @override
  void dispose() {
    _out.cancel();
    _gone?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Positioned(
    // Hangs from the top bar's "?" (top right on every game screen).
    top: MediaQuery.paddingOf(context).top + 58,
    right: MediaQuery.paddingOf(context).right + 10,
    child: IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedOpacity(
          opacity: _on ? 1 : 0,
          duration: Motion.of(Motion.slow),
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              key: const Key('first game hint'),
              padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
              decoration: Toon.box(Toon.yellow, radius: 12, shadow: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.text,
                    style: Toon.text(14, weight: FontWeight.w600, color: Toon.inkLight),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.north_east_rounded, size: 18, color: Toon.inkLight),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
