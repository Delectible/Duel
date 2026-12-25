import 'dart:async';

import 'package:flutter/material.dart';

import '../session/away.dart';
import '../theme/toon.dart';
import 'party.dart';
import 'social.dart';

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

  Widget _chip(Key key, Widget mark, String words, Color colour) =>
      LineChip(key: key, mark: mark, words: words, colour: colour);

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

/// The chip itself: a small mark and a few words on a card ([Reconnecting],
/// [WaitingOn]).
class LineChip extends StatelessWidget {
  const LineChip({super.key, required this.mark, required this.words, required this.colour});

  final Widget mark;
  final String words;
  final Color colour;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: Toon.box(Toon.card, radius: 12, shadow: 2),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        const SizedBox(width: 6),
        Text(
          words,
          // (It sits over the game's screen, outside any Material: without
          // this the words get Flutter's yellow "unstyled" underline.)
          style: Toon.text(
            13,
            weight: FontWeight.w600,
            color: colour,
          ).copyWith(decoration: TextDecoration.none),
        ),
      ],
    ),
  );
}

/// "Sam", "Sam and Alex", "Sam, Alex and Kai".
String namesOf(List<String> names) =>
    names.length <= 1 ? names.join() : '${names.take(names.length - 1).join(', ')} and ${names.last}';

/// A party game waiting on someone else's move says so once it has been a
/// while, with their clock: "Waiting for Sam… 23", then "Sam's time is
/// up…" until the referee has moved for them. Never dead air: a long
/// wait is someone thinking (or gone), and the table says which and for
/// how much longer. Same place and look as [Reconnecting] (which wins
/// while the line is down); nothing in the tree, and no redraws, until
/// the wait has lasted [after].
class WaitingOn extends StatefulWidget {
  const WaitingOn({
    super.key,
    required this.party,
    this.after = const Duration(seconds: 5),
    this.top = 50,
    this.names,
  });

  final PartyService party;

  /// A wait shorter than this never shows.
  final Duration after;

  /// As [ReconnectingBar.top].
  final double top;

  /// Everyone being waited for, when the game knows better than whose turn
  /// it is ([OnlineLink.waitingFor]; null: whose turn it is).
  final List<String>? Function()? names;

  @override
  State<WaitingOn> createState() => _WaitingOnState();
}

class _WaitingOnState extends State<WaitingOn> {
  late final Timer _tick;
  String? _words;

  @override
  void initState() {
    super.initState();
    _tick = awakeTimer(const Duration(seconds: 1), (_) => _look());
    widget.party.addListener(_look);
  }

  @override
  void dispose() {
    _tick.cancel();
    widget.party.removeListener(_look);
    super.dispose();
  }

  /// What to say now (null: nothing). Redrawn only when the words change.
  void _look() {
    final words = _now();
    if (words == _words || !mounted) return;
    setState(() => _words = words);
  }

  String? _now() {
    final party = widget.party;
    final m = party.match;
    final left = party.turnMsLeft, heard = party.turnHeard;
    if (m == null || left == null || heard == null || party.trouble) return null;
    if (m['paused'] != null || !party.inGame) return null;
    final several = widget.names?.call();
    final turn = m['turn'];
    if (turn is! int || (several == null && turn == party.seat) || (several?.isEmpty ?? false)) return null;
    final bots = (m['bots'] as List?) ?? const [];
    if (several == null && ((turn < bots.length && bots[turn] != null) || party.standIn(turn))) return null;
    if (party.clockNow.difference(heard) < widget.after) return null;
    final name = several == null ? party.nameAt(turn) : namesOf(several);
    final secs = (left / 1000).ceil();
    return secs > 0 ? 'Waiting for $name… $secs' : '$name’s time is up…';
  }

  @override
  Widget build(BuildContext context) {
    final words = _words;
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.only(top: widget.top),
          child: Center(
            child: IgnorePointer(
              child: AnimatedSwitcher(
                duration: Motion.of(Motion.normal),
                switchInCurve: Motion.ease,
                switchOutCurve: Motion.exit,
                child: words == null
                    ? const SizedBox.shrink(key: ValueKey('no wait'))
                    : RepaintBoundary(
                        key: const ValueKey('wait'),
                        child: Semantics(
                          liveRegion: false,
                          child: LineChip(
                            key: const Key('waiting on'),
                            mark: Icon(Icons.hourglass_bottom_rounded, size: 14, color: Toon.muted),
                            words: words,
                            colour: Toon.muted,
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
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

/// A menu screen that talks to the referee (the party, friends): the same
/// chip for the end of its header row, following [party]'s line (nothing
/// at all offline, where [party] is null). It takes what room is left
/// after the title, shrinking a little on a narrow phone.
///
/// A game asks the referee something every few seconds anyway; a menu
/// doesn't, so while the chip is up this asks ([probeEvery]: a hello,
/// which the referee only writes down when something changed) until an
/// answer comes: "Reconnecting…" is then true, and it clears by itself.
class LineStatus extends StatefulWidget {
  const LineStatus({super.key, required this.party, this.probeEvery = const Duration(seconds: 6)});

  final PartyService? party;
  final Duration probeEvery;

  @override
  State<LineStatus> createState() => _LineStatusState();
}

class _LineStatusState extends State<LineStatus> {
  Timer? _probe;
  PartyService? _party;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(LineStatus old) {
    super.didUpdateWidget(old);
    if (old.party != widget.party) _follow();
  }

  void _follow() {
    _party?.removeListener(_changed);
    _party = widget.party?..addListener(_changed);
    _changed();
  }

  /// The timer runs only while there's trouble (none otherwise: nothing
  /// ticks behind a healthy screen).
  void _changed() {
    final trouble = _party?.trouble ?? false;
    if (!trouble) {
      _probe?.cancel();
      _probe = null;
    } else {
      _probe ??= awakeTimer(widget.probeEvery, (_) => _ask());
    }
  }

  void _ask() {
    final party = _party;
    // Not from under another screen (that one asks for itself).
    if (party == null || !mounted || !(ModalRoute.isCurrentOf(context) ?? true)) return;
    final social = Social.of(party);
    unawaited(social != null ? social.hello(force: true) : party.hello(force: true));
  }

  @override
  void dispose() {
    _party?.removeListener(_changed);
    _probe?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final party = widget.party;
    if (party == null) return const SizedBox.shrink();
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.only(left: 8),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          // Its own listener: the screen isn't rebuilt for the chip.
          child: ListenableBuilder(
            listenable: party,
            builder: (context, _) => Reconnecting(on: party.trouble),
          ),
        ),
      ),
    );
  }
}
