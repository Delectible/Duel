import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../session/away.dart';
import '../theme/toon.dart';
import 'table_bits.dart';

/// Online tables: the hands the referee played for you while you were
/// away (folded, or at Blackjack the dealer stood for you), told once
/// you're back, with why: Duel wasn't on screen (the app in the
/// background, the window minimised or its tab hidden), or "Are you still
/// here?" went unanswered.
///
/// [count] is how many so far, as the referee has it (it only goes up
/// while you're at this table). Each change of [listenable] (and coming
/// back) compares it with what it was when you were last here.
class AwayNote extends StatefulWidget {
  const AwayNote({
    super.key,
    required this.listenable,
    required this.count,
    this.checks,
    this.bets,
    this.stood = false,
    this.overTable = false,
  });

  final Listenable listenable;
  final int Function() count;

  /// Poker: the turns checked for you, where folding wasn't needed.
  final int Function()? checks;

  /// Poker: the turns a bot in your seat called or raised.
  final int Function()? bets;

  /// Blackjack: the dealer stood for you (nothing's folded).
  final bool stood;

  /// Over a whole [GameLayout] screen: on its side, kept over the table,
  /// clear of the side panel.
  final bool overTable;

  /// After coming back, what the referee does about your turn (it only
  /// acts when a phone asks) can take a few seconds to come in.
  static const backFor = Duration(seconds: 15);

  /// Shown this long, unless tapped away.
  static const showFor = Duration(seconds: 9);

  /// Why you were away, in words.
  static String why({required bool idle}) =>
      idle ? 'you didn\u2019t answer \u201cAre you still here?\u201d' : 'Duel wasn\u2019t on screen';

  /// The note: [n] hands folded, [checks] turns checked, [bets] called or
  /// raised, [idle] the reason.
  static String text(int n, {int checks = 0, int bets = 0, required bool idle, bool stood = false}) {
    final hands = n == 1 ? 'a hand' : '$n hands';
    String times(int n) => n == 1 ? 'once' : '$n times';
    final did = [
      if (n > 0) 'folded $hands for you',
      if (checks > 0) 'checked for you ${times(checks)}',
      if (bets > 0) 'called or raised for you ${times(bets)}',
    ];
    final said = did.length < 2 ? did.join() : '${did.sublist(0, did.length - 1).join(', ')} and ${did.last}';
    final what = stood ? 'The dealer stood for you on $hands' : 'We $said';
    return '$what: ${why(idle: idle)} on your turn.';
  }

  @override
  State<AwayNote> createState() => _AwayNoteState();
}

class _AwayNoteState extends State<AwayNote> {
  /// The counts when you were last here.
  ({int folds, int checks, int bets})? _seen;

  /// Away since the count was last seen (and why), and when you came back.
  bool _away = false, _idle = false;
  DateTime? _backAt;

  String? _note;
  Timer? _hide;

  static bool get _here => !Away.now && !Absent.now && !Absent.tabHidden;

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_check);
    Away.notifier.addListener(_check);
    Absent.notifier.addListener(_check);
    _check();
  }

  @override
  void didUpdateWidget(AwayNote old) {
    super.didUpdateWidget(old);
    if (old.listenable != widget.listenable) {
      old.listenable.removeListener(_check);
      widget.listenable.addListener(_check);
    }
  }

  void _check() {
    if (!mounted) return;
    final n = (folds: widget.count(), checks: widget.checks?.call() ?? 0, bets: widget.bets?.call() ?? 0);
    if (!_here) {
      if (!_away) _idle = false;
      _away = true;
      _idle = _idle || (Absent.idle && !Away.now && !Absent.tabHidden);
      _backAt = null;
      return;
    }
    final seen = _seen;
    if (_away && _backAt == null) _backAt = DateTime.now();
    final back = _backAt;
    if (back != null && DateTime.now().difference(back) > AwayNote.backFor) {
      _away = false;
      _backAt = null;
    }
    if (seen == null || n.folds + n.checks + n.bets <= seen.folds + seen.checks + seen.bets) {
      _seen = n;
      return;
    }
    _seen = n;
    if (!_away) return;
    // More since you were last here (and you've been away): say so, adding
    // to a note still up.
    final before = _note == null ? (folds: 0, checks: 0, bets: 0) : _shownCount;
    _shownCount = (
      folds: before.folds + max(0, n.folds - seen.folds),
      checks: before.checks + max(0, n.checks - seen.checks),
      bets: before.bets + max(0, n.bets - seen.bets),
    );
    _hide?.cancel();
    _hide = Timer(AwayNote.showFor, _close);
    setState(
      () => _note = AwayNote.text(
        _shownCount.folds,
        checks: _shownCount.checks,
        bets: _shownCount.bets,
        idle: _idle,
        stood: widget.stood,
      ),
    );
  }

  var _shownCount = (folds: 0, checks: 0, bets: 0);

  void _close() {
    _hide?.cancel();
    if (mounted) setState(() => _note = null);
  }

  @override
  void dispose() {
    _hide?.cancel();
    widget.listenable.removeListener(_check);
    Away.notifier.removeListener(_check);
    Absent.notifier.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final note = _note;
    if (note == null) return const SizedBox.shrink();
    return LayoutBuilder(builder: (context, box) => _at(box, note));
  }

  Widget _at(BoxConstraints box, String note) {
    final panel = widget.overTable && GameLayout.isWide(box.biggest)
        ? GameLayout.panelWidth(box.maxWidth)
        : 0.0;
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16 + panel, 0),
        child: Pop(
          key: ValueKey(note),
          child: GestureDetector(
            onTap: _close,
            child: Container(
              key: const Key('away note'),
              constraints: const BoxConstraints(maxWidth: 380),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              decoration: Toon.box(Toon.yellow, radius: 14, shadow: 3),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'While you were away',
                    style: Toon.text(13, weight: FontWeight.w800, color: Toon.inkLight),
                  ),
                  Text(
                    note,
                    textAlign: TextAlign.center,
                    style: Toon.text(14, weight: FontWeight.w600, color: Toon.inkLight),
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
