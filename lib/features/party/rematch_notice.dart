import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/online/party.dart';
import '../../core/theme/toon.dart';
import 'lobby.dart';

/// The host hears who's asking for a rematch of the party's game that was
/// stopped early (or that they left): a notice at the top of whatever
/// screen is showing, naming them, with Rematch (starts it for the party).
/// ✕ puts it away until someone else asks. Sits round home, under
/// [SocialWatcher].
class RematchWatcher extends StatefulWidget {
  const RematchWatcher({super.key, required this.child});

  final Widget child;

  @override
  State<RematchWatcher> createState() => _RematchWatcherState();
}

class _RematchWatcherState extends State<RematchWatcher> {
  PartyService? _party;
  OverlayEntry? _entry;

  /// The asks put away with ✕ (match and names).
  String? _closed;
  var _asks = (names: const <String>[], everyone: false);
  String _game = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final party = PartyScope.read(context);
    if (party == _party) return;
    _party?.removeListener(_changed);
    _party = party;
    party?.addListener(_changed);
    _changed();
  }

  @override
  void dispose() {
    _party?.removeListener(_changed);
    _hide();
    super.dispose();
  }

  /// The party can change mid-build: the notice catches up just after.
  void _changed() => scheduleMicrotask(_update);

  String? get _key {
    final m = _party?.match;
    return _asks.names.isEmpty ? null : '${m?['id']}:${_asks.names.join(',')}';
  }

  void _update() {
    final party = _party;
    if (!mounted || party == null) return;
    _asks = party.rematchAsks;
    _game = gameName(party.match?['game'] as String?);
    final key = _key;
    if (key == null || key == _closed) return _hide();
    final entry = _entry;
    if (entry != null) return entry.markNeedsBuild();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _entry = OverlayEntry(
      builder: (context) => RematchNotice(
        names: _asks.names,
        everyone: _asks.everyone,
        game: _game,
        busy: party.busy,
        onRematch: _rematch,
        onClose: () {
          _closed = _key;
          _hide();
        },
      ),
    );
    overlay.insert(_entry!);
  }

  Future<void> _rematch() async {
    final party = _party;
    if (party == null) return;
    final error = await party.rematch(start: true);
    if (error != null && mounted) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error)));
    }
  }

  void _hide() {
    final entry = _entry;
    _entry = null;
    entry
      ?..remove()
      ..dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// "Sam is asking for a rematch", "Everyone is asking for a rematch": the
/// host's notice, with Rematch.
class RematchNotice extends StatelessWidget {
  const RematchNotice({
    super.key,
    required this.names,
    required this.everyone,
    required this.game,
    required this.onRematch,
    required this.onClose,
    this.busy = false,
  });

  final List<String> names;
  final bool everyone;
  final String game;
  final bool busy;
  final VoidCallback onRematch;
  final VoidCallback onClose;

  static String line(List<String> names, {required bool everyone}) {
    if (everyone) return 'Everyone is asking for a rematch';
    final who = names.length < 2
        ? names.join()
        : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
    return '$who ${names.length == 1 ? 'is' : 'are'} asking for a rematch';
  }

  @override
  Widget build(BuildContext context) => Positioned(
    top: 0,
    left: 0,
    right: 0,
    child: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Material(
              type: MaterialType.transparency,
              child: ToonBox(
                key: const Key('rematch notice'),
                color: Toon.yellow,
                padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                child: Row(
                  children: [
                    const Icon(Icons.replay_rounded, color: Toon.inkLight),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            line(names, everyone: everyone),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Toon.text(16, weight: FontWeight.w700, color: Toon.inkLight),
                          ),
                          Text(
                            'Rematch starts $game again for everyone.',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Toon.text(13, weight: FontWeight.w500, color: Toon.inkLight),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ToonButton(
                      key: const Key('rematch now'),
                      color: Toon.green,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      onPressed: busy ? null : onRematch,
                      child: Text('Rematch', style: Toon.text(16, weight: FontWeight.w700)),
                    ),
                    IconButton(
                      key: const Key('rematch close'),
                      tooltip: 'Close',
                      onPressed: onClose,
                      icon: const Icon(Icons.close_rounded, color: Toon.inkLight),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
