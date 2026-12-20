import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/online/party.dart';
import '../../../core/session/play_setup.dart';
import '../../../core/sound/sound.dart';
import '../../../core/theme/toon.dart';
import '../../party/party_screen.dart';

/// Your party, if there's someone else in it to share a helper with.
PartyService? sharedParty(PartyService? p) =>
    p != null && p.party != null && p.members.length >= 2 ? p : null;

/// Everyone in [p] by name (yours too: not "You", which the others would
/// read as themselves).
List<String> memberNames(PartyService p) => [
  for (final m in p.members) m.you ? p.account.name : m.persona.name,
];

/// A Tabletop helper on every phone in the party: the host drives (rolls,
/// flips, spins, picks, keeps the score), everyone else watches it happen.
/// The host's phone sends its state to the referee's `tools/{party}`
/// (`POST /v1/tools/<party>`); the others hear it there. Alone, or out of
/// a party, it does nothing: the tool works on this phone.
class SharedTool extends ChangeNotifier {
  SharedTool(this.tool, PartyService? party) : party = sharedParty(party) {
    final pid = this.party?.party?['id'] as String?;
    if (pid != null) _sub = this.party!.backend.watch('tools/$pid').listen(_heard);
  }

  /// This phone's party, for [tool] (from the nearest [PlaySetupScope]).
  factory SharedTool.of(BuildContext context, String tool) =>
      SharedTool(tool, PlaySetupScope.read(context)?.party);

  final String tool;
  final PartyService? party;
  StreamSubscription<Doc?>? _sub;
  var _disposed = false;

  /// The host's latest (null until the host does something).
  Map<String, Object?>? state;

  /// Counts the host's changes (a watcher acts on a new one).
  int n = 0;

  bool get shared => party != null;
  bool get host => !shared || party!.isHost;

  /// Shared, and not the host: look, don't touch.
  bool get watching => shared && !host;

  void _heard(Doc? d) {
    if (d == null || _disposed) return;
    final s = d[tool];
    if (s is! Map) return;
    final count = s['n'] as int? ?? 0;
    if (count == n) return;
    n = count;
    state = s.cast<String, Object?>();
    notifyListeners();
  }

  Future<void> _last = Future.value();

  /// The host's phone tells the party (in order; a lost one is overtaken
  /// by the next).
  void send(Map<String, Object?> s) {
    final pid = party?.party?['id'] as String?;
    if (pid == null || !host) return;
    _last = _last.then((_) async {
      try {
        await party!.signedIn();
        await party!.backend.call('/v1/tools/$pid', {'tool': tool, 'state': s});
      } on Object {
        // The next change sends everything again.
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_sub?.cancel());
    super.dispose();
  }
}

/// A Tabletop page that starts over when you join or leave a party (its
/// helper goes from this phone to everyone's, or back).
class PartyKeyed extends StatelessWidget {
  const PartyKeyed({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = sharedParty(PlaySetupScope.maybeOf(context)?.party);
    return KeyedSubtree(key: ValueKey(p?.party?['id'] ?? 'solo'), child: child);
  }
}

/// The party, from any Tabletop page: start one, invite, see who's in.
/// Shows how many are in it; gold when you're the host.
class PartyButton extends StatelessWidget {
  const PartyButton({super.key});

  @override
  Widget build(BuildContext context) {
    final setup = PlaySetupScope.maybeOf(context);
    if (setup == null) return const SizedBox.shrink();
    final p = sharedParty(setup.party);
    final host = p?.isHost ?? false;
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: ToonButton(
        key: const Key('tool party'),
        color: p == null ? Toon.card : (host ? Toon.yellow : Toon.purple),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
        tooltip: p == null ? 'Play with your party' : (host ? 'Your party: you\'re the host' : 'Your party'),
        onPressed: () {
          Sound.play(Sfx.tap, gain: 0.6);
          setup.mode = PlayMode.friends;
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PartyScreen()));
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              host ? Icons.star_rounded : Icons.groups_rounded,
              size: 22,
              color: p == null ? null : Toon.on(host ? Toon.yellow : Toon.purple),
            ),
            if (p != null) ...[
              const SizedBox(width: 4),
              Text(
                '${p.members.length}',
                style: Toon.text(
                  16,
                  weight: FontWeight.w700,
                  color: Toon.on(host ? Toon.yellow : Toon.purple),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Under a shared helper's title: who drives it.
String sharedLine(SharedTool t, String hostLine) => t.watching
    ? 'The host ${hostLine.toLowerCase()} · you watch'
    : (t.shared ? 'Your party watches' : hostLine);

/// A watcher's note: what the host is doing.
class WatchingNote extends StatelessWidget {
  const WatchingNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('watching'),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: Toon.box(Toon.purple, radius: 12, shadow: 2),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.visibility_rounded, size: 18, color: Toon.on(Toon.purple)),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            style: Toon.text(14, weight: FontWeight.w600, color: Toon.on(Toon.purple)),
          ),
        ),
      ],
    ),
  );
}
