import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/toon.dart';
import 'party.dart';

/// The one connection status every online screen shows the same way: a
/// quiet chip while calls or live updates aren't getting through (offline,
/// or the server slow). Never an error dialog mid-game, and never in the
/// way: it takes no taps.
///
/// - It waits [grace] before showing, so a hiccup that mends itself (most
///   do: [RefereeHttp] tries again at once) never flickers a chip.
/// - "Reconnecting…" with [ToonSpinner], eased in and out ([Motion]).
/// - Once things arrive again it says "Back online" for [thanks], then
///   goes. (Only if it had shown: no chip, no thanks.)
/// - While nothing's wrong there's nothing in the tree: no spinner
///   ticking unseen behind a game.
class Reconnecting extends StatefulWidget {
  const Reconnecting({
    super.key,
    required this.on,
    this.grace = const Duration(milliseconds: 900),
    this.thanks = const Duration(milliseconds: 1600),
  });

  /// Something isn't getting through ([PartyService.trouble], a table's own).
  final bool on;

  /// Trouble shorter than this never shows.
  final Duration grace;

  /// How long "Back online" stays.
  final Duration thanks;

  @override
  State<Reconnecting> createState() => _ReconnectingState();
}

enum _Line { fine, waiting, down, back }

class _ReconnectingState extends State<Reconnecting> {
  var _line = _Line.fine;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.on) _went();
  }

  @override
  void didUpdateWidget(Reconnecting old) {
    super.didUpdateWidget(old);
    if (widget.on == old.on) return;
    if (widget.on) {
      _went();
    } else {
      _came();
    }
  }

  /// Trouble: shown after the grace (at once if "Back online" was still up).
  void _went() {
    _timer?.cancel();
    if (_line == _Line.back) {
      _line = _Line.down;
      return;
    }
    _line = _Line.waiting;
    _timer = Timer(widget.grace, () {
      if (mounted) setState(() => _line = _Line.down);
    });
  }

  /// Through again.
  void _came() {
    _timer?.cancel();
    if (_line != _Line.down) {
      _line = _Line.fine;
      return;
    }
    _line = _Line.back;
    _timer = Timer(widget.thanks, () {
      if (mounted) setState(() => _line = _Line.fine);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Widget _chip(Key key, Widget mark, String words, Color colour) => Container(
    key: key,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: Toon.box(Toon.card, radius: 12, shadow: 2),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        const SizedBox(width: 6),
        Text(
          words,
          style: Toon.text(13, weight: FontWeight.w600, color: colour),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedSwitcher(
      duration: Motion.of(Motion.normal),
      reverseDuration: Motion.of(Motion.normal),
      switchInCurve: Motion.ease,
      switchOutCurve: Motion.exit,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, -0.35), end: Offset.zero).animate(animation),
          child: child,
        ),
      ),
      child: switch (_line) {
        _Line.fine || _Line.waiting => const SizedBox.shrink(key: ValueKey('line fine')),
        _Line.down => Semantics(
          key: const ValueKey('line down'),
          liveRegion: true,
          child: _chip(
            const Key('reconnecting'),
            // Its dots hop only while it's up.
            const ToonSpinner(size: 5),
            'Reconnecting…',
            Toon.muted,
          ),
        ),
        _Line.back => Semantics(
          key: const ValueKey('line back'),
          liveRegion: true,
          child: _chip(
            const Key('back online'),
            const Icon(Icons.check_circle_rounded, size: 15, color: Toon.green),
            'Back online',
            Toon.fg,
          ),
        ),
      },
    ),
  );
}

/// [Reconnecting] at the top of a game screen, under its top bar.
class ReconnectingBar extends StatelessWidget {
  const ReconnectingBar({super.key, required this.on, this.top = 50});

  final bool on;

  /// How far under the top of the safe area (just under a game's top bar, clear of the words in the strip below it).
  final double top;

  @override
  Widget build(BuildContext context) => Positioned(
    top: 0,
    left: 0,
    right: 0,
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.only(top: top),
        child: Center(child: Reconnecting(on: on)),
      ),
    ),
  );
}

/// A menu screen that talks to the referee (the party, friends): [child]
/// with the same chip floating over its top, following [party]'s line
/// (nothing at all offline, where [party] is null).
class LineStatus extends StatelessWidget {
  const LineStatus({super.key, required this.party, required this.child, this.top = 6});

  final PartyService? party;
  final Widget child;
  final double top;

  @override
  Widget build(BuildContext context) {
    final party = this.party;
    if (party == null) return child;
    return Stack(
      children: [
        child,
        // Its own listener: the screen under it isn't rebuilt for the chip.
        ListenableBuilder(
          listenable: party,
          builder: (context, _) => ReconnectingBar(on: party.trouble, top: top),
        ),
      ],
    );
  }
}
